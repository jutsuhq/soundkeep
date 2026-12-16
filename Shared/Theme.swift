import SoundCore
import SwiftUI

/// System background and label colours, so light and dark follow the device; colour comes from the glow and format badges.
enum Theme {
    static let glow: [Color] = palette(.mp3)
    static let ok = Color(red: 0.20, green: 0.83, blue: 0.60)
    static let warning = Color(red: 1.00, green: 0.62, blue: 0.04)
    static let danger = Color(red: 1.00, green: 0.27, blue: 0.23)

    /// Four glow colours per format; the badge uses the first and third.
    static func palette(_ format: AudioFormat) -> [Color] {
        let hex: [UInt32] = switch format {
        case .mp3: [0x3B5BFF, 0x9B4DFF, 0xFF4FA3, 0x2EC5FF]
        case .m4a: [0x34D399, 0xA3E635, 0x10B981, 0x5EEAD4]
        case .wav: [0x3B82F6, 0x1E3A8A, 0x6366F1, 0x60A5FA]
        case .aiff: [0x7C3AED, 0x4C1D95, 0xA78BFA, 0x312E81]
        case .m4r: [0xFBBF24, 0xFB923C, 0xF472B6, 0xFDE047]
        }
        return hex.map { Color(red: Double($0 >> 16 & 0xFF) / 255, green: Double($0 >> 8 & 0xFF) / 255, blue: Double($0 & 0xFF) / 255) }
    }
}

/// Spacing scale; `margin` is the screen edge for scrolling content outside a `List`.
enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let margin: CGFloat = 20
}

enum Radius {
    static let badge: CGFloat = 5
    static let small: CGFloat = 8
    static let card: CGFloat = 20
    static let hero: CGFloat = 28
}

extension Font {
    /// Onboarding and other full-screen headlines.
    static let heroTitle = Font.largeTitle.bold()
    /// The title inside a sheet or a screen without a navigation title.
    static let screenTitle = Font.title2.bold()
    /// Large counters: percent done, saved of total.
    static let counter = Font.system(.largeTitle, design: .rounded, weight: .bold)
    /// Small heading above a card.
    static let sectionLabel = Font.subheadline.weight(.semibold)
}

extension View {
    /// Grouped content on the secondary background; `vertical` is 4 for cards of divided rows.
    func card(vertical: CGFloat = Space.l) -> some View {
        padding(.horizontal, Space.l)
            .padding(.vertical, vertical)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: Radius.card))
    }

    func sectionLabel() -> some View {
        font(.sectionLabel)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Small capsule: filled with the label colour when on, glass when off.
    @ViewBuilder
    func chip(isOn: Bool = false, interactive: Bool = false, fillsWidth: Bool = false) -> some View {
        let base = font(.footnote.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, Space.m)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 32)
            .contentShape(.capsule)
        if isOn {
            base
                .foregroundStyle(Color(uiColor: .systemBackground))
                .background(.primary, in: .capsule)
        } else {
            base
                .foregroundStyle(.primary)
                .glassEffect(.regular.interactive(interactive), in: .capsule)
        }
    }

    /// 44 pt glass circle for toolbar and player icons; filled like an on chip when `isOn`.
    @ViewBuilder
    func glassIconButton(isOn: Bool = false) -> some View {
        let base = labelStyle(.iconOnly)
            .frame(width: 44, height: 44)
            .contentShape(.circle)
        if isOn {
            base
                .foregroundStyle(Color(uiColor: .systemBackground))
                .background(.primary, in: .circle)
        } else {
            base
                .foregroundStyle(.primary)
                .glassEffect(.regular.interactive(), in: .circle)
        }
    }
}

/// "MP3" on the format's gradient.
struct FormatBadge: View {
    let format: AudioFormat

    var body: some View {
        let palette = Theme.palette(format)
        Text(format.displayName)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, Space.xxs)
            .background(LinearGradient(colors: [palette[0], palette[2]], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: .rect(cornerRadius: Radius.badge))
            // A label, not text to read: at accessibility sizes it would push the title out of the row.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// The one main action of a screen: a filled capsule in the label colour.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Color(uiColor: .systemBackground))
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(.primary.opacity(isEnabled ? 1 : 0.4), in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.2), value: configuration.isPressed)
    }
}

/// The action next to or below a primary one: the same size, on glass.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.primary.opacity(isEnabled ? 1 : 0.4))
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.2), value: configuration.isPressed)
    }
}

/// Text-only "Skip" / "Not now" under a primary button.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(.primary.opacity(configuration.isPressed ? 0.5 : 0.85))
            .frame(minHeight: 44)
            .contentShape(.rect)
    }
}

struct ChipStyle: ButtonStyle {
    var isOn = false
    var fillsWidth = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .chip(isOn: isOn, interactive: true, fillsWidth: fillsWidth)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

extension ButtonStyle where Self == ChipStyle {
    static var chip: ChipStyle { ChipStyle() }
    static func chip(isOn: Bool, fillsWidth: Bool = false) -> ChipStyle { ChipStyle(isOn: isOn, fillsWidth: fillsWidth) }
}

extension Duration {
    /// "4:12" or "1:02:33".
    static func clock(_ seconds: TimeInterval) -> String {
        let pattern: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(max(0, seconds.rounded())).formatted(.time(pattern: pattern))
    }
}

extension Int64 {
    /// "9.7 MB".
    var fileSize: String { formatted(.byteCount(style: .file)) }
}
