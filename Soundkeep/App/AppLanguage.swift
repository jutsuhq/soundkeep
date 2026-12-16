import Foundation
import Observation
import SwiftUI

/// The app's language: the system's, or one the user picked here or in the Settings app.
/// The choice is the app's own `AppleLanguages`, the same key iOS writes for per-app languages, so both stay in sync.
@Observable final class AppLanguage {
    private static let key = "AppleLanguages"

    /// Localization codes the app ships, sorted by their own names.
    let available: [String]
    /// nil follows the system.
    private(set) var override: String?
    private let systemLanguage: String

    init() {
        let codes = Bundle.main.localizations.filter { $0 != "Base" }
        available = codes.sorted { Self.nativeName($0).localizedStandardCompare(Self.nativeName($1)) == .orderedAscending }

        let global = CFPreferencesCopyAppValue(Self.key as CFString, kCFPreferencesAnyApplication) as? [String]
        systemLanguage = Bundle.preferredLocalizations(from: codes, forPreferences: global).first ?? "en"

        let own = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[Self.key] as? [String]
        override = own.flatMap { Bundle.preferredLocalizations(from: codes, forPreferences: $0).first }
    }

    var current: String { override ?? systemLanguage }

    var locale: Locale { Locale(identifier: current) }

    func select(_ code: String?) {
        override = code
        if let code {
            UserDefaults.standard.set([code], forKey: Self.key)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.key)
        }
    }

    static func nativeName(_ code: String) -> String {
        let name = Locale(identifier: code).localizedString(forIdentifier: code) ?? code
        return name.prefix(1).uppercased(with: Locale(identifier: code)) + name.dropFirst()
    }
}
