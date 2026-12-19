import Fluent
import FrndstrAPI
import Foundation

/// M6.2's highlights. Kept so existing databases keep their migration history; on every database
/// `MoveHighlightsToPublicMoments` empties and drops these tables again.
struct CreateHighlights: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("highlights")
            .id()
            .field("owner_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("title", .string, .required)
            .field("cover_item_id", .uuid)
            .field("created_at", .datetime)
            .create()
        try await database.schema("highlight_items")
            .id()
            .field("highlight_id", .uuid, .required, .references("highlights", "id", onDelete: .cascade))
            .field("source_id", .uuid, .required)
            .field("caption", .string)
            .field("taken_at", .datetime, .required)
            .unique(on: "highlight_id", "source_id")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("highlight_items").delete()
        try await database.schema("highlights").delete()
    }
}

struct CreatePublicMoments: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(PublicMoment.schema)
            .id()
            .field("owner_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("caption", .string)
            .field("taken_at", .datetime, .required)
            .field("latitude", .double)
            .field("longitude", .double)
            .field("place_name", .string)
            .field("created_at", .datetime)
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(PublicMoment.schema).delete()
    }
}

/// M10b: every highlighted moment becomes a public moment (a moment in several highlights only once),
/// so nothing friends could see is lost. Then the highlight tables and files go.
/// The place comes from the owner's Memories backup when it has that moment.
struct MoveHighlightsToPublicMoments: AsyncMigration {
    let mediaDirectory: String

    func prepare(on database: any Database) async throws {
        let items = try await LegacyHighlightItem.query(on: database).with(\.$highlight).sort(\.$takenAt).all()
        let root = PublicMoment.directoryRoot(mediaDirectory)
        let files = FileManager.default

        // Files first (copies, so a failed run can simply run again), then the rows in one transaction.
        var moments: [PublicMoment] = []
        var seen = Set<UUID>()
        for item in items where seen.insert(item.sourceID).inserted {
            guard let itemID = item.id else { continue }
            let source = "\(mediaDirectory)/highlights/\(itemID.uuidString)"
            guard files.fileExists(atPath: "\(source)/image.jpg") else { continue }
            if try await PublicMoment.find(item.sourceID, on: database) != nil { continue }

            let target = "\(root)/\(item.sourceID.uuidString)"
            try? files.removeItem(atPath: target)
            try files.createDirectory(atPath: root, withIntermediateDirectories: true)
            try files.copyItem(atPath: source, toPath: target)

            let ownerID = item.highlight.$owner.id
            let backup = try await MemoryBackup.query(on: database)
                .filter(\.$id == item.sourceID).filter(\.$owner.$id == ownerID).first()
            moments.append(PublicMoment(id: item.sourceID, ownerID: ownerID, caption: item.caption, takenAt: item.takenAt,
                                        location: try backup?.toDTO().location))
        }

        let rows = moments
        try await database.transaction { db in
            for moment in rows { try await moment.create(on: db) }
            try await db.schema("highlight_items").delete()
            try await db.schema("highlights").delete()
        }
        try? files.removeItem(atPath: "\(mediaDirectory)/highlights")
    }

    /// Highlights can't be rebuilt from public moments; this only brings back the empty tables.
    func revert(on database: any Database) async throws {
        try await CreateHighlights().prepare(on: database)
    }
}

// The highlight tables as they were, only for reading them in the migration above.

final class LegacyHighlight: Model, @unchecked Sendable {
    static let schema = "highlights"

    @ID(key: .id) var id: UUID?
    @Parent(key: "owner_id") var owner: User
    @Field(key: "title") var title: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(ownerID: UUID, title: String) {
        self.$owner.id = ownerID
        self.title = title
    }
}

final class LegacyHighlightItem: Model, @unchecked Sendable {
    static let schema = "highlight_items"

    @ID(key: .id) var id: UUID?
    @Parent(key: "highlight_id") var highlight: LegacyHighlight
    @Field(key: "source_id") var sourceID: UUID
    @OptionalField(key: "caption") var caption: String?
    @Field(key: "taken_at") var takenAt: Date

    init() {}

    init(id: UUID, highlightID: UUID, sourceID: UUID, caption: String?, takenAt: Date) {
        self.id = id
        self.$highlight.id = highlightID
        self.sourceID = sourceID
        self.caption = caption
        self.takenAt = takenAt
    }
}
