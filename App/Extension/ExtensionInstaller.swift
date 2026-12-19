import AppKit
import Foundation
import SystemExtensions

final class ExtensionInstaller: NSObject, OSSystemExtensionRequestDelegate, ObservableObject {
    @Published private(set) var status =
        UserDefaults.standard.string(forKey: "installedVersion") == nil
        ? "Camera extension required" : "Camera unavailable. Check Camera Extensions or restart your Mac."
    @Published private(set) var isInstalling = false
    @Published private(set) var needsApproval = false
    @Published var needsRelaunch = false
    var onCompletion: (() -> Void)?

    func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { app, error in
            DispatchQueue.main.async {
                if app != nil {
                    NSApp.terminate(nil)
                } else {
                    self.needsRelaunch = false
                    self.status = error?.localizedDescription ?? "Quit and reopen CamMyMac."
                }
            }
        }
    }

    func install() {
        guard !isInstalling else { return }
        guard Bundle.main.bundleURL.path.hasPrefix("/Applications/") else {
            status = "Move CamMyMac to Applications and reopen it."
            return
        }
        isInstalling = true
        needsRelaunch = false
        status = "Installing camera extension…"
        let request = OSSystemExtensionRequest.activationRequest(
            forExtensionWithIdentifier: Bundle.main.bundleIdentifier! + ".Camera", queue: .main)
        request.delegate = self
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        needsApproval = true
        status = "Allow CamMyMac in General → Login Items & Extensions → Camera Extensions."
    }

    func request(
        _ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties,
        withExtension replacement: OSSystemExtensionProperties
    ) -> OSSystemExtensionRequest.ReplacementAction {
        existing.bundleVersion.compare(replacement.bundleVersion, options: .numeric) == .orderedAscending
            ? .replace : .cancel
    }

    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result)
    {
        isInstalling = false
        needsApproval = false
        status = result == .completed ? "Connecting to CamMyMac…" : "Restart your Mac to finish installing."
        UserDefaults.standard.set(Bundle.main.infoDictionary?["CFBundleVersion"], forKey: "installedVersion")
        if result == .completed { onCompletion?() }
    }

    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        isInstalling = false
        needsApproval = false
        status = error.localizedDescription
    }
}
