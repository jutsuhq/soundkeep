import Foundation
import SoundCore
import SwiftUI

/// Settings keys and their defaults. They live in the app group so the share extension converts with the same defaults.
enum AppSettings {
    nonisolated static let group = "group.app.soundkeep"
    nonisolated(unsafe) static let store = UserDefaults(suiteName: group)!

    static let hasOnboarded = "hasOnboarded"
    static let defaultFormat = "defaultFormat"          // AudioFormat raw value, default .mp3
    static let defaultBitrate = "defaultBitrate"        // Bitrate raw value, default .k192
    static let keepPlaying = "keepPlaying"              // Bool, default true: play the next sound when one ends
    static let librarySort = "librarySort"              // TrackSort raw value, default .newest
    static let appearance = "appearance"                // Appearance raw value, default .dark

    static let fallbackFormat = AudioFormat.mp3
    static let fallbackBitrate = Bitrate.k192

    static var format: AudioFormat {
        AudioFormat(rawValue: store.string(forKey: defaultFormat) ?? "") ?? fallbackFormat
    }

    static var bitrate: Bitrate {
        Bitrate(rawValue: store.integer(forKey: defaultBitrate)) ?? fallbackBitrate
    }

    /// Reads one of the Bool settings above; all of them default to true.
    static func isOn(_ key: String) -> Bool {
        store.object(forKey: key) as? Bool ?? true
    }

    static func title(_ info: SourceInfo, sourceName: String) -> String {
        info.title ?? FileNaming.title(fromSourceName: sourceName)
    }
}

enum Appearance: String, CaseIterable {
    case system, light, dark

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}
