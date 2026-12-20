@testable import App
import Fluent
import FrndstrAPI
import Testing
import VaporTesting

private func status(_ app: Application, _ path: String, token: String? = nil, build: String? = nil) async throws -> HTTPStatus {
    var result = HTTPStatus.internalServerError
    try await app.testing().test(.GET, path, beforeRequest: { req in
        if let token { req.headers.bearerAuthorization = BearerAuthorization(token: token) }
        if let build { req.headers.replaceOrAdd(name: API.clientBuildHeader, value: build) }
    }, afterResponse: { res in
        result = res.status
    })
    return result
}

@Suite struct ClientBuildGateTests {
    @Test func olderBuildsAreAskedToUpdateOnceAMinimumIsSet() async throws {
        try await withTestApp { app, _ in
            let anna = try await signUp(app)

            // Off by default: every build works, including ones that don't say which they are.
            #expect(try await status(app, API.Path.me, token: anna) == .ok)
            #expect(try await status(app, API.Path.me, token: anna, build: "3") == .ok)

            try await InstanceSetting.setMinimumClientBuild(7, on: app.db)
            #expect(try await status(app, API.Path.me, token: anna) == .upgradeRequired)        // builds ≤ 6 send nothing
            #expect(try await status(app, API.Path.me, token: anna, build: "6") == .upgradeRequired)
            #expect(try await status(app, API.Path.me, token: anna, build: "nonsense") == .upgradeRequired)
            #expect(try await status(app, API.Path.me, token: anna, build: "7") == .ok)
            #expect(try await status(app, API.Path.me, token: anna, build: "12") == .ok)
            // Even signing in is turned away, so an old app never gets as far as half-loaded screens.
            #expect(try await status(app, API.Path.feed, build: "6") == .upgradeRequired)

            // Health stays open: it's how any build learns the server's API level.
            #expect(try await status(app, API.Path.health) == .ok)
        }
    }

    @Test func remembersWhichBuildEachPersonRuns() async throws {
        try await withTestApp { app, _ in
            let anna = try await signUp(app)
            let user = { try #require(try await User.query(on: app.db).filter(\.$username == "anna").first()) }
            #expect(try await user().clientBuild == nil)

            _ = try await status(app, API.Path.me, token: anna, build: "7")
            #expect(try await user().clientBuild == 7)
            // A request without the header (an old build on another phone) doesn't erase it.
            _ = try await status(app, API.Path.me, token: anna)
            #expect(try await user().clientBuild == 7)
            _ = try await status(app, API.Path.me, token: anna, build: "8")
            #expect(try await user().clientBuild == 8)
        }
    }
}
