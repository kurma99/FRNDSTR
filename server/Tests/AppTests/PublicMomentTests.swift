@testable import App
import Fluent
import FrndstrAPI
import Testing
import VaporTesting

private func request(_ app: Application, _ method: HTTPMethod, _ path: String, token: String) async throws
    -> (status: HTTPStatus, body: Data) {
    var result: (HTTPStatus, Data) = (.internalServerError, Data())
    try await app.testing().test(method, path, beforeRequest: { req in
        req.headers.bearerAuthorization = BearerAuthorization(token: token)
    }, afterResponse: { res in
        result = (res.status, Data(buffer: res.body))
    })
    return result
}

private func decoded<T: Decodable>(_ type: T.Type, _ response: (status: HTTPStatus, body: Data)) throws -> T {
    #expect(response.status == .ok, "\(String(decoding: response.body, as: UTF8.self))")
    return try API.makeDecoder().decode(T.self, from: response.body)
}

private func userID(_ app: Application, _ token: String) async throws -> UUID {
    try decoded(UserDTO.self, try await request(app, .GET, API.Path.me, token: token)).id
}

private func befriend(_ app: Application, _ a: String, _ b: String) async throws {
    _ = try await request(app, .POST, API.Path.friend(try await userID(app, b)), token: a)
    _ = try await request(app, .POST, API.Path.friend(try await userID(app, a)), token: b)
}

private func makePublic(_ app: Application, token: String, jpeg: Data, id: UUID = UUID(), caption: String? = "Beach",
                        takenAt: Date) async throws -> (status: HTTPStatus, body: Data) {
    let boundary = "Boundary-\(UUID().uuidString)"
    var body = Data()
    func part(_ name: String, filename: String?, type: String, data: Data) {
        body.append(Data("--\(boundary)\r\n".utf8))
        let file = filename.map { "; filename=\"\($0)\"" } ?? ""
        body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\(file)\r\nContent-Type: \(type)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n".utf8))
    }
    part("image", filename: "image.jpg", type: "image/jpeg", data: jpeg)
    part("thumb", filename: "thumb.jpg", type: "image/jpeg", data: jpeg)
    part("payload", filename: nil, type: "application/json", data: try API.makeEncoder().encode(
        MakePublicRequest(id: id, caption: caption, takenAt: takenAt,
                          location: PostLocation(latitude: 53.55, longitude: 9.99, placeName: "Hamburg"))))
    body.append(Data("--\(boundary)--\r\n".utf8))

    var result: (HTTPStatus, Data) = (.internalServerError, Data())
    try await app.testing().test(.POST, API.Path.publicMoments, beforeRequest: { req in
        req.headers.bearerAuthorization = BearerAuthorization(token: token)
        req.headers.replaceOrAdd(name: .contentType, value: "multipart/form-data; boundary=\(boundary)")
        req.body = ByteBuffer(data: body)
    }, afterResponse: { res in
        result = (res.status, Data(buffer: res.body))
    })
    return result
}

private func feed(_ app: Application, token: String, user: UUID? = nil, before: String? = nil, limit: Int? = nil) async throws
    -> PublicFeedPage {
    var query: [String] = []
    if let user { query.append("user=\(user.uuidString)") }
    if let before { query.append("before=\(before)") }
    if let limit { query.append("limit=\(limit)") }
    return try decoded(PublicFeedPage.self, try await request(app, .GET, "\(API.Path.feed)?\(query.joined(separator: "&"))", token: token))
}

private let day: TimeInterval = 86_400

@Suite(.enabled(if: ffmpegAvailable, "needs ffmpeg to make sample JPEGs"))
struct PublicMomentTests {
    @Test func friendsOnlyAndOnlyAfter24Hours() async throws {
        try await withTestApp { app, dir in
            let anna = try await signUp(app, username: "anna")
            let ben = try await signUp(app, username: "ben")
            let cleo = try await signUp(app, username: "cleo")
            try await befriend(app, anna, ben)
            let jpeg = try await makeSample("p.jpg", in: dir, args: ["-f", "lavfi", "-i", "color=blue:s=64x64", "-frames:v", "1"])

            let old = try decoded(PublicMomentDTO.self, try await makePublic(app, token: anna, jpeg: jpeg, takenAt: .now - 2 * day))
            // Taken an hour ago: still live for its recipients.
            let live = try decoded(PublicMomentDTO.self, try await makePublic(app, token: anna, jpeg: jpeg, takenAt: .now - 3600))
            #expect(old.owner.username == "anna" && old.location?.placeName == "Hamburg" && old.caption == "Beach")

            // Anna sees both right away, newest first; friend Ben only the one that's over; Cleo nothing.
            #expect(try await feed(app, token: anna).items.map(\.id) == [live.id, old.id])
            #expect(try await feed(app, token: ben).items.map(\.id) == [old.id])
            #expect(try await feed(app, token: cleo).items.isEmpty)

            // The photos follow the same rules.
            #expect(try await request(app, .GET, old.imagePath, token: ben).status == .ok)
            #expect(try await request(app, .GET, live.imagePath, token: ben).status == .notFound)
            #expect(try await request(app, .GET, live.thumbnailPath, token: anna).status == .ok)
            #expect(try await request(app, .GET, old.imagePath, token: cleo).status == .notFound)

            // Future dates are clamped to now, so they're not visible early.
            let future = try decoded(PublicMomentDTO.self, try await makePublic(app, token: anna, jpeg: jpeg, takenAt: .now + 365 * day))
            #expect(future.takenAt <= .now)
            #expect(try await feed(app, token: ben).items.map(\.id) == [old.id])

            // Unfriending hides everything again.
            _ = try await request(app, .DELETE, API.Path.friend(try await userID(app, anna)), token: ben)
            #expect(try await feed(app, token: ben).items.isEmpty)
        }
    }

    @Test func makePublicIsIdempotentAndOwnerOnly() async throws {
        try await withTestApp { app, dir in
            let anna = try await signUp(app, username: "anna")
            let ben = try await signUp(app, username: "ben")
            try await befriend(app, anna, ben)
            let jpeg = try await makeSample("p.jpg", in: dir, args: ["-f", "lavfi", "-i", "color=red:s=64x64", "-frames:v", "1"])
            let id = UUID()

            _ = try decoded(PublicMomentDTO.self, try await makePublic(app, token: anna, jpeg: jpeg, id: id, takenAt: .now - 2 * day))
            _ = try decoded(PublicMomentDTO.self, try await makePublic(app, token: anna, jpeg: jpeg, id: id, takenAt: .now - 2 * day))
            #expect(try await PublicMoment.query(on: app.db).count() == 1)
            #expect(try decoded([UUID].self, try await request(app, .GET, API.Path.publicMoments, token: anna)) == [id])
            #expect(try decoded([UUID].self, try await request(app, .GET, API.Path.publicMoments, token: ben)).isEmpty)

            // Someone else's ID clashes; only the owner can make it private.
            #expect(try await makePublic(app, token: ben, jpeg: jpeg, id: id, takenAt: .now).status == .conflict)
            #expect(try await request(app, .DELETE, API.Path.publicMoment(id), token: ben).status == .notFound)
            #expect(try await makePublic(app, token: anna, jpeg: Data("nope".utf8), takenAt: .now).status == .unsupportedMediaType)

            #expect(try await request(app, .DELETE, API.Path.publicMoment(id), token: anna).status == .noContent)
            #expect(!FileManager.default.fileExists(atPath: PublicMoment.directory(for: id, in: app)))
            #expect(try await feed(app, token: ben).items.isEmpty)
            // Already private: still fine, so the phone can retry.
            #expect(try await request(app, .DELETE, API.Path.publicMoment(id), token: anna).status == .noContent)
        }
    }

    @Test func deletingTheMemoryAlsoMakesItPrivate() async throws {
        try await withTestApp { app, dir in
            let anna = try await signUp(app, username: "anna")
            let ben = try await signUp(app, username: "ben")
            try await befriend(app, anna, ben)
            let jpeg = try await makeSample("p.jpg", in: dir, args: ["-f", "lavfi", "-i", "color=green:s=64x64", "-frames:v", "1"])
            let id = UUID()
            _ = try decoded(PublicMomentDTO.self, try await makePublic(app, token: anna, jpeg: jpeg, id: id, takenAt: .now - 2 * day))

            // Not Anna's: Ben's delete leaves it alone.
            #expect(try await request(app, .DELETE, API.Path.memory(id), token: ben).status == .notFound)
            #expect(try await feed(app, token: ben).items.map(\.id) == [id])

            // No backup of it (backup off), but the public copy still goes.
            #expect(try await request(app, .DELETE, API.Path.memory(id), token: anna).status == .noContent)
            #expect(try await feed(app, token: ben).items.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: PublicMoment.directory(for: id, in: app)))
            #expect(try await request(app, .DELETE, API.Path.memory(id), token: anna).status == .notFound)
        }
    }

    @Test func paginatesNewestFirstAndFiltersByUser() async throws {
        try await withTestApp { app, dir in
            let anna = try await signUp(app, username: "anna")
            let ben = try await signUp(app, username: "ben")
            let cleo = try await signUp(app, username: "cleo")
            try await befriend(app, anna, ben)
            try await befriend(app, anna, cleo)
            let jpeg = try await makeSample("p.jpg", in: dir, args: ["-f", "lavfi", "-i", "color=green:s=64x64", "-frames:v", "1"])

            // Ben and Cleo take turns, one a day; two of Ben's at exactly the same time.
            let same = Date(timeIntervalSince1970: (Date.now - 20 * day).timeIntervalSince1970.rounded(.down))
            var expected: [UUID] = []
            for index in 0..<7 {
                let token = index.isMultiple(of: 2) ? ben : cleo
                expected.append(try decoded(PublicMomentDTO.self, try await makePublic(
                    app, token: token, jpeg: jpeg, takenAt: .now - Double(index + 2) * day)).id)
            }
            let tied = [try decoded(PublicMomentDTO.self, try await makePublic(app, token: ben, jpeg: jpeg, takenAt: same)).id,
                        try decoded(PublicMomentDTO.self, try await makePublic(app, token: ben, jpeg: jpeg, takenAt: same)).id]
            expected += tied.sorted { $0.uuidString > $1.uuidString }

            var seen: [UUID] = []
            var cursor: String?
            repeat {
                let page = try await feed(app, token: anna, before: cursor, limit: 3)
                seen += page.items.map(\.id)
                cursor = page.nextCursor
            } while cursor != nil
            #expect(seen.count == expected.count)
            #expect(Array(seen.prefix(7)) == Array(expected.prefix(7)))
            #expect(Set(seen) == Set(expected))
            // Same time: still each one once, in a stable order.
            #expect(Array(seen.suffix(2)) == Array(expected.suffix(2)))

            let benID = try await userID(app, ben)
            let onlyBen = try await feed(app, token: anna, user: benID)
            #expect(onlyBen.items.count == 6 && onlyBen.items.allSatisfy { $0.owner.id == benID })
            // Cleo isn't Ben's friend: filtering to Ben shows her nothing.
            #expect(try await feed(app, token: cleo, user: benID).items.isEmpty)
            #expect(try await request(app, .GET, "\(API.Path.feed)?before=nope", token: anna).status == .badRequest)
        }
    }

    @Test func highlightsBecomePublicMoments() async throws {
        try await withTestApp { app, dir in
            let annaToken = try await signUp(app, username: "anna")
            let ben = try await signUp(app, username: "ben")
            let anna = try #require(try await User.query(on: app.db).filter(\.$username == "anna").first())
            let annaID = try anna.requireID()
            let jpeg = try await makeSample("h.jpg", in: dir, args: ["-f", "lavfi", "-i", "color=blue:s=64x64", "-frames:v", "1"])
            let media = app.appConfig.mediaDirectory

            // A database from before M10b: the highlight tables exist again, with two highlights
            // sharing one moment, and a moment that's also in Anna's Memories backup (with a place).
            try await CreateHighlights().prepare(on: app.db)
            let summer = LegacyHighlight(ownerID: annaID, title: "Summer")
            let best = LegacyHighlight(ownerID: annaID, title: "Best of")
            try await summer.create(on: app.db)
            try await best.create(on: app.db)
            let shared = UUID(), other = UUID()
            let takenAt = Date(timeIntervalSince1970: (Date.now - 10 * day).timeIntervalSince1970.rounded(.down))
            let backup = MemoryDTO(id: shared, takenAt: takenAt, caption: "Am Meer", recipientNames: [], layout: nil,
                                   location: PostLocation(latitude: 54.3, longitude: 10.1, placeName: "Kiel"))
            try await MemoryBackup(backup, ownerID: annaID).create(on: app.db)
            for (highlight, source, caption) in [(summer, shared, "Am Meer"), (best, shared, "Am Meer"), (best, other, nil as String?)] {
                let itemID = UUID()
                try FileManager.default.createDirectory(atPath: "\(media)/highlights/\(itemID)", withIntermediateDirectories: true)
                try jpeg.write(to: URL(fileURLWithPath: "\(media)/highlights/\(itemID)/image.jpg"))
                try jpeg.write(to: URL(fileURLWithPath: "\(media)/highlights/\(itemID)/thumb.jpg"))
                try await LegacyHighlightItem(id: itemID, highlightID: try highlight.requireID(), sourceID: source,
                                              caption: caption, takenAt: source == shared ? takenAt : takenAt - day)
                    .create(on: app.db)
            }

            try await MoveHighlightsToPublicMoments(mediaDirectory: media).prepare(on: app.db)

            let moments = try await PublicMoment.query(on: app.db).sort(\.$takenAt, .descending).all()
            #expect(moments.compactMap(\.id) == [shared, other])
            #expect(moments.first?.caption == "Am Meer" && moments.first?.placeName == "Kiel")
            #expect(moments.allSatisfy { $0.$owner.id == annaID })
            for id in [shared, other] {
                #expect(FileManager.default.fileExists(atPath: "\(PublicMoment.directory(for: id, in: app))/image.jpg"))
                #expect(FileManager.default.fileExists(atPath: "\(PublicMoment.directory(for: id, in: app))/thumb.jpg"))
            }
            #expect(!FileManager.default.fileExists(atPath: "\(media)/highlights"))
            // The highlight tables are gone.
            await #expect(throws: (any Error).self) { try await LegacyHighlight.query(on: app.db).count() }

            // Anna's friends see them in the feed like any public moment.
            try await befriend(app, annaToken, ben)
            let page = try await feed(app, token: ben)
            #expect(page.items.map(\.id) == [shared, other])
            #expect(try await request(app, .GET, page.items[0].imagePath, token: ben).status == .ok)
        }
    }
}
