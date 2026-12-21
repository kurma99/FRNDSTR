#if DEBUG
import FrndstrAPI
import SwiftUI
import UIKit

/// Sample data for `#Preview`s and image tests: people, friends, live and locked moments, public moments,
/// streaks and a small Journal archive, built from the real `FrndstrAPI` DTOs. Models made here never
/// touch the network (`AppModel.client` is nil). Photos are gradients, served by `RemoteImage` for any
/// path starting with `preview/`.
enum PreviewData {
    // MARK: People

    static let me = user(1, "demo", "Demo", avatar: true, isAdmin: true)
    static let anna = user(2, "anna", "Anna", avatar: true)
    static let ben = user(3, "ben", "Ben")
    static let cleo = user(4, "cleo", "Cleo", avatar: true)
    static let dani = user(5, "dani", "Dani Long-Surname")
    /// Asked to be friends, not answered yet.
    static let emil = user(6, "emil", "Emil")

    static let friends = [anna, ben, cleo, dani]

    static let hamburg = PostLocation(latitude: 53.55, longitude: 9.99, placeName: "Hamburg, Germany")
    static let kiel = PostLocation(latitude: 54.32, longitude: 10.13, placeName: "Kiel, Germany")

    private static func user(_ number: Int, _ username: String, _ name: String, avatar: Bool = false,
                             isAdmin: Bool? = nil) -> UserDTO {
        UserDTO(id: id(number), username: username, displayName: name,
                createdAt: .now.addingTimeInterval(-90 * 86_400),
                avatarPath: avatar ? "preview/avatar/\(username)" : nil, isAdmin: isAdmin)
    }

    /// Stable IDs, so previews and tests can point at the same things.
    static func id(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!
    }

    // MARK: Live moments

    static func moment(_ number: Int, from sender: UserDTO, hoursAgo: Double, caption: String? = nil,
                       locked: Bool = false, location: PostLocation? = nil,
                       recipients: [MomentRecipientDTO]? = nil, social: MomentSocial? = MomentSocial()) -> MomentDTO {
        let createdAt = Date.now.addingTimeInterval(-hoursAgo * 3600)
        return MomentDTO(id: id(100 + number), sender: sender, caption: caption, createdAt: createdAt,
                         expiresAt: createdAt.addingTimeInterval(API.Moments.lifetime), isLocked: locked,
                         backPath: locked ? nil : "preview/moment/\(number)/back",
                         frontPath: locked ? nil : "preview/moment/\(number)/front",
                         recipients: recipients, layout: MomentLayout(), location: locked ? nil : location,
                         social: locked ? nil : social)
    }

    /// Nobody sent anything today, and you haven't either.
    static let emptyFeed = MomentsFeed(hasPostedToday: false, received: [], sent: [])

    /// Friends sent theirs, you haven't: all locked.
    static let lockedFeed = MomentsFeed(hasPostedToday: false, received: [
        moment(1, from: anna, hoursAgo: 1, caption: "Hi from the demo", locked: true),
        moment(2, from: ben, hoursAgo: 3, locked: true),
        moment(3, from: cleo, hoursAgo: 5, locked: true),
    ], sent: [])

    /// You posted: friends' moments are unlocked, and yours shows who saw it.
    static let postedFeed = MomentsFeed(hasPostedToday: true, received: [
        moment(1, from: anna, hoursAgo: 1, caption: "Hi from the demo", location: hamburg,
               social: MomentSocial(reactions: [ReactionCount(emoji: "🔥", count: 2), ReactionCount(emoji: "😂", count: 1)],
                                    myReaction: "🔥", commentCount: 3)),
        moment(2, from: ben, hoursAgo: 3),
    ], sent: [
        moment(10, from: me, hoursAgo: 0.5, caption: "Coffee first", location: kiel, recipients: [
            MomentRecipientDTO(user: anna, viewedAt: .now, screenshotAt: nil),
            MomentRecipientDTO(user: ben, viewedAt: .now, screenshotAt: .now),
            MomentRecipientDTO(user: cleo, viewedAt: nil, screenshotAt: nil),
        ], social: MomentSocial(reactions: [ReactionCount(emoji: "❤️", count: 2)], commentCount: 1)),
    ])

    static let streaks = [
        StreakDTO(friend: anna, count: 5, sentToday: false, receivedToday: true, graceUsedThisWeek: false),
        StreakDTO(friend: ben, count: 2, sentToday: true, receivedToday: true, graceUsedThisWeek: true),
    ]

    /// Later today, so the status card shows it blurred.
    static var momentTime: Date { .now.addingTimeInterval(2 * 3600) }

    // MARK: Public moments

    static func publicMoment(_ number: Int, owner: UserDTO, hoursAgo: Double, caption: String? = nil,
                             location: PostLocation? = nil, social: MomentSocial = MomentSocial()) -> PublicMomentDTO {
        PublicMomentDTO(id: id(200 + number), owner: owner, caption: caption,
                        takenAt: .now.addingTimeInterval(-hoursAgo * 3600), location: location,
                        imagePath: "preview/public/\(number)/image", thumbnailPath: "preview/public/\(number)/thumb",
                        social: social)
    }

    /// Yours that friends don't see yet ("Friends see it in …").
    static let ownLivePublic = publicMoment(1, owner: me, hoursAgo: 3, caption: "Sunday walk", location: kiel)
    /// Yours that friends see ("Public").
    static let ownPublic = publicMoment(2, owner: me, hoursAgo: 50)

    /// Newest first, like `GET /api/feed`.
    static let publicMoments = [
        ownLivePublic,
        publicMoment(3, owner: anna, hoursAgo: 30, caption: "Harbour at dawn", location: hamburg,
                     social: MomentSocial(reactions: [ReactionCount(emoji: "❤️", count: 3)], myReaction: "❤️", commentCount: 4)),
        ownPublic,
        publicMoment(4, owner: ben, hoursAgo: 75),
        publicMoment(5, owner: cleo, hoursAgo: 100, caption: "Look who's visiting!", location: kiel),
    ]

    // MARK: Models

    static func app() -> AppModel { AppModel(preview: me) }

    static func friendsModel(withFriends: Bool = true, incoming: [UserDTO] = []) -> FriendsModel {
        FriendsModel(preview: FriendsOverview(friends: withFriends ? friends : [], incoming: incoming, outgoing: []),
                     everyone: [me, emil] + friends, streaks: withFriends ? streaks : [])
    }

    static func momentsModel(_ feed: MomentsFeed, streaks: [StreakDTO] = streaks) -> MomentsModel {
        MomentsModel(preview: feed, streaks: streaks, momentTime: momentTime)
    }

    static func publicFeedModel(_ items: [PublicMomentDTO] = publicMoments, user: UUID? = nil) -> PublicFeedModel {
        PublicFeedModel(preview: items, user: user)
    }

    // MARK: Journal

    /// One memory a day for the last week (two yesterday), plus one last month.
    static let memories: [ArchivedMoment] = [0.2, 1, 1.3, 2, 3, 4, 6, 35].enumerated().map { index, daysAgo in
        ArchivedMoment(id: id(300 + index), createdAt: .now.addingTimeInterval(-daysAgo * 86_400),
                       caption: index == 1 ? "Two on one day" : nil, recipientNames: ["Anna", "Ben"],
                       layout: MomentLayout(), location: index == 0 ? kiel : nil)
    }

    /// The newest memory, with a caption and a place.
    static var memory: ArchivedMoment { memories[0] }

    private static var archives: [Bool: MomentArchive] = [:]

    /// A throwaway archive in the temporary folder holding `memories`, written once per process
    /// (rewriting it while an earlier render still loads thumbnails leaves the grid empty).
    static func archive(empty: Bool = false) -> MomentArchive {
        if let existing = archives[empty] { return existing }
        let root = URL.temporaryDirectory.appending(path: empty ? "PreviewArchiveEmpty" : "PreviewArchive",
                                                    directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: root)
        let archive = MomentArchive(root: root)
        archives[empty] = archive
        guard !empty else { return archive }
        for (index, memory) in memories.enumerated() {
            let back = gradient(seed: index * 2, size: CGSize(width: 600, height: 800))
            let front = gradient(seed: index * 2 + 1, size: CGSize(width: 300, height: 400))
            let composite = MomentComposer.composite(back: back, front: front, layout: memory.layout ?? MomentLayout())
            try? archive.save(memory, back: back.jpegData(compressionQuality: 0.8) ?? Data(),
                              front: front.jpegData(compressionQuality: 0.8) ?? Data(),
                              composite: composite.jpegData(compressionQuality: 0.8) ?? Data())
        }
        return archive
    }

    // MARK: Send step

    static var editedMoment: EditedMoment {
        EditedMoment(back: gradient(seed: 7, size: CGSize(width: 600, height: 800)),
                     front: gradient(seed: 8, size: CGSize(width: 300, height: 400)),
                     layout: MomentLayout(), caption: "Coffee first")
    }

    // MARK: Images

    private static var imageCache: [String: UIImage] = [:]

    /// The image behind a sample path; nil for real server paths.
    static func image(for path: String) -> UIImage? {
        guard path.hasPrefix("preview/") else { return nil }
        if let cached = imageCache[path] { return cached }
        let seed = path.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) }
        let size = path.contains("avatar") ? CGSize(width: 120, height: 120)
            : path.hasSuffix("front") ? CGSize(width: 300, height: 400) : CGSize(width: 600, height: 800)
        let image = gradient(seed: seed, size: size)
        imageCache[path] = image
        return image
    }

    private static let palette: [UIColor] = [
        .systemYellow, .systemOrange, .systemPink, .systemTeal, .systemIndigo, .systemGreen, .systemMint, .systemPurple,
    ]

    /// A two-colour gradient with a soft "sun", so photos look like photos and differ from each other.
    static func gradient(seed: Int, size: CGSize) -> UIImage {
        let first = palette[abs(seed) % palette.count]
        let second = palette[abs(seed / palette.count + 3) % palette.count]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors = [first.cgColor, second.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height),
                                                     options: [])
            }
            UIColor.white.withAlphaComponent(0.35).setFill()
            let radius = min(size.width, size.height) * 0.22
            let center = CGPoint(x: size.width * (0.3 + Double(abs(seed) % 5) * 0.1), y: size.height * 0.35)
            context.cgContext.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius,
                                                     width: radius * 2, height: radius * 2))
        }
    }
}

extension View {
    /// What `FrndstrApp` gives every screen: the signed-in session and the gold tint.
    func previewEnvironment(_ app: AppModel = PreviewData.app()) -> some View {
        environment(app).tint(Theme.accent)
    }
}
#endif
