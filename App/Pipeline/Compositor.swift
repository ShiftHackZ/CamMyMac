import CoreImage
import CoreImage.CIFilterBuiltins
import CoreMedia
import Metal
import Vision

final class Compositor {
    private let context: CIContext
    private let pool: CVPixelBufferPool
    private let limit = [kCVPixelBufferPoolAllocationThresholdKey: 6] as CFDictionary
    private let bounds = CGRect(x: 0, y: 0, width: CameraFormat.width, height: CameraFormat.height)
    private let sequence = VNSequenceRequestHandler()
    private let segmentation = VNGeneratePersonSegmentationRequest()
    private let stabilizer: MatteStabilizer
    private let refine = CIFilter.edgePreserveUpsample()
    private let blend = CIFilter.blendWithMask()
    private var format: CMVideoFormatDescription?
    #if DEBUG
        private(set) var gpuTime: Double = 0
    #endif

    init() throws {
        guard let queue = MTLCreateSystemDefaultDevice()?.makeCommandQueue() else {
            throw CocoaError(.featureUnsupported)
        }
        context = CIContext(mtlCommandQueue: queue, options: [.cacheIntermediates: false])
        stabilizer = try MatteStabilizer(queue: queue)
        segmentation.qualityLevel = .balanced
        segmentation.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let attributes: [CFString: Any] = [
            kCVPixelBufferWidthKey: CameraFormat.width,
            kCVPixelBufferHeightKey: CameraFormat.height,
            kCVPixelBufferPixelFormatTypeKey: CameraFormat.pixelFormat,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary,
            kCVPixelBufferMetalCompatibilityKey: true,
        ]
        var buffers: CVPixelBufferPool?
        guard CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &buffers) == kCVReturnSuccess,
            let buffers
        else { throw CocoaError(.fileWriteUnknown) }
        pool = buffers
    }

    func compose(
        camera: CVPixelBuffer, background: CIImage, isForegroundMirrored: Bool,
        isBackgroundMirrored: Bool, time: CMTime
    ) throws -> CMSampleBuffer? {
        var result: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limit, &result) == kCVReturnSuccess,
            let result
        else { return nil }
        // Reuse the stateful request for temporal smoothing, and use camera luminance to guide matte edges.
        try sequence.perform([segmentation], on: camera, orientation: .up)
        guard let matte = segmentation.results?.first?.pixelBuffer else { return nil }
        let person = CIImage(cvPixelBuffer: camera)
        // Refine at half size. The camera and movie remain full resolution.
        refine.inputImage = person.transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5))
        let confidence = CIImage(cvPixelBuffer: matte, options: [.colorSpace: NSNull()])
        refine.smallImage = stabilizer.apply(to: confidence, camera: person, time: time, context: context)
        guard let mask = refine.outputImage else { return nil }
        // Keep the history in sensor coordinates. Flip the aligned foreground and mask together.
        let foregroundOrientation: CGImagePropertyOrientation = isForegroundMirrored ? .upMirrored : .up
        let backgroundOrientation: CGImagePropertyOrientation = isBackgroundMirrored ? .upMirrored : .up
        blend.inputImage = fill(person).oriented(foregroundOrientation)
        blend.maskImage = fill(mask).oriented(foregroundOrientation)
        blend.backgroundImage = fill(background).oriented(backgroundOrientation)
            .composited(over: CIImage.black.cropped(to: bounds))
        guard let image = blend.outputImage else { return nil }
        let destination = CIRenderDestination(pixelBuffer: result)
        destination.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        let task = try context.startTask(toRender: image, to: destination)
        let info = try task.waitUntilCompleted()
        #if DEBUG
            gpuTime = info.kernelExecutionTime
        #endif
        if format == nil {
            format = try CMVideoFormatDescription(imageBuffer: result)
        }
        guard let format else { return nil }
        let timing = CMSampleTimingInfo(
            duration: CameraFormat.interval, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        return try CMSampleBuffer(
            imageBuffer: result, formatDescription: format, sampleTiming: timing)
    }

    private func fill(_ image: CIImage) -> CIImage {
        let scale = max(bounds.width / image.extent.width, bounds.height / image.extent.height)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return scaled.transformed(
            by: CGAffineTransform(
                translationX: bounds.midX - scaled.extent.midX, y: bounds.midY - scaled.extent.midY)
        ).cropped(to: bounds)
    }
}
