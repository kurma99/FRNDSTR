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

private let day: TimeInterval = 86_400

@Suite struct MomentSocialTests {
    @Test func everyoneWhoSeesALiveMomentSharesOneConversation() async throws {
        try await withTestApp { app, _ in
            let anna = try await signUp(app, username: "anna")
            let ben = try await signUp(app, username: "ben")
            let cleo = try await signUp(app, username: "cleo")
            let dani = try await signUp(app, username: "dani")
            try await befriend(app, anna, ben)
            try await befriend(app, anna, cleo)
            let annaID = try await id(app, anna), benID = try await id(app, ben), cleoID = try await id(app, cleo)
            let moment = try await liveMoment(app, from: annaID, to: [benID, cleoID])

            // Ben reacts, Cleo comments, Anna (the owner) replies.
            let afterBen = try decoded(MomentSocial.self,
                                       try await call(app, .PUT, API.Path.momentReaction(moment), token: ben, json: ReactionRequest(emoji: "🔥")))
            #expect(afterBen.reactions == [ReactionCount(emoji: "🔥", count: 1)] && afterBen.myReaction == "🔥")
            _ = try decoded(CommentDTO.self, try await call(app, .POST, API.Path.momentComments(moment), token: cleo,
                                                            json: CreateCommentRequest(text: "Nice view!")))
            _ = try decoded(CommentDTO.self, try await call(app, .POST, API.Path.momentComments(moment), token: anna,
                                                            json: CreateCommentRequest(text: "Thanks!")))

            // Everyone who can see it sees the whole thread and the counts, in their moments feed too.
            let thread = try decoded([CommentDTO].self, try await call(app, .GET, API.Path.momentComments(moment), token: ben))
            #expect(thread.map(\.text) == ["Nice view!", "Thanks!"] && thread.allSatisfy { $0.postID == moment })
            let bensFeed = try decoded(MomentsFeed.self, try await call(app, .GET, API.Path.moments, token: ben))
            #expect(bensFeed.received.first?.social == MomentSocial(reactions: [ReactionCount(emoji: "🔥", count: 1)],
                                                                    myReaction: "🔥", commentCount: 2))
            let annasFeed = try decoded(MomentsFeed.self, try await call(app, .GET, API.Path.moments, token: anna))
            #expect(annasFeed.sent.first?.social?.commentCount == 2 && annasFeed.sent.first?.social?.myReaction == nil)

            // Dani isn't in it at all.
            #expect(try await call(app, .GET, API.Path.momentComments(moment), token: dani).status == .notFound)
            #expect(try await call(app, .PUT, API.Path.momentReaction(moment), token: dani, json: ReactionRequest(emoji: "🔥")).status == .notFound)
            // Only palette emoji.
            #expect(try await call(app, .PUT, API.Path.momentReaction(moment), token: ben, json: ReactionRequest(emoji: "abc")).status == .badRequest)

            // Notifications: Anna about Ben's reaction and Cleo's comment; Cleo about Anna's reply, as moment events.
            // (Friend requests from the setup are events too; only look at the moment ones.)
            let annasEvents = try await Event.query(on: app.db).filter(\.$user.$id == annaID).filter(\.$aboutMoment == true).all()
            #expect(Set(annasEvents.map(\.typeRaw)) == ["reaction", "comment"])
            let cleosEvents = try await Event.query(on: app.db).filter(\.$user.$id == cleoID).filter(\.$aboutMoment == true).all()
            #expect(cleosEvents.map(\.text) == ["Thanks!"])
            // Through the inbox they arrive with `aboutMoment`, as plain comment/reaction types.
            let inbox = try await app.db.query(Event.self).filter(\.$user.$id == annaID).with(\.$actor).all()
            #expect(try inbox.compactMap { try $0.toDTO() }.filter { $0.aboutMoment == true }.map(\.type).sorted { $0.rawValue < $1.rawValue } == [.comment, .reaction])

            // Deleting: your own comment, or any as the owner; not someone else's.
            let cleosComment = thread[0], annasComment = thread[1]
            #expect(try await call(app, .DELETE, API.Path.momentComment(moment, annasComment.id), token: ben).status == .forbidden)
            #expect(try await call(app, .DELETE, API.Path.momentComment(moment, cleosComment.id), token: anna).status == .noContent)
            #expect(try await call(app, .DELETE, API.Path.momentComment(moment, annasComment.id), token: anna).status == .noContent)

            // Removing a reaction.
            let removed = try decoded(MomentSocial.self, try await call(app, .DELETE, API.Path.momentReaction(moment), token: ben))
            #expect(removed.reactions.isEmpty && removed.myReaction == nil)
        }
    }

    @Test func lockedUntilYouPostToday() async throws {
        try await withTestApp { app, _ in
            let anna = try await signUp(app, username: "anna")
            let ben = try await signUp(app, username: "ben")
            try await befriend(app, anna, ben)
            let moment = try await liveMoment(app, from: try await id(app, anna), to: [try await id(app, ben)], today: true)

            #expect(try await call(app, .GET, API.Path.momentComments(moment), token: ben).status == .forbidden)
            let feed = try decoded(MomentsFeed.self, try await call(app, .GET, API.Path.moments, token: ben))
            #expect(feed.received.first?.isLocked == true && feed.received.first?.social == nil)

            // Ben shares his own moment today: unlocked.
            _ = try await liveMoment(app, from: try await id(app, ben), to: [], today: true)
            #expect(try await call(app, .GET, API.Path.momentComments(moment), token: ben).status == .ok)
        }
    }

    @Test func theyComeAlongWhenPublicAndGoWithIt() async throws {
        try await withTestApp { app, _ in
            let anna = try await signUp(app, username: "anna")
            let ben = try await signUp(app, username: "ben")
            let cleo = try await signUp(app, username: "cleo")
            try await befriend(app, anna, ben)
            try await befriend(app, anna, cleo)
            let annaID = try await id(app, anna)
            // Sent to Ben only; taken two days ago, so as a public moment friends see it right away.
            let moment = try await liveMoment(app, from: annaID, to: [try await id(app, ben)])
            _ = try await call(app, .POST, API.Path.momentComments(moment), token: ben, json: CreateCommentRequest(text: "Wow"))
            try await PublicMoment(id: moment, ownerID: annaID, caption: nil, takenAt: .now - 2 * day, location: nil).create(on: app.db)

            // The moment expires; the janitor keeps its conversation because it's public.
            let live = try #require(try await Moment.find(moment, on: app.db))
            live.expiresAt = .now.addingTimeInterval(-1)
            try await live.save(on: app.db)
            try await MomentJanitor.purge(on: app)

            // Cleo never got the live moment but sees it public, with Ben's comment, and can join in.
            let page = try decoded(PublicFeedPage.self, try await call(app, .GET, API.Path.feed, token: cleo))
            #expect(page.items.first?.social?.commentCount == 1)
            #expect(try decoded([CommentDTO].self, try await call(app, .GET, API.Path.momentComments(moment), token: cleo)).map(\.text) == ["Wow"])
            #expect(try await call(app, .PUT, API.Path.momentReaction(moment), token: cleo, json: ReactionRequest(emoji: "❤️")).status == .ok)

            // Made private: hidden, but kept, and back when it's public again.
            #expect(try await call(app, .DELETE, API.Path.publicMoment(moment), token: anna).status == .noContent)
            #expect(try await call(app, .GET, API.Path.momentComments(moment), token: cleo).status == .notFound)
            #expect(try await MomentComment.query(on: app.db).count() == 1)
            try await PublicMoment(id: moment, ownerID: annaID, caption: nil, takenAt: .now - 2 * day, location: nil).create(on: app.db)
            let again = try decoded(PublicFeedPage.self, try await call(app, .GET, API.Path.feed, token: cleo))
            #expect(again.items.first?.social == MomentSocial(reactions: [ReactionCount(emoji: "❤️", count: 1)],
                                                              myReaction: "❤️", commentCount: 1))

            // Anna deletes the memory: now it's gone for good.
            #expect(try await call(app, .DELETE, API.Path.memory(moment), token: anna).status == .noContent)
            #expect(try await MomentComment.query(on: app.db).count() == 0)
            #expect(try await MomentReaction.query(on: app.db).count() == 0)
        }
    }

    /// Made public long after it expired (from Journal), a moment still has its conversation.
    @Test func aConversationWaitsForTheMomentToGoPublicLater() async throws {
        try await withTestApp { app, _ in
            let anna = try await signUp(app, username: "anna")
            let ben = try await signUp(app, username: "ben")
            try await befriend(app, anna, ben)
            let annaID = try await id(app, anna)
            let moment = try await liveMoment(app, from: annaID, to: [try await id(app, ben)])
            _ = try await call(app, .POST, API.Path.momentComments(moment), token: ben, json: CreateCommentRequest(text: "Hi"))
            _ = try await call(app, .PUT, API.Path.momentReaction(moment), token: ben, json: ReactionRequest(emoji: "🔥"))

            // It expires privately: nobody can see the conversation, not even Ben who wrote in it.
            let live = try #require(try await Moment.find(moment, on: app.db))
            live.expiresAt = .now.addingTimeInterval(-1)
            try await live.save(on: app.db)
            try await MomentJanitor.purge(on: app)
            #expect(try await call(app, .GET, API.Path.momentComments(moment), token: ben).status == .notFound)
            #expect(try await MomentComment.query(on: app.db).count() == 1)

            // Anna still sees her own moment's conversation (Journal), and its summary.
            #expect(try decoded([CommentDTO].self, try await call(app, .GET, API.Path.momentComments(moment), token: anna)).map(\.text) == ["Hi"])
            #expect(try decoded(MomentSocial.self, try await call(app, .GET, API.Path.momentSocial(moment), token: anna))
                    == MomentSocial(reactions: [ReactionCount(emoji: "🔥", count: 1)], commentCount: 1))
            #expect(try await call(app, .GET, API.Path.momentSocial(moment), token: ben).status == .notFound)

            // Weeks later Anna makes it public: the conversation is back for her friends.
            try await PublicMoment(id: moment, ownerID: annaID, caption: nil, takenAt: .now - 20 * day, location: nil).create(on: app.db)
            #expect(try decoded([CommentDTO].self, try await call(app, .GET, API.Path.momentComments(moment), token: ben)).map(\.text) == ["Hi"])
            let page = try decoded(PublicFeedPage.self, try await call(app, .GET, API.Path.feed, token: ben))
            #expect(page.items.first?.social?.reactions == [ReactionCount(emoji: "🔥", count: 1)])
        }
    }

    /// Deleting the owner's account takes the conversations on their moments with it.
    @Test func ownerAccountDeletionRemovesTheirConversations() async throws {
        try await withTestApp { app, _ in
            let anna = try await signUp(app, username: "anna")
            let ben = try await signUp(app, username: "ben")
            try await befriend(app, anna, ben)
            let annaID = try await id(app, anna)
            let moment = try await liveMoment(app, from: annaID, to: [try await id(app, ben)])
            _ = try await call(app, .POST, API.Path.momentComments(moment), token: ben, json: CreateCommentRequest(text: "Hi"))

            try await User.find(annaID, on: app.db)?.delete(on: app.db)
            #expect(try await MomentComment.query(on: app.db).count() == 0)
        }
    }
}
