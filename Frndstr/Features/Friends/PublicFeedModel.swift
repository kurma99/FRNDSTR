import Foundation
import FrndstrAPI
import Observation

/// The Friends feed: public moments, newest first, page by page. `user` limits it to one person.
@Observable
final class PublicFeedModel {
    private(set) var user: UUID?
    private(set) var items: [PublicMomentDTO] = []
    private(set) var nextCursor: String?
    private(set) var hasLoaded = false
    private(set) var isLoading = false
    var errorMessage: String?

    var canLoadMore: Bool { hasLoaded && nextCursor != nil && !isLoading }

    init() {}

    #if DEBUG
    /// Previews and image tests: one loaded page for `user` (nil = everyone), no network.
    init(preview items: [PublicMomentDTO], user: UUID? = nil) {
        self.items = items
        self.user = user
        self.hasLoaded = true
    }
    #endif

    /// Starts over for another person (or everyone); a page still loading for the old filter is dropped.
    func show(user: UUID?, using app: AppModel) async {
        if user != self.user {
            self.user = user
            items = []
            nextCursor = nil
            hasLoaded = false
        }
        await load(cursor: nil, using: app)
    }

    /// Reloads the first page (pull to refresh).
    func refresh(using app: AppModel) async {
        await load(cursor: nil, using: app)
    }

    func loadMore(using app: AppModel) async {
        guard canLoadMore else { return }
        await load(cursor: nextCursor, using: app)
    }

    /// A reaction or comment changed on one of them (M10.3).
    func updateSocial(_ social: MomentSocial, for id: UUID) {
        if let index = items.firstIndex(where: { $0.id == id }) { items[index].social = social }
    }

    /// After making one of your own private.
    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    private func load(cursor: String?, using app: AppModel) async {
        guard let client = app.client else { return }
        // A new first page wins over a page still loading; "more" waits its turn.
        if cursor != nil && isLoading { return }
        let user = self.user
        isLoading = true
        defer { if self.user == user { isLoading = false } }

        do {
            let page = try await client.publicFeed(user: user, before: cursor)
            guard self.user == user else { return }
            if cursor == nil {
                items = page.items
            } else {
                let known = Set(items.map(\.id))
                items += page.items.filter { !known.contains($0.id) }
            }
            nextCursor = page.nextCursor
            hasLoaded = true
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            app.handle(error)
            if self.user == user {
                errorMessage = error.localizedDescription
                hasLoaded = true
            }
        }
    }
}
