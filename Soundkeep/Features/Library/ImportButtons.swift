import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The Photos and Files buttons used by the + menu and the empty state.
struct ImportButtons: View {
    enum Style {
        case menu, buttons
    }

    let style: Style

    @State private var isPickingPhotos = false
    @State private var isImportingFiles = false

    var body: some View {
        Group {
            switch style {
            case .menu:
                Menu {
                    photosButton
                    filesButton
                } label: {
                    Label("Add", systemImage: "plus")
                }
            case .buttons:
                HStack(spacing: Space.m) {
                    photosButton
                    filesButton
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .mediaImporters(photos: $isPickingPhotos, files: $isImportingFiles)
    }

    private var photosButton: some View {
        Button { isPickingPhotos = true } label: {
            Label("Photos", systemImage: "photo.on.rectangle")
        }
    }

    private var filesButton: some View {
        Button { isImportingFiles = true } label: {
            Label("Files", systemImage: "folder")
        }
    }
}

extension View {
    /// Photos picker (videos, unlimited, `.current` encoding) and Files importer; picks go to the queue and open the convert sheet.
    func mediaImporters(photos: Binding<Bool>, files: Binding<Bool>) -> some View {
        modifier(MediaImporters(isPickingPhotos: photos, isImportingFiles: files))
    }
}

private struct MediaImporters: ViewModifier {
    @Binding var isPickingPhotos: Bool
    @Binding var isImportingFiles: Bool

    @Environment(ConversionQueue.self) private var queue
    @Environment(Router.self) private var router
    @State private var photos: [PhotosPickerItem] = []

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $isPickingPhotos, selection: $photos, maxSelectionCount: 0,
                          matching: .videos, preferredItemEncoding: .current, photoLibrary: .shared())
            .onChange(of: photos) { _, items in
                guard !items.isEmpty else { return }
                queue.add(photos: items)
                photos = []
                router.sheet = .convert
            }
            .fileImporter(isPresented: $isImportingFiles, allowedContentTypes: [.movie, .audiovisualContent],
                          allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result, !urls.isEmpty else { return }
                queue.add(files: urls)
                router.sheet = .convert
            }
    }
}
