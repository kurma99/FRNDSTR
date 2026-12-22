import Fluent
import FrndstrAPI
import Vapor

// Reactions and comments on moments (M10.3). `moment_id` is the moment's ID, which is the same for the
// live moment, the public moment and the owner's archive copy; there's no foreign key to the moment
// because the row may belong to either. The conversation stays with the moment for good: while it's
// neither live nor public nobody can see it, and it's back once the moment is made public (even weeks
// later from Journal). It only goes when the owner deletes the memory (`MomentSocialStore.delete`) or
// the owner's account is deleted (`owner_id` cascades).

/// One emoji per person and moment (reacting again replaces it).
final class MomentReaction: Model, @unchecked Sendable {
    static let schema = "moment_reactions"

    @ID(key: .id) var id: UUID?
    @Field(key: "moment_id") var momentID: UUID
    /// Whose moment it is.
    @Parent(key: "owner_id") var owner: User
    @Parent(key: "user_id") var user: User
    @Field(key: "emoji") var emoji: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(momentID: UUID, ownerID: UUID, userID: UUID, emoji: String) {
        self.momentID = momentID
        self.$owner.id = ownerID
        self.$user.id = userID
        self.emoji = emoji
    }
}

final class MomentComment: Model, @unchecked Sendable {
    static let schema = "moment_comments"

    @ID(key: .id) var id: UUID?
    @Field(key: "moment_id") var momentID: UUID
    /// Whose moment it is.
    @Parent(key: "owner_id") var owner: User
    @Parent(key: "author_id") var author: User
    @Field(key: "text") var text: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(momentID: UUID, ownerID: UUID, authorID: UUID, text: String) {
        self.momentID = momentID
        self.$owner.id = ownerID
        self.$author.id = authorID
        self.text = text
    }

    /// Requires `author` to be eager-loaded. `postID` carries the moment's ID (see `CommentDTO`).
    func toDTO() throws -> CommentDTO {
        CommentDTO(id: try requireID(), postID: momentID, author: try author.toDTO(),
                   text: text, createdAt: createdAt ?? .now)
    }
}

enum MomentSocialStore {
    /// Reactions and comment counts for many moments in two queries, keyed by moment ID.
    static func summaries(for ids: [UUID], viewerID: UUID, on db: any Database) async throws -> [UUID: MomentSocial] {
        guard !ids.isEmpty else { return [:] }
        // Leaves out people the viewer blocked or was blocked by (M11.2).
        let hidden = Array(try await Block.hiddenIDs(for: viewerID, on: db))
        let reactions = try await MomentReaction.query(on: db)
            .filter(\.$momentID ~~ ids).filter(\.$user.$id !~ hidden).all()
        let comments = try await MomentComment.query(on: db)
            .filter(\.$momentID ~~ ids).filter(\.$author.$id !~ hidden).all()
        let reactionsByMoment = Dictionary(grouping: reactions, by: \.momentID)
        let commentCounts = Dictionary(grouping: comments, by: \.momentID).mapValues(\.count)
        return Dictionary(uniqueKeysWithValues: ids.map { id in
            (id, summary(reactionsByMoment[id] ?? [], commentCount: commentCounts[id] ?? 0, viewerID: viewerID))
        })
    }

    static func summary(for id: UUID, viewerID: UUID, on db: any Database) async throws -> MomentSocial {
        try await summaries(for: [id], viewerID: viewerID, on: db)[id] ?? MomentSocial()
    }

    private static func summary(_ reactions: [MomentReaction], commentCount: Int, viewerID: UUID) -> MomentSocial {
        let counts = Dictionary(grouping: reactions, by: \.emoji).mapValues(\.count)
        return MomentSocial(
            reactions: counts.map { ReactionCount(emoji: $0.key, count: $0.value) }
                .sorted { ($0.count, $0.emoji) > ($1.count, $1.emoji) },
            myReaction: reactions.first { $0.$user.id == viewerID }?.emoji,
            commentCount: commentCount)
    }

    /// The owner deleted the memory: its conversation goes for good.
    static func delete(_ id: UUID, ownerID: UUID, on db: any Database) async throws {
        try await MomentReaction.query(on: db).filter(\.$momentID == id).filter(\.$owner.$id == ownerID).delete()
        try await MomentComment.query(on: db).filter(\.$momentID == id).filter(\.$owner.$id == ownerID).delete()
    }
}

struct CreateMomentSocial: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(MomentReaction.schema)
            .id()
            .field("moment_id", .uuid, .required)
            .field("owner_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("user_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("emoji", .string, .required)
            .field("created_at", .datetime)
            .unique(on: "moment_id", "user_id")
            .create()
        try await database.schema(MomentComment.schema)
            .id()
            .field("moment_id", .uuid, .required)
            .field("owner_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("author_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("text", .string, .required)
            .field("created_at", .datetime)
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(MomentComment.schema).delete()
        try await database.schema(MomentReaction.schema).delete()
    }
}

/// Marks comment/reaction events that are about a moment (M10.3), see `EventDTO.aboutMoment`.
struct AddEventAboutMoment: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(Event.schema).field("about_moment", .bool).update()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(Event.schema).deleteField("about_moment").update()
    }
}
