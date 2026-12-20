import AVFoundation
import ServiceManagement
import SwiftUI

struct CameraPanel: View {
    @ObservedObject var model: CameraModel
    @ObservedObject var installer: ExtensionInstaller
    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("CamMyMac").font(.headline)
                if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
                    let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
                {
                    Text(verbatim: "\(version) (\(build))")
                        .font(.callout.weight(.light))
                }
                Spacer()
                Label(cameraStatus, systemImage: model.status == .live ? "video.fill" : "video.slash")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            preview
            Picker("Camera", selection: $model.cameraID) {
                if model.camera == nil { Text("Disconnected").tag(model.cameraID) }
                ForEach(model.devices, id: \.uniqueID) { device in
                    Text(device.localizedName).tag(device.uniqueID)
                }
            }
            .disabled(model.devices.isEmpty)
            BackgroundGrid(model: model)
            Divider()
            extensionStatus
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    option("Mirror myself", isOn: $model.isForegroundMirrored)
                        .help("Flip your camera image horizontally.")
                    option("Mirror background", isOn: $model.isBackgroundMirrored)
                        .help("Flip the selected photo or video horizontally.")
                    option("Open at Login", isOn: Binding(get: { model.login == .enabled }, set: model.setLogin))
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.link)
                    .keyboardShortcut("q")
            }
            if let message = model.message {
                HStack {
                    Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss") { model.message = nil }
                }
            }
        }
        .frame(width: 352)
        .padding(16)
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 3).padding(4)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !model.isImporting, !urls.isEmpty else { return false }
            model.importBackgrounds(urls)
            return true
        } isTargeted: {
            isTargeted = $0
        }
    }

    private func option(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            Text(title)
                .accessibilityHidden(true)
                .onTapGesture { isOn.wrappedValue.toggle() }
        }
    }

    private var cameraStatus: String {
        if model.permission != .authorized { return "Access required" }
        if model.camera == nil { return "Disconnected" }
        switch model.status {
        case .idle: return "Camera off"
        case .starting: return "Starting…"
        case .live: return model.destination == nil || model.hasOutputFailed ? "Preview" : "In use"
        case .failed: return "Unavailable"
        }
    }

    private var preview: some View {
        ZStack {
            Color.black
            PreviewLayer(display: model.layer)
                .accessibilityLabel("CamMyMac preview")
            if model.status != .live {
                VStack(spacing: 10) {
                    if model.permission != .authorized {
                        Image(systemName: "video").font(.title)
                        Text("Allow camera access for your preview and video calls.")
                        Button(model.permission == .notDetermined ? "Allow Camera Access" : "Open Camera Settings")
                        {
                            model.requestAccess()
                        }.buttonStyle(.borderedProminent)
                    } else if model.camera == nil {
                        Label("Reconnect your camera or choose another.", systemImage: "video.slash")
                    } else if model.selected == nil {
                        Label("Choose an image or video to start your preview.", systemImage: "photo")
                    } else if case .failed(let text) = model.status {
                        Text(text)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .padding(24)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .background(Color.black)
            }
        }
        .frame(height: 198)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var extensionStatus: some View {
        if model.hasOutputFailed {
            Label("Reconnecting to the camera extension…", systemImage: "exclamationmark.triangle")
        } else if installer.needsRelaunch && !model.isInstalled {
            HStack {
                Text("Reopen CamMyMac to finish setup.")
                Spacer()
                Button("Reopen", action: installer.relaunch)
            }
        } else if model.isInstalled && !installer.isInstalling {
            Label("Camera extension active", systemImage: "checkmark.circle")
                .foregroundStyle(.secondary)
            if model.destination == nil {
                Text(
                    "Select CamMyMac in your meeting app. Turn off other background effects in the app and macOS."
                )
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            HStack {
                Text(installer.status).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if installer.needsApproval {
                    Button("Open Settings") { SMAppService.openSystemSettingsLoginItems() }
                } else {
                    Button("Install Extension", action: installer.install)
                        .disabled(installer.isInstalling)
                }
            }
        }
    }
}

private struct PreviewLayer: NSViewRepresentable {
    let display: AVSampleBufferDisplayLayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        display.videoGravity = .resizeAspectFill
        view.layer = display
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
