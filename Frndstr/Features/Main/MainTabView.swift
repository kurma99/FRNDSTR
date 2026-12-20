import FrndstrAPI
import SwiftUI

/// Signed-in shell: Moments, Friends, Journal and Settings.
struct MainTabView: View {
    enum AppTab: Hashable {
        case moments, friends, journal, settings
    }

    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: AppTab = UITestLaunch.initialTab ?? .moments
    @State private var friends = FriendsModel()
    @State private var moments = MomentsModel()
    @State private var routedPost: PostDTO?
    @State private var showFriendsSheet = false

    var body: some View {
        TabView(selection: $selection) {
            Tab("Moments", systemImage: "camera.aperture", value: AppTab.moments) {
                MomentsView(model: moments, friends: friends)
            }
            .badge(moments.unseenCount)

            Tab("Friends", systemImage: "person.2", value: AppTab.friends) {
                FriendsFeedView(friends: friends)
            }
            .badge(friends.incomingCount)

            Tab("Journal", systemImage: "book.closed", value: AppTab.journal) {
                NavigationStack {
                    MemoriesView()
                }
            }

            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack {
                    SettingsView()
                        .frndstrDestinations()
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // Profiles (in every tab) show the person's live moments from here.
        .environment(moments)
        .environment(friends)
        // Notifications about older posts still open them until posts go away (M10c).
        .sheet(item: $routedPost) { post in
            NavigationStack {
                PostDetailView(post: post)
                    .frndstrDestinations()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close", systemImage: "xmark") { routedPost = nil }
                        }
                    }
            }
        }
        .sheet(isPresented: $showFriendsSheet) {
            NavigationStack {
                FriendsView(model: friends)
                    .frndstrDestinations()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close", systemImage: "xmark") { showFriendsSheet = false }
                        }
                    }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back to the app: show what happened meanwhile.
            guard phase == .active else { return }
            Task {
                await MomentOutbox.shared.flush(using: app)
                async let momentFeed: Void = moments.refresh(using: app)
                async let people: Void = friends.refresh(using: app)
                _ = await (momentFeed, people)
            }
        }
        .onChange(of: app.pendingRoute) { _, route in
            if let route { open(route) }
        }
        .task {
            // Moments taken without a connection go out first, and again whenever it comes back.
            MomentOutbox.shared.load(for: app.currentUser?.id)
            MomentOutbox.shared.startWatchingConnection(using: app)
            await MomentOutbox.shared.flush(using: app)
            await app.refreshCurrentUser()
            await app.refreshConfig()
            await moments.refresh(using: app)
            // The system prompt would cover the app during UI tests.
            if !UITestLaunch.isActive { await Notifier.shared.requestAuthorizationIfNeeded() }
            await Notifier.shared.sync(using: app)
            if let route = app.pendingRoute { open(route) }
        }
    }

    /// Handles a tapped notification.
    private func open(_ route: NotificationRoute) {
        app.pendingRoute = nil
        switch route {
        case .moments:
            selection = .moments
            Task { await moments.refresh(using: app) }
        case .friends:
            selection = .friends
            showFriendsSheet = true
        case let .post(id):
            Task { routedPost = try? await app.client?.post(id) }
        }
    }
}
