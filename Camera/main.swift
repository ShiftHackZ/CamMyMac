import CoreMediaIO
import Foundation

final class CameraProvider: NSObject, CMIOExtensionProviderSource {
    let camera = CameraDevice()
    lazy var provider = CMIOExtensionProvider(source: self, clientQueue: camera.queue)

    func connect(to client: CMIOExtensionClient) throws {}
    func disconnect(from client: CMIOExtensionClient) {}

    let availableProperties: Set<CMIOExtensionProperty> = [.providerManufacturer]

    func providerProperties(forProperties properties: Set<CMIOExtensionProperty>) throws
        -> CMIOExtensionProviderProperties
    {
        let result = CMIOExtensionProviderProperties(dictionary: [:])
        result.manufacturer = "CamMyMac"
        return result
    }

    func setProviderProperties(_ providerProperties: CMIOExtensionProviderProperties) throws {}
}

let service = CameraProvider()
try service.provider.addDevice(service.camera.device)
CMIOExtensionProvider.startService(provider: service.provider)
dispatchMain()
