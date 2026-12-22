import Foundation
import FrndstrAPI
import Observation

/// App-wide session state: which server we talk to and who is signed in.
@Observable
final class AppModel {
    enum Phase {
        case connect
        case auth
        case signedIn
    }

    private(set) var serverURL: URL?
    private(set) var instanceName: String = "Frndstr"
    private(set) var currentUser: UserDTO?
    private(set) var token: String?
    /// Service token when the server sits behind Cloudflare Access.
    private(set) var cloudflareAccess: CloudflareAccess?
    /// Extra headers for a proxy in front of the server.
    private(set) var customHeaders: CustomHeaders?
    /// Reaction palette configured by the server admin.
    private(set) var reactionEmojis: [String] = API.defaultReactionEmojis
    private(set) var momentWindow: MomentWindow = .default
    /// Where a tapped notification wants to go; `MainTabView` consumes it.
    var pendingRoute: NotificationRoute?

    /// Someone tapped a person: `MainTabView` switches to Friends, and `FriendsFeedView` selects them.
    var friendsFilterRequest: UUID?

    func showInFriends(_ userID: UUID) {
        friendsFilterRequest = userID
    }

    /// Goes up when someone is blocked or unblocked (M11.2); the feeds and friends lists reload.
    private(set) var blocksRevision = 0

    func didChangeBlocks() {
        blocksRevision += 1
    }

    /// Why the app can't be used with this server right now (M10.1); `ContentView` then shows only
    /// `UpdateRequiredView`, never half-loaded screens.
    enum Blocker: Equatable {
        /// The server turned this build away (`426`); the message is the server's.
        case appTooOld(String)
        /// The server's API level is below what this build needs.
        case serverTooOld
    }

    private(set) var blocker: Blocker?

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let serverURL = "serverURL"
        static let instanceName = "instanceName"
        static let currentUser = "currentUser"
        static let token = "sessionToken"
        static let reactionEmojis = "reactionEmojis"
    }

    var phase: Phase {
        if serverURL == nil { return .connect }
        return token != nil && currentUser != nil ? .signedIn : .auth
    }

    /// Client for the current server, authenticated when signed in.
    var client: APIClient? {
        serverURL.map { APIClient(baseURL: $0, token: token, access: cloudflareAccess, customHeaders: customHeaders) }
    }

    init() {
        serverURL = defaults.url(forKey: Keys.serverURL)
        instanceName = defaults.string(forKey: Keys.instanceName) ?? "Frndstr"
        token = Keychain.get(Keys.token)
        cloudflareAccess = CloudflareAccess.load()
        customHeaders = CustomHeaders.load()
        if let palette = defaults.stringArray(forKey: Keys.reactionEmojis), !palette.isEmpty {
            reactionEmojis = palette
        }
        if let data = defaults.data(forKey: Keys.currentUser) {
            currentUser = try? API.makeDecoder().decode(UserDTO.self, from: data)
        }
        // Any request answered with 426 switches the whole app to the update screen.
        Task { [weak self] in
            for await note in NotificationCenter.default.notifications(named: .frndstrUpdateRequired) {
                let reason = note.userInfo?["reason"] as? String ?? ""
                self?.blocker = .appTooOld(reason)
            }
        }
    }

    #if DEBUG
    /// Previews and image tests: signed in as `user`, no server (so `client` is nil and nothing hits the network),
    /// and nothing read from or written to UserDefaults or the Keychain.
    init(preview user: UserDTO, instanceName: String = "Frndstr Preview") {
        self.currentUser = user
        self.instanceName = instanceName
    }
    #endif

    // MARK: Server

    /// Pass `access` for servers behind Cloudflare Access (e.g. a Cloudflare Tunnel), `headers` for any
    /// other proxy that wants its own. Without a scheme in `input` it tries https first, then http.
    func connect(to input: String, access: CloudflareAccess? = nil, headers: CustomHeaders? = nil) async throws {
        let candidates = ServerAddress.candidates(for: input)
        guard !candidates.isEmpty else {
            throw APIError.server(status: 0, reason: String(localized: "Please enter an address like frndstr.example.com or 192.168.1.20:8080."))
        }
        let (url, health) = try await Self.firstAnswering(candidates, access: access, headers: headers)
        guard health.apiVersion >= API.version else {
            throw APIError.server(status: 0, reason: String(localized: "\(health.instanceName) runs an older Frndstr server than this app needs. Ask whoever runs it to update the server."))
        }
        serverURL = url
        cloudflareAccess = access
        CloudflareAccess.save(access)
        customHeaders = headers
        CustomHeaders.save(headers)
        instanceName = health.instanceName
        defaults.set(url, forKey: Keys.serverURL)
        defaults.set(health.instanceName, forKey: Keys.instanceName)
    }

    /// The first address whose Frndstr server answers. If none does, the most telling error: one from a
    /// server that answered (not Frndstr, Cloudflare said no) over "can't connect", and for connection
    /// problems the last one tried (plain http), whose message fits a home server best.
    private static func firstAnswering(_ candidates: [URL], access: CloudflareAccess?,
                                       headers: CustomHeaders?) async throws -> (URL, HealthResponse) {
        var answered: Error?, unreachable: Error?
        for url in candidates {
            do {
                return (url, try await APIClient(baseURL: url, access: access, customHeaders: headers).health())
            } catch is CancellationError {
                throw CancellationError()
            } catch APIError.transport(let error) {
                unreachable = APIError.transport(error)
            } catch {
                answered = answered ?? error
            }
        }
        throw answered ?? unreachable ?? APIError.invalidResponse
    }

    /// Checks the server's API level (on launch and from the update screen). Offline counts as fine:
    /// the app works from its caches until the server can be asked again.
    func checkServer() async {
        guard let url = serverURL,
              let health = try? await APIClient(baseURL: url, access: cloudflareAccess, customHeaders: customHeaders).health()
        else { return }
        if health.apiVersion < API.version {
            blocker = .serverTooOld
        } else if blocker == .serverTooOld {
            blocker = nil
        }
    }

    /// "Try again" on the update screen: lifts the block if the server now accepts this build and is new enough.
    func recheckBlocker() async {
        blocker = nil
        await checkServer()
        guard blocker == nil, phase == .signedIn else { return }
        await refreshCurrentUser()   // a 426 here puts the update screen right back
    }

    // MARK: Demo (M11.3)

    /// Signed in to the demo built into the app (`DemoServer`) rather than a real server.
    var isDemo: Bool { DemoServer.handles(serverURL) }

    /// "Try the demo": the whole app against sample data on this iPhone. Kept across launches until
    /// the person logs out, which ends the demo and goes back to the connect screen.
    func startDemo() {
        let demo = DemoServer.shared
        demo.reset()
        serverURL = DemoServer.baseURL
        cloudflareAccess = nil
        CloudflareAccess.save(nil)
        customHeaders = nil
        CustomHeaders.save(nil)
        instanceName = DemoServer.instanceName
        defaults.set(DemoServer.baseURL, forKey: Keys.serverURL)
        defaults.set(DemoServer.instanceName, forKey: Keys.instanceName)
        apply(AuthResponse(token: DemoServer.token, user: demo.me))
    }

    /// Leaves no trace of the demo: its Journal and waiting moments on this iPhone go too.
    private func endDemo() {
        if let userID = currentUser?.id {
            try? FileManager.default.removeItem(at: MomentArchive.forUser(userID).root)
            MomentOutbox.shared.removeAll(for: userID)
        }
        DemoServer.shared.reset()
        disconnectServer()
    }

    func disconnectServer() {
        clearSession()
        serverURL = nil
        cloudflareAccess = nil
        CloudflareAccess.save(nil)
        customHeaders = nil
        CustomHeaders.save(nil)
        defaults.removeObject(forKey: Keys.serverURL)
    }

    // MARK: Auth

    func login(username: String, password: String) async throws {
        guard let client else { return }
        apply(try await client.login(LoginRequest(username: username, password: password)))
    }

    func register(inviteCode: String, username: String, displayName: String, password: String) async throws {
        guard let client else { return }
        let request = RegisterRequest(inviteCode: inviteCode, username: username, displayName: displayName, password: password)
        apply(try await client.register(request))
    }

    func logout() async {
        try? await client?.logout()
        Notifier.shared.removeAll()
        if isDemo { return endDemo() }
        clearSession()
    }

    /// Deletes the account on the server, then everything of it on this iPhone (Journal, waiting moments)
    /// and signs out. Throws (and keeps everything) if the server refuses, e.g. a wrong password.
    func deleteAccount(password: String) async throws {
        guard let client, let userID = currentUser?.id else { return }
        try await client.deleteAccount(password: password)
        try? FileManager.default.removeItem(at: MomentArchive.forUser(userID).root)
        MomentOutbox.shared.removeAll(for: userID)
        Notifier.shared.removeAll()
        if isDemo { return endDemo() }
        clearSession()
    }

    /// Refreshes the profile; signs out if the server no longer accepts the token.
    func refreshCurrentUser() async {
        guard phase == .signedIn, let client else { return }
        do {
            let user = try await client.me()
            store(user: user)
        } catch {
            handle(error)
        }
    }

    var isAdmin: Bool { currentUser?.isAdmin == true }

    /// Loads instance settings such as the reaction palette.
    func refreshConfig() async {
        guard phase == .signedIn, let client else { return }
        do {
            apply(try await client.config())
        } catch {
            handle(error)
        }
    }

    /// The server's web dashboard (admins manage users, invites and settings there).
    var adminDashboardURL: URL? { serverURL?.appending(path: "admin") }

    private func apply(_ config: InstanceConfig) {
        reactionEmojis = config.reactionEmojis
        momentWindow = config.momentWindow ?? .default
        instanceName = config.instanceName
        defaults.set(config.reactionEmojis, forKey: Keys.reactionEmojis)
        defaults.set(config.instanceName, forKey: Keys.instanceName)
    }

    /// Call with errors from authenticated requests.
    func handle(_ error: Error) {
        if case APIError.unauthorized = error {
            clearSession()
        }
    }

    private func apply(_ response: AuthResponse) {
        token = response.token
        Keychain.set(response.token, for: Keys.token)
        store(user: response.user)
    }

    /// Call after the user edited their profile.
    func updateCurrentUser(_ user: UserDTO) {
        store(user: user)
    }

    private func store(user: UserDTO) {
        currentUser = user
        defaults.set(try? API.makeEncoder().encode(user), forKey: Keys.currentUser)
    }

    private func clearSession() {
        token = nil
        currentUser = nil
        Keychain.set(nil, for: Keys.token)
        defaults.removeObject(forKey: Keys.currentUser)
    }
}
