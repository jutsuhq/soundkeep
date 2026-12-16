import SwiftUI

/// "Add to…": appends the tracks to a playlist, or to a new one named here.
struct PlaylistPicker: View {
    let trackIDs: [UUID]
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var isNaming = false

    var body: some View {
        NavigationStack {
            List {
                Button("New Playlist", systemImage: "plus") { isNaming = true }
                ForEach(library.index.playlists) { playlist in
                    Button {
                        library.add(trackIDs, toPlaylist: playlist.id)
                        dismiss()
                    } label: {
                        LabeledContent(playlist.name, value: "\(playlist.trackIDs.count)")
                    }
                    .tint(.primary)
                }
            }
            .navigationTitle("Add to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
            }
            .newPlaylistAlert(isPresented: $isNaming, trackIDs: trackIDs) { dismiss() }
        }
        .presentationDetents([.medium, .large])
    }
}

extension View {
    /// Asks for a name and creates a playlist holding `trackIDs`.
    func newPlaylistAlert(isPresented: Binding<Bool>, trackIDs: [UUID] = [], onCreate: @escaping () -> Void = {}) -> some View {
        modifier(NewPlaylistAlert(isPresented: isPresented, trackIDs: trackIDs, onCreate: onCreate))
    }
}

private struct NewPlaylistAlert: ViewModifier {
    @Binding var isPresented: Bool
    let trackIDs: [UUID]
    let onCreate: () -> Void
    @Environment(Library.self) private var library
    @State private var name = ""

    func body(content: Content) -> some View {
        content.alert("New Playlist", isPresented: $isPresented) {
            TextField("Name", text: $name)
            Button("Create") {
                library.createPlaylist(trimmed, trackIDs: trackIDs)
                name = ""
                onCreate()
            }
            .disabled(trimmed.isEmpty)
            Button("Cancel", role: .cancel) { name = "" }
        }
    }

    private var trimmed: String {
        name.trimmingCharacters(in: .whitespaces)
    }
}
