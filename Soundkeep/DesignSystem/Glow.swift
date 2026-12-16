import SwiftUI

/// Blurred colour blobs that rise from the bottom edge with the sound level
/// and cross-fade to a new palette when the format changes.
struct Glow: View {
    var level: Float
    var palette: [Color]
    /// Read every frame instead of `level` when set, so the glow follows the audio.
    var meter: (() -> Float)?

    /// Per-frame easing state. A plain class so updating it while drawing
    /// doesn't invalidate the view.
    private final class Smoothing {
        var level: Double = 0
        var colors: [Color.Resolved] = []
    }

    @State private var smoothing = Smoothing()
    @Environment(\.self) private var environment

    private struct Blob {
        let speed: Double
        let phase: Double
        let sway: Double
        let width: Double
        let reach: Double
    }

    private let blobs: [Blob] = [
        Blob(speed: 0.31, phase: 0.0, sway: 0.34, width: 0.75, reach: 1.0),
        Blob(speed: 0.23, phase: 2.1, sway: 0.40, width: 0.60, reach: 0.8),
        Blob(speed: 0.41, phase: 4.0, sway: 0.30, width: 0.55, reach: 1.15),
        Blob(speed: 0.19, phase: 1.3, sway: 0.42, width: 0.70, reach: 0.65),
        Blob(speed: 0.37, phase: 5.2, sway: 0.25, width: 0.50, reach: 0.9)
    ]

    var body: some View {
        let targets = palette.map { $0.resolve(in: environment) }
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let (level, colors) = step(toward: targets)

                context.addFilter(.blur(radius: size.width * 0.14))

                for (index, blob) in blobs.enumerated() {
                    let centerX = size.width * (0.5 + blob.sway * sin(t * blob.speed * 2 + blob.phase))
                    let breathe = 1 + 0.12 * sin(t * blob.speed * 5 + blob.phase)
                    let height = size.height * (0.06 + 0.22 * level * blob.reach) * breathe
                    let width = size.width * blob.width * (1 + 0.25 * level)
                    let rect = CGRect(
                        x: centerX - width / 2,
                        y: size.height - height,
                        width: width,
                        height: height * 2
                    )
                    let color = Color(colors[index % colors.count]).opacity(0.55 + 0.3 * level)
                    context.fill(Path(ellipseIn: rect), with: .color(color))
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Eases the drawn level and colours toward their targets, once per frame.
    private func step(toward targets: [Color.Resolved]) -> (Double, [Color.Resolved]) {
        let target = Double(meter?() ?? level)
        // Fast attack, slow release, like a VU meter.
        let rate = target > smoothing.level ? 0.45 : 0.12
        smoothing.level += (target - smoothing.level) * rate

        if smoothing.colors.count != targets.count {
            smoothing.colors = targets
        } else {
            for index in smoothing.colors.indices {
                let current = smoothing.colors[index]
                let target = targets[index]
                smoothing.colors[index] = Color.Resolved(
                    red: current.red + (target.red - current.red) * 0.04,
                    green: current.green + (target.green - current.green) * 0.04,
                    blue: current.blue + (target.blue - current.blue) * 0.04
                )
            }
        }
        return (smoothing.level, smoothing.colors)
    }
}
