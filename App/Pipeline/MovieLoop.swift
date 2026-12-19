import AVFoundation
import CoreImage

/// Playback follows the host clock, so a 25 fps background stays at normal speed at 30 fps.
final class MovieLoop {
    private let player = AVQueuePlayer()
    private let looper: AVPlayerLooper
    private let transform: CGAffineTransform
    private var latest: CIImage?

    init(asset: AVComposition, transform: CGAffineTransform) {
        self.transform = transform
        player.isMuted = true
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: asset))
        for item in looper.loopingPlayerItems { _ = output(for: item) }
        player.play()
    }

    deinit {
        player.pause()
        looper.disableLooping()
    }

    private func output(for item: AVPlayerItem) -> AVPlayerItemVideoOutput {
        // AVPlayerLooper doesn't copy outputs from the template to its replicas.
        if let output = item.outputs.first as? AVPlayerItemVideoOutput { return output }
        let output = AVPlayerItemVideoOutput(outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        output.suppressesPlayerRendering = true
        item.add(output)
        return output
    }

    func frame() throws -> CIImage? {
        guard looper.status != .failed, player.status != .failed,
            player.currentItem?.status != .failed
        else { throw Background.MediaError.unsupported }
        guard let item = player.currentItem else { return latest }
        let output = output(for: item)
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        if time.isNumeric, output.hasNewPixelBuffer(forItemTime: time),
            let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
        {
            // Track transforms use top-left coordinates, Core Image uses bottom-left.
            let flip = CGAffineTransform(scaleX: 1, y: -1)
            latest = CIImage(cvPixelBuffer: buffer).transformed(
                by: flip.concatenating(transform).concatenating(flip))
        }
        return latest
    }

    #if DEBUG
        var loopCount: Int { looper.loopCount }
    #endif
}
