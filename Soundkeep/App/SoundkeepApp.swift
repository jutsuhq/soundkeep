import SwiftUI

@main
struct SoundkeepApp: App {
    @State private var library: Library
    @State private var player: Player
    @State private var queue: ConversionQueue
    @State private var router = Router()
    @State private var language = AppLanguage()
    @AppStorage(AppSettings.appearance, store: AppSettings.store) private var appearance = Appearance.dark

    init() {
        let library = Library()
        _library = State(initialValue: library)
        _player = State(initialValue: Player(library: library))
        _queue = State(initialValue: ConversionQueue(library: library))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(player)
                .environment(queue)
                .environment(router)
                .environment(language)
                .environment(\.locale, language.locale)
                .defaultAppStorage(AppSettings.store)
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}
