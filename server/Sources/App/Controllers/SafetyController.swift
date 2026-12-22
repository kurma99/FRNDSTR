import Fluent
import FrndstrAPI
import Vapor

/// Blocking and reporting (M11.2, App Store guideline 1.2).
struct SafetyController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let auth = routes.grouped(TokenAuthenticator(), User.guardMiddleware())
        let blocks = auth.grouped("blocks")
        blocks.get(use: blocked)
        blocks.post(":userID", use: block)
        blocks.delete(":userID", use: unblock)
        auth.post("reports", use: report)
    }

    // MARK: Blocks

    /// The people the viewer blocked, by name.
    @Sendable
    func blocked(req: Request) async throws -> [UserDTO] {
        let viewerID = try req.auth.require(User.self).requireID()
        return try await Block.query(on: req.db)
            .filter(\.$blocker.$id == viewerID)
            .with(\.$blocked)
            .all()
            .map { try $0.blocked.toDTO() }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    /// Unfriends them (or drops a pending request either way) and takes each other's live moments out
    /// of both inboxes. Idempotent.
    @Sendable
    func block(req: Request) async throws -> HTTPStatus {
        let viewerID = try req.auth.require(User.self).requireID()
        let otherID = try await target(req, viewerID: viewerID)
        try await req.db.transaction { db in
            if try await Block.query(on: db)
                .filter(\.$blocker.$id == viewerID).filter(\.$blocked.$id == otherID).count() == 0 {
                try await Block(blockerID: viewerID, blockedID: otherID).create(on: db)
            }
            try await Friendship.between(viewerID, otherID, on: db)?.delete(on: db)
            for (sender, recipient) in [(viewerID, otherID), (otherID, viewerID)] {
                let sent = try await Moment.query(on: db).filter(\.$sender.$id == sender).all().map { try $0.requireID() }
                guard !sent.isEmpty else { continue }
                try await MomentRecipient.query(on: db)
                    .filter(\.$moment.$id ~~ sent).filter(\.$user.$id == recipient).delete()
            }
        }
        return .noContent
    }

    /// They can be found and befriended again; nothing that blocking removed comes back.
    @Sendable
    func unblock(req: Request) async throws -> HTTPStatus {
        let viewerID = try req.auth.require(User.self).requireID()
        let otherID = try await target(req, viewerID: viewerID)
        try await Block.query(on: req.db)
            .filter(\.$blocker.$id == viewerID).filter(\.$blocked.$id == otherID).delete()
        return .noContent
    }

    private func target(_ req: Request, viewerID: UUID) async throws -> UUID {
        guard let id = req.parameters.get("userID", as: UUID.self),
              try await User.find(id, on: req.db) != nil
        else { throw Abort(.notFound) }
        guard id != viewerID else { throw Abort(.badRequest, reason: "You can't block yourself.") }
        return id
    }

    // MARK: Reports

    /// Only for things the reporter can see. Keeps a copy of the reported text, so the admins see what
    /// was said even if it's deleted before they look.
    @Sendable
    func report(req: Request) async throws -> HTTPStatus {
        let viewerID = try req.auth.require(User.self).requireID()
        let body = try req.content.decode(ReportRequest.self)
        let reason = body.reason?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (reason?.count ?? 0) <= API.Limits.maxReportReasonLength else {
            throw Abort(.badRequest, reason: "Please keep it under \(API.Limits.maxReportReasonLength) characters.")
        }

        let targetUserID: UUID?, snapshot: String?, momentID: UUID?
        switch body.kind {
        case .moment:
            let (id, ownerID) = try await MomentSocialController.viewableMoment(body.targetID, req: req, viewerID: viewerID)
            momentID = id
            targetUserID = ownerID
            snapshot = try await Self.caption(of: id, on: req.db)
        case .comment:
            guard let onMoment = body.momentID,
                  let comment = try await MomentComment.find(body.targetID, on: req.db),
                  comment.momentID == onMoment
            else { throw Abort(.notFound) }
            _ = try await MomentSocialController.viewableMoment(onMoment, req: req, viewerID: viewerID)
            momentID = onMoment
            targetUserID = comment.$author.id
            snapshot = comment.text
        case .user:
            guard try await User.find(body.targetID, on: req.db) != nil else { throw Abort(.notFound) }
            momentID = nil
            targetUserID = body.targetID
            snapshot = nil
        }
        guard targetUserID != viewerID else { throw Abort(.badRequest, reason: "You can't report yourself.") }

        try await Report(reporterID: viewerID, kind: body.kind, targetID: body.targetID, momentID: momentID,
                         targetUserID: targetUserID, snapshot: snapshot,
                         reason: reason?.isEmpty == false ? reason : nil).create(on: req.db)
        req.logger.notice("New report (\(body.kind.rawValue)); see the admin dashboard.")
        return .created
    }

    private static func caption(of momentID: UUID, on db: any Database) async throws -> String? {
        if let live = try await Moment.find(momentID, on: db) { return live.caption }
        return try await PublicMoment.find(momentID, on: db)?.caption
    }
}
