import SoundCore
import SwiftUI

/// Reorderable queue sheet for the tracks after the current one.
struct UpNextView: View {
    @Environment(Player.self) private var player
    @State private var editMode = EditMode.active

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Up Next")
                    .font(.screenTitle)
                Spacer()
                Button("Clear") {
                    player.clearUpNext()
                }
                .buttonStyle(.chip)
                .disabled(player.upNext.isEmpty)
            }
            .padding(.horizontal, Space.margin)
            .padding(.top, Space.margin)
            .padding(.bottom, Space.m)

            HStack(spacing: Space.s) {
                Button {
                    toggleRepeatOne()
                } label: {
                    Label("Repeat one", systemImage: "repeat.1")
                }
                .buttonStyle(.chip(isOn: isRepeatOne, fillsWidth: true))

                Button {
                    player.setShuffled(!isShuffled)
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                }
                .buttonStyle(.chip(isOn: isShuffled, fillsWidth: true))
            }
            .padding(.horizontal, Space.margin)
            .padding(.bottom, Space.m)

            if player.upNext.isEmpty {
                ContentUnavailableView("Nothing up next", systemImage: "list.bullet")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(player.upNext) { track in
                        TrackRow(track: track)
                    }
                    .onMove { source, destination in
                        player.moveUpNext(fromOffsets: source, toOffset: destination)
                    }
                }
                .listStyle(.insetGrouped)
                .environment(\.editMode, $editMode)

                Text("Hold ≡ and drag to reorder.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, Space.m)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var isRepeatOne: Bool {
        player.queue?.repeatMode == .one
    }

    private var isShuffled: Bool {
        player.queue?.isShuffled ?? false
    }

    private func toggleRepeatOne() {
        if isRepeatOne {
            player.cycleRepeat()
        } else {
            if player.queue?.repeatMode == .off {
                player.cycleRepeat()
            }
            player.cycleRepeat()
        }
    }
}
