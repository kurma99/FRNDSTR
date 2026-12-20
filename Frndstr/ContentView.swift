import SwiftUI

/// Routes between onboarding and the main app based on the session state.
struct ContentView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            // A build or server that's too old shows only the update screen, never half-loaded tabs.
            if let blocker = app.blocker, app.phase != .connect {
                UpdateRequiredView(blocker: blocker)
                    .transition(.opacity)
            } else {
                phaseView
            }
        }
        .animation(.smooth, value: app.phase)
        .animation(.smooth, value: app.blocker)
        // UI tests (`-uiTestDemoLogin`) start signed in to the demo server.
        .task { await UITestLaunch.signInIfRequested(app) }
        // Is the server new enough for this build? (Also re-checked from the update screen.)
        .task(id: app.serverURL) { await app.checkServer() }
    }

    @ViewBuilder
    private var phaseView: some View {
        switch app.phase {
        case .connect:
            ConnectServerView()
                .transition(.opacity)
        case .auth:
            AuthView()
                .transition(.opacity)
        case .signedIn:
            MainTabView()
                .transition(.opacity)
        }
    }
}

#Preview {
    ContentView()
        .environment(AppModel())
}
