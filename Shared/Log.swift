import Foundation
import os

extension Logger {
    nonisolated static func soundkeep(_ category: String) -> Logger {
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "app.soundkeep", category: category)
    }
}
