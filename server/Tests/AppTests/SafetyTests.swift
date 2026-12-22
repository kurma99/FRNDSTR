@testable import App
import Fluent
import FrndstrAPI
import Testing
import VaporTesting

private func call(_ app: Application, _ method: HTTPMethod, _ path: String, token: String,
                  json: (some Encodable)? = Optional<String>.none) async throws -> (status: HTTPStatus, body: Data) {
    var result: (HTTPStatus, Data) = (.internalServerError, Data())
    try await app.testing().test(method, path, beforeRequest: { req in
        req.headers.bearerAuthorization = BearerAuthorization(token: token)
        if let json { try req.content.encode(json, using: API.makeEncoder()) }
    }, afterResponse: { res in
        result = (res.status, Data(buffer: res.body))
    })
    return result
}

private func decoded<T: Decodable>(_ type: T.Type, _ response: (status: HTTPStatus, body: Data)) throws -> T {
    #expect(response.status == .ok, "\(String(decoding: response.body, as: UTF8.self))")
    return try API.makeDecoder().decode(T.self, from: response.body)
}

private func id(_ app: Application, _ token: String) async throws -> UUID {
    try decoded(UserDTO.self, try await call(app, .GET, API.Path.me, token: token)).id
}

private func befriend(_ app: Application, _ a: String, _ b: String) async throws {
    _ = try await call(app, .POST, API.Path.friend(try await id(app, b)), token: a)
    _ = try await call(app, .POST, API.Path.friend(try await id(app, a)), token: b)
}

/// A live moment from `sender` to `recipients`, created yesterday unless `today` (so it isn't locked).
private func liveMoment(_ app: Application, from sender: UUID, to recipients: [UUID], today: Bool = false) async throws -> UUID {
    let momentID = UUID()
    let moment = Moment(id: momentID, senderID: sender, caption: nil, expiresAt: .now.addingTimeInterval(3600))
    try await moment.create(on: app.db)
    if !today {
        moment.createdAt = .now.addingTimeInterval(-30 * 3600)
        try await moment.save(on: app.db)
    }
    for recipient in recipients {
        try await MomentRecipient(momentID: momentID, userID: recipient).create(on: app.db)
    }
    return momentID
}
@Suite struct SafetyTests {
    @Test func blockingUnfriendsAndHidesThemBothWays() async throws {
        try await withTestApp { app, _ in
            let anna = try await signUp(app, username: "anna")
            let ben = try await signUp(app, username: "ben")
            let cleo = try await signUp(app, username: "cleo")
            try await befriend(app, anna, ben)
            try await befriend(app, anna, cleo)
            try await befriend(app, cleo, ben)
            let annaID = try await id(app, anna), benID = try await id(app, ben), cleoID = try await id(app, cleo)
            let bensMoment = try await liveMoment(app, from: benID, to: [annaID])
            // Ben and Anna both talk on Cleo's moment.
            let cleosMoment = try await liveMoment(app, from: cleoID, to: [annaID, benID])
            _ = try await call(app, .POST, API.Path.momentComments(cleosMoment), token: ben, json: CreateCommentRequest(text: "Ugh"))
            _ = try await call(app, .PUT, API.Path.momentReaction(cleosMoment), token: ben, json: ReactionRequest(emoji: "😂"))
            _ = try await call(app, .POST, API.Path.momentComments(cleosMoment), token: anna, json: CreateCommentRequest(text: "Hi"))

            #expect(try await call(app, .POST, API.Path.block(benID), token: anna).status == .noContent)
            #expect(try decoded([UserDTO].self, try await call(app, .GET, API.Path.blocks, token: anna)).map(\.id) == [benID])

            // No longer friends, his moment is out of her inbox, and neither can ask again.
            let annasFriends = try decoded(FriendsOverview.self, try await call(app, .GET, API.Path.friends, token: anna))
            #expect(annasFriends.friends.map(\.id) == [cleoID])
            let annasFeed = try decoded(MomentsFeed.self, try await call(app, .GET, API.Path.moments, token: anna))
            #expect(!annasFeed.received.contains { $0.id == bensMoment })
            #expect(try await call(app, .POST, API.Path.friend(annaID), token: ben).status == .forbidden)
            #expect(try await call(app, .POST, API.Path.friend(benID), token: anna).status == .forbidden)
            #expect(try decoded([UserDTO].self, try await call(app, .GET, API.Path.users, token: ben)).allSatisfy { $0.id != annaID })

            // On Cleo's moment each sees only their own side; Cleo still sees both.
            let annaSees = try decoded([CommentDTO].self, try await call(app, .GET, API.Path.momentComments(cleosMoment), token: anna))
            #expect(annaSees.map(\.text) == ["Hi"])
            let benSees = try decoded([CommentDTO].self, try await call(app, .GET, API.Path.momentComments(cleosMoment), token: ben))
            #expect(benSees.map(\.text) == ["Ugh"])
            #expect(try decoded([ReactionDTO].self, try await call(app, .GET, API.Path.momentReactions(cleosMoment), token: anna)).isEmpty)
            #expect(try decoded(MomentSocial.self, try await call(app, .GET, API.Path.momentSocial(cleosMoment), token: anna))
                == MomentSocial(reactions: [], myReaction: nil, commentCount: 1))
            let cleoSees = try decoded([CommentDTO].self, try await call(app, .GET, API.Path.momentComments(cleosMoment), token: cleo))
            #expect(cleoSees.count == 2)

            // His new comment doesn't notify her.
            let since = String(Date().timeIntervalSince1970 - 1)
            _ = try await call(app, .POST, API.Path.momentComments(cleosMoment), token: ben, json: CreateCommentRequest(text: "Again"))
            let inbox = try decoded(InboxPage.self, try await call(app, .GET, "\(API.Path.inbox)?since=\(since)", token: anna))
            #expect(inbox.events.allSatisfy { $0.actor?.id != benID })

            // Unblocking lets them find each other again.
            #expect(try await call(app, .DELETE, API.Path.block(benID), token: anna).status == .noContent)
            #expect(try decoded([UserDTO].self, try await call(app, .GET, API.Path.blocks, token: anna)).isEmpty)
            #expect(try await call(app, .POST, API.Path.friend(annaID), token: ben).status == .ok)
        }
    }

    @Test func reportsReachTheDashboardAndTheAdminCanRemoveTheComment() async throws {
        try await withTestApp { app, _ in
            let anna = try await signUp(app, username: "anna")
            let ben = try await signUp(app, username: "ben")
            let cleo = try await signUp(app, username: "cleo")
            try await befriend(app, anna, ben)
            let annaID = try await id(app, anna), benID = try await id(app, ben)
            let moment = try await liveMoment(app, from: annaID, to: [benID])
            let comment = try decoded(CommentDTO.self, try await call(app, .POST, API.Path.momentComments(moment), token: ben,
                                                                      json: CreateCommentRequest(text: "Something nasty")))

            #expect(try await call(app, .POST, API.Path.reports, token: anna,
                                   json: ReportRequest(kind: .comment, targetID: comment.id, momentID: moment, reason: "Rude")).status == .created)
            #expect(try await call(app, .POST, API.Path.reports, token: anna, json: ReportRequest(kind: .user, targetID: benID)).status == .created)
            // Not for things you can't see, and not yourself.
            #expect(try await call(app, .POST, API.Path.reports, token: cleo, json: ReportRequest(kind: .moment, targetID: moment)).status == .notFound)
            #expect(try await call(app, .POST, API.Path.reports, token: anna, json: ReportRequest(kind: .moment, targetID: moment)).status == .badRequest)

            let rows = try await ReportAdmin.rows(on: app.db)
            #expect(rows.count == 2)
            let commentRow = try #require(rows.first { $0.kind == "comment" })
            #expect(commentRow.snapshot == "Something nasty" && commentRow.reason == "Rude" && commentRow.canRemove)
            #expect(commentRow.about.contains("@ben") && commentRow.reporter.contains("@anna"))

            let report = try #require(try await Report.find(UUID(uuidString: commentRow.id), on: app.db))
            try await ReportAdmin.remove(report, app: app)
            #expect(try await MomentComment.find(comment.id, on: app.db) == nil)
            #expect(try await ReportAdmin.rows(on: app.db).map(\.kind) == ["user"])
        }
    }
}
