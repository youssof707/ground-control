import SwiftUI
import UIKit

@MainActor
enum AppWiring {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        installAppearance()
        let stream = EventStream.shared
        stream.onEvent { event in
            SessionsStore.shared.apply(event)
            PermissionsStore.shared.apply(event)
            SchedulesStore.shared.apply(event)
        }
        stream.onConnect {
            Task { await reloadAll() }
        }
    }

    static func reloadAll() async {
        async let sessions: Void = SessionsStore.shared.resync()
        async let permissions: Void = PermissionsStore.shared.load()
        async let schedules: Void = SchedulesStore.shared.load()
        _ = await (sessions, permissions, schedules)
    }

    static func resetStores() {
        SessionsStore.shared.reset()
        PermissionsStore.shared.reset()
        ModelSwitchStore.shared.reset()
        SchedulesStore.shared.reset()
    }

    private static func installAppearance() {
        UIRefreshControl.appearance().tintColor = UIColor(Theme.Color.textDim)
    }
}
