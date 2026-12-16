import SoundCore
import SwiftUI

/// Compact glass capsule above the bottom edge that reopens the full player; swipe it down to close.
struct MiniPlayer: View {
    @Environment(Player.self) private var player
    @Environment(Router.self) private var router
    @State private var drag: CGFloat = 0

    var body: some View {
        if let track = player.current {
            let duration = max(track.duration, 1)
            let progress = min(max(player.time / duration, 0), 1)

            VStack(spacing: 0) {
                HStack(spacing: Space.s) {
                    Button {
                        router.sheet = .player
                    } label: {
                        HStack(spacing: 10) {
                            Artwork(track: track, size: 36)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(track.tags.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text(track.tags.artist)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the player")

                    Button {
                        player.togglePlay()
                    } label: {
                        if player.isPlaying {
                            Label("Pause", systemImage: "pause.fill")
                        } else {
                            Label("Play", systemImage: "play.fill")
                        }
                    }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .buttonStyle(.plain)

                    Button {
                        player.next()
                    } label: {
                        Label("Next", systemImage: "forward.end.fill")
                    }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .buttonStyle(.plain)
                }
                .foregroundStyle(.primary)
                .padding(.leading, 10)
                .padding(.trailing, Space.xs)
                .padding(.vertical, Space.s)
            }
            .overlay(alignment: .bottom) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.15))
                        Capsule().fill(.primary).frame(width: proxy.size.width * progress)
                    }
                }
                .frame(height: 2)
                .padding(.horizontal, Space.xl)
                .padding(.bottom, Space.xs)
            }
            .clipShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
            .contextMenu {
                Button("Close Player", systemImage: "xmark", action: close)
            }
            .accessibilityAction(named: "Close Player", close)
            .padding(.horizontal, Space.l)
            .offset(y: drag)
            .opacity(1 - min(drag / 120, 0.6))
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { drag = max(0, $0.translation.height) }
                    .onEnded { value in
                        if value.translation.height > 50 || value.predictedEndTranslation.height > 140 {
                            close()
                        } else {
                            withAnimation(.snappy) { drag = 0 }
                        }
                    }
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func close() {
        withAnimation(.snappy) { player.close() }
        drag = 0
    }
}
