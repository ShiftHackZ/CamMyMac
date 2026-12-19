import CoreMediaIO
import OSLog

/// Owned by the capture queue. CMIO takes ownership of each successfully enqueued sample.
final class CameraOutput {
    let destination: Destination
    private let queue: CMSimpleQueue

    init?(_ destination: Destination) {
        var result: Unmanaged<CMSimpleQueue>?
        // A nil callback unregisters the producer and returns no queue, even on success.
        let status = CMIOStreamCopyBufferQueue(destination.sink, { _, _, _ in }, nil, &result)
        guard status == 0, let result else {
            Logger(subsystem: "CamMyMac", category: "CMIO").error("Sink queue failed: \(status)")
            return nil
        }
        queue = result.takeRetainedValue()
        self.destination = destination
        let start = CMIODeviceStartStream(destination.device, destination.sink)
        guard start == 0 else {
            Logger(subsystem: "CamMyMac", category: "CMIO").error("Sink start failed: \(start)")
            return nil
        }
    }

    deinit {
        CMIODeviceStopStream(destination.device, destination.sink)
    }

    func send(_ sample: CMSampleBuffer) -> Bool {
        guard CMSimpleQueueGetCount(queue) == 0 else { return false }
        let retained = Unmanaged.passRetained(sample)
        if CMSimpleQueueEnqueue(queue, element: retained.toOpaque()) != noErr {
            retained.release()
            return false
        }
        return true
    }
}
