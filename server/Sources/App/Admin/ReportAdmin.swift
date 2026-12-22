import Fluent
import FrndstrAPI
import Vapor

/// The dashboard's Reports section (M11.2): what people flagged, and the admin's ways to act on it.
enum ReportAdmin {
    struct Row: Encodable {
        var id: String
        var kind: String
        var reporter: String
        /// Whose moment, comment or account it is.
        var about: String
        var snapshot: String?
        var reason: String?
        var created: String
        /// The reported comment, or the moment, is still there to be removed.
        var canRemove: Bool
        var removeLabel: String
    }

    static func rows(on db: any Database) async throws -> [Row] {
        let reports = try await Report.query(on: db).with(\.$reporter).sort(\.$createdAt, .descending).all()
        let userIDs = Set(reports.compactMap(\.targetUserID))
        let names = Dictionary(uniqueKeysWithValues: try await User.query(on: db).filter(\.$id ~~ Array(userIDs)).all()
            .map { (try $0.requireID(), "\($0.displayName) (@\($0.username))") })
        let format = Date.FormatStyle(date: .abbreviated, time: .shortened)

        var rows: [Row] = []
        for report in reports {
            let kind = ReportRequest.Kind(rawValue: report.kind)
            var canRemove = false
            switch kind {
            case .comment: canRemove = try await MomentComment.find(report.targetID, on: db) != nil
            case .moment: canRemove = try await exists(moment: report.targetID, on: db)
            case .user, nil: break
            }
            rows.append(Row(
                id: try report.requireID().uuidString,
                kind: report.kind,
                reporter: "\(report.reporter.displayName) (@\(report.reporter.username))",
                about: report.targetUserID.flatMap { names[$0] } ?? "a deleted account",
                snapshot: report.snapshot, reason: report.reason,
                created: report.createdAt?.formatted(format) ?? "–",
                canRemove: canRemove,
                removeLabel: kind == .comment ? "Delete comment" : "Remove moment"))
        }
        return rows
    }

    /// Deletes the reported comment, or the reported moment (live and public copy), then the report.
    static func remove(_ report: Report, app: Application) async throws {
        let db = app.db
        switch ReportRequest.Kind(rawValue: report.kind) {
        case .comment:
            try await MomentComment.find(report.targetID, on: db)?.delete(on: db)
        case .moment:
            let id = report.targetID
            if let live = try await Moment.find(id, on: db) {
                try await MomentRecipient.query(on: db).filter(\.$moment.$id == id).delete()
                try await live.delete(on: db)
                try? FileManager.default.removeItem(atPath: Moment.directory(for: id, in: app))
            }
            if let published = try await PublicMoment.find(id, on: db) {
                try await published.delete(on: db)
                try? FileManager.default.removeItem(atPath: PublicMoment.directory(for: id, in: app))
            }
        case .user, nil:
            break
        }
        // Every report about the same thing is dealt with.
        try await Report.query(on: db).filter(\.$targetID == report.targetID).delete()
    }

    private static func exists(moment id: UUID, on db: any Database) async throws -> Bool {
        if let live = try await Moment.find(id, on: db), live.expiresAt > .now { return true }
        return try await PublicMoment.find(id, on: db) != nil
    }
}
