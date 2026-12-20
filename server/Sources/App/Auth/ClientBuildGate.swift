import Fluent
import FrndstrAPI
import Vapor

/// Turns away app builds older than the minimum the admin set (M10.1), so an outdated app shows a clear
/// "please update" screen instead of half-working against a server that changed under it.
/// Off (0) by default. Builds that don't send `Frndstr-Build` (≤ 6) count as too old once a minimum is set.
struct ClientBuildGate: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let minimum = try await InstanceSetting.minimumClientBuild(on: request.db)
        if minimum > 0, (request.clientBuild ?? 0) < minimum {
            throw Abort(.upgradeRequired, reason: "This version of Frndstr is too old for \(request.application.appConfig.instanceName). Please update the app.")
        }
        return try await next.respond(to: request)
    }
}

extension Request {
    /// The app build from `Frndstr-Build`, if it sent one.
    var clientBuild: Int? {
        headers.first(name: API.clientBuildHeader).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }
}

extension InstanceSetting {
    static let minimumClientBuildKey = "minimum_client_build"

    /// The oldest app build the server still serves; 0 = everyone.
    static func minimumClientBuild(on db: any Database) async throws -> Int {
        try await get(minimumClientBuildKey, as: Int.self, on: db) ?? 0
    }

    static func setMinimumClientBuild(_ build: Int, on db: any Database) async throws {
        try await set(minimumClientBuildKey, to: max(0, build), on: db)
    }
}
