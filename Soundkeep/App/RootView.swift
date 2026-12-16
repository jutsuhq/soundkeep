import SwiftUI

struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(ConversionQueue.self) private var queue
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppSettings.hasOnboarded) private var hasOnboarded = false
    @State private var isPickingPhotos = false
    @State private var isImportingFiles = false
    @State private var onboardingAction: OnboardingView.Action?

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
            LibraryView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .track(let id): TrackView(id: id)
                    case .playlist(let id): PlaylistView(id: id)
                    }
                }
        }
        .safeAreaInset(edge: .bottom) {
            if player.current != nil { MiniPlayer() }
        }
        .sheet(item: $router.sheet) { sheet in
            switch sheet {
            case .convert: ConvertSheet()
            case .queue: QueueView()
            case .settings: SettingsView()
            case .player: PlayerView()
            }
        }
        // The pickers open after the cover is gone: presenting them while it dismisses is dropped.
        .fullScreenCover(isPresented: .constant(!hasOnboarded)) {
            switch onboardingAction {
            case .pickVideos: isPickingPhotos = true
            case .pickFiles: isImportingFiles = true
            case .explore, nil: break
            }
            onboardingAction = nil
        } content: {
            OnboardingView { onboardingAction = $0 }
        }
        .mediaImporters(photos: $isPickingPhotos, files: $isImportingFiles)
        .task { await library.load(); player.restore() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                library.importInbox()
                queue.resumeIfNeeded()
            case .background:
                library.savePending()
                player.saveState()
            default: break
            }
        }
    }
}
