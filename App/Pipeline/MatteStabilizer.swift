import CoreImage
import CoreMedia
import Metal

/// Tracks confidence and brightness at Vision's mask resolution, before edge-guided upsampling.
final class MatteStabilizer {
    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private let maskSpace = CGColorSpace(name: CGColorSpace.linearSRGB)!
    private var buffers: Buffers?
    private var lastTime = CMTime.invalid

    init(queue: MTLCommandQueue) throws {
        self.queue = queue
        let library = try queue.device.makeLibrary(source: Self.source, options: nil)
        guard let function = library.makeFunction(name: "stabilize") else { throw CocoaError(.featureUnsupported) }
        pipeline = try queue.device.makeComputePipelineState(function: function)
    }

    func apply(to mask: CIImage, camera: CIImage, time: CMTime, context: CIContext) -> CIImage {
        let size = mask.extent.size
        if buffers?.size != size {
            buffers = Buffers(device: queue.device, size: size)
            lastTime = .invalid
        }
        guard let buffers, let command = queue.makeCommandBuffer() else { return mask }
        let guide = camera.transformed(
            by: CGAffineTransform(scaleX: size.width / camera.extent.width, y: size.height / camera.extent.height),
            highQualityDownsample: false)
        context.render(mask, to: buffers.input, commandBuffer: command, bounds: mask.extent, colorSpace: maskSpace)
        context.render(
            guide, to: buffers.guide, commandBuffer: command, bounds: mask.extent, colorSpace: colorSpace)
        guard let encoder = command.makeComputeCommandEncoder() else { return mask }
        let dt = (time - lastTime).seconds
        var elapsed = Float(dt > 0 && dt < 0.2 ? dt : 0)
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(buffers.input, index: 0)
        encoder.setTexture(buffers.guide, index: 1)
        encoder.setTexture(buffers.output, index: 2)
        encoder.setBuffer(buffers.history, offset: 0, index: 0)
        encoder.setBytes(&elapsed, length: MemoryLayout<Float>.size, index: 1)
        encoder.dispatchThreads(
            MTLSize(width: buffers.input.width, height: buffers.input.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        encoder.endEncoding()
        // The final Core Image render runs on this same serial Metal queue.
        command.commit()
        lastTime = time
        return buffers.result
    }

    private struct Buffers {
        let size: CGSize
        let input, guide, output: MTLTexture
        let history: MTLBuffer
        let result: CIImage

        init?(device: MTLDevice, size: CGSize) {
            let width = Int(size.width)
            let height = Int(size.height)
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
            descriptor.storageMode = .private
            descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
            guard let input = device.makeTexture(descriptor: descriptor),
                let guide = device.makeTexture(descriptor: descriptor),
                let output = device.makeTexture(descriptor: descriptor),
                let history = device.makeBuffer(
                    length: width * height * MemoryLayout<SIMD2<Float>>.stride, options: .storageModePrivate),
                let result = CIImage(mtlTexture: output, options: [.colorSpace: NSNull()])
            else { return nil }
            self.size = size
            self.input = input
            self.guide = guide
            self.output = output
            self.history = history
            self.result = result
        }
    }

    private static let source = """
        #include <metal_stdlib>
        using namespace metal;
        kernel void stabilize(texture2d<float> mask [[texture(0)]], texture2d<float, access::read> guide [[texture(1)]],
                              texture2d<float, access::write> result [[texture(2)]],
                              device float2 *history [[buffer(0)]], constant float &elapsed [[buffer(1)]],
                              uint2 p [[thread_position_in_grid]]) {
            constexpr sampler tap(coord::pixel, address::clamp_to_edge, filter::linear);
            float2 uv = float2(p) + 0.5;
            float center = mask.sample(tap, uv).r;
            float support = 0.25 * (mask.sample(tap, uv + float2(-1.5, -1.5)).r +
                                    mask.sample(tap, uv + float2( 1.5, -1.5)).r +
                                    mask.sample(tap, uv + float2(-1.5,  1.5)).r +
                                    mask.sample(tap, uv + float2( 1.5,  1.5)).r);
            // Suppress isolated specks and pull the matte slightly inside the silhouette.
            float confidence = min(center, 0.65 * center + 0.35 * support) * smoothstep(0.02, 0.30, support);
            float luma = dot(guide.read(p).rgb, float3(0.2126, 0.7152, 0.0722));
            uint i = p.y * mask.get_width() + p.x;
            if (elapsed > 0) {
                float2 old = history[i];
                float motion = smoothstep(0.025, 0.115, abs(luma - old.y));
                // Hold a stationary foreground through brief dropouts. Follow movement immediately.
                float rate = mix(confidence < old.x ? 5.5 : 9.0, 85.0, motion);
                confidence = mix(old.x, confidence, 1.0 - exp(-rate * elapsed));
            }
            history[i] = float2(confidence, luma);
            float matte = smoothstep(0.31, 0.82, confidence);
            result.write(float4(matte, matte, matte, 1.0), p);
        }
        """
}
