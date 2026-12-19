import AppKit
import ServiceManagement
import SystemExtensions

/// Only the signed host can manage its login item, camera extension and sandboxed library.
final class Uninstaller: NSObject, OSSystemExtensionRequestDelegate {
    private let identifier = Bundle.main.bundleIdentifier!

    func start() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Remove CamMyMac and its data?"
        alert.informativeText = """
            This turns off Open at Login, removes the camera extension and deletes your preferences \
            and imported backgrounds. Your original files stay in place.
            """
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Remove CamMyMac").hasDestructiveAction = true
        NSApp.activate()
        guard alert.runModal() == .alertSecondButtonReturn else { exit(1) }
        let request = OSSystemExtensionRequest.deactivationRequest(
            forExtensionWithIdentifier: identifier + ".Camera", queue: .main)
        request.delegate = self
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        SMAppService.openSystemSettingsLoginItems()
    }

    func request(
        _ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties,
        withExtension replacement: OSSystemExtensionProperties
    ) -> OSSystemExtensionRequest.ReplacementAction {
        .cancel
    }

    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        let failure = error as NSError
        if failure.domain == OSSystemExtensionErrorDomain,
            failure.code == OSSystemExtensionError.Code.extensionNotFound.rawValue
        {
            clearData()
        }
        fail(error)
    }

    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result)
    {
        if result == .willCompleteAfterReboot {
            print("macOS requires a restart to finish removing the camera extension.")
        }
        clearData()
    }

    private func clearData() -> Never {
        do {
            let login = SMAppService.mainApp
            if login.status == .enabled || login.status == .requiresApproval { try login.unregister() }
            guard login.status == .notRegistered || login.status == .notFound else {
                throw CocoaError(.featureUnsupported)
            }
            let files = FileManager.default
            let library = URL.applicationSupportDirectory.appending(path: "MacCam")
            let savedState = URL.libraryDirectory.appending(
                path: "Saved Application State/\(identifier).savedState")
            for url in [library, savedState, URL.cachesDirectory.appending(path: identifier)] {
                do {
                    try files.removeItem(at: url)
                } catch CocoaError.fileNoSuchFile {}
            }
            NSDocumentController.shared.clearRecentDocuments(nil)
            let defaults = UserDefaults.standard
            defaults.removePersistentDomain(forName: identifier)
            guard defaults.synchronize() else { throw CocoaError(.fileWriteUnknown) }
            print("Login item disabled. Managed backgrounds and preferences removed.")
            exit(0)
        } catch {
            fail(error)
        }
    }

    private func fail(_ error: Error) -> Never {
        FileHandle.standardError.write(Data("CamMyMac removal failed: \(error)\n".utf8))
        exit(1)
    }
}
