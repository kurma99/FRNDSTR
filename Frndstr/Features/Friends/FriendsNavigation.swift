import FrndstrAPI
import SwiftUI

/// Opens the friend list (pushed from the "+" in the Friends tab).
struct FriendsDestination: Hashable {}

extension View {
    /// Register once at the root of each NavigationStack.
    func frndstrDestinations() -> some View {
        navigationDestination(for: FriendsDestination.self) { _ in
            FriendsScreen()
        }
    }
}

/// The shared friends model comes from `MainTabView`'s environment.
private struct FriendsScreen: View {
    @Environment(FriendsModel.self) private var friends

    var body: some View {
        FriendsView(model: friends)
    }
}

/// A person's name or avatar that, when tapped, switches to the Friends tab with them selected,
/// so you see their public moments (`AppModel.showInFriends`).
struct PersonLink<Label: View>: View {
    let user: UserDTO
    @ViewBuilder var label: Label

    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.showInFriends(user.id) } label: { label }
            .buttonStyle(.plain)
            .accessibilityHint("Shows their moments in Friends")
    }
}
