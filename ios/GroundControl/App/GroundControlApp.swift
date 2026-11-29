import SwiftUI

@main
struct GroundControlApp: App {
    init() {
        AppWiring.install()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .onOpenURL { url in
                    PairingStore.shared.handle(url: url)
                }
        }
    }
}
