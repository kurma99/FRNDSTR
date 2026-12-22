import Foundation
import FrndstrAPI

/// Launch arguments for the UI tests (`FrndstrUITests`), Debug builds only:
/// - `-uiTestDemoLogin` signs in to the demo server (`server/scripts/demo.sh`) as demo / demodemo.
///   `-uiTestServer <address>` overrides the address (default `localhost:8090`).
/// - `-uiTestTab <moments|friends|journal|settings>` opens that tab right away.
/// - `-uiTestSignedOut` starts on the connect screen (e.g. to try the built-in demo).
/// - `-uiTestBuiltInDemo` starts in the built-in demo (M11.3), e.g. for App Store screenshots;
///   with `-uiTestDemoPosted` you've already shared today's moment, so friends' moments are open.
/// UI-test runs also skip the notification permission prompt, which would cover the app.
enum UITestLaunch {
    #if DEBUG
    private static let arguments = ProcessInfo.processInfo.arguments
    #else
    private static let arguments: [String] = []
    #endif

    static var isActive: Bool { wantsDemoLogin || initialTab != nil || wantsSignedOut || wantsBuiltInDemo }

    static var wantsBuiltInDemo: Bool { arguments.contains("-uiTestBuiltInDemo") }

    static var wantsSignedOut: Bool { arguments.contains("-uiTestSignedOut") }

    static var wantsDemoLogin: Bool { arguments.contains("-uiTestDemoLogin") }

    static var serverAddress: String { value(after: "-uiTestServer") ?? "localhost:8090" }

    static var initialTab: MainTabView.AppTab? {
        switch value(after: "-uiTestTab") {
        case "moments": .moments
        case "friends": .friends
        case "journal": .journal
        case "settings": .settings
        default: nil
        }
    }

    static let username = "demo"
    static let password = "demodemo"

    /// Signs in as demo on the demo server, unless that's already the session (keeps launches fast).
    /// The saved session is checked first: after `demo.sh --reset` (or a Mac restart, which clears `/tmp`)
    /// the server's data is new and the old token answers 401.
    static func signInIfRequested(_ app: AppModel) async {
        if wantsBuiltInDemo {
            if !app.isDemo || app.phase != .signedIn { app.startDemo() }
            #if DEBUG
            if arguments.contains("-uiTestDemoPosted") { DemoServer.shared.addSampleSentMoment() }
            #endif
            return
        }
        if wantsSignedOut {
            if app.isDemo { await app.logout() } else if app.phase != .connect { app.disconnectServer() }
            return
        }
        guard wantsDemoLogin else { return }
        let expected = ServerAddress.parse(serverAddress)
        if app.phase == .signedIn, app.serverURL == expected, app.currentUser?.username == username {
            do {
                _ = try await app.client?.me()
                return
            } catch APIError.unauthorized {
                // Stale token: sign in again below.
            } catch {
                return   // anything else (offline, 426) is for the app to show
            }
        }
        if app.phase != .connect { app.disconnectServer() }
        do {
            try await app.connect(to: serverAddress)
            try await app.login(username: username, password: password)
        } catch {
            print("UITestLaunch: demo sign-in failed: \(error)")
        }
    }

    private static func value(after flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}
