import SoundCore
import SwiftUI

/// One playlist: a mosaic header, play controls and reorderable sounds.
struct PlaylistView: View {
    let id: UUID

    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss

    @State private var isRenaming = false
    @State private var newName = ""
    @State private var isAdding = false
    @State private var isConfirmingDelete = false

    var body: some View {
        if let playlist {
            content(playlist)
        } else {
            Color.clear.onAppear { dismiss() }
        }
    }

    private var playlist: Playlist? {
        library.index.playlists.first { $0.id == id }
    }

    private func content(_ playlist: Playlist) -> some View {
        let tracks = library.tracks(in: playlist)
        return Group {
            if tracks.isEmpty {
                ContentUnavailableView("No sounds yet", systemImage: "music.note.list",
                                       description: Text("Add sounds from the library or here."))
            } else {
                List {
                    Section {
                        header(playlist, tracks: tracks)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        ForEach(tracks) { track in
                            Button {
                                player.play(tracks.map(\.id), startAt: track.id, from: playlist.name)
                            } label: {
                                TrackRow(track: track)
                            }
                            .tint(.primary)
                        }
                        .onMove { library.movePlaylistTracks(playlist.id, fromOffsets: $0, toOffset: $1) }
                        .onDelete { library.removeFromPlaylist(playlist.id, at: $0) }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(playlist.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) { menu(playlist) }
        }
        .sheet(isPresented: $isAdding) { AddSoundsSheet(playlist: playlist) }
        .alert("Rename Playlist", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Rename") {
                library.renamePlaylist(playlist.id, to: newName.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete Playlist?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete Playlist", role: .destructive) {
                library.deletePlaylist(playlist.id)
                dismiss()
            }
        } message: {
            Text("The sounds stay in your library.")
        }
    }

    private func header(_ playlist: Playlist, tracks: [Track]) -> some View {
        VStack(spacing: Space.l) {
            Grid(horizontalSpacing: Space.xs, verticalSpacing: Space.xs) {
                GridRow {
                    tile(tracks, at: 0)
                    tile(tracks, at: 1)
                }
                GridRow {
                    tile(tracks, at: 2)
                    tile(tracks, at: 3)
                }
            }
            Text("^[\(tracks.count) sound](inflect: true) · \(Duration.clock(total(tracks)))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: Space.m) {
                Button("Play") { start(playlist, tracks: tracks, shuffled: false) }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Shuffle") { start(playlist, tracks: tracks, shuffled: true) }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
    }

    @ViewBuilder
    private func tile(_ tracks: [Track], at index: Int) -> some View {
        if tracks.indices.contains(index) {
            Artwork(track: tracks[index], size: 80)
        } else {
            Color(.tertiarySystemFill)
                .frame(width: 80, height: 80)
                .clipShape(.rect(cornerRadius: 80 * 0.22))
        }
    }

    private func menu(_ playlist: Playlist) -> some View {
        Menu {
            Button("Rename", systemImage: "pencil") {
                newName = playlist.name
                isRenaming = true
            }
            Button("Add Sounds", systemImage: "plus") { isAdding = true }
            Button("Delete Playlist", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
    }

    private func start(_ playlist: Playlist, tracks: [Track], shuffled: Bool) {
        player.play(tracks.map(\.id), startAt: nil, from: playlist.name)
        if shuffled { player.setShuffled(true) }
    }

    private func total(_ tracks: [Track]) -> TimeInterval {
        tracks.reduce(0) { $0 + $1.duration }
    }
}

private struct AddSoundsSheet: View {
    let playlist: Playlist

    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var selected: Set<UUID> = []

    var body: some View {
        NavigationStack {
            List(library.index.tracks) { track in
                Button {
                    if selected.contains(track.id) {
                        selected.remove(track.id)
                    } else {
                        selected.insert(track.id)
                    }
                } label: {
                    HStack {
                        TrackRow(track: track)
                        if selected.contains(track.id) {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                        }
                    }
                }
                .tint(.primary)
            }
            .navigationTitle("Add Sounds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        library.add(library.index.tracks.map(\.id).filter(selected.contains), toPlaylist: playlist.id)
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
