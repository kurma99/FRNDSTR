import Foundation
import FrndstrAPI
import Observation

/// Which of your moments you keep public, and switching that. Making one public uploads its composite
/// from your archive, so older moments work too; your friends see it in their Friends feed once its
/// 24 hours are over. Making it private deletes the server copy (your own stays in Journal).
@Observable
final class PublicMoments {
    static let shared = PublicMoments()

    /// Archive IDs of your public moments, as the server last said.
    private(set) var ids: Set<UUID> = []
    /// Being switched right now.
    private(set) var pending: Set<UUID> = []

    func isPublic(_ id: UUID) -> Bool { ids.contains(id) }

    #if DEBUG
    /// Previews and image tests: which archive IDs count as public, without asking the server.
    func setPreviewIDs(_ ids: Set<UUID>) {
        self.ids = ids
    }
    #endif

    func refresh(using app: AppModel) async {
        guard let client = app.client else { return }
        do {
            ids = Set(try await client.publicMomentIDs())
        } catch {
            app.handle(error)
        }
    }

    /// Uploads the archived composite and thumbnail. Doing it again is a no-op on the server.
    func makePublic(_ memory: ArchivedMoment, archive: MomentArchive, using app: AppModel) async throws {
        guard let client = app.client, pending.insert(memory.id).inserted else { return }
        defer { pending.remove(memory.id) }
        let (image, thumbnail) = try await Self.files(for: memory.id, in: archive)
        _ = try await client.makePublic(MakePublicRequest(id: memory.id, caption: memory.caption, takenAt: memory.createdAt,
                                                          location: memory.location),
                                        image: image, thumbnail: thumbnail)
        ids.insert(memory.id)
    }

    func makePrivate(_ id: UUID, using app: AppModel) async throws {
        guard let client = app.client, pending.insert(id).inserted else { return }
        defer { pending.remove(id) }
        try await client.makePrivate(id)
        ids.remove(id)
    }

    /// Switches between public and private; returns the message to show.
    func toggle(_ memory: ArchivedMoment, archive: MomentArchive, using app: AppModel) async -> String {
        do {
            if isPublic(memory.id) {
                try await makePrivate(memory.id, using: app)
                return String(localized: "Private again. Your friends don't see it in Friends anymore.")
            }
            try await makePublic(memory, archive: archive, using: app)
            return API.PublicMoments.visibleToFriendsFrom(takenAt: memory.createdAt) > .now
                ? String(localized: "Public. Your friends see it in Friends once it's 24 hours old.")
                : String(localized: "Public. Your friends see it in Friends.")
        } catch {
            app.handle(error)
            return error.localizedDescription
        }
    }

    /// Reads the archived composite and thumbnail off the main actor.
    @concurrent
    private nonisolated static func files(for id: UUID, in archive: MomentArchive) async throws -> (Data, Data) {
        (try Data(contentsOf: archive.fileURL(for: id, .composite)), try Data(contentsOf: archive.thumbnailURL(for: id)))
    }
}
