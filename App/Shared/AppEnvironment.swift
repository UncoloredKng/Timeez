import Foundation
import TimeezKit

/// Configuration commune aux apps iPhone/iPad, Mac et Apple Watch.
enum AppEnvironment {
    /// Doit correspondre au conteneur déclaré dans les entitlements
    /// et créé dans le portail Apple Developer.
    static let cloudKitContainer = "iCloud.com.uncoloredkng.timeez"

    @MainActor
    static func makeStore() -> TimerStore {
        // En aperçu SwiftUI ou en test, pas d'iCloud.
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        let sync: TimerSync = isPreview ? LocalOnlySync() : CloudKitTimerSync(containerIdentifier: cloudKitContainer)
        return TimerStore(sync: sync, preferencesStore: PreferencesStore(useICloud: !isPreview))
    }
}
