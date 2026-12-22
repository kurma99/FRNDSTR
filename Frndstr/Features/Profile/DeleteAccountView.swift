import FrndstrAPI
import SwiftUI

/// Deletes your account (App Store 5.1.1(v)): everything you shared on the server, and your Journal
/// and waiting moments on this iPhone. Your password confirms it; "Download my data" first is offered.
struct DeleteAccountView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var isDeleting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Your moments, public moments, comments, reactions, friends and streaks on \(app.instanceName)", systemImage: "server.rack")
                    Label("Your Journal and backup, also on this iPhone", systemImage: "book.closed")
                    Label("Your account (\(app.currentUser.map { "@\($0.username)" } ?? ""))", systemImage: "person.crop.circle.badge.xmark")
                } header: {
                    Text("This deletes for good")
                } footer: {
                    Text("It can't be undone. To keep a copy, use Download my data in Settings first.")
                }

                Section {
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .accessibilityIdentifier("deleteAccountPassword")
                } footer: {
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }

                Section {
                    Button(role: .destructive, action: delete) {
                        if isDeleting {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Text("Delete my account").frame(maxWidth: .infinity)
                        }
                    }
                    .disabled(password.isEmpty || isDeleting)
                    .accessibilityIdentifier("confirmDeleteAccountButton")
                }
            }
            .navigationTitle("Delete account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    private func delete() {
        isDeleting = true
        errorMessage = nil
        Task {
            do {
                try await app.deleteAccount(password: password)
                // Signed out now: ContentView goes back to the sign-in screen.
            } catch {
                errorMessage = error.localizedDescription
                isDeleting = false
            }
        }
    }
}

#if DEBUG
#Preview {
    DeleteAccountView()
        .previewEnvironment()
}
#endif
