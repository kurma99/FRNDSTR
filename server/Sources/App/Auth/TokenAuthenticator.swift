import Fluent
import FrndstrAPI
import Vapor

/// Authenticates `Authorization: Bearer <token>`. For media routes the token may also come
/// from the `?token=` query item, because AVPlayer can't set custom headers.
struct TokenAuthenticator: AsyncRequestAuthenticator {
    var allowQueryToken = false

    func authenticate(request: Request) async throws {
        let raw = request.headers.bearerAuthorization?.token
            ?? (allowQueryToken ? request.query[String.self, at: API.mediaTokenQueryItem] : nil)
        guard let raw, !raw.isEmpty else { return }

        guard let token = try await UserToken.query(on: request.db)
            .filter(\.$tokenHash == UserToken.hash(raw))
            .with(\.$user)
            .first()
        else { return }

        request.auth.login(token.user)
        request.auth.login(token)
        // Every request keeps the person's zone current, so friends' streaks use the right "today"
        // even if they haven't opened Moments since they travelled.
        _ = try await request.rememberCallerTimeZone()
        // Lets admins see when everyone runs a new build before they raise the minimum.
        if let build = request.clientBuild, token.user.clientBuild != build {
            token.user.clientBuild = build
            try await token.user.save(on: request.db)
        }
    }
}

extension UserToken: Authenticatable {}
