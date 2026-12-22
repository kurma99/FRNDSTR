import SwiftUI

/// Shown instead of the whole app when this build and the server don't fit together (M10.1):
/// the server turned the build away (update the app in TestFlight), or the server is older than
/// the app needs (whoever runs it has to update it).
struct UpdateRequiredView: View {
    let blocker: AppModel.Blocker

    @Environment(AppModel.self) private var app
    @State private var isChecking = false

    /// Opens the TestFlight app, where the update is.
    private static let testFlight = URL(string: "itms-beta://")!

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Wordmark(size: 56)
            Image(systemName: isAppTooOld ? "arrow.down.app" : "server.rack")
                .font(.system(size: 52, weight: .semibold))
                .foregroundStyle(Theme.brandGradient)
            VStack(spacing: 10) {
                Text(isAppTooOld ? "Please update Frndstr" : "Your server needs an update")
                    .font(.title2.bold())
                Text(message)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            Spacer()
            VStack(spacing: 12) {
                if isAppTooOld {
                    Link(destination: Self.testFlight) {
                        Label("Open TestFlight", systemImage: "arrow.up.forward.app")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .primaryButtonStyle()
                    .accessibilityIdentifier("openTestFlightButton")
                }
                Button {
                    Task {
                        isChecking = true
                        await app.recheckBlocker()
                        isChecking = false
                    }
                } label: {
                    if isChecking {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("Try again").frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(isChecking)
                .accessibilityIdentifier("tryAgainButton")
            }
        }
        .padding(24)
        // A container of its own, so the buttons keep their own identifiers.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("updateRequiredView")
    }

    private var isAppTooOld: Bool {
        if case .appTooOld = blocker { return true }
        return false
    }

    private var message: String {
        switch blocker {
        case let .appTooOld(reason):
            reason.isEmpty
                ? String(localized: "This version is too old for \(app.instanceName). Get the latest build in TestFlight, then come back.")
                : reason
        case .serverTooOld:
            String(localized: "\(app.instanceName) runs an older Frndstr server than this app needs. Ask whoever runs it to update the server, then try again.")
        }
    }
}

#if DEBUG
#Preview("App too old") {
    UpdateRequiredView(blocker: .appTooOld("This version of Frndstr is too old for Friends Server. Please update the app."))
        .previewEnvironment()
}

#Preview("Server too old") {
    UpdateRequiredView(blocker: .serverTooOld)
        .previewEnvironment()
}
#endif
