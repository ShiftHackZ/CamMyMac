import SwiftUI
import UniformTypeIdentifiers

struct BackgroundGrid: View {
    @ObservedObject var model: CameraModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Backgrounds").fontWeight(.medium)
                Spacer()
                if model.isImporting { ProgressView().controlSize(.small) }
                Button("Add Backgrounds", systemImage: "plus", action: choose)
                    .labelStyle(.iconOnly)
                    .help("Import images or videos")
                    .disabled(model.isImporting)
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(model.backgrounds) { item in
                        Button {
                            model.selectedID = item.id
                        } label: {
                            Thumbnail(item: item, isSelected: model.selectedID == item.id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.name)
                        .accessibilityAddTraits(model.selectedID == item.id ? .isSelected : [])
                        .help(item.name)
                        .contextMenu {
                            if !item.isBundled {
                                Button("Remove Background", systemImage: "trash", role: .destructive) {
                                    model.remove(item)
                                }
                            }
                        }
                    }
                }
            }
            .frame(height: model.backgrounds.count > 3 ? 134 : 63)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .movie, .video]
        panel.allowsMultipleSelection = true
        panel.prompt = "Import"
        if panel.runModal() == .OK { model.importBackgrounds(panel.urls) }
    }
}

private struct Thumbnail: View {
    let item: Background
    let isSelected: Bool
    @State private var image: CGImage?

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(.quaternary)
            .frame(height: 63)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 2).resizable().scaledToFill()
                } else {
                    Image(systemName: "film")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .bottomTrailing) {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 3)
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.accentColor)
                        .font(.title3)
                        .padding(6)
                }
            }
            .task(id: item.id) {
                if image == nil { image = try? await item.thumbnail() }
            }
    }
}
