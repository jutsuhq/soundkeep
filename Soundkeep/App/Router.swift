import Foundation
import Observation

enum Route: Hashable {
    case track(UUID)
    case playlist(UUID)
}

/// Navigation and sheet state shared by every screen; RootView presents it.
@Observable final class Router {
    enum Sheet: String, Identifiable {
        case convert, queue, settings, player
        var id: String { rawValue }
    }

    var path: [Route] = []
    var sheet: Sheet?
}
