import Fluent
import Vapor

/// Admin actions on accounts.
enum UserAdmin {
    /// Logs the user out everywhere (all app sessions).
    static func kick(_ userID: UUID, on db: any Database) async throws {
        try await UserToken.query(on: db).filter(\.$user.$id == userID).delete()
    }

    /// Sets a new random password, logs the user out everywhere and returns the password to hand over.
    static func resetPassword(_ user: User, req: Request) async throws -> String {
        try await resetPassword(user, on: req.db) { try await req.password.async.hash($0) }
    }

    /// The same from the command line (`./App password <username>`), where there's no request.
    static func resetPassword(_ user: User, app: Application) async throws -> String {
        try await resetPassword(user, on: app.db) { try app.password.hash($0) }
    }

    private static func resetPassword(_ user: User, on db: any Database,
                                      hash: (String) async throws -> String) async throws -> String {
        let alphabet = Array("abcdefghjkmnpqrstuvwxyz23456789")
        var generator = SystemRandomNumberGenerator()
        let password = String((0..<12).map { _ in alphabet.randomElement(using: &generator)! })
        user.passwordHash = try await hash(password)
        try await user.save(on: db)
        try await kick(try user.requireID(), on: db)
        return password
    }

    /// Removes the account and everything it owns: posts and their media files, uploads, moments,
    /// public moments, the Memories backup, avatar, comments, reactions, friendships, sessions and notifications.
    static func delete(_ user: User, app: Application) async throws {
        let userID = try user.requireID()
        let db = app.db
        let mediaDir = app.appConfig.mediaDirectory

        let mediaIDs = try await PostMedia.query(on: db).filter(\.$owner.$id == userID).all().compactMap(\.id)
        let momentIDs = try await Moment.query(on: db).filter(\.$sender.$id == userID).all().compactMap(\.id)
        let postIDs = try await Post.query(on: db).filter(\.$author.$id == userID).all().compactMap(\.id)
        let publicMomentIDs = try await PublicMoment.query(on: db).filter(\.$owner.$id == userID).all().compactMap(\.id)

        try await db.transaction { db in
            // Explicit deletes (not only FK cascades) so this works regardless of SQLite FK settings.
            if !postIDs.isEmpty {
                try await Reaction.query(on: db).filter(\.$post.$id ~~ postIDs).delete()
                try await Comment.query(on: db).filter(\.$post.$id ~~ postIDs).delete()
            }
            try await Reaction.query(on: db).filter(\.$user.$id == userID).delete()
            try await Comment.query(on: db).filter(\.$author.$id == userID).delete()
            // Reactions and comments on moments: theirs anywhere, and everyone's on their moments.
            try await MomentReaction.query(on: db)
                .group(.or) { $0.filter(\.$user.$id == userID).filter(\.$owner.$id == userID) }.delete()
            try await MomentComment.query(on: db)
                .group(.or) { $0.filter(\.$author.$id == userID).filter(\.$owner.$id == userID) }.delete()
            try await PostMedia.query(on: db).filter(\.$owner.$id == userID).delete()
            try await Post.query(on: db).filter(\.$author.$id == userID).delete()
            if !momentIDs.isEmpty {
                try await MomentRecipient.query(on: db).filter(\.$moment.$id ~~ momentIDs).delete()
            }
            try await MomentRecipient.query(on: db).filter(\.$user.$id == userID).delete()
            try await Moment.query(on: db).filter(\.$sender.$id == userID).delete()
            try await MomentDay.query(on: db)
                .group(.or) { $0.filter(\.$senderID == userID).filter(\.$recipientID == userID) }
                .delete()
            try await PublicMoment.query(on: db).filter(\.$owner.$id == userID).delete()
            try await MemoryBackup.query(on: db).filter(\.$owner.$id == userID).delete()
            try await Friendship.query(on: db)
                .group(.or) { $0.filter(\.$requester.$id == userID).filter(\.$addressee.$id == userID) }
                .delete()
            try await Block.query(on: db)
                .group(.or) { $0.filter(\.$blocker.$id == userID).filter(\.$blocked.$id == userID) }
                .delete()
            try await Report.query(on: db).filter(\.$reporter.$id == userID).delete()
            try await Event.query(on: db).filter(\.$user.$id == userID).delete()
            try await Event.query(on: db).filter(\.$actor.$id == userID).delete()
            try await UserToken.query(on: db).filter(\.$user.$id == userID).delete()
            try await Invite.query(on: db).filter(\.$usedBy.$id == userID).set(\.$usedBy.$id, to: nil).update()
            try await user.delete(on: db)
        }

        for id in mediaIDs { try? FileManager.default.removeItem(atPath: "\(mediaDir)/\(id.uuidString)") }
        for id in momentIDs { try? FileManager.default.removeItem(atPath: Moment.directory(for: id, in: app)) }
        for id in publicMomentIDs { try? FileManager.default.removeItem(atPath: PublicMoment.directory(for: id, in: app)) }
        try? FileManager.default.removeItem(atPath: "\(mediaDir)/avatars/\(userID.uuidString)")
        try? FileManager.default.removeItem(atPath: MemoryBackup.ownerDirectory(userID, in: app))
    }

    /// Deletes uploads that never became a post and are older than a day.
    @discardableResult
    static func removeStaleUploads(app: Application, olderThan age: TimeInterval = 24 * 3600) async throws -> Int {
        let stale = try await PostMedia.query(on: app.db)
            .filter(\.$post.$id == nil)
            .filter(\.$createdAt < Date().addingTimeInterval(-age))
            .all()
        // Keep photos that a pending moment will still publish.
        let reserved = Set(try await Moment.query(on: app.db).all().flatMap(\.postMediaIDs))
        var removed = 0
        for item in stale {
            guard let id = item.id, !reserved.contains(id) else { continue }
            try await item.delete(on: app.db)
            try? FileManager.default.removeItem(atPath: "\(app.appConfig.mediaDirectory)/\(id.uuidString)")
            removed += 1
        }
        return removed
    }
}
