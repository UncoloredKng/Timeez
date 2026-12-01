#if canImport(WatchConnectivity)
import Foundation
import WatchConnectivity

/// Synchronisation directe iPhone ↔ Apple Watch, sans iCloud (WatchConnectivity).
///
/// - État du timer : message immédiat quand l'autre appareil est joignable (1–2 s),
///   et toujours `updateApplicationContext` pour que le dernier état arrive au prochain lancement.
///   Les conflits sont résolus par `TimerEngine.merge` (le plus récent gagne).
/// - Bibliothèque (templates, routines) : copie complète horodatée, la plus récente gagne.
/// - Historique : la montre envoie ses sessions à l'iPhone (`transferUserInfo`, livraison garantie).
public final class CompanionLink: NSObject, TimerSync, WCSessionDelegate, @unchecked Sendable {
    public static let shared = CompanionLink()

    public var onRemoteSnapshot: (@MainActor (TimerSnapshot) -> Void)?
    public var onStatusChange: (@MainActor (SyncStatus) -> Void)?
    /// Bibliothèque reçue de l'autre appareil.
    public var onLibrary: (@MainActor (LibrarySnapshot) -> Void)?
    /// Session d'historique reçue de la montre.
    public var onSession: (@MainActor (SessionTransfer) -> Void)?
    /// Demande de la bibliothèque locale (pour répondre à l'autre appareil).
    public var libraryProvider: (@MainActor () -> LibrarySnapshot?)?
    /// État local du timer (pour répondre à l'autre appareil, même si rien n'a été publié
    /// depuis le lancement : app réveillée en arrière-plan, par exemple).
    public var snapshotProvider: (@MainActor () -> TimerSnapshot?)?

    private let lock = NSLock()
    private var lastLocal: Data?
    private var pendingLibrary: Data?

    private enum Key {
        static let snapshot = "snapshot"
        static let library = "library"
        static let session = "session"
        static let request = "request"
    }

    private var session: WCSession? { WCSession.isSupported() ? WCSession.default : nil }

    public func start() {
        guard let session else {
            report(.disabled)
            return
        }
        if session.delegate == nil { session.delegate = self }
        if session.activationState != .activated { session.activate() }
        updateStatus()
    }

    public func push(_ snapshot: TimerSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        lock.withLock { lastLocal = data }
        send([Key.snapshot: data])
    }

    public func refresh() {
        guard let session, session.activationState == .activated else { return start() }
        deliverContext(session.receivedApplicationContext)
        if session.isReachable {
            session.sendMessage([Key.request: "all"], replyHandler: { [weak self] reply in
                self?.handle(reply)
            }, errorHandler: nil)
        }
        updateStatus()
    }

    /// Envoie la bibliothèque locale (après une modification, ou à la demande).
    @MainActor
    public func pushLibrary(_ library: LibrarySnapshot) {
        guard let data = try? JSONEncoder().encode(library) else { return }
        lock.withLock { pendingLibrary = data }
        send([Key.library: data])
    }

    /// Envoie une session d'historique (livraison garantie, même app fermée de l'autre côté).
    public func pushSession(_ transfer: SessionTransfer) {
        guard let session, session.activationState == .activated, let data = try? JSONEncoder().encode(transfer) else { return }
        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else { return }
        #endif
        session.transferUserInfo([Key.session: data])
    }

    /// Arrière-plan (montre) : attend que les données en attente soient livrées,
    /// pour que l'état et les notifications programmées soient à jour avant la mise en veille.
    public func waitForPendingContent(timeout: TimeInterval = 10) async {
        start()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            guard let session else { return }
            if session.activationState == .activated, !session.hasContentPending { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        // Laisse le temps au fil principal d'appliquer ce qui vient d'arriver.
        try? await Task.sleep(for: .milliseconds(500))
    }

    // MARK: - Envoi

    private func send(_ payload: [String: Any]) {
        guard let session, session.activationState == .activated else { return }
        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else { return }
        #endif
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { [weak self] _ in
                self?.updateContext()
            }
        }
        updateContext()
    }

    /// Le contexte d'application garde le dernier état connu (timer + bibliothèque).
    private func updateContext() {
        guard let session, session.activationState == .activated else { return }
        var context: [String: Any] = [:]
        lock.withLock {
            if let lastLocal { context[Key.snapshot] = lastLocal }
            if let pendingLibrary { context[Key.library] = pendingLibrary }
        }
        guard !context.isEmpty else { return }
        context["t"] = Date().timeIntervalSince1970
        try? session.updateApplicationContext(context)
    }

    // MARK: - Réception

    private func handle(_ payload: [String: Any]) {
        if let data = payload[Key.snapshot] as? Data, let snapshot = try? JSONDecoder().decode(TimerSnapshot.self, from: data) {
            Task { @MainActor [weak self] in self?.onRemoteSnapshot?(snapshot) }
        }
        if let data = payload[Key.library] as? Data, let library = try? JSONDecoder().decode(LibrarySnapshot.self, from: data) {
            Task { @MainActor [weak self] in self?.onLibrary?(library) }
        }
        if let data = payload[Key.session] as? Data, let transfer = try? JSONDecoder().decode(SessionTransfer.self, from: data) {
            Task { @MainActor [weak self] in self?.onSession?(transfer) }
        }
    }

    private func deliverContext(_ context: [String: Any]) {
        guard !context.isEmpty else { return }
        handle(context)
    }

    /// Réponse à une demande de l'autre appareil : notre dernier état et notre bibliothèque.
    private func reply(to request: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        Task { @MainActor [weak self] in
            guard let self else { return replyHandler([:]) }
            var reply: [String: Any] = [:]
            if let current = self.snapshotProvider?(), let data = try? JSONEncoder().encode(current) {
                reply[Key.snapshot] = data
            } else if let local = self.lock.withLock({ self.lastLocal }) {
                reply[Key.snapshot] = local
            }
            if let library = self.libraryProvider?(), let data = try? JSONEncoder().encode(library) { reply[Key.library] = data }
            replyHandler(reply)
        }
    }

    public func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        deliverContext(session.receivedApplicationContext)
        updateStatus()
        if activationState == .activated, session.isReachable {
            session.sendMessage([Key.request: "all"], replyHandler: { [weak self] reply in self?.handle(reply) }, errorHandler: nil)
        }
    }

    public func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }

    public func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        if message[Key.request] != nil {
            reply(to: message, replyHandler: replyHandler)
        } else {
            handle(message)
            replyHandler([:])
        }
    }

    public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        handle(applicationContext)
    }

    public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo)
    }

    public func sessionReachabilityDidChange(_ session: WCSession) {
        updateStatus()
        if session.isReachable {
            session.sendMessage([Key.request: "all"], replyHandler: { [weak self] reply in self?.handle(reply) }, errorHandler: nil)
        }
    }

    #if os(iOS)
    public func sessionDidBecomeInactive(_ session: WCSession) {}

    public func sessionDidDeactivate(_ session: WCSession) {
        // Changement de montre : on réactive pour la nouvelle.
        session.activate()
    }

    public func sessionWatchStateDidChange(_ session: WCSession) {
        updateStatus()
    }
    #endif

    // MARK: - État

    private func updateStatus() {
        guard let session else { return report(.disabled) }
        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else { return report(.disabled) }
        #endif
        report(session.isReachable ? .upToDate(.now) : .idle)
    }

    private func report(_ status: SyncStatus) {
        Task { @MainActor [weak self] in self?.onStatusChange?(status) }
    }
}
#endif
