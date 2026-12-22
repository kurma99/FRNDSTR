@testable import App
import Fluent
import FrndstrAPI
import Testing
import VaporTesting

private func call(_ app: Application, _ method: HTTPMethod, _ path: String, token: String,
                  json: (some Encodable)? = Optional<String>.none) async throws -> HTTPStatus {
    var status = HTTPStatus.internalServerError
    try await app.testing().test(method, path, beforeRequest: { req in
        req.headers.bearerAuthorization = BearerAuthorization(token: token)
        if let json { try req.content.encode(json, using: API.makeEncoder()) }
    }, afterResponse: { res in
        status = res.status
    })
    return status
}

@Suite struct AccountDeletionTests {
    @Test func deletingYourAccountNeedsYourPasswordAndRemovesEverything() async throws {
        try await withTestApp { app, _ in
            let anna = try await signUp(app, username: "anna")   // first account: admin
            let ben = try await signUp(app, username: "ben")
            let annaID = try #require(try await User.query(on: app.db).filter(\.$username == "anna").first()?.id)
            let benID = try #require(try await User.query(on: app.db).filter(\.$username == "ben").first()?.id)
            // Ben has commented on one of Anna's moments and has one with a comment of his own.
            try await MomentComment(momentID: UUID(), ownerID: annaID, authorID: benID, text: "Hi").create(on: app.db)
            try await MomentComment(momentID: UUID(), ownerID: benID, authorID: annaID, text: "Yo").create(on: app.db)

            #expect(try await call(app, .DELETE, API.Path.me, token: ben, json: DeleteAccountRequest(password: "wrong")) == .forbidden)
            #expect(try await User.find(benID, on: app.db) != nil)

            #expect(try await call(app, .DELETE, API.Path.me, token: ben, json: DeleteAccountRequest(password: "supersecret")) == .noContent)
            #expect(try await User.find(benID, on: app.db) == nil)
            #expect(try await MomentComment.query(on: app.db).count() == 0)
            // The session is gone with it.
            #expect(try await call(app, .GET, API.Path.me, token: ben) == .unauthorized)

            // Anna is the last account now, so even as the only admin she may go.
            #expect(try await call(app, .DELETE, API.Path.me, token: anna, json: DeleteAccountRequest(password: "supersecret")) == .noContent)
        }
    }

    @Test func theOnlyAdminCantLeaveOthersWithoutOne() async throws {
        try await withTestApp { app, _ in
            let anna = try await signUp(app, username: "anna")
            _ = try await signUp(app, username: "ben")
            #expect(try await call(app, .DELETE, API.Path.me, token: anna, json: DeleteAccountRequest(password: "supersecret")) == .conflict)
        }
    }
}
