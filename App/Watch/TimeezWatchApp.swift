import SwiftUI
import WatchKit
import TimeezKit

@main
struct TimeezWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = AppModel(store: AppEnvironment.makeStore())

    var body: some Scene {
        WindowGroup {
            WatchRootView(model: model)
                .onAppear {
                    // Vibrations distinctes, app ouverte. Écran éteint, c'est la notification
                    // locale programmée à l'heure de fin qui fait vibrer la montre.
                    model.store.onPhaseEnded = { kind in
                        let device = WKInterfaceDevice.current()
                        switch kind {
                        case .focusEnded: device.play(.stop)
                        case .breakEnded: device.play(.start)
                        case .stepEnded: device.play(.directionUp)
                        case .routineEnded: device.play(.success)
                        }
                    }
                    model.store.start()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { model.store.refresh() }
                }
        }
        // Réveil en arrière-plan par l'iPhone (session arrêtée, pause prise…) : on applique
        // le nouvel état, ce qui annule les notifications devenues fausses sur la montre.
        .backgroundTask(.watchConnectivity) {
            await CompanionLink.shared.waitForPendingContent()
        }
    }
}

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        // Nécessaire pour recevoir les notifications push silencieuses de CloudKit.
        if AppEnvironment.isCloudSyncEnabled { WKApplication.shared().registerForRemoteNotifications() }
    }
}
