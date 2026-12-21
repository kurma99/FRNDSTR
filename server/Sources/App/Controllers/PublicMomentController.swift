import Fluent
import FluentSQL
import FrndstrAPI
import Vapor

/// Public moments: the moments people choose to keep, shown to their friends in the Friends feed.
/// Friends only, and each one only once its 24 hours are over, so it never spoils a live moment.
struct PublicMomentController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let auth = routes.grouped(TokenAuthenticator(), User.guardMiddleware())
        auth.get("feed", use: feed)

        let moments = auth.grouped("public-moments")
        moments.get(use: ownIDs)
        moments.on(.POST, body: .collect(maxSize: ByteCount(value: API.PublicMoments.maxPhotoBytes
                                                                 + API.PublicMoments.maxThumbnailBytes + 64 * 1024)),
                   use: makePublic)
        moments.delete(":momentID", use: makePrivate)

        // Photos are loaded like other media, so the query token is allowed.
        routes.grouped("public-moments").grouped(TokenAuthenticator(allowQueryToken: true), User.guardMiddleware())
            .get(":momentID", ":variant", use: photo)
    }

    /// Multipart body: `image` (composite) and `thumb` JPEGs plus a JSON `payload` (`MakePublicRequest`).
    struct Upload: Content {
        var image: File
        var thumb: File
        var payload: String
    }

    /// Newest first (by when they were taken): your own right away, your friends' once their 24 hours are over.
    /// `?user=<id>` limits it to one person (nothing for people who aren't friends). The cursor (`before`)
    /// is the ID of the last moment of the previous page, compared inside SQL like the post feed does.
    @Sendable
    func feed(req: Request) async throws -> PublicFeedPage {
        let viewerID = try req.auth.require(User.self).requireID()
        let limit = min(max(req.query[Int.self, at: "limit"] ?? API.PublicMoments.pageSize, 1), 30)
        let friendIDs = Array(try await MomentController.friendIDs(of: viewerID, on: req.db))
        let visibleBefore = Date.now.addingTimeInterval(-API.Moments.lifetime)

        var query = PublicMoment.query(on: req.db)
            .with(\.$owner)
            .group(.or) { visible in
                visible.filter(\.$owner.$id == viewerID)
                if !friendIDs.isEmpty {
                    visible.group(.and) { $0.filter(\.$owner.$id ~~ friendIDs).filter(\.$takenAt <= visibleBefore) }
                }
            }
            .sort(\.$takenAt, .descending)
            .sort(\.$id, .descending)
            .limit(limit + 1)

        if let user = req.query[UUID.self, at: "user"] {
            query = query.filter(\.$owner.$id == user)
        }
        if let cursor = req.query[String.self, at: "before"] {
            guard let lastID = UUID(uuidString: cursor) else { throw Abort(.badRequest, reason: "Invalid cursor.") }
            // Same order as the sort: older, or same time and smaller ID. A deleted cursor moment ends the feed.
            let lastDate: SQLQueryString = "(SELECT \(ident: "taken_at") FROM \(ident: PublicMoment.schema) WHERE \(ident: "id") = \(bind: lastID))"
            let takenAt: SQLQueryString = "\(ident: PublicMoment.schema).\(ident: "taken_at")"
            let id: SQLQueryString = "\(ident: PublicMoment.schema).\(ident: "id")"
            query = query.filter(.sql(embed: "(\(takenAt) < \(lastDate) OR (\(takenAt) = \(lastDate) AND \(id) < \(bind: lastID)))"))
        }

        let rows = try await query.all()
        let page = Array(rows.prefix(limit))
        let social = try await MomentSocialStore.summaries(for: page.compactMap(\.id), viewerID: viewerID, on: req.db)
        return PublicFeedPage(items: try page.map { row in
                                  var dto = try row.toDTO()
                                  dto.social = social[dto.id]
                                  return dto
                              },
                              nextCursor: rows.count > limit ? page.last?.id?.uuidString : nil)
    }

    /// Archive IDs of the caller's public moments, so Journal knows which ones are public.
    @Sendable
    func ownIDs(req: Request) async throws -> Response {
        let ownerID = try req.auth.require(User.self).requireID()
        let ids = try await PublicMoment.query(on: req.db).filter(\.$owner.$id == ownerID).all().compactMap(\.id)
        let response = Response(status: .ok)
        try response.content.encode(ids, as: .json)
        return response
    }

    /// Makes one of the caller's archived moments public. Doing it again is a no-op, so the phone can retry.
    @Sendable
    func makePublic(req: Request) async throws -> PublicMomentDTO {
        let user = try req.auth.require(User.self)
        let ownerID = try user.requireID()
        let upload = try req.content.decode(Upload.self)
        let body = try API.makeDecoder().decode(MakePublicRequest.self, from: Data(upload.payload.utf8))

        if let existing = try await PublicMoment.query(on: req.db).filter(\.$id == body.id).with(\.$owner).first() {
            guard existing.$owner.id == ownerID else { throw Abort(.conflict) }
            return try existing.toDTO()
        }
        let caption = body.caption?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (caption?.count ?? 0) <= API.Moments.maxCaptionLength else {
            throw Abort(.badRequest, reason: "Caption is too long.")
        }
        if let location = body.location, !location.isValid {
            throw Abort(.badRequest, reason: "Invalid location.")
        }
        let files = [("image", upload.image, API.PublicMoments.maxPhotoBytes),
                     ("thumb", upload.thumb, API.PublicMoments.maxThumbnailBytes)]
        for (_, file, limit) in files {
            guard file.data.readableBytes <= limit,
                  file.data.getBytes(at: file.data.readerIndex, length: 2) == [0xFF, 0xD8]
            else { throw Abort(.unsupportedMediaType, reason: "Public moments must be JPEG photos.") }
        }

        // Written to a folder of its own first, so two uploads of the same moment at once can't clash.
        let directory = PublicMoment.directory(for: body.id, in: req.application)
        let staging = "\(directory).upload-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: staging) }
        for (name, file, _) in files {
            try await req.fileio.writeFile(file.data, at: "\(staging)/\(name).jpg")
        }
        let row = PublicMoment(id: body.id, ownerID: ownerID, caption: (caption?.isEmpty ?? true) ? nil : caption,
                               // A future date would show up early for nobody and late for everyone; clamp it.
                               takenAt: min(body.takenAt, .now), location: body.location)
        do {
            try await row.create(on: req.db)
        } catch {
            // The other upload won the race: same moment, already public.
            if let existing = try await PublicMoment.query(on: req.db).filter(\.$id == body.id).with(\.$owner).first(),
               existing.$owner.id == ownerID {
                return try existing.toDTO()
            }
            throw error
        }
        do {
            try? FileManager.default.removeItem(atPath: directory)
            try FileManager.default.moveItem(atPath: staging, toPath: directory)
        } catch {
            try? await row.delete(on: req.db)
            throw error
        }
        row.$owner.value = user
        return try row.toDTO()
    }

    /// Makes it private again: the server copy is deleted (the phone keeps its own). Already private is fine too.
    @Sendable
    func makePrivate(req: Request) async throws -> HTTPStatus {
        let ownerID = try req.auth.require(User.self).requireID()
        guard let id = req.parameters.get("momentID", as: UUID.self) else { throw Abort(.badRequest) }
        guard let row = try await PublicMoment.find(id, on: req.db) else { return .noContent }
        guard row.$owner.id == ownerID else { throw Abort(.notFound) }
        try await row.delete(on: req.db)
        try? FileManager.default.removeItem(atPath: PublicMoment.directory(for: id, in: req.application))
        // Its reactions and comments go too, unless it's still live.
        try await MomentSocialStore.purge([id], on: req.db)
        return .noContent
    }

    /// Serves `image` or `thumb` to the owner, and to friends once the moment's 24 hours are over.
    @Sendable
    func photo(req: Request) async throws -> Response {
        let viewerID = try req.auth.require(User.self).requireID()
        guard let id = req.parameters.get("momentID", as: UUID.self),
              let variant = req.parameters.get("variant"), API.PublicMoments.variants.contains(variant),
              let row = try await PublicMoment.find(id, on: req.db),
              try await Self.canView(row, viewerID: viewerID, on: req.db)
        else { throw Abort(.notFound) }

        let response = try await req.fileio.asyncStreamFile(
            at: "\(PublicMoment.directory(for: id, in: req.application))/\(variant).jpg")
        // Files never change for an ID; private so shared caches don't keep them.
        response.headers.replaceOrAdd(name: .cacheControl, value: "private, max-age=604800")
        return response
    }

    static func canView(_ moment: PublicMoment, viewerID: UUID, on db: any Database) async throws -> Bool {
        if moment.$owner.id == viewerID { return true }
        guard API.PublicMoments.visibleToFriendsFrom(takenAt: moment.takenAt) <= .now else { return false }
        return try await MomentController.friendIDs(of: viewerID, on: db).contains(moment.$owner.id)
    }
}
