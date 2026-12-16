import AVKit
import SoundCore
import SwiftUI

/// Full-screen now playing sheet with scrubber, transport, speed, sleep timer, repeat, shuffle, AirPlay and Up Next.
struct PlayerView: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss

    @State private var scrubTime: TimeInterval?
    @State private var showsUpNext = false

    var body: some View {
        Group {
            if let track = player.current {
                playerContent(track)
            } else {
                Color.clear
            }
        }
        .onChange(of: player.current?.id, initial: true) { _, id in
            if id == nil {
                dismiss()
            } else {
                scrubTime = nil
            }
        }
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showsUpNext) {
            UpNextView()
        }
    }

    private func playerContent(_ track: Track) -> some View {
        let duration = max(track.duration, 0)
        let displayedTime = min(max(scrubTime ?? player.time, 0), duration)

        return GeometryReader { proxy in
            let artworkSize = min(proxy.size.width - 64, 320)
            VStack(spacing: 0) {
                Text("Playing from \(player.sourceName)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, Space.l)

                Spacer(minLength: Space.m)

                Artwork(track: track, size: artworkSize)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 12)

                Spacer(minLength: Space.margin)

                VStack(spacing: Space.xs) {
                    Text(track.tags.title)
                        .font(.screenTitle)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    Text(track.tags.artist)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, Space.xl)

                VStack(spacing: Space.s) {
                    Slider(
                        value: Binding(
                            get: { displayedTime },
                            set: { scrubTime = $0 }
                        ),
                        in: 0...max(duration, 0.01),
                        onEditingChanged: { editing in
                            if !editing, let time = scrubTime {
                                player.seek(to: time)
                                scrubTime = nil
                            }
                        }
                    )
                    .tint(.primary)
                    .disabled(duration <= 0)

                    HStack {
                        Text(Duration.clock(displayedTime))
                        Spacer()
                        Text("−\(Duration.clock(duration - displayedTime))")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, Space.xl)
                .padding(.top, Space.margin)

                transportRow
                    .padding(.top, Space.m)

                Spacer(minLength: Space.l)

                controlsRow
                    .padding(.horizontal, Space.l)
                    .padding(.bottom, Space.l)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            Glow(level: 0.25, palette: Theme.palette(track.format)) {
                0.25 + 0.75 * player.level
            }
                .ignoresSafeArea()
        }
    }

    private var transportRow: some View {
        HStack {
            shuffleButton
            Spacer(minLength: 0)
            Button {
                player.previous()
            } label: {
                Label("Previous", systemImage: "backward.end.fill")
            }
            .labelStyle(.iconOnly)
            .font(.title2)
            .frame(width: 44, height: 44)
            .buttonStyle(.plain)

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
            .font(.title.bold())
            .foregroundStyle(Color(uiColor: .systemBackground))
            .frame(width: 72, height: 72)
            .background(.primary, in: .circle)
            .contentShape(.circle)
            .buttonStyle(.plain)
            .padding(.horizontal, Space.l)

            Button {
                player.next()
            } label: {
                Label("Next", systemImage: "forward.end.fill")
            }
            .labelStyle(.iconOnly)
            .font(.title2)
            .frame(width: 44, height: 44)
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            repeatButton
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, Space.xl)
    }

    private var controlsRow: some View {
        HStack(spacing: Space.xs) {
            speedMenu

            sleepMenu

            Spacer(minLength: 0)

            RoutePicker()
                .glassIconButton()

            Button {
                showsUpNext = true
            } label: {
                Label("Up Next", systemImage: "list.bullet")
            }
            .buttonStyle(.plain)
            .glassIconButton()
        }
    }

    private var speedMenu: some View {
        Menu {
            ForEach(Player.rates, id: \.self) { rate in
                Button("\(rate, format: .number.precision(.fractionLength(0...2)))×") {
                    player.setRate(rate)
                }
            }
        } label: {
            Text("\(player.rate, format: .number.precision(.fractionLength(0...2)))×")
                .monospacedDigit()
        }
        .chip(interactive: true)
    }

    private var sleepMenu: some View {
        Menu {
            Button("Off") { player.setSleepTimer(.off) }
            ForEach([15, 30, 45, 60], id: \.self) { minutes in
                Button("\(minutes) min") { player.setSleepTimer(.minutes(minutes)) }
            }
            Button("End of track") { player.setSleepTimer(.endOfTrack) }
        } label: {
            sleepMenuLabel
        }
        .chip(interactive: true)
    }

    @ViewBuilder
    private var sleepMenuLabel: some View {
        if let end = player.sleepEnd {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, end.timeIntervalSince(context.date))
                Label {
                    Text(Duration.clock(remaining)).monospacedDigit()
                } icon: {
                    Image(systemName: "moon.fill")
                }
            }
        } else if player.sleepTimer == .endOfTrack {
            Label("Sleep timer", systemImage: "moon.fill")
                .labelStyle(.iconOnly)
        } else {
            Label("Sleep timer", systemImage: "moon")
                .labelStyle(.iconOnly)
        }
    }

    private var repeatButton: some View {
        let mode = player.queue?.repeatMode ?? .off
        let isOn = mode != .off
        return Button {
            player.cycleRepeat()
        } label: {
            switch mode {
            case .one:
                Label("Repeat one", systemImage: "repeat.1")
            case .all:
                Label("Repeat all", systemImage: "repeat")
            case .off:
                Label("Repeat", systemImage: "repeat")
            }
        }
        .modeToggle(isOn: isOn)
    }

    private var shuffleButton: some View {
        let isOn = player.queue?.isShuffled ?? false
        return Button {
            player.setShuffled(!isOn)
        } label: {
            Label("Shuffle", systemImage: "shuffle")
        }
        .modeToggle(isOn: isOn)
    }
}

private extension View {
    /// Shuffle and repeat beside the transport: dimmed when off, bright with a dot under it when on.
    func modeToggle(isOn: Bool) -> some View {
        buttonStyle(.plain)
            .labelStyle(.iconOnly)
            .font(.title3.weight(.semibold))
            .foregroundStyle(isOn ? .primary : .secondary)
            .frame(width: 44, height: 44)
            .overlay(alignment: .bottom) {
                Circle()
                    .frame(width: 4, height: 4)
                    .opacity(isOn ? 1 : 0)
            }
            .contentShape(.rect)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .label
        picker.activeTintColor = .label
        picker.backgroundColor = .clear
        picker.accessibilityLabel = String(localized: "AirPlay")
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
