import Fluent
import FrndstrAPI
import Vapor

/// Builds a zip of everything a user posted: the media files (photos get caption, location and date
/// written into them when exiftool is available) plus `posts.json` with the comments and reactions,
/// and their public moments. The app adds the moments from the phone's archive under `moments/`.
enum Takeout {
    struct ExportedComment: Codable { var author: String; var text: String; var createdAt: Date }
    struct ExportedReaction: Codable { var user: String; var emoji: String }
    struct ExportedPost: Codable {
        var id: UUID
        var caption: String?
        var createdAt: Date
        var takenAt: Date?
        var location: PostLocation?
        var files: [String]
        var comments: [ExportedComment]
        var reactions: [ExportedReaction]
    }
    struct ExportedPublicMoment: Codable {
        var file: String
        var caption: String?
        var takenAt: Date
        var location: PostLocation?
        var comments: [ExportedComment]
        var reactions: [ExportedReaction]
    }
    struct Profile: Codable {
        var username: String
        var displayName: String
        var joined: Date?
        var exportedAt: Date
        var server: String
    }

    /// Returns the path of the finished zip in a temporary folder (caller deletes it).
    static func build(for user: User, app: Application) async throws -> String {
        let userID = try user.requireID()
        let db = app.db
        let config = app.appConfig
        let stamp = ISO8601DateFormatter().string(from: .now).prefix(10)
        let workDir = FileManager.default.temporaryDirectory.appendingPathComponent("takeout-\(UUID().uuidString)")
        let rootName = "frndstr-\(user.username)-\(stamp)"
        let root = workDir.appendingPathComponent(rootName)
        let postsDir = root.appendingPathComponent("posts")
        try FileManager.default.createDirectory(at: postsDir, withIntermediateDirectories: true)

        let posts = try await Post.query(on: db)
            .filter(\.$author.$id == userID)
            .with(\.$media)
            .sort(\.$createdAt, .ascending)
            .all()
        let postIDs = posts.compactMap(\.id)
        let comments = postIDs.isEmpty ? [] : try await Comment.query(on: db).filter(\.$post.$id ~~ postIDs).with(\.$author).all()
        let reactions = postIDs.isEmpty ? [] : try await Reaction.query(on: db).filter(\.$post.$id ~~ postIDs).with(\.$user).all()

        let folderFormat = DateFormatter()
        folderFormat.locale = Locale(identifier: "en_US_POSIX")
        folderFormat.timeZone = config.timeZone
        folderFormat.dateFormat = "yyyy-MM-dd_HHmm"

        var exported: [ExportedPost] = []
        for post in posts {
            let postID = try post.requireID()
            let date = post.takenAt ?? post.createdAt ?? .now
            let folderName = "\(folderFormat.string(from: date))_\(postID.uuidString.prefix(8))"
            let folder = postsDir.appendingPathComponent(folderName)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

            var files: [String] = []
            for (index, item) in post.media.sorted(by: { $0.position < $1.position }).enumerated() {
                guard let mediaID = item.id else { continue }
                let source = "\(config.mediaDirectory)/\(mediaID.uuidString)/\(item.originalFile)"
                let ext = (item.originalFile as NSString).pathExtension
                let name = String(format: "%02d.%@", index + 1, ext.isEmpty ? "jpg" : ext)
                let target = folder.appendingPathComponent(name)
                guard (try? FileManager.default.copyItem(atPath: source, toPath: target.path)) != nil else { continue }
                if item.kind == .image, let exiftool = config.exiftoolPath {
                    try? await embedMetadata(exiftool: exiftool, file: target.path, caption: post.caption,
                                             location: post.location, date: date, timeZone: config.timeZone)
                }
                files.append("posts/\(folderName)/\(name)")
            }

            exported.append(ExportedPost(
                id: postID, caption: post.caption, createdAt: post.createdAt ?? .now, takenAt: post.takenAt,
                location: post.location, files: files,
                comments: comments.filter { $0.$post.id == postID }
                    .sorted { ($0.createdAt ?? .now) < ($1.createdAt ?? .now) }
                    .map { ExportedComment(author: $0.author.displayName, text: $0.text, createdAt: $0.createdAt ?? .now) },
                reactions: reactions.filter { $0.$post.id == postID }
                    .map { ExportedReaction(user: $0.user.displayName, emoji: $0.emoji) }
            ))
        }

        let publicMoments = try await exportPublicMoments(of: userID, to: root, app: app, folderFormat: folderFormat)

        let encoder = API.makeEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(exported).write(to: root.appendingPathComponent("posts.json"))
        try encoder.encode(publicMoments).write(to: root.appendingPathComponent("public-moments.json"))
        try encoder.encode(Profile(username: user.username, displayName: user.displayName, joined: user.createdAt,
                                   exportedAt: .now, server: config.instanceName))
            .write(to: root.appendingPathComponent("profile.json"))
        try Data("""
        Frndstr export for \(user.displayName) (@\(user.username))

        posts/        one folder per post with its photos and videos (original files).
                      Photos have the caption, location and date written into them, so apps
                      like Apple Photos show them.
        posts.json    every post with caption, dates, location, comments and reactions.
        public-moments/      the moments you keep public (the photo your friends see), with
                             caption, place and date written into them.
        public-moments.json  every public moment with its caption, date and place.
        profile.json  your account details.
        moments/      your moments from your iPhone's archive (added by the app; missing if you
                      downloaded this zip another way).

        """.utf8).write(to: root.appendingPathComponent("README.txt"))

        let zipPath = workDir.appendingPathComponent("\(rootName).zip").path
        try await ProcessRunner.run(config.zipPath, ["-r", "-q", zipPath, rootName], currentDirectory: workDir)
        try? FileManager.default.removeItem(at: root)
        return zipPath
    }

    /// Copies each public moment's composite into `public-moments/` (dated names, caption, place and date embedded).
    private static func exportPublicMoments(of userID: UUID, to root: URL, app: Application,
                                            folderFormat: DateFormatter) async throws -> [ExportedPublicMoment] {
        let config = app.appConfig
        let moments = try await PublicMoment.query(on: app.db)
            .filter(\.$owner.$id == userID).sort(\.$takenAt, .ascending).all()
        let folder = root.appendingPathComponent("public-moments")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var exported: [ExportedPublicMoment] = []
        for moment in moments {
            let id = try moment.requireID()
            let fileName = "\(folderFormat.string(from: moment.takenAt))_\(id.uuidString.prefix(8)).jpg"
            let target = folder.appendingPathComponent(fileName)
            guard (try? FileManager.default.copyItem(atPath: "\(PublicMoment.directory(for: id, in: app))/image.jpg",
                                                     toPath: target.path)) != nil else { continue }
            if let exiftool = config.exiftoolPath {
                try? await embedMetadata(exiftool: exiftool, file: target.path, caption: moment.caption,
                                         location: moment.location, date: moment.takenAt, timeZone: config.timeZone)
            }
            let comments = try await MomentComment.query(on: app.db).filter(\.$momentID == id)
                .with(\.$author).sort(\.$createdAt, .ascending).all()
                .map { ExportedComment(author: $0.author.displayName, text: $0.text, createdAt: $0.createdAt ?? .now) }
            let reactions = try await MomentReaction.query(on: app.db).filter(\.$momentID == id).with(\.$user).all()
                .map { ExportedReaction(user: $0.user.displayName, emoji: $0.emoji) }
            exported.append(ExportedPublicMoment(file: "public-moments/\(fileName)", caption: moment.caption,
                                                 takenAt: moment.takenAt, location: moment.location,
                                                 comments: comments, reactions: reactions))
        }
        return exported
    }

    private static func embedMetadata(exiftool: String, file: String, caption: String?, location: PostLocation?,
                                      date: Date, timeZone: TimeZone) async throws {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = timeZone
        format.dateFormat = "yyyy:MM:dd HH:mm:ss"
        var args = ["-q", "-overwrite_original", "-charset", "iptc=UTF8", "-codedcharacterset=utf8",
                    "-EXIF:DateTimeOriginal=\(format.string(from: date))"]
        if let caption, !caption.isEmpty {
            args += ["-IPTC:Caption-Abstract=\(caption)", "-XMP-dc:Description=\(caption)", "-EXIF:ImageDescription=\(caption)"]
        }
        if let location {
            args += ["-GPSLatitude=\(abs(location.latitude))", "-GPSLatitudeRef=\(location.latitude >= 0 ? "N" : "S")",
                     "-GPSLongitude=\(abs(location.longitude))", "-GPSLongitudeRef=\(location.longitude >= 0 ? "E" : "W")"]
        }
        try await ProcessRunner.run(exiftool, args + [file])
    }
}
