import CoreMediaIO
import Foundation
import IOKit.audio

#if DEBUG
    import OSLog
#endif

/// CMIO calls all three sources on the same serial client queue.
final class CameraDevice: NSObject, CMIOExtensionDeviceSource {
    let queue = DispatchQueue(label: "CamMyMac.relay", qos: .userInteractive)
    private(set) var device: CMIOExtensionDevice!
    private let source: VideoStream
    private let sink: VideoStream
    private var timer: DispatchSourceTimer?
    private var isReading = false
    private var generation = 0
    #if DEBUG
        private var frames = 0
        private var latency = 0.0
        private var start = 0.0
    #endif

    override init() {
        var description: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(
            allocator: nil, codecType: CameraFormat.pixelFormat,
            width: Int32(CameraFormat.width), height: Int32(CameraFormat.height),
            extensions: nil, formatDescriptionOut: &description)
        let format = CMIOExtensionStreamFormat(
            formatDescription: description!, maxFrameDuration: CameraFormat.interval,
            minFrameDuration: CameraFormat.interval, validFrameDurations: nil)
        source = VideoStream(direction: .source, format: format)
        sink = VideoStream(direction: .sink, format: format)
        super.init()
        device = CMIOExtensionDevice(
            localizedName: "CamMyMac", deviceID: CameraFormat.deviceID, legacyDeviceID: nil, source: self)
        try! device.addStream(source.stream)
        try! device.addStream(sink.stream)
        sink.onChange = { [weak self] in self?.updateReader() }
    }

    let availableProperties: Set<CMIOExtensionProperty> = [.deviceModel, .deviceTransportType]

    func deviceProperties(forProperties properties: Set<CMIOExtensionProperty>) throws
        -> CMIOExtensionDeviceProperties
    {
        let result = CMIOExtensionDeviceProperties(dictionary: [:])
        result.model = "CamMyMac"
        result.transportType = kIOAudioDeviceTransportTypeVirtual
        return result
    }

    func setDeviceProperties(_ deviceProperties: CMIOExtensionDeviceProperties) throws {}

    private func updateReader() {
        generation += 1
        timer?.cancel()
        timer = nil
        isReading = false
        guard sink.isRunning else { return }
        #if DEBUG
            frames = 0
            latency = 0
            start = CMClockGetTime(CMClockGetHostTimeClock()).seconds
        #endif
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1.0 / 60, leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in self?.consume() }
        self.timer = timer
        timer.resume()
    }

    private func consume() {
        guard !isReading, let client = sink.stream.streamingClients.first else { return }
        isReading = true
        let current = generation
        sink.stream.consumeSampleBuffer(from: client) { [weak self] sample, sequence, flags, _, _ in
            self?.queue.async { [weak self] in
                guard let self, current == self.generation else { return }
                self.isReading = false
                guard let sample else { return }
                let time = sample.presentationTimeStamp
                if self.source.isRunning, time.isNumeric, time.seconds >= 0,
                    let image = sample.imageBuffer,
                    CVPixelBufferGetPixelFormatType(image) == CameraFormat.pixelFormat,
                    CVPixelBufferGetWidth(image) == CameraFormat.width,
                    CVPixelBufferGetHeight(image) == CameraFormat.height
                {
                    let nanos = time.convertScale(1_000_000_000, method: .default).value
                    self.source.stream.send(
                        sample, discontinuity: flags, hostTimeInNanoseconds: UInt64(clamping: nanos))
                    #if DEBUG
                        let now = CMClockGetTime(CMClockGetHostTimeClock()).seconds
                        self.frames += 1
                        self.latency += now - time.seconds
                        if now - self.start >= 5 {
                            let fps = Double(self.frames) / (now - self.start)
                            let delay = self.latency * 1000 / Double(self.frames)
                            let clients = self.source.stream.streamingClients.count
                            let summary = String(
                                format: "%.1f fps, %.1f ms capture to relay, %d viewers", fps, delay, clients)
                            Logger(subsystem: "CamMyMac", category: "relay").notice("\(summary, privacy: .public)")
                            self.frames = 0
                            self.latency = 0
                            self.start = now
                        }
                    #endif
                }
                self.sink.stream.notifyScheduledOutputChanged(
                    CMIOExtensionScheduledOutput(
                        sequenceNumber: sequence, hostTimeInNanoseconds: DispatchTime.now().uptimeNanoseconds))
            }
        }
    }
}
