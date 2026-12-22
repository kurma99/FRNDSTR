import Foundation

/// Endpoint paths and wire-format settings shared by app and server.
public enum API {
    /// The server's API level, in `/api/health`. Bumped when the server gains something an app build
    /// relies on; the app refuses servers below its own level ("Your server needs an update").
    /// 2: public moments (M10b).
    public static let version = 2

    public enum Path {
        public static let health = "/api/health"
        public static let register = "/api/auth/register"
        public static let login = "/api/auth/login"
        public static let logout = "/api/auth/logout"
        public static let me = "/api/me"
        public static let media = "/api/media"
        public static let posts = "/api/posts"

        public static let users = "/api/users"
        public static let friends = "/api/friends"
        public static let avatar = "/api/me/avatar"
        public static let config = "/api/config"
        public static let moments = "/api/moments"
        public static let inbox = "/api/inbox"
        public static let momentTime = "/api/moment-time"
        public static let takeout = "/api/takeout"
        public static let streaks = "/api/streaks"
        public static let feed = "/api/feed"
        public static let publicMoments = "/api/public-moments"
        public static let memories = "/api/memories"
        /// People you blocked (M11.2): `GET` lists them, `POST`/`DELETE` `block(_:)` blocks and unblocks.
        public static let blocks = "/api/blocks"
        /// `POST` a `ReportRequest`; the admins see it in the dashboard.
        public static let reports = "/api/reports"

        public static func post(_ id: UUID) -> String { "\(posts)/\(id.uuidString)" }
        public static func reaction(_ postID: UUID) -> String { "\(post(postID))/reaction" }
        public static func reactions(_ postID: UUID) -> String { "\(post(postID))/reactions" }
        public static func comments(_ postID: UUID) -> String { "\(post(postID))/comments" }
        public static func comment(_ id: UUID) -> String { "/api/comments/\(id.uuidString)" }
        public static func user(_ id: UUID) -> String { "\(users)/\(id.uuidString)" }
        public static func friend(_ userID: UUID) -> String { "\(friends)/\(userID.uuidString)" }
        public static func moment(_ id: UUID) -> String { "\(moments)/\(id.uuidString)" }
        public static func block(_ userID: UUID) -> String { "\(blocks)/\(userID.uuidString)" }
        // Reactions and comments on a moment (M10.3). The same ID covers the live moment and, once it's
        // public, the public moment, so they come along when a moment goes public.
        public static func momentReaction(_ id: UUID) -> String { "\(moment(id))/reaction" }
        /// The `MomentSocial` summary on its own (Journal player: the phone has the moment, not its counts).
        public static func momentSocial(_ id: UUID) -> String { "\(moment(id))/social" }
        public static func momentReactions(_ id: UUID) -> String { "\(moment(id))/reactions" }
        public static func momentComments(_ id: UUID) -> String { "\(moment(id))/comments" }
        public static func momentComment(_ momentID: UUID, _ commentID: UUID) -> String {
            "\(momentComments(momentID))/\(commentID.uuidString)"
        }
        /// A public moment; its ID is the moment's ID in the owner's archive.
        public static func publicMoment(_ id: UUID) -> String { "\(publicMoments)/\(id.uuidString)" }
        /// `variant`: one of `API.PublicMoments.variants`.
        public static func publicMomentFile(_ id: UUID, _ variant: String) -> String { "\(publicMoment(id))/\(variant)" }
        public static func memory(_ id: UUID) -> String { "\(memories)/\(id.uuidString)" }
        /// `variant`: one of `API.Memories.variants`.
        public static func memoryFile(_ id: UUID, _ variant: String) -> String { "\(memory(id))/\(variant)" }
    }

    /// Palette a fresh server starts with. Admins can change it (`InstanceConfig.reactionEmojis`).
    public static let defaultReactionEmojis = ["❤️", "😂", "😮", "😢", "🔥", "👏"]

    public enum Moments {
        /// Moments disappear from the server this long after sending.
        public static let lifetime: TimeInterval = 24 * 60 * 60
        public static let maxPhotoBytes = 10 * 1024 * 1024
        public static let maxCaptionLength = 200
    }

    /// Moments the sender keeps public: kept on the server, shown to their friends in the Friends feed.
    public enum PublicMoments {
        public static let maxPhotoBytes = 10 * 1024 * 1024
        public static let maxThumbnailBytes = 1024 * 1024
        /// Files kept per public moment: the composite and its thumbnail.
        public static let variants = ["image", "thumb"]
        public static let pageSize = 12

        /// A public moment stays with its recipients for its normal lifetime, so it never spoils a live one;
        /// after that all the owner's friends can see it.
        public static func visibleToFriendsFrom(takenAt: Date) -> Date {
            takenAt.addingTimeInterval(Moments.lifetime)
        }
    }

    /// Private backup of the sender's own Memories (owner-only), so a new phone or reinstall gets them back.
    public enum Memories {
        public static let maxPhotoBytes = 10 * 1024 * 1024
        public static let maxThumbnailBytes = 1024 * 1024
        /// Files kept per memory; the upload parts use the same names.
        public static let variants = ["back", "front", "composite", "thumb"]
    }

    public static let maxReactionEmojis = 12

    /// Normalizes an admin-entered palette: trims, drops duplicates, keeps only single emoji.
    /// Returns `nil` if the result is empty or longer than `maxReactionEmojis`.
    public static func normalizedPalette(_ emojis: [String]) -> [String]? {
        var seen = Set<String>()
        var result: [String] = []
        for raw in emojis {
            let emoji = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard emoji.count == 1, let character = emoji.first, character.isEmojiLike,
                  seen.insert(emoji).inserted
            else { continue }
            result.append(emoji)
        }
        return (1...maxReactionEmojis).contains(result.count) ? result : nil
    }

    /// Upload limits enforced by the server; the app checks them before uploading.
    public enum Limits {
        public static let maxMediaPerPost = 10
        public static let maxUploadBytes = 250 * 1024 * 1024
        public static let maxVideoSeconds: Double = 180
        public static let maxCaptionLength = 2_200
        public static let maxCommentLength = 1_000
        public static let maxReportReasonLength = 500
        public static let maxAvatarBytes = 5 * 1024 * 1024
    }

    /// Query parameter that can carry the bearer token for media URLs (used by AVPlayer).
    public static let mediaTokenQueryItem = "token"

    /// The app's IANA time zone (e.g. `Asia/Tokyo`), sent on every request. The daily moment
    /// fires at the same wall-clock time in everyone's own zone, so the server needs to know it.
    public static let timeZoneHeader = "Frndstr-Time-Zone"

    /// The app's build number (`CFBundleVersion`), sent on every request. Servers with a minimum build
    /// set answer older builds, and builds that don't send it, with `426 Upgrade Required` (M10.1).
    public static let clientBuildHeader = "Frndstr-Build"

    /// The app build this version of the server and app belong together with. The server turns away
    /// older builds by itself (admins can only raise it), so updating the server is all a release needs.
    /// **Release step:** set it to the new build number together with `CURRENT_PROJECT_VERSION`, and
    /// only update the server once that build is available in TestFlight. An app test checks that the
    /// app's own build is at least this.
    public static let minimumAppBuild = 10

    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

extension Character {
    /// True for emoji presentation characters (😀, ❤️, 👍🏽, 🇩🇪 …), false for plain letters/digits.
    var isEmojiLike: Bool {
        unicodeScalars.contains { $0.properties.isEmojiPresentation }
            || (unicodeScalars.count > 1 && unicodeScalars.contains { $0.properties.isEmoji })
    }
}
