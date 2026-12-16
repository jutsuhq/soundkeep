import PhotosUI
import SoundCore
import SwiftUI
import UIKit

/// Edits a track's title, artist, album and cover.
struct TagEditor: View {
    let track: Track

    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var artist: String
    @State private var album: String
    @State private var cover: Library.ArtworkChange = .keep
    @State private var photo: PhotosPickerItem?
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(track: Track) {
        self.track = track
        _title = State(initialValue: track.tags.title)
        _artist = State(initialValue: track.tags.artist)
        _album = State(initialValue: track.tags.album)
    }

    private enum Field { case title, artist, album }
    @FocusState private var focus: Field?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    coverMenu
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                Section {
                    field("Title", text: $title, prompt: "Required", focus: .title, next: .artist)
                    field("Artist", text: $artist, prompt: "Optional", focus: .artist, next: .album)
                    field("Album", text: $album, prompt: "Optional", focus: .album, next: nil)
                }
            }
            .navigationTitle("Edit")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(hasChanges)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(isSaving || !hasChanges || trimmed(title).isEmpty)
                }
            }
            .errorAlert("Couldn’t save", message: $errorMessage)
            .task(id: photo) {
                guard let item = photo else { return }
                await loadCover(item)
            }
        }
    }

    private func field(_ label: LocalizedStringKey, text: Binding<String>, prompt: LocalizedStringKey,
                       focus field: Field, next: Field?) -> some View {
        LabeledContent(label) {
            TextField(label, text: text, prompt: Text(prompt))
                .multilineTextAlignment(.trailing)
                .focused($focus, equals: field)
                .submitLabel(next == nil ? .done : .next)
                .onSubmit { focus = next }
        }
    }

    private var hasChanges: Bool {
        if case .keep = cover {
            return trimmed(title) != track.tags.title || trimmed(artist) != track.tags.artist
                || trimmed(album) != track.tags.album
        }
        return true
    }

    private var coverMenu: some View {
        Menu {
            PhotosPicker(selection: $photo, matching: .images) {
                Label("Choose Photo", systemImage: "photo")
            }
            if coverData != nil {
                Button("Remove Cover", systemImage: "trash", role: .destructive) {
                    cover = .remove
                    photo = nil
                }
            }
        } label: {
            VStack(spacing: Space.m) {
                EditableCover(data: coverData, size: 140) {
                    FormatArtwork(format: track.format, size: 140)
                }
                .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
                Text(coverData == nil ? "Add Cover" : "Change Cover")
                    .font(.subheadline.weight(.semibold))
            }
        }
        .accessibilityLabel("Cover")
    }

    private var coverData: Data? {
        switch cover {
        case .set(let data): data
        case .remove: nil
        case .keep: track.hasArtwork ? try? Data(contentsOf: library.artworkURL(track.id)) : nil
        }
    }

    private func loadCover(_ item: PhotosPickerItem) async {
        guard let jpeg = await CoverImage.load(item), !Task.isCancelled else { return }
        cover = .set(jpeg)
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        let tags = Tags(title: trimmed(title), artist: trimmed(artist), album: trimmed(album))
        Task {
            do {
                try await library.update(track.id, tags: tags, artwork: cover)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
