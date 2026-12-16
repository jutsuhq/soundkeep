import SoundCore
import SwiftUI

/// A track's cover, actions and file details.
struct TrackView: View {
    let id: UUID

    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(ConversionQueue.self) private var queue
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var isEditing = false
    @State private var isAdding = false

    var body: some View {
        if let track = library.index.track(id) {
            content(track)
        } else {
            Color.clear.onAppear { dismiss() }
        }
    }

    private func content(_ track: Track) -> some View {
        ScrollView {
            VStack(spacing: Space.xl) {
                header(track)
                buttons(track)
                actions(track)
                details(track)
            }
            .padding(.horizontal, Space.margin)
            .padding(.top, Space.s)
            .padding(.bottom, Space.xl)
        }
        .background {
            Glow(level: 0.3, palette: Theme.palette(track.format))
                .ignoresSafeArea()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { isEditing = true }
            }
        }
        .sheet(isPresented: $isEditing) { TagEditor(track: track) }
        .sheet(isPresented: $isAdding) { PlaylistPicker(trackIDs: [track.id]) }
    }

    private func header(_ track: Track) -> some View {
        VStack(spacing: Space.s) {
            Artwork(track: track, size: 200)
                .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
            Text(track.tags.title)
                .font(.screenTitle)
                .multilineTextAlignment(.center)
            if !subtitle(track).isEmpty {
                Text(subtitle(track))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func buttons(_ track: Track) -> some View {
        HStack(spacing: Space.m) {
            Button("Play") {
                player.play(library.index.tracks.map(\.id), startAt: track.id, from: "Library")
            }
            .buttonStyle(PrimaryButtonStyle())
            Button("Add to…") { isAdding = true }
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    private func actions(_ track: Track) -> some View {
        VStack(spacing: 0) {
            if track.format != .m4r {
                Button {
                    queue.reconvert(track, to: .m4r)
                    router.sheet = .convert
                } label: {
                    ActionLabel(title: "Make ringtone", systemImage: "bell.badge", colors: Theme.palette(.m4r))
                }
                Divider()
            }
            Menu {
                ForEach(AudioFormat.allCases.filter { $0 != track.format }, id: \.self) { format in
                    Button(format.displayName) {
                        queue.reconvert(track, to: format)
                        router.sheet = .convert
                    }
                }
            } label: {
                ActionLabel(title: "Convert to another format", systemImage: "arrow.triangle.2.circlepath",
                            colors: Theme.palette(.mp3))
            }
            Divider()
            ShareLink(item: library.fileURL(track)) {
                ActionLabel(title: "Share", systemImage: "square.and.arrow.up", colors: Theme.palette(.m4a))
            }
            Divider()
            Button {
                showInFiles(track)
            } label: {
                ActionLabel(title: "Show in Files", detail: "On My iPhone › Soundkeep",
                            systemImage: "folder", colors: Theme.palette(.wav))
            }
        }
        .card(vertical: Space.xs)
    }

    private func details(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("File")
                .sectionLabel()
            VStack(spacing: 0) {
                DetailRow(title: "Format", value: format(of: track))
                Divider()
                DetailRow(title: "Length", value: Duration.clock(track.duration))
                Divider()
                DetailRow(title: "Size", value: track.size.fileSize)
                if let sourceName = track.sourceName {
                    Divider()
                    DetailRow(title: "From", value: sourceName)
                }
                Divider()
                DetailRow(title: "Added", value: track.createdAt.formatted(date: .abbreviated, time: .omitted))
            }
            .card(vertical: Space.xs)
        }
    }

    private func subtitle(_ track: Track) -> String {
        [track.tags.artist, track.tags.album]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private func format(of track: Track) -> String {
        var parts = [track.format.displayName]
        if let bitrate = track.bitrate { parts.append("\(bitrate.rawValue) kbps") }
        return parts.joined(separator: " · ")
    }

    /// Files opens a folder from a shareddocuments:// link, but shows "Content Unavailable" for a file path.
    private func showInFiles(_ track: Track) {
        let path = library.fileURL(track).deletingLastPathComponent().path
        guard let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "shareddocuments://\(encoded)") else { return }
        openURL(url)
    }
}

private struct ActionLabel: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
    let systemImage: String
    let colors: [Color]

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(
                    LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: Radius.small)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title)
                    .foregroundStyle(.primary)
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: Space.s)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 52)
        .contentShape(.rect)
    }
}

private struct DetailRow: View {
    let title: LocalizedStringKey
    let value: String

    var body: some View {
        HStack(spacing: Space.l) {
            Text(title)
            Spacer(minLength: 0)
            Text(value)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(minHeight: 44)
    }
}
