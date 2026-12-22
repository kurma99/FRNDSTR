import Fluent
import FrndstrAPI
import Vapor

/// Reactions and comments on moments (M10.3). Whoever can see a moment can react and comment, and sees
/// everyone else's: the sender and its unlocked recipients while it's live, the owner and their friends
/// once it's public (after its 24 hours). The same ID covers both, so they come along when it goes public,
/// even if that's long after it expired (the conversation is kept, just not visible, in between).
struct MomentSocialController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let moment = routes.grouped(TokenAuthenticator(), User.guardMiddleware()).grouped("moments", ":momentID")
        moment.get("social", use: summary)
        moment.put("reaction", use: react)
        moment.delete("reaction", use: removeReaction)
        moment.get("reactions", use: reactions)
        moment.get("comments", use: comments)
        moment.post("comments", use: addComment)
        moment.delete("comments", ":commentID", use: deleteComment)
    }

    /// Reactions and comment count of one moment (for the Journal player).
    @Sendable
    func summary(req: Request) async throws -> MomentSocial {
        let viewerID = try req.auth.require(User.self).requireID()
        let (momentID, _) = try await Self.viewableMoment(req, viewerID: viewerID)
        return try await MomentSocialStore.summary(for: momentID, viewerID: viewerID, on: req.db)
    }

    // MARK: Reactions

    /// Sets (or replaces) the viewer's reaction; the owner is told.
    @Sendable
    func react(req: Request) async throws -> MomentSocial {
        let viewerID = try req.auth.require(User.self).requireID()
        let (momentID, ownerID) = try await Self.viewableMoment(req, viewerID: viewerID)
        let emoji = try req.content.decode(ReactionRequest.self).emoji
        guard try await InstanceSetting.reactionPalette(on: req.db).contains(emoji) else {
            throw Abort(.badRequest, reason: "Unsupported reaction.")
        }

        let existing = try await MomentReaction.query(on: req.db)
            .filter(\.$momentID == momentID).filter(\.$user.$id == viewerID).first()
        if let existing {
            existing.emoji = emoji
            try await existing.save(on: req.db)
        } else {
            try await MomentReaction(momentID: momentID, ownerID: ownerID, userID: viewerID, emoji: emoji).create(on: req.db)
        }
        if existing?.emoji != emoji {
            try await Event.record(.reaction, for: [ownerID], actor: viewerID, ref: momentID, text: emoji,
                                   aboutMoment: true, on: req.db)
        }
        return try await MomentSocialStore.summary(for: momentID, viewerID: viewerID, on: req.db)
    }

    @Sendable
    func removeReaction(req: Request) async throws -> MomentSocial {
        let viewerID = try req.auth.require(User.self).requireID()
        let (momentID, _) = try await Self.viewableMoment(req, viewerID: viewerID)
        try await MomentReaction.query(on: req.db)
            .filter(\.$momentID == momentID).filter(\.$user.$id == viewerID).delete()
        return try await MomentSocialStore.summary(for: momentID, viewerID: viewerID, on: req.db)
    }

    /// Who reacted with what, newest first.
    @Sendable
    func reactions(req: Request) async throws -> [ReactionDTO] {
        let viewerID = try req.auth.require(User.self).requireID()
        let (momentID, _) = try await Self.viewableMoment(req, viewerID: viewerID)
        let hidden = try await Block.hiddenIDs(for: viewerID, on: req.db)
        return try await MomentReaction.query(on: req.db)
            .filter(\.$momentID == momentID)
            .filter(\.$user.$id !~ Array(hidden))
            .with(\.$user)
            .sort(\.$createdAt, .descending)
            .all()
            .map { ReactionDTO(user: try $0.user.toDTO(), emoji: $0.emoji) }
    }

    // MARK: Comments

    /// The whole conversation, oldest first.
    @Sendable
    func comments(req: Request) async throws -> [CommentDTO] {
        let viewerID = try req.auth.require(User.self).requireID()
        let (momentID, _) = try await Self.viewableMoment(req, viewerID: viewerID)
        let hidden = try await Block.hiddenIDs(for: viewerID, on: req.db)
        return try await MomentComment.query(on: req.db)
            .filter(\.$momentID == momentID)
            .filter(\.$author.$id !~ Array(hidden))
            .with(\.$author)
            .sort(\.$createdAt, .ascending)
            .limit(1000)
            .all()
            .map { try $0.toDTO() }
    }

    /// Anyone who can see the moment, its owner included (to reply). The owner and everyone who
    /// commented before are told, so a conversation reaches the people in it.
    @Sendable
    func addComment(req: Request) async throws -> CommentDTO {
        let user = try req.auth.require(User.self)
        let viewerID = try user.requireID()
        let (momentID, ownerID) = try await Self.viewableMoment(req, viewerID: viewerID)
        let text = try req.content.decode(CreateCommentRequest.self).text
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...API.Limits.maxCommentLength).contains(text.count) else {
            throw Abort(.badRequest, reason: "Comments need 1–\(API.Limits.maxCommentLength) characters.")
        }

        let earlier = try await MomentComment.query(on: req.db).filter(\.$momentID == momentID).all().map(\.$author.id)
        let comment = MomentComment(momentID: momentID, ownerID: ownerID, authorID: viewerID, text: text)
        try await comment.create(on: req.db)
        try await Event.record(.comment, for: [ownerID] + earlier, actor: viewerID, ref: momentID, text: text,
                               aboutMoment: true, on: req.db)
        comment.$author.value = user
        return try comment.toDTO()
    }

    /// Its author or the moment's owner may delete a comment.
    @Sendable
    func deleteComment(req: Request) async throws -> HTTPStatus {
        let viewerID = try req.auth.require(User.self).requireID()
        let (momentID, ownerID) = try await Self.viewableMoment(req, viewerID: viewerID)
        guard let commentID = req.parameters.get("commentID", as: UUID.self),
              let comment = try await MomentComment.find(commentID, on: req.db),
              comment.momentID == momentID
        else { throw Abort(.notFound) }
        guard comment.$author.id == viewerID || ownerID == viewerID else {
            throw Abort(.forbidden, reason: "You can't delete this comment.")
        }
        try await comment.delete(on: req.db)
        return .noContent
    }

    // MARK: Access

    /// The moment's ID and owner, if the viewer may see it as a live moment (sender, or a recipient
    /// who has posted today if it's from today) or as a public one. The owner always sees their own
    /// moment's conversation, also while it's hidden from everyone else (Journal). Otherwise 403 (locked) or 404.
    static func viewableMoment(_ req: Request, viewerID: UUID) async throws -> (id: UUID, ownerID: UUID) {
        guard let id = req.parameters.get("momentID", as: UUID.self) else { throw Abort(.badRequest) }
        return try await viewableMoment(id, req: req, viewerID: viewerID)
    }

    static func viewableMoment(_ id: UUID, req: Request, viewerID: UUID) async throws -> (id: UUID, ownerID: UUID) {
        var locked = false
        if let live = try await Moment.find(id, on: req.db), live.expiresAt > .now {
            let ownerID = live.$sender.id
            if ownerID == viewerID { return (id, ownerID) }
            let isRecipient = try await MomentRecipient.query(on: req.db)
                .filter(\.$moment.$id == id).filter(\.$user.$id == viewerID).count() > 0
            if isRecipient {
                let postedToday = try await MomentController.hasPostedToday(viewerID, req: req)
                if try !MomentController.isLocked(live, viewerID: viewerID, postedToday: postedToday, req: req) {
                    return (id, ownerID)
                }
                locked = true
            }
        }
        if let published = try await PublicMoment.find(id, on: req.db),
           try await PublicMomentController.canView(published, viewerID: viewerID, on: req.db) {
            return (id, published.$owner.id)
        }
        // Expired and private: only its owner, recognized by the backup or by the conversation itself.
        let ownsMemory = try await MemoryBackup.find(id, on: req.db)?.$owner.id == viewerID
        let ownsConversation = try await MomentComment.query(on: req.db)
            .filter(\.$momentID == id).filter(\.$owner.$id == viewerID).count() > 0
        let ownsReactions = try await MomentReaction.query(on: req.db)
            .filter(\.$momentID == id).filter(\.$owner.$id == viewerID).count() > 0
        if ownsMemory || ownsConversation || ownsReactions { return (id, viewerID) }
        if locked { throw Abort(.forbidden, reason: "Share your own moment today to see this one.") }
        throw Abort(.notFound, reason: "This moment isn't available anymore.")
    }
}
