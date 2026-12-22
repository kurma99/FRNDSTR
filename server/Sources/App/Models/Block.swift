import Fluent
import FrndstrAPI
import Vapor

/// `blocker` blocked `blocked` (M11.2). Blocking unfriends them, stops friend requests both ways and hides
/// either person's comments, reactions and notifications from the other. At most one row per direction.
final class Block: Model, @unchecked Sendable {
    static let schema = "blocks"

    @ID(key: .id) var id: UUID?
    @Parent(key: "blocker_id") var blocker: User
    @Parent(key: "blocked_id") var blocked: User
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(blockerID: UUID, blockedID: UUID) {
        self.$blocker.id = blockerID
        self.$blocked.id = blockedID
    }

    /// Everyone `userID` blocked or was blocked by: the people whose things they don't see.
    static func hiddenIDs(for userID: UUID, on db: any Database) async throws -> Set<UUID> {
        let rows = try await Block.query(on: db)
            .group(.or) { $0.filter(\.$blocker.$id == userID).filter(\.$blocked.$id == userID) }
            .all()
        return Set(rows.map { $0.$blocker.id == userID ? $0.$blocked.id : $0.$blocker.id })
    }

    static func exists(between a: UUID, _ b: UUID, on db: any Database) async throws -> Bool {
        try await Block.query(on: db)
            .group(.or) { either in
                either.group(.and) { $0.filter(\.$blocker.$id == a).filter(\.$blocked.$id == b) }
                either.group(.and) { $0.filter(\.$blocker.$id == b).filter(\.$blocked.$id == a) }
            }
            .count() > 0
    }
}

/// Someone flagged a moment, a comment or a person for the admins (M11.2, App Store 1.2).
final class Report: Model, @unchecked Sendable {
    static let schema = "reports"

    @ID(key: .id) var id: UUID?
    @Parent(key: "reporter_id") var reporter: User
    @Field(key: "kind") var kind: String
    @Field(key: "target_id") var targetID: UUID
    /// For comments, the moment they're on.
    @OptionalField(key: "moment_id") var momentID: UUID?
    /// Whose moment, comment or account it is (kept as a plain ID: the report outlives deletions).
    @OptionalField(key: "target_user_id") var targetUserID: UUID?
    /// What was reported, as it was then (the comment's text, the moment's caption), for the dashboard.
    @OptionalField(key: "snapshot") var snapshot: String?
    @OptionalField(key: "reason") var reason: String?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(reporterID: UUID, kind: ReportRequest.Kind, targetID: UUID, momentID: UUID?,
         targetUserID: UUID?, snapshot: String?, reason: String?) {
        self.$reporter.id = reporterID
        self.kind = kind.rawValue
        self.targetID = targetID
        self.momentID = momentID
        self.targetUserID = targetUserID
        self.snapshot = snapshot
        self.reason = reason
    }
}

struct CreateBlocksAndReports: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(Block.schema)
            .id()
            .field("blocker_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("blocked_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("created_at", .datetime)
            .unique(on: "blocker_id", "blocked_id")
            .create()
        try await database.schema(Report.schema)
            .id()
            .field("reporter_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("kind", .string, .required)
            .field("target_id", .uuid, .required)
            .field("moment_id", .uuid)
            .field("target_user_id", .uuid)
            .field("snapshot", .string)
            .field("reason", .string)
            .field("created_at", .datetime)
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(Report.schema).delete()
        try await database.schema(Block.schema).delete()
    }
}
