#if FRONTDROP_SPARKLE
import Combine
import Sparkle

@MainActor
final class FrontdropUpdater: ObservableObject {
    private let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    @Published private(set) var canCheckForUpdates = false

    init() {
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .assign(to: &$canCheckForUpdates)
    }

    func start() { controller.startUpdater() }
    func checkForUpdates() { controller.checkForUpdates(nil) }
}
#endif
