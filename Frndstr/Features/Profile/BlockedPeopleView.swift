import FrndstrAPI
import SwiftUI

/// Settings › Blocked people (M11.2): everyone you blocked, to unblock. Unblocking doesn't make you
/// friends again; you can add each other like anyone else.
struct BlockedPeopleView: View {
    @Environment(AppModel.self) private var app
    @State private var people: [UserDTO] = []
    @State private var hasLoaded = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            ForEach(people) { user in
                HStack(spacing: 12) {
                    AvatarView(user: user, size: 40, showsRing: false)
                    Text(user.displayName).font(.body.weight(.medium))
                    Spacer()
                    Button("Unblock") { unblock(user) }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .accessibilityIdentifier("unblock-\(user.username)")
                }
            }
        }
        .overlay {
            if !hasLoaded {
                ProgressView()
            } else if people.isEmpty {
                ContentUnavailableView("Nobody blocked", systemImage: "hand.raised",
                                       description: Text("People you block can't see your moments, comments or reactions, and you don't see theirs."))
            }
        }
        .navigationTitle("Blocked people")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.blocksRevision) { await load() }
        .alert("Something went wrong", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func load() async {
        defer { hasLoaded = true }
        do {
            people = try await app.client?.blockedUsers() ?? []
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func unblock(_ user: UserDTO) {
        Task {
            do {
                try await app.client?.unblock(user.id)
                people.removeAll { $0.id == user.id }
                app.didChangeBlocks()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        BlockedPeopleView()
    }
    .previewEnvironment()
}
#endif
