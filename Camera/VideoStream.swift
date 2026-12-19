import CoreMediaIO
import Foundation
import OSLog
import Security

final class VideoStream: NSObject, CMIOExtensionStreamSource {
    private(set) var stream: CMIOExtensionStream!
    let formats: [CMIOExtensionStreamFormat]
    var onChange: (() -> Void)?
    private var starts = 0
    var isRunning: Bool { starts > 0 }
    private let isSource: Bool

    init(direction: CMIOExtensionStream.Direction, format: CMIOExtensionStreamFormat) {
        isSource = direction == .source
        formats = [format]
        super.init()
        stream = CMIOExtensionStream(
            localizedName: isSource ? "CamMyMac Video" : "CamMyMac Producer",
            streamID: isSource ? CameraFormat.sourceID : CameraFormat.sinkID,
            direction: direction, clockType: .hostTime, source: self)
    }

    var availableProperties: Set<CMIOExtensionProperty> {
        var result: Set<CMIOExtensionProperty> = [.streamActiveFormatIndex, .streamFrameDuration]
        if isSource {
            result.insert(CameraFormat.demand)
        } else {
            result.formUnion([.streamSinkBufferQueueSize, .streamSinkBuffersRequiredForStartup])
        }
        return result
    }

    private var demandState: CMIOExtensionPropertyState<AnyObject> {
        CMIOExtensionPropertyState(
            value: (isRunning ? "1" : "0") as NSString, attributes: .readOnlyPropertyAttribute)
    }

    func streamProperties(forProperties properties: Set<CMIOExtensionProperty>) throws
        -> CMIOExtensionStreamProperties
    {
        let result = CMIOExtensionStreamProperties(dictionary: [:])
        if properties.contains(.streamActiveFormatIndex) { result.activeFormatIndex = 0 }
        if properties.contains(.streamFrameDuration) { result.frameDuration = CameraFormat.interval }
        if isSource {
            if properties.contains(CameraFormat.demand) {
                result.setPropertyState(demandState, forProperty: CameraFormat.demand)
            }
        } else {
            result.sinkBufferQueueSize = 2
            result.sinkBuffersRequiredForStartup = 1
        }
        return result
    }

    func setStreamProperties(_ properties: CMIOExtensionStreamProperties) throws {
        if let index = properties.activeFormatIndex, index != 0 {
            throw CocoaError(.featureUnsupported)
        }
    }

    func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool {
        if isSource { return true }
        guard !isRunning, client.pid > 0,
            let rule = Bundle.main.object(forInfoDictionaryKey: "MacCamHostRequirement") as? String
        else { return false }
        // CMIO can report "unknown" for signingID. Check the running producer's signature instead.
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
            let requirement
        else { return false }
        let attributes: [CFString: Any] = [kSecGuestAttributePid: client.pid, kSecGuestAttributeDynamicCode: true]
        var code: SecCode?
        let lookup = SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, [], &code)
        let status = code.map { SecCodeCheckValidity($0, [], requirement) } ?? lookup
        guard code != nil, status == errSecSuccess else {
            Logger(subsystem: "CamMyMac", category: "relay").error("Producer verification failed: \(status)")
            return false
        }
        return true
    }

    func startStream() throws {
        starts += 1
        if starts == 1 { changed() }
    }

    func stopStream() throws {
        guard starts > 0 else { return }
        starts -= 1
        if starts == 0 { changed() }
    }

    private func changed() {
        if isSource {
            stream.notifyPropertiesChanged([CameraFormat.demand: demandState])
        }
        onChange?()
    }
}
