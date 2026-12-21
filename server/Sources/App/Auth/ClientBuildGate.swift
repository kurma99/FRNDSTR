import Fluent
import FrndstrAPI
import Vapor

/// Turns away app builds older than the minimum (M10.1), so an outdated app shows a clear "please update"
/// screen instead of half-working against a server that changed under it. The minimum comes with the
/// server version (`API.minimumAppBuild`), so updating the server applies it; admins can raise it further.
/// Builds that don't send `Frndstr-Build` (≤ 6) count as too old once there is a minimum.
struct ClientBuildGate: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let minimum = try await Self.minimum(on: request)
        if minimum > 0, (request.clientBuild ?? 0) < minimum {
            throw Abort(.upgradeRequired, reason: "This version of Frndstr is too old for \(request.application.appConfig.instanceName). Please update the app.")
        }
        return try await next.respond(to: request)
    }
}

extension ClientBuildGate {
    /// The higher of the server version's own minimum and the admin's.
    static func minimum(on request: Request) async throws -> Int {
        max(request.application.appConfig.minimumAppBuild, try await InstanceSetting.minimumClientBuild(on: request.db))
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

    /// The admin's own minimum on top of the server version's (`AppConfig.minimumAppBuild`); 0 = none.
    static func minimumClientBuild(on db: any Database) async throws -> Int {
        try await get(minimumClientBuildKey, as: Int.self, on: db) ?? 0
    }

    static func setMinimumClientBuild(_ build: Int, on db: any Database) async throws {
        try await set(minimumClientBuildKey, to: max(0, build), on: db)
    }
}
