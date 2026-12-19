#if DEBUG
    import CoreMedia
    import OSLog

    /// Local debug measurements only. Latency ends at submission, before the meeting app renders.
    struct FrameMetrics {
        private let log = Logger(subsystem: "CamMyMac", category: "video")
        private var start: Double?
        private var count = 0
        private var sent = 0
        private var latency = 0.0
        private var processing = 0.0
        private var gpuTime = 0.0

        mutating func record(time: CMTime, arrival: Double, gpu: Double, loops: Int, didSend: Bool) {
            let now = CMClockGetTime(CMClockGetHostTimeClock()).seconds
            guard let start else {
                self.start = now
                return
            }
            count += 1
            if didSend { sent += 1 }
            latency += now - time.seconds
            processing += now - arrival
            gpuTime += gpu
            guard now - start >= 5 else { return }
            let frames = Double(count)
            let summary = String(
                format:
                    "%.1f fps, %.1f ms capture to submit, %.1f ms processing, %.2f ms CI kernels, loops %d, sink %d/%d",
                frames / (now - start), 1000 * latency / frames, 1000 * processing / frames,
                1000 * gpuTime / frames, loops, sent, count)
            log.notice("\(summary, privacy: .public)")
            self = FrameMetrics()
            self.start = now
        }
    }
#endif
