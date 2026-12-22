import FrndstrAPI
import Vapor

func routes(_ app: Application) throws {
    // Admin dashboard (first-run setup at /setup, then /admin).
    try app.register(collection: WebController(sessions: app.sessions.middleware))

    // Health stays open to every build: it's how apps find out the server's API level.
    app.grouped("api").get("health") { req in
        HealthResponse(status: "ok", instanceName: req.application.appConfig.instanceName, apiVersion: API.version)
    }

    // Everything else turns away builds below the admin's minimum (M10.1).
    let api = app.grouped("api").grouped(ClientBuildGate())

    try api.register(collection: AuthController())
    try api.register(collection: PostController())
    try api.register(collection: MediaController())
    try api.register(collection: SocialController())
    try api.register(collection: UserController())
    try api.register(collection: FriendController())
    try api.register(collection: ConfigController())
    try api.register(collection: MomentController())
    try api.register(collection: MomentSocialController())
    try api.register(collection: InboxController())
    try api.register(collection: PublicMomentController())
    try api.register(collection: MemoryController())
    try api.register(collection: SafetyController())
}
