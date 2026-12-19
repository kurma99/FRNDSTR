import FrndstrAPI
import SwiftUI

/// Friends tab: everyone's icon in a bar on top (you, then your friends, then "+" to add more),
/// and below it the moments people chose to keep public. Tapping an icon shows only that
/// person's moments; tapping it again shows everyone again.
struct FriendsFeedView: View {
    let friends: FriendsModel

    @Environment(AppModel.self) private var app
    /// Whose public moments the feed shows; nil = everyone.
    @State private var filter: UUID?

    private var filteredUser: UserDTO? {
        guard let filter else { return nil }
        if app.currentUser?.id == filter { return app.currentUser }
        return friends.overview.friends.first { $0.id == filter }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    friendsBar
                    feed
                }
                .padding(.vertical, 12)
            }
            // Same header as Moments: the title in the wordmark's script, top left.
            .navigationTitle("Friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Wordmark(text: String(localized: "Friends"), size: 30)
                        .fixedSize()
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .refreshable { await friends.refresh(using: app) }
            .task { await friends.refresh(using: app) }
            .frndstrDestinations()
        }
    }

    // MARK: Friends bar

    private var friendsBar: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 14) {
                if let me = app.currentUser {
                    bubble(for: me, title: String(localized: "You"))
                }
                ForEach(friends.overview.friends) { friend in
                    bubble(for: friend, title: friend.displayName)
                }
                addFriendsButton
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }

    /// The selected person gets the colored ring; everyone else a plain one.
    private func bubble(for user: UserDTO, title: String) -> some View {
        StoryBubble(user: user, title: title, state: filter == user.id ? .unseen : .seen) {
            withAnimation(.smooth) { filter = filter == user.id ? nil : user.id }
        }
        .accessibilityAddTraits(filter == user.id ? .isSelected : [])
        .accessibilityIdentifier("friendFilterBubble")
    }

    private var addFriendsButton: some View {
        NavigationLink(value: FriendsDestination()) {
            VStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.title2.weight(.semibold))
                    .frame(width: 70, height: 70)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .overlay(alignment: .topTrailing) {
                        // Open friend requests.
                        if friends.incomingCount > 0 {
                            Text(friends.incomingCount, format: .number)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(minWidth: 20, minHeight: 20)
                                .background(.red, in: .capsule)
                        }
                    }
                Text("Add")
                    .font(.caption)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add friends")
        .accessibilityIdentifier("addFriendsButton")
    }

    // MARK: Feed

    /// Public moments arrive in M10b; until then the feed explains what will show up here.
    private var feed: some View {
        Group {
            if let user = filteredUser {
                ContentUnavailableView(
                    "No public moments yet",
                    systemImage: "photo.on.rectangle.angled",
                    description: Text(user.id == app.currentUser?.id
                                      ? "Moments you keep public show up here for your friends, 24 hours after you took them."
                                      : "Moments \(user.displayName) keeps public show up here."))
            } else {
                ContentUnavailableView(
                    "No public moments yet",
                    systemImage: "photo.on.rectangle.angled",
                    description: Text("Moments you and your friends keep public show up here, 24 hours after they were taken."))
            }
        }
        .padding(.top, 40)
    }
}
