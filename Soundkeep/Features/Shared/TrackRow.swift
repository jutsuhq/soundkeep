import SoundCore
import SwiftUI

struct TrackRow: View {
    let track: Track
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: Space.m) {
            Artwork(track: track)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Space.xs) {
                    titles(lines: 3)
                    FormatBadge(format: track.format)
                }
            } else {
                titles(lines: 1)
                Spacer(minLength: Space.s)
                FormatBadge(format: track.format)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func titles(lines: Int) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(track.tags.title).font(.body).lineLimit(lines)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(lines)
        }
    }

    private var subtitle: String {
        [track.tags.artist, Duration.clock(track.duration), track.size.fileSize]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}
