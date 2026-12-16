import SoundCore
import SwiftUI

/// The track's cover, or its format gradient with a waveform when it has none.
struct Artwork: View {
    let track: Track
    var size: CGFloat = 44
    @Environment(Library.self) private var library

    var body: some View {
        Group {
            // note: decodes the jpg on every render; fine for 600 px covers, upgrade path is a thumbnail cache
            if track.hasArtwork, let image = UIImage(contentsOfFile: library.artworkURL(track.id).path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                FormatArtwork(format: track.format, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.22))
        .accessibilityHidden(true)
    }
}

/// The placeholder cover for a sound without artwork, coloured by its format.
struct FormatArtwork: View {
    let format: AudioFormat
    var size: CGFloat = 44

    var body: some View {
        let palette = Theme.palette(format)
        LinearGradient(colors: [palette[0], palette[1]], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                Image(systemName: "waveform")
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: size * 0.22))
            .accessibilityHidden(true)
    }
}
