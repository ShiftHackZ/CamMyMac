import AVFoundation
import AppKit
import IOKit.audio
import ServiceManagement

@MainActor
final class CameraModel: ObservableObject {
    let installer = ExtensionInstaller()
    let layer = AVSampleBufferDisplayLayer()
    private let monitor = DemandMonitor()
    private let pipeline = VideoPipeline()
    private let discovery = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .external], mediaType: .video,
        position: .unspecified)
    private var observation: NSKeyValueObservation?
    private var retry: Task<Void, Never>?
    private var isPreviewOpen = false
    private var isSleeping = false
    private var isSessionActive = true
    private let defaults = UserDefaults.standard

    @Published private(set) var devices: [AVCaptureDevice] = []
    @Published private(set) var permission = AVCaptureDevice.authorizationStatus(for: .video)
    @Published private(set) var isInstalled = false
    @Published private(set) var hasOutputFailed = false
    @Published private(set) var destination: Destination?
    @Published private(set) var status = VideoPipeline.Status.idle
    @Published private(set) var login = SMAppService.mainApp.status
    @Published private(set) var backgrounds: [Background] = [.horizon]
    @Published private(set) var isImporting = false
    @Published var message: String?
    @Published var isForegroundMirrored = UserDefaults.standard.bool(forKey: "isMirrored") {
        didSet {
            defaults.set(isForegroundMirrored, forKey: "isMirrored")
            update()
        }
    }
    @Published var isBackgroundMirrored = UserDefaults.standard.bool(forKey: "isBackgroundMirrored") {
        didSet {
            defaults.set(isBackgroundMirrored, forKey: "isBackgroundMirrored")
            update()
        }
    }
    @Published var cameraID = UserDefaults.standard.string(forKey: "camera") ?? "" {
        didSet {
            defaults.set(cameraID, forKey: "camera")
            update()
        }
    }
    @Published var selectedID = UserDefaults.standard.string(forKey: "selected").flatMap(UUID.init) {
        didSet {
            defaults.set(selectedID?.uuidString, forKey: "selected")
            update()
        }
    }

    var selected: Background? { backgrounds.first { $0.id == selectedID } }
    var camera: AVCaptureDevice? { devices.first { $0.uniqueID == cameraID } }

    func start() {
        if let data = defaults.data(forKey: "backgrounds") {
            do {
                let items = try JSONDecoder().decode([Background].self, from: data)
                backgrounds = items.filter { !$0.isBundled && FileManager.default.fileExists(atPath: $0.url.path) }
                backgrounds.append(.horizon)
            } catch {
                message = "Couldn’t load the background library."
            }
        }
        if selected == nil { selectedID = backgrounds.first?.id }
        pipeline.onStatus = { [weak self] status in
            guard let self else { return }
            self.status = status
            if case .failed = status { self.retryLater() }
        }
        pipeline.onOutputChange = { [weak self] hasFailed in
            guard let self, self.destination != nil else { return }
            self.hasOutputFailed = hasFailed
            if hasFailed { self.retryLater() }
        }
        monitor.onChange = { [weak self] isInstalled, destination in
            guard let self else { return }
            self.isInstalled = isInstalled
            self.destination = destination
            if destination == nil { self.hasOutputFailed = false }
            self.update()
        }
        installer.onCompletion = { [weak self] in
            guard let self else { return }
            self.monitor.discover()
            Task {
                try? await Task.sleep(for: .seconds(2))
                self.monitor.discover()
                guard !self.isInstalled else { return }
                // Some CMIO clients only see a newly registered camera on the next launch.
                if self.isPreviewOpen || self.isImporting {
                    self.installer.needsRelaunch = true
                } else {
                    self.installer.relaunch()
                }
            }
        }
        monitor.start()
        if let version = defaults.string(forKey: "installedVersion"),
            let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
            version.compare(build, options: .numeric) == .orderedAscending
        {
            installer.install()
        }
        observation = discovery.observe(\.devices, options: [.initial, .new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        for name in [
            NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.sessionDidResignActiveNotification,
        ] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(workspaceChanged), name: name, object: nil)
        }
        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.interruptionEndedNotification] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(captureChanged), name: name, object: nil)
        }
    }

    @objc private func workspaceChanged(_ note: Notification) {
        switch note.name {
        case NSWorkspace.willSleepNotification: isSleeping = true
        case NSWorkspace.didWakeNotification: isSleeping = false
        case NSWorkspace.sessionDidResignActiveNotification: isSessionActive = false
        default: isSessionActive = true
        }
        refresh()
    }

    @objc nonisolated private func captureChanged(_ note: Notification) {
        Task { @MainActor in
            pipeline.update(device: nil, background: nil, preview: nil, destination: nil)
            retryLater()
        }
    }

    private func retryLater() {
        retry?.cancel()
        retry = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { refresh() }
        }
    }

    func refresh() {
        permission = AVCaptureDevice.authorizationStatus(for: .video)
        login = SMAppService.mainApp.status
        devices = discovery.devices.filter {
            $0.uniqueID.uppercased() != CameraFormat.deviceID.uuidString
                && ($0.deviceType != .external
                    || UInt32(bitPattern: $0.transportType) != kIOAudioDeviceTransportTypeVirtual)
        }
        if cameraID.isEmpty,
            let first = devices.first(where: { $0.deviceType == .builtInWideAngleCamera }) ?? devices.first
        {
            cameraID = first.uniqueID
        }
        monitor.discover()
    }

    func preview(_ isVisible: Bool) {
        isPreviewOpen = isVisible
        if isVisible { refresh() } else { update() }
    }

    private func update() {
        let canRun = permission == .authorized && isSessionActive && !isSleeping
        if !canRun || (!isPreviewOpen && destination == nil) { retry?.cancel() }
        pipeline.update(
            device: canRun ? camera : nil, background: selected,
            isForegroundMirrored: isForegroundMirrored, isBackgroundMirrored: isBackgroundMirrored,
            preview: isPreviewOpen ? layer.sampleBufferRenderer : nil, destination: destination)
    }

    func requestAccess() {
        if permission == .notDetermined {
            Task {
                _ = await AVCaptureDevice.requestAccess(for: .video)
                refresh()
            }
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    func setLogin(_ isEnabled: Bool) {
        do {
            if isEnabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            login = SMAppService.mainApp.status
            if login == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch {
            message = error.localizedDescription
        }
    }

    func importBackgrounds(_ urls: [URL]) {
        guard !isImporting else { return }
        isImporting = true
        Task {
            defer { isImporting = false }
            for url in urls {
                do {
                    let item = try await Background.copyMedia(from: url)
                    backgrounds.insert(item, at: 0)
                    try saveLibrary()
                    selectedID = item.id
                } catch {
                    message = error.localizedDescription
                }
            }
        }
    }

    func remove(_ item: Background) {
        guard !item.isBundled else { return }
        do {
            try FileManager.default.removeItem(at: item.url)
            backgrounds.removeAll { $0.id == item.id }
            try saveLibrary()
            if selectedID == item.id { selectedID = backgrounds.first?.id }
        } catch {
            message = error.localizedDescription
        }
    }

    private func saveLibrary() throws {
        defaults.set(try JSONEncoder().encode(backgrounds.filter { !$0.isBundled }), forKey: "backgrounds")
    }
}
