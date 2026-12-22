import FrndstrAPI
import SwiftUI

/// Friends tab: everyone's icon in a bar on top (you, your friends, and "+" on the right to add more),
/// and below it the moments people chose to keep public. Tapping an icon shows only that
/// person's moments; tapping it again shows everyone again.
struct FriendsFeedView: View {
    let friends: FriendsModel

    @Environment(AppModel.self) private var app
    /// Whose public moments the feed shows; nil = everyone.
    @State private var filter: UUID?
    @State private var feedModel: PublicFeedModel
    /// Back to the feed when a person is selected from elsewhere (the friends list is pushed here).
    @State private var path = NavigationPath()

    /// `feedModel` and `filter` let previews start with a loaded feed or a person selected.
    init(friends: FriendsModel, feedModel: PublicFeedModel = PublicFeedModel(), filter: UUID? = nil) {
        self.friends = friends
        _feedModel = State(initialValue: feedModel)
        _filter = State(initialValue: filter)
    }

    private var filteredUser: UserDTO? {
        guard let filter else { return nil }
        if app.currentUser?.id == filter { return app.currentUser }
        return friends.overview.friends.first { $0.id == filter }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 24) {
                    FriendsBar(me: app.currentUser, friends: friends.overview.friends,
                               incomingCount: friends.incomingCount, filter: $filter)
                    feed
                }
                .padding(.vertical, 12)
            }
            // The same large title as Moments, Journal and Settings.
            .navigationTitle("Friends")
            .refreshable {
                async let people: Void = friends.refresh(using: app)
                await feedModel.refresh(using: app)
                await people
            }
            .task { await friends.refresh(using: app) }
            // Also reloads after signing in again, so an error from the old session doesn't stick.
            .task(id: FeedRequest(user: filter, token: app.token, blocks: app.blocksRevision)) {
                await feedModel.show(user: filter, using: app)
            }
            .frndstrDestinations()
        }
        // Someone tapped a person (a moment card, the friends list): show theirs.
        .onChange(of: app.friendsFilterRequest, initial: true) { _, request in
            guard let request else { return }
            filter = request
            path = NavigationPath()
            app.friendsFilterRequest = nil
        }
        // Blocked someone: they're no longer a friend, so start over with everyone.
        .onChange(of: app.blocksRevision) {
            filter = nil
            Task { await friends.refresh(using: app) }
        }
    }

    /// What the feed shows, and for which session.
    private struct FeedRequest: Equatable {
        let user: UUID?
        let token: String?
        let blocks: Int
    }

    // MARK: Feed

    @ViewBuilder
    private var feed: some View {
        if !feedModel.items.isEmpty {
            LazyVStack(spacing: 28) {
                ForEach(feedModel.items) { moment in
                    PublicMomentCard(moment: moment, isOwn: moment.owner.id == app.currentUser?.id) {
                        feedModel.remove(moment.id)
                    } onSocialChange: { feedModel.updateSocial($0, for: moment.id) }
                    .onAppear {
                        if moment.id == feedModel.items.last?.id {
                            Task { await feedModel.loadMore(using: app) }
                        }
                    }
                }
                if feedModel.isLoading {
                    ProgressView().padding()
                }
            }
            .padding(.horizontal, 16)
        } else if !feedModel.hasLoaded {
            ProgressView().padding(.top, 60)
        } else if let error = feedModel.errorMessage {
            ContentUnavailableView("Couldn't load", systemImage: "wifi.exclamationmark", description: Text(error))
                .padding(.top, 40)
        } else {
            PublicFeedEmptyState(user: filteredUser, isMe: filteredUser?.id == app.currentUser?.id)
                .padding(.top, 40)
        }
    }
}

/// You and your friends (these scroll), and "+" to add friends pinned on the right. Tapping someone
/// filters the feed to them (thick ring + check mark), tapping them again shows everyone.
/// The "+" doesn't scroll away, so it stays reachable with many friends.
struct FriendsBar: View {
    let me: UserDTO?
    let friends: [UserDTO]
    let incomingCount: Int
    @Binding var filter: UUID?
    /// `false` for image tests: `ImageRenderer` can't draw a `ScrollView`.
    var scrolls = true

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if scrolls {
                ScrollView(.horizontal) { people }
                    .scrollIndicators(.hidden)
            } else {
                people
            }
            addFriendsButton
                .padding(.leading, 14)
                .padding(.trailing, 16)
        }
        .padding(.vertical, 4)
    }

    private var people: some View {
        HStack(alignment: .top, spacing: 14) {
            if let me {
                bubble(for: me, title: String(localized: "You"))
            }
            ForEach(friends) { friend in
                bubble(for: friend, title: friend.displayName)
            }
        }
        .padding(.leading, 16)
        // Room for the selected ring's check mark, which sits on the edge.
        .padding(.vertical, 2)
    }

    /// The selected person gets the thick ring and a check mark; everyone else a plain one.
    private func bubble(for user: UserDTO, title: String) -> some View {
        StoryBubble(user: user, title: title, state: filter == user.id ? .selected : .seen) {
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
                        if incomingCount > 0 {
                            Text(incomingCount, format: .number)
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
}

/// Nothing public (yet) for everyone (`user` nil), for you, or for the selected friend.
struct PublicFeedEmptyState: View {
    let user: UserDTO?
    var isMe = false

    var body: some View {
        if let user {
            ContentUnavailableView(
                "No public moments yet",
                systemImage: "photo.on.rectangle.angled",
                description: Text(isMe
                                  ? "Moments you keep public show up here for your friends, 24 hours after you took them."
                                  : "Moments \(user.displayName) keeps public show up here."))
            .accessibilityIdentifier("publicFeedEmpty")
        } else {
            ContentUnavailableView(
                "No public moments yet",
                systemImage: "photo.on.rectangle.angled",
                description: Text("Moments you and your friends keep public show up here, 24 hours after they were taken."))
            .accessibilityIdentifier("publicFeedEmpty")
        }
    }
}

/// One public moment: who, when and where, the photo as their friends saw it, and the caption.
/// Viewers get no save or share action. Your own also show when friends get to see them,
/// and can be made private again.
struct PublicMomentCard: View {
    let moment: PublicMomentDTO
    let isOwn: Bool
    /// `false` for image tests (`ImageRenderer` crashes on a `Menu`) and in Xcode previews, where this
    /// glass `Menu` crashes too (AttributeGraph, since the iOS 27 simulator; the app itself is fine and
    /// `testMakeOwnCardPrivateFromFeed` uses it).
    var showsMenu = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1"
    var onMadePrivate: () -> Void
    var onSocialChange: (MomentSocial) -> Void = { _ in }

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var errorMessage: String?
    @State private var reporting: ReportSubject?
    @State private var blocking: UserDTO?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            RemoteImage(path: moment.imagePath)
                .aspectRatio(3 / 4, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 24))
                .overlay(alignment: .topLeading) {
                    if isOwn {
                        PublicBadge(takenAt: moment.takenAt).padding(12)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel(moment.caption ?? String(localized: "Moment"))
                .accessibilityAddTraits(.isImage)
            if let caption = moment.caption {
                Text(caption).font(.body)
            }
            // Reactions and the conversation, including the ones from while it was live (M10.3).
            if let social = moment.social {
                MomentSocialBar(target: SocialTarget(publicMoment: moment), social: social, onChange: onSocialChange)
            }
        }
        .alert("Couldn't make it private", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        // One container per card, so UI tests can count cards and find the menu inside one.
        .safetyDialogs(reporting: $reporting, blocking: $blocking)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("publicMomentCard")
    }

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                AvatarView(user: moment.owner, size: 38, showsRing: false)
                info
            }
            .accessibilityElement(children: .combine)
            Spacer()
            if showsMenu {
                moreMenu
            }
        }
    }

    /// Your own cards: "Make private". Others': report or block (M11.2).
    private var moreMenu: some View {
        Menu {
            if isOwn {
                PublicToggleButton(isPublic: true, action: makePrivate)
            } else {
                SafetyMenuItems(subject: .moment(moment.id, by: moment.owner), person: moment.owner,
                                reporting: $reporting, blocking: $blocking)
            }
        } label: {
            Label("More", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityIdentifier("publicMomentMenu")
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(isOwn ? String(localized: "You") : moment.owner.displayName)
                .font(.headline)
            // Side by side normally; stacked at large text sizes so neither gets squeezed.
            // (Two plain stacks rather than `AnyLayout`: switching layouts next to the "…" menu crashed previews.)
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 1) {
                        takenAt
                        if let place = moment.location?.placeName { Text(place).lineLimit(2) }
                    }
                } else {
                    HStack(spacing: 4) {
                        takenAt
                        if let place = moment.location?.placeName {
                            Text("·")
                            Text(place).lineLimit(1)
                        }
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var takenAt: some View {
        Text(moment.takenAt, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    private func makePrivate() {
        Task {
            do {
                try await PublicMoments.shared.makePrivate(moment.id, using: app)
                onMadePrivate()
            } catch {
                app.handle(error)
                errorMessage = error.localizedDescription
            }
        }
    }
}

#if DEBUG
#Preview("Feed with cards") {
    FriendsFeedView(friends: PreviewData.friendsModel(incoming: [PreviewData.emil]),
                    feedModel: PreviewData.publicFeedModel())
        .previewEnvironment()
}

#Preview("No friends") {
    FriendsFeedView(friends: PreviewData.friendsModel(withFriends: false), feedModel: PreviewData.publicFeedModel([]))
        .previewEnvironment()
}

#Preview("Filter: Anna") {
    let anna = PreviewData.anna
    FriendsFeedView(friends: PreviewData.friendsModel(),
                    feedModel: PreviewData.publicFeedModel(PreviewData.publicMoments.filter { $0.owner == anna }, user: anna.id),
                    filter: anna.id)
        .previewEnvironment()
}

#Preview("Filter: you (badges)") {
    let me = PreviewData.me
    FriendsFeedView(friends: PreviewData.friendsModel(),
                    feedModel: PreviewData.publicFeedModel([PreviewData.ownLivePublic, PreviewData.ownPublic], user: me.id),
                    filter: me.id)
        .previewEnvironment()
}

#Preview("Filter: nothing public") {
    FriendsFeedView(friends: PreviewData.friendsModel(), feedModel: PreviewData.publicFeedModel([], user: PreviewData.dani.id),
                    filter: PreviewData.dani.id)
        .previewEnvironment()
}
#endif
