import SoundCore
import SwiftUI

/// Mockup 17: one video, a format and one button.
struct ShareView: View {
    @Bindable var model: ShareModel
    let close: () -> Void
    @AppStorage(AppSettings.appearance) private var appearance = Appearance.dark

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.xl) {
                header
                formatPicker
                formatNote
                Spacer(minLength: 0)
                button
                Text("Your Library gets it the next time you open Soundkeep.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
            .padding(Space.margin)
            .navigationTitle("Soundkeep")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") {
                        model.cancel()
                        close()
                    }
                }
            }
        }
        .tint(.primary)
        .preferredColorScheme(appearance.colorScheme)
    }

    private var formatPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                ForEach(AudioFormat.allCases, id: \.self) { format in
                    let selected = model.format == format
                    Button(format.displayName) { model.format = format }
                        .buttonStyle(.chip(isOn: selected))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .disabled(model.phase != .ready)
    }

    private var header: some View {
        HStack(spacing: Space.m) {
            Group {
                if let data = model.thumbnail, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Color(.tertiarySystemFill)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(.rect(cornerRadius: 56 * 0.22))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(model.title.isEmpty ? (model.isVideo ? String(localized: "Video") : String(localized: "Sound")) : model.title)
                    .font(.headline)
                    .lineLimit(1)
                status
                    .font(.subheadline)
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        switch model.phase {
        case .loading:
            Text("Reading video…")
                .foregroundStyle(.secondary)
        case .noAudio:
            Text("This video has no sound.")
                .foregroundStyle(Theme.warning)
        case .failed:
            Text("Couldn't read this video.")
                .foregroundStyle(Theme.danger)
        case .ready, .converting, .done:
            HStack(spacing: Space.xs) {
                if model.isVideo {
                    Text("Video · \(Duration.clock(model.duration)) · audio found")
                } else {
                    Text("Sound · \(Duration.clock(model.duration))")
                }
                Image(systemName: "checkmark")
                    .foregroundStyle(Theme.ok)
            }
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var formatNote: some View {
        if let limit = model.format.maxDuration, model.duration > limit {
            Text("Ringtones keep the first 30 seconds. To pick another part, trim it in the app.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        if model.format.usesBitrate {
            LabeledContent("Quality", value: "\(model.bitrate.rawValue) kbps")
        }
    }

    @ViewBuilder
    private var button: some View {
        switch model.phase {
        case .converting(let progress):
            Button {} label: {
                Text("Extracting… \(progress.formatted(.percent.precision(.fractionLength(0))))")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(true)
        case .done:
            Button("Saved — Done", action: close)
                .buttonStyle(PrimaryButtonStyle())
        case .noAudio, .failed:
            Button("Close", action: close)
                .buttonStyle(PrimaryButtonStyle())
        case .loading, .ready:
            Button("Extract sound", action: model.extract)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.phase != .ready)
        }
    }
}
