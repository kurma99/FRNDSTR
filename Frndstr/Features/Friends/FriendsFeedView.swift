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
    @State private var feedModel = PublicFeedModel()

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
            .refreshable {
                async let people: Void = friends.refresh(using: app)
                await feedModel.refresh(using: app)
                await people
            }
            .task { await friends.refresh(using: app) }
            .task(id: filter) { await feedModel.show(user: filter, using: app) }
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

    @ViewBuilder
    private var feed: some View {
        if !feedModel.items.isEmpty {
            LazyVStack(spacing: 28) {
                ForEach(feedModel.items) { moment in
                    PublicMomentCard(moment: moment, isOwn: moment.owner.id == app.currentUser?.id) {
                        feedModel.remove(moment.id)
                    }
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
            emptyState
        }
    }

    /// Nothing public (yet) for everyone, or for the selected person.
    private var emptyState: some View {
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

/// One public moment: who, when and where, the photo as their friends saw it, and the caption.
/// Viewers get no save or share action. Your own also show when friends get to see them,
/// and can be made private again.
struct PublicMomentCard: View {
    let moment: PublicMomentDTO
    let isOwn: Bool
    var onMadePrivate: () -> Void

    @Environment(AppModel.self) private var app
    @State private var errorMessage: String?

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
        }
        .alert("Couldn't make it private", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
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
            if isOwn {
                Menu {
                    PublicToggleButton(isPublic: true, action: makePrivate)
                } label: {
                    Label("More", systemImage: "ellipsis")
                        .labelStyle(.iconOnly)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            }
        }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(isOwn ? String(localized: "You") : moment.owner.displayName)
                .font(.headline)
            HStack(spacing: 4) {
                Text(moment.takenAt, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
                if let place = moment.location?.placeName {
                    Text("·")
                    Text(place).lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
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
