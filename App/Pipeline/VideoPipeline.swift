@preconcurrency import AVFoundation
import CoreImage
import OSLog

/// All capture, output and renderer state is confined to one queue. AVFoundation drops late input.
final class VideoPipeline: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Status: Equatable {
        case idle
        case starting
        case live
        case failed(String)
    }

    @MainActor var onStatus: ((Status) -> Void)?
    @MainActor var onOutputChange: ((_ hasFailed: Bool) -> Void)?
    private let queue = DispatchQueue(
        label: "CamMyMac.video", qos: .userInitiated, autoreleaseFrequency: .workItem)
    private var session: AVCaptureSession?
    private var cameraID: String?
    private var movie: MovieLoop?
    private var still: CIImage?
    private var isForegroundMirrored = false
    private var isBackgroundMirrored = false
    private var preparing: Task<Void, Never>?
    private var generation = 0
    private var requestedBackground: UUID?
    private var compositor: Compositor?
    private var output: CameraOutput?
    private var preview: AVSampleBufferVideoRenderer?
    private var lastTime = CMTime.invalid
    private var status = Status.idle {
        didSet {
            if oldValue != status {
                let value = status
                DispatchQueue.main.async { self.onStatus?(value) }
            }
        }
    }
    #if DEBUG
        private var metrics = FrameMetrics()
    #endif

    func update(
        device: AVCaptureDevice?, background: Background?,
        isForegroundMirrored: Bool = false, isBackgroundMirrored: Bool = false,
        preview: AVSampleBufferVideoRenderer?,
        destination: Destination?
    ) {
        queue.async {
            guard let device, let background, preview != nil || destination != nil else {
                self.stop()
                self.status = .idle
                return
            }
            if self.cameraID != device.uniqueID { self.stop() }
            self.isForegroundMirrored = isForegroundMirrored
            self.isBackgroundMirrored = isBackgroundMirrored
            if self.preview !== preview {
                self.preview?.flush(removingDisplayedImage: true)
                self.preview = preview
            }
            if self.output?.destination != destination {
                self.output = nil
                if let destination {
                    self.output = CameraOutput(destination)
                    let hasFailed = self.output == nil
                    DispatchQueue.main.async { self.onOutputChange?(hasFailed) }
                    if hasFailed && preview == nil {
                        self.stop()
                        self.status = .idle
                        return
                    }
                }
            }
            guard self.requestedBackground != background.id else { return }
            self.preparing?.cancel()
            self.generation += 1
            let current = self.generation
            self.requestedBackground = background.id
            self.cameraID = device.uniqueID
            self.status = .starting
            self.preparing = Task {
                do {
                    let asset = background.isImage ? nil : try await background.video()
                    let track = try await asset?.loadTracks(withMediaType: .video).first
                    let transform = try await track?.load(.preferredTransform) ?? .identity
                    let still = background.isImage ? CIImage(cgImage: try background.image(maxSize: 3840)) : nil
                    self.queue.async {
                        guard self.generation == current else { return }
                        do {
                            self.still = still
                            self.movie = asset.map { MovieLoop(asset: $0, transform: transform) }
                            if self.session == nil { try self.start(device) }
                        } catch {
                            self.fail(error.localizedDescription)
                        }
                    }
                } catch {
                    self.queue.async {
                        if self.generation == current { self.fail(error.localizedDescription) }
                    }
                }
            }
        }
    }

    private func start(_ device: AVCaptureDevice) throws {
        let session = AVCaptureSession()
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw AVError(.deviceNotConnected) }
        session.addInput(input)
        if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
        let video = AVCaptureVideoDataOutput()
        video.alwaysDiscardsLateVideoFrames = true
        guard session.canAddOutput(video) else { throw AVError(.sessionConfigurationChanged) }
        session.addOutput(video)
        let yuv = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        if video.availableVideoPixelFormatTypes.contains(yuv) {
            video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: yuv]
        }
        if device.activeFormat.videoSupportedFrameRateRanges.contains(where: {
            $0.minFrameRate <= 30 && $0.maxFrameRate >= 30
        }) {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            device.activeVideoMinFrameDuration = CameraFormat.interval
            device.activeVideoMaxFrameDuration = CameraFormat.interval
        }
        compositor = try Compositor()
        video.setSampleBufferDelegate(self, queue: queue)
        self.session = session
        session.startRunning()
        if !session.isRunning { throw AVError(.deviceInUseByAnotherApplication) }
    }

    private func stop() {
        #if DEBUG
            if session != nil { Logger(subsystem: "CamMyMac", category: "video").notice("Stopping capture") }
        #endif
        generation += 1
        preparing?.cancel()
        preparing = nil
        requestedBackground = nil
        movie = nil
        still = nil
        output = nil
        preview?.flush(removingDisplayedImage: true)
        preview = nil
        session?.stopRunning()
        session = nil
        compositor = nil
        cameraID = nil
        lastTime = .invalid
        #if DEBUG
            metrics = FrameMetrics()
        #endif
    }

    private func fail(_ message: String) {
        Logger(subsystem: "CamMyMac", category: "video").error("Capture failed: \(message)")
        stop()
        status = .failed(message)
    }

    func captureOutput(
        _ captureOutput: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        dispatchPrecondition(condition: .onQueue(queue))
        #if DEBUG
            let arrival = CMClockGetTime(CMClockGetHostTimeClock()).seconds
        #endif
        guard let session, session.outputs.first === captureOutput,
            let compositor, let image = sample.imageBuffer,
            let clock = session.synchronizationClock
        else { return }
        let time = CMSyncConvertTime(sample.presentationTimeStamp, from: clock, to: CMClockGetHostTimeClock())
        guard time.isNumeric, !lastTime.isValid || (time - lastTime).seconds > 0.030 else { return }
        lastTime = time
        do {
            guard let frame = try still ?? movie?.frame(),
                let rendered = try compositor.compose(
                    camera: image, background: frame, isForegroundMirrored: isForegroundMirrored,
                    isBackgroundMirrored: isBackgroundMirrored, time: time)
            else { return }
            assert(output != nil || preview != nil)
            let didSend = output?.send(rendered) ?? false
            if let preview {
                if preview.requiresFlushToResumeDecoding { preview.flush() }
                if preview.isReadyForMoreMediaData { preview.enqueue(rendered) }
            }
            status = .live
            #if DEBUG
                metrics.record(
                    time: time, arrival: arrival, gpu: compositor.gpuTime, loops: movie?.loopCount ?? 0,
                    didSend: didSend
                )
            #endif
        } catch {
            fail(error.localizedDescription)
        }
    }
}
