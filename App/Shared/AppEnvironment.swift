import Foundation
import TimeezKit

/// Configuration commune aux apps iPhone/iPad, Mac et Apple Watch.
enum AppEnvironment {
    /// Doit correspondre au conteneur déclaré dans App/Config/*-Cloud.entitlements
    /// et créé dans le portail Apple Developer.
    static let cloudKitContainer = "iCloud.com.uncoloredkng.timeez"

    /// La synchro iCloud est activée par `TIMEEZ_CLOUD_SYNC = YES` dans App/Config/Timeez.xcconfig.
    /// Sans les entitlements iCloud (compte Apple gratuit), créer un `CKContainer`
    /// fait planter l'app : on ne le crée donc que si la synchro est activée.
    static var isCloudSyncEnabled: Bool {
        if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" { return false }
        let value = Bundle.main.object(forInfoDictionaryKey: "TimeezCloudSync")
        if let flag = value as? Bool { return flag }
        if let text = value as? String { return ["YES", "1", "TRUE"].contains(text.uppercased()) }
        return false
    }

    @MainActor
    static func makeStore() -> TimerStore {
        let cloud = isCloudSyncEnabled
        let sync: TimerSync
        if cloud {
            sync = CloudKitTimerSync(containerIdentifier: cloudKitContainer)
        } else {
            #if canImport(WatchConnectivity)
            // Sans iCloud : synchro directe iPhone ↔ Apple Watch.
            sync = CompanionLink.shared
            #else
            sync = LocalOnlySync()
            #endif
        }
        return TimerStore(sync: sync, preferencesStore: PreferencesStore(useICloud: cloud))
    }
}
