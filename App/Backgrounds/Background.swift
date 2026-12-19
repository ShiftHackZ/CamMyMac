import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Background: Codable, Identifiable, Equatable {
    let id: UUID
    let name: String
    let fileExtension: String
    let isImage: Bool

    static let horizon = Background(
        id: UUID(uuidString: "9FBF6003-59A0-43BF-A2CA-3E13D8938BA4")!,
        name: "CamMyMac • Horizon", fileExtension: "mp4", isImage: false)
    var isBundled: Bool { id == Self.horizon.id }

    private enum CodingKeys: CodingKey {
        case id, name, fileExtension, isImage
    }
    private enum LegacyKeys: CodingKey { case isQuickTime }

    private init(id: UUID, name: String, fileExtension: String, isImage: Bool) {
        self.id = id
        self.name = name
        self.fileExtension = fileExtension
        self.isImage = isImage
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        if let suffix = try values.decodeIfPresent(String.self, forKey: .fileExtension) {
            guard Self.isValidExtension(suffix) else { throw MediaError.unsupported }
            fileExtension = suffix
            isImage = try values.decode(Bool.self, forKey: .isImage)
        } else {
            // MacCam stored just the container flag. Keep its filenames and selection IDs intact.
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            fileExtension = try legacy.decode(Bool.self, forKey: .isQuickTime) ? "mov" : "mp4"
            isImage = false
        }
    }

    private static func isValidExtension(_ value: String) -> Bool {
        !value.isEmpty && value.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }
    }

    private static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "MacCam/Backgrounds", directoryHint: .isDirectory)
    }

    // Paths never come from a user-supplied filename or stored absolute URL.
    var url: URL {
        if isBundled { return Bundle.main.resourceURL!.appending(component: "Horizon.mp4") }
        return Self.directory.appending(component: id.uuidString).appendingPathExtension(fileExtension)
    }

    static func copyMedia(from original: URL) async throws -> Background {
        guard original.isFileURL else { throw MediaError.unsupported }
        let hasAccess = original.startAccessingSecurityScopedResource()
        defer { if hasAccess { original.stopAccessingSecurityScopedResource() } }
        let source = original.resolvingSymlinksInPath()
        let info = try source.resourceValues(forKeys: [.isRegularFileKey, .contentTypeKey])
        guard info.isRegularFile == true, let type = info.contentType,
            type.conforms(to: .movie) || type.conforms(to: .video) || type.conforms(to: .image)
        else { throw MediaError.unsupported }
        let suffix =
            source.pathExtension.isEmpty
            ? type.preferredFilenameExtension ?? "" : source.pathExtension.lowercased()
        guard isValidExtension(suffix) else { throw MediaError.unsupported }
        let background = Background(
            id: UUID(), name: source.deletingPathExtension().lastPathComponent, fileExtension: suffix,
            isImage: type.conforms(to: .image))
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try files.copyItem(at: source, to: background.url)
        do {
            if background.isImage {
                _ = try background.image(maxSize: 320)
            } else {
                _ = try await background.video()
            }
            return background
        } catch {
            try? files.removeItem(at: background.url)
            throw error
        }
    }

    /// Restrict playback to one video track, including for movies that also contain sound.
    func video() async throws -> AVComposition {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard try await asset.load(.isPlayable), !(try await asset.load(.hasProtectedContent)),
            let track = try await asset.loadTracks(withMediaType: .video).first,
            try await track.load(.isDecodable)
        else { throw MediaError.unsupported }
        let range = try await track.load(.timeRange)
        let composition = AVMutableComposition()
        guard range.duration.isNumeric, range.duration > .zero,
            let video = composition.addMutableTrack(
                withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw MediaError.unsupported }
        try video.insertTimeRange(range, of: track, at: .zero)
        video.preferredTransform = try await track.load(.preferredTransform)
        return composition
    }

    /// Apply EXIF orientation when decoding. Animated images use their first frame.
    func image(maxSize: Int) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw MediaError.unsupported }
        return image
    }

    func thumbnail() async throws -> CGImage {
        if isImage { return try image(maxSize: 320) }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 200)
        return try await generator.image(at: .zero).image
    }

    enum MediaError: LocalizedError {
        case unsupported
        var errorDescription: String? { "Choose a local image or unprotected video that macOS can decode." }
    }
}
