import FrndstrAPI
import UIKit

/// "Try the demo" (M11.3): a pretend Frndstr server inside the app, so the whole app can be tried without
/// running a server (App Review, and anyone curious first). `APIClient` and `ImagePipeline` hand every
/// request for `baseURL` to `respond(to:body:)` instead of the network; nothing leaves the iPhone.
/// It starts from the same sample friends, moments and Journal every time and keeps changes (moments you
/// send, comments, reactions, friends) until the app quits. Photos are drawn on the fly.
final class DemoServer {
    static let shared = DemoServer()

    static let baseURL = URL(string: "https://demo.frndstr.invalid")!
    static let instanceName = "Frndstr Demo"
    static let token = "demo-session"

    static func handles(_ url: URL?) -> Bool { url?.host() == baseURL.host() }

    // MARK: State

    private(set) var me: UserDTO
    private var people: [UserDTO] = []
    private var friendIDs: Set<UUID> = []
    private var incomingIDs: Set<UUID> = []
    private var outgoingIDs: Set<UUID> = []
    private var blockedIDs: Set<UUID> = []
    private var received: [MomentDTO] = []
    private var sent: [MomentDTO] = []
    /// Newest first.
    private var publicMoments: [PublicMomentDTO] = []
    private var memories: [MemoryDTO] = []
    private var comments: [UUID: [CommentDTO]] = [:]
    /// Moment → person → emoji.
    private var reactions: [UUID: [UUID: String]] = [:]
    /// Photos sent from the app, by path.
    private var uploads: [String: Data] = [:]
    /// Sample photos by path, drawn when first asked for.
    private var samples: [String: Sample] = [:]
    private var rendered: [String: Data] = [:]

    private init() {
        me = Self.person(0, "you", "You")
        reset()
    }

    // MARK: Sample data

    private nonisolated enum Sample: Sendable {
        case back(Int), front(Int), composite(Int, thumbnail: Bool)
    }

    private static func id(_ kind: Int, _ number: Int) -> UUID {
        UUID(uuidString: String(format: "D3A0%04X-0000-4000-8000-%012X", kind, number))!
    }

    private static func person(_ number: Int, _ username: String, _ name: String) -> UserDTO {
        UserDTO(id: id(1, number), username: username, displayName: name, createdAt: .now.addingTimeInterval(-120 * 86_400))
    }

    private static let places = [
        PostLocation(latitude: 53.55, longitude: 9.99, placeName: "Hamburg, Germany"),
        PostLocation(latitude: 52.52, longitude: 13.40, placeName: "Berlin, Germany"),
        PostLocation(latitude: 54.32, longitude: 10.13, placeName: "Kiel, Germany"),
        PostLocation(latitude: 48.14, longitude: 11.58, placeName: "Munich, Germany"),
    ]

    private static let captions: [String?] = [
        "Sunday walk", "Breakfast on the balcony", "Look at this sky", nil, "New plant!", "Rainy day inside",
        "Beach day", "Finally finished the puzzle", "Road trip, day 1", nil, "First snow", "Game night",
        "Market haul", "Sunset again",
    ]

    private static let chat = ["So nice!", "Wow 😍", "Where is that?", "Miss you all", "Next time I'm coming too",
                               "Haha love it", "Looks cozy", "Save me a piece!"]

    /// Back to the sample data (also when someone leaves the demo, so the next try starts fresh).
    func reset() {
        let now = Date.now
        me = Self.person(0, "you", "You")
        let anna = Self.person(1, "anna", "Anna"), ben = Self.person(2, "ben", "Ben")
        let cleo = Self.person(3, "cleo", "Cleo"), dani = Self.person(4, "dani", "Dani")
        let emil = Self.person(5, "emil", "Emil"), finn = Self.person(6, "finn", "Finn")
        let friends = [anna, ben, cleo, dani]
        people = friends + [emil, finn]
        friendIDs = Set(friends.map(\.id))
        incomingIDs = [emil.id]
        outgoingIDs = []
        blockedIDs = []
        sent = []
        comments = [:]
        reactions = [:]
        uploads = [:]
        samples = [:]
        rendered = [:]
        var scene = 0
        func nextScene() -> Int { defer { scene += 1 }; return scene }

        // Live moments: two from today (locked until you share yours, like BeReal) and one from last night.
        received = [(anna, 1.5), (ben, 4.0), (cleo, 20.0)].enumerated().map { index, entry in
            let (sender, hoursAgo) = entry
            let id = Self.id(2, index)
            let picture = nextScene()
            samples[API.Path.moment(id) + "/back"] = .back(picture)
            samples[API.Path.moment(id) + "/front"] = .front(picture)
            return MomentDTO(id: id, sender: sender, caption: Self.captions[index], createdAt: now.addingTimeInterval(-hoursAgo * 3600),
                             expiresAt: now.addingTimeInterval((24 - hoursAgo) * 3600), isLocked: false,
                             backPath: API.Path.moment(id) + "/back", frontPath: API.Path.moment(id) + "/front",
                             recipients: nil, layout: MomentLayout(), location: Self.places[index % Self.places.count])
        }
        reactions[received[2].id] = [anna.id: "🔥", dani.id: "😂"]
        comments[received[2].id] = [comment(on: received[2].id, by: anna, "Haha love it", minutesAgo: 600)]

        // Your Journal: eight moments from the last two weeks; two of them are public.
        let days = [1, 2, 4, 5, 7, 9, 11, 13]
        memories = days.enumerated().map { index, daysAgo in
            let id = Self.id(3, index)
            let picture = nextScene()
            for variant in ["back", "front", "composite", "thumb"] {
                samples[API.Path.memoryFile(id, variant)] = Self.sample(variant, picture)
            }
            let takenAt = Calendar.current.date(byAdding: .day, value: -daysAgo, to: now)!
            return MemoryDTO(id: id, takenAt: takenAt, caption: Self.captions[(index + 3) % Self.captions.count],
                             recipientNames: friends.map(\.displayName), layout: MomentLayout(),
                             location: Self.places[index % Self.places.count])
        }

        // The Friends feed: your two public ones and a dozen from friends, with conversations.
        var feed: [PublicMomentDTO] = memories.enumerated().filter { [1, 4].contains($0.offset) }.map { index, memory in
            for variant in ["image", "thumb"] {
                samples[API.Path.publicMomentFile(memory.id, variant)] = samples[API.Path.memoryFile(memory.id, variant == "image" ? "composite" : "thumb")]
            }
            return publicMoment(memory.id, owner: me, caption: memory.caption, takenAt: memory.takenAt, location: memory.location)
        }
        for (index, hoursAgo) in [28, 40, 55, 75, 98, 130, 160, 200, 250, 300, 360, 420].enumerated() {
            let owner = friends[index % friends.count]
            let id = Self.id(4, index)
            let picture = nextScene()
            samples[API.Path.publicMomentFile(id, "image")] = .composite(picture, thumbnail: false)
            samples[API.Path.publicMomentFile(id, "thumb")] = .composite(picture, thumbnail: true)
            feed.append(publicMoment(id, owner: owner, caption: Self.captions[(index + 5) % Self.captions.count],
                                     takenAt: now.addingTimeInterval(-Double(hoursAgo) * 3600),
                                     location: Self.places[(index + 1) % Self.places.count]))
            let others = friends.filter { $0.id != owner.id } + [me]
            if index % 3 != 2 {
                reactions[id] = Dictionary(uniqueKeysWithValues: others.prefix(index % 3 + 1).enumerated().map { offset, person in
                    (person.id, API.defaultReactionEmojis[(index + offset) % API.defaultReactionEmojis.count])
                }.filter { $0.0 != me.id })
                comments[id] = others.filter { $0.id != me.id }.prefix(index % 3 + 1).enumerated().map { offset, person in
                    comment(on: id, by: person, Self.chat[(index + offset) % Self.chat.count], minutesAgo: hoursAgo * 60 - 30 - offset * 20)
                }
            }
        }
        publicMoments = feed.sorted { $0.takenAt > $1.takenAt }
    }

    #if DEBUG
    /// Store screenshots: as if you had already shared today's moment, so friends' moments are unlocked.
    func addSampleSentMoment() {
        guard sent.isEmpty else { return }
        let id = Self.id(5, 0)
        samples[API.Path.moment(id) + "/back"] = .back(30)
        samples[API.Path.moment(id) + "/front"] = .front(30)
        let friends = people.filter { friendIDs.contains($0.id) }
        sent = [MomentDTO(id: id, sender: me, caption: "Lunch break", createdAt: .now.addingTimeInterval(-1200),
                          expiresAt: .now.addingTimeInterval(API.Moments.lifetime - 1200), isLocked: false,
                          backPath: API.Path.moment(id) + "/back", frontPath: API.Path.moment(id) + "/front",
                          recipients: friends.map { MomentRecipientDTO(user: $0, viewedAt: .now, screenshotAt: nil) },
                          layout: MomentLayout(), location: Self.places[0])]
        reactions[id] = [friends[0].id: "😍", friends[1].id: "🔥"]
        comments[id] = [comment(on: id, by: friends[2], "Save me a piece!", minutesAgo: 10)]
    }
    #endif

    private static func sample(_ variant: String, _ picture: Int) -> Sample {
        switch variant {
        case "back": .back(picture)
        case "front": .front(picture)
        case "thumb": .composite(picture, thumbnail: true)
        default: .composite(picture, thumbnail: false)
        }
    }

    private func comment(on momentID: UUID, by author: UserDTO, _ text: String, minutesAgo: Int) -> CommentDTO {
        CommentDTO(id: UUID(), postID: momentID, author: author, text: text,
                   createdAt: .now.addingTimeInterval(-Double(minutesAgo) * 60))
    }

    private func publicMoment(_ id: UUID, owner: UserDTO, caption: String?, takenAt: Date, location: PostLocation?) -> PublicMomentDTO {
        PublicMomentDTO(id: id, owner: owner, caption: caption, takenAt: takenAt, location: location,
                        imagePath: API.Path.publicMomentFile(id, "image"), thumbnailPath: API.Path.publicMomentFile(id, "thumb"))
    }

    // MARK: Requests

    private struct Reply {
        var status = 200
        var body = Data()
        var contentType = "application/json"

        static func json(_ value: some Encodable, status: Int = 200) -> Reply {
            Reply(status: status, body: (try? API.makeEncoder().encode(value)) ?? Data())
        }

        static let noContent = Reply(status: 204)

        static func error(_ status: Int, _ reason: String) -> Reply {
            json(APIErrorResponse(reason: reason), status: status)
        }

        static func jpeg(_ data: Data?) -> Reply {
            guard let data else { return error(404, "Not found") }
            return Reply(body: data, contentType: "image/jpeg")
        }
    }

    /// Answers like the real server would. `body` is the request body (also for uploads).
    func respond(to request: URLRequest, body: Data?) async -> (Data, URLResponse) {
        // A moment of "network", so loading states look natural rather than flickering.
        try? await Task.sleep(for: .milliseconds(120))
        let url = request.url ?? Self.baseURL
        // Photos are drawn off the main thread: the Journal restore alone asks for two dozen at once.
        if request.httpMethod ?? "GET" == "GET", let data = await photo(at: url.path()) {
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "image/jpeg"])!
            return (data, response)
        }
        let reply = route(request.httpMethod ?? "GET", url: url, request: request, body: body ?? request.httpBody)
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": reply.contentType])!
        return (reply.body, response)
    }

    private func route(_ method: String, url: URL, request: URLRequest, body: Data?) -> Reply {
        let parts = url.path().split(separator: "/").map(String.init)
        guard parts.first == "api" else { return .error(404, "Not found") }
        let path = Array(parts.dropFirst())
        let query = Dictionary(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .map { ($0.name, $0.value ?? "") } ?? [], uniquingKeysWith: { $1 })
        let uuid = { (index: Int) in path.indices.contains(index) ? UUID(uuidString: path[index]) : nil }

        switch (method, path.first ?? "", path.count) {
        case ("GET", "health", 1):
            return .json(HealthResponse(status: "ok", instanceName: Self.instanceName, apiVersion: API.version))
        case ("POST", "auth", 2):
            return .json(AuthResponse(token: Self.token, user: me))
        case (_, "me", 1):
            return profile(method, body: body)
        case (_, "me", 2):
            return avatar(method, body: body)
        case ("GET", "config", 1):
            return .json(InstanceConfig(instanceName: Self.instanceName, reactionEmojis: API.defaultReactionEmojis,
                                        momentWindow: .default))
        case ("GET", "users", 1):
            return .json([me] + people.filter { !blockedIDs.contains($0.id) })
        case (_, "friends", 1):
            return .json(friendsOverview)
        case (_, "friends", 2):
            guard let id = uuid(1) else { break }
            return befriend(method, id)
        case ("GET", "blocks", 1):
            return .json(people.filter { blockedIDs.contains($0.id) })
        case (_, "blocks", 2):
            guard let id = uuid(1) else { break }
            block(method, id)
            return .noContent
        case ("POST", "reports", 1):
            return Reply(status: 201)
        case ("GET", "inbox", 1):
            return .json(InboxPage(events: [], cursor: String(Date.now.timeIntervalSince1970)))
        case ("GET", "moment-time", 1):
            return .json(momentTime)
        case ("GET", "streaks", 1):
            return .json(streaks)
        case ("GET", "takeout", 1):
            return .error(404, String(localized: "There's nothing to download in the demo."))
        case (_, "moments", _):
            return moments(method, path: path, id: uuid(1), body: body, request: request)
        case ("GET", "feed", 1):
            return feed(query)
        case (_, "public-moments", _):
            return publicMomentsRoute(method, path: path, id: uuid(1), body: body, request: request)
        case (_, "memories", _):
            return memoriesRoute(method, path: path, id: uuid(1), body: body, request: request)
        case ("GET", "demo", 3):
            return .jpeg(uploads[url.path()])
        default:
            break
        }
        return .error(404, "Not found")
    }

    // MARK: People

    private func profile(_ method: String, body: Data?) -> Reply {
        switch method {
        case "PATCH":
            if let update = decode(UpdateProfileRequest.self, body) {
                let name = update.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { me.displayName = name }
            }
            return .json(me)
        case "DELETE":
            return .noContent
        default:
            return .json(me)
        }
    }

    private func avatar(_ method: String, body: Data?) -> Reply {
        if method == "PUT", let body {
            let path = "/api/demo/avatar/\(UUID().uuidString)"
            uploads[path] = body
            me.avatarPath = path
        } else if method == "DELETE" {
            me.avatarPath = nil
        }
        return .json(me)
    }

    private var friendsOverview: FriendsOverview {
        let byName = { (ids: Set<UUID>) in
            self.people.filter { ids.contains($0.id) }
                .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        }
        return FriendsOverview(friends: byName(friendIDs), incoming: byName(incomingIDs), outgoing: byName(outgoingIDs))
    }

    private func befriend(_ method: String, _ id: UUID) -> Reply {
        guard let person = people.first(where: { $0.id == id }) else { return .error(404, "Not found") }
        if method == "POST" {
            guard !blockedIDs.contains(id) else { return .error(403, String(localized: "You can't add this person.")) }
            if incomingIDs.remove(id) != nil { friendIDs.insert(id) } else if !friendIDs.contains(id) { outgoingIDs.insert(id) }
        } else {
            friendIDs.remove(id)
            incomingIDs.remove(id)
            outgoingIDs.remove(id)
        }
        let status: FriendshipStatus = friendIDs.contains(id) ? .friends
            : outgoingIDs.contains(id) ? .outgoing : incomingIDs.contains(id) ? .incoming : .none
        return .json(ProfileDTO(user: person, postCount: 0, friendCount: 4, friendship: status))
    }

    private func block(_ method: String, _ id: UUID) {
        if method == "POST" {
            blockedIDs.insert(id)
            friendIDs.remove(id)
            incomingIDs.remove(id)
            outgoingIDs.remove(id)
            received.removeAll { $0.sender.id == id }
        } else {
            blockedIDs.remove(id)
        }
    }

    // MARK: Moments

    private var startOfToday: Date { Calendar.current.startOfDay(for: .now) }

    private var hasPostedToday: Bool { sent.contains { $0.createdAt >= startOfToday } }

    /// Today at 13:37 and tomorrow at 11:04, on this iPhone's clock.
    private var momentTime: MomentTimeDTO {
        let calendar = Calendar.current
        let today = calendar.date(bySettingHour: 13, minute: 37, second: 0, of: .now)!
        let tomorrow = calendar.date(bySettingHour: 11, minute: 4, second: 0, of: calendar.date(byAdding: .day, value: 1, to: .now)!)!
        return MomentTimeDTO(today: today, tomorrow: tomorrow)
    }

    private var streaks: [StreakDTO] {
        let counts = [12, 4, 27, 2]
        return people.filter { friendIDs.contains($0.id) }.enumerated().map { index, friend in
            StreakDTO(friend: friend, count: counts[index % counts.count], sentToday: hasPostedToday,
                      receivedToday: received.contains { $0.sender.id == friend.id && $0.createdAt >= startOfToday },
                      graceUsedThisWeek: false)
        }
    }

    private func moments(_ method: String, path: [String], id: UUID?, body: Data?, request: URLRequest) -> Reply {
        if path.count == 1 {
            if method == "POST" { return sendMoment(body: body, request: request) }
            let posted = hasPostedToday
            let visible = received.filter { $0.expiresAt > .now }.map { moment in
                var moment = moment
                moment.isLocked = !posted && moment.createdAt >= startOfToday
                if moment.isLocked {
                    moment.backPath = nil
                    moment.frontPath = nil
                    moment.location = nil
                } else {
                    moment.social = social(moment.id)
                }
                return moment
            }
            let mine = sent.filter { $0.expiresAt > .now }.map { moment in
                var moment = moment
                moment.social = social(moment.id)
                return moment
            }
            return .json(MomentsFeed(hasPostedToday: posted, received: visible, sent: mine))
        }
        guard let id, path.count >= 3 else { return .error(404, "Not found") }
        switch (method, path[2]) {
        case ("GET", "back"), ("GET", "front"):
            return .jpeg(storedPhoto(at: API.Path.moment(id) + "/" + path[2]))
        case ("POST", "view"), ("POST", "screenshot"):
            return .noContent
        case ("GET", "social"):
            return .json(social(id))
        case ("PUT", "reaction"):
            guard let emoji = decode(ReactionRequest.self, body)?.emoji else { return .error(400, "Bad request") }
            reactions[id, default: [:]][me.id] = emoji
            return .json(social(id))
        case ("DELETE", "reaction"):
            reactions[id]?[me.id] = nil
            return .json(social(id))
        case ("GET", "reactions"):
            let byID = Dictionary(uniqueKeysWithValues: ([me] + people).map { ($0.id, $0) })
            return .json((reactions[id] ?? [:]).compactMap { userID, emoji in
                byID[userID].flatMap { blockedIDs.contains($0.id) ? nil : ReactionDTO(user: $0, emoji: emoji) }
            }.sorted { $0.user.displayName < $1.user.displayName })
        case ("GET", "comments"):
            return .json(visibleComments(id))
        case ("POST", "comments"):
            let text = decode(CreateCommentRequest.self, body)?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard (1...API.Limits.maxCommentLength).contains(text.count) else {
                return .error(400, String(localized: "Comments need 1–\(API.Limits.maxCommentLength) characters."))
            }
            let comment = CommentDTO(id: UUID(), postID: id, author: me, text: text, createdAt: .now)
            comments[id, default: []].append(comment)
            return .json(comment)
        case ("DELETE", "comments"):
            guard path.count == 4, let commentID = UUID(uuidString: path[3]) else { break }
            comments[id]?.removeAll { $0.id == commentID }
            return .noContent
        default:
            break
        }
        return .error(404, "Not found")
    }

    private func visibleComments(_ id: UUID) -> [CommentDTO] {
        (comments[id] ?? []).filter { !blockedIDs.contains($0.author.id) }.sorted { $0.createdAt < $1.createdAt }
    }

    private func social(_ id: UUID) -> MomentSocial {
        let all = (reactions[id] ?? [:]).filter { !blockedIDs.contains($0.key) }
        let counts = Dictionary(grouping: all.values, by: { $0 }).mapValues(\.count)
        return MomentSocial(reactions: counts.map { ReactionCount(emoji: $0.key, count: $0.value) }
                                .sorted { ($0.count, $0.emoji) > ($1.count, $1.emoji) },
                            myReaction: all[me.id], commentCount: visibleComments(id).count)
    }

    /// Your moment goes "out" to your friends; a little later two of them answer, so the conversation
    /// has something in it. Sharing also unlocks today's moments from friends.
    private func sendMoment(body: Data?, request: URLRequest) -> Reply {
        let form = Self.multipart(body, request: request)
        guard let payload = form["payload"].flatMap({ decode(CreateMomentRequest.self, $0) }),
              let back = form["back"], let front = form["front"]
        else { return .error(400, "Bad request") }
        let id = payload.clientID ?? UUID()
        if let existing = sent.first(where: { $0.id == id }) { return .json(existing) }
        uploads[API.Path.moment(id) + "/back"] = back
        uploads[API.Path.moment(id) + "/front"] = front
        let recipients = people.filter {
            friendIDs.contains($0.id) && (payload.allFriends == true || payload.recipientIDs.contains($0.id))
        }
        let moment = MomentDTO(id: id, sender: me, caption: payload.caption, createdAt: .now,
                               expiresAt: .now.addingTimeInterval(API.Moments.lifetime), isLocked: false,
                               backPath: API.Path.moment(id) + "/back", frontPath: API.Path.moment(id) + "/front",
                               recipients: recipients.map { MomentRecipientDTO(user: $0, viewedAt: nil, screenshotAt: nil) },
                               layout: payload.layout, location: payload.location, social: MomentSocial())
        sent.insert(moment, at: 0)

        if let first = recipients.first {
            Task {
                try? await Task.sleep(for: .seconds(3))
                self.reactions[id, default: [:]][first.id] = "😍"
                if let second = recipients.dropFirst().first {
                    self.comments[id, default: []].append(self.comment(on: id, by: second, "Nice one!", minutesAgo: 0))
                }
                if let index = self.sent.firstIndex(where: { $0.id == id }) {
                    self.sent[index].recipients = recipients.map { MomentRecipientDTO(user: $0, viewedAt: .now, screenshotAt: nil) }
                }
            }
        }
        return .json(moment)
    }

    // MARK: Public moments

    private func feed(_ query: [String: String]) -> Reply {
        let visibleFrom = Date.now
        var items = publicMoments.filter { moment in
            moment.owner.id == me.id
                || (friendIDs.contains(moment.owner.id) && moment.visibleToFriendsFrom <= visibleFrom)
        }
        if let user = query["user"].flatMap(UUID.init(uuidString:)) { items = items.filter { $0.owner.id == user } }
        if let before = query["before"].flatMap(UUID.init(uuidString:)) {
            guard let index = items.firstIndex(where: { $0.id == before }) else {
                return .json(PublicFeedPage(items: [], nextCursor: nil))
            }
            items = Array(items[(index + 1)...])
        }
        let limit = query["limit"].flatMap(Int.init) ?? API.PublicMoments.pageSize
        let page = items.prefix(limit).map { moment in
            var moment = moment
            moment.social = social(moment.id)
            return moment
        }
        let next = items.count > limit ? page.last?.id.uuidString : nil
        return .json(PublicFeedPage(items: Array(page), nextCursor: next))
    }

    private func publicMomentsRoute(_ method: String, path: [String], id: UUID?, body: Data?, request: URLRequest) -> Reply {
        switch (method, path.count) {
        case ("GET", 1):
            return .json(publicMoments.filter { $0.owner.id == me.id }.map(\.id))
        case ("POST", 1):
            let form = Self.multipart(body, request: request)
            guard let payload = form["payload"].flatMap({ decode(MakePublicRequest.self, $0) }),
                  let image = form["image"], let thumb = form["thumb"]
            else { return .error(400, "Bad request") }
            uploads[API.Path.publicMomentFile(payload.id, "image")] = image
            uploads[API.Path.publicMomentFile(payload.id, "thumb")] = thumb
            if let existing = publicMoments.first(where: { $0.id == payload.id }) { return .json(existing) }
            let moment = publicMoment(payload.id, owner: me, caption: payload.caption, takenAt: payload.takenAt,
                                      location: payload.location)
            publicMoments.append(moment)
            publicMoments.sort { $0.takenAt > $1.takenAt }
            return .json(moment)
        case ("DELETE", 2):
            publicMoments.removeAll { $0.id == id && $0.owner.id == me.id }
            return .noContent
        case ("GET", 3):
            guard let id else { break }
            return .jpeg(storedPhoto(at: API.Path.publicMomentFile(id, path[2])))
        default:
            break
        }
        return .error(404, "Not found")
    }

    // MARK: Memories backup

    private func memoriesRoute(_ method: String, path: [String], id: UUID?, body: Data?, request: URLRequest) -> Reply {
        switch (method, path.count) {
        case ("GET", 1):
            return .json(memories.sorted { $0.takenAt < $1.takenAt })
        case ("POST", 1):
            let form = Self.multipart(body, request: request)
            guard let memory = form["payload"].flatMap({ decode(MemoryDTO.self, $0) }) else { return .error(400, "Bad request") }
            for variant in API.Memories.variants {
                if let data = form[variant] { uploads[API.Path.memoryFile(memory.id, variant)] = data }
            }
            if !memories.contains(where: { $0.id == memory.id }) { memories.append(memory) }
            return .json(memory)
        case ("DELETE", 2):
            memories.removeAll { $0.id == id }
            publicMoments.removeAll { $0.id == id }
            return .noContent
        case ("PATCH", 2):
            guard let memory = memories.first(where: { $0.id == id }) else { break }
            return .json(memory)
        case ("GET", 3):
            guard let id else { break }
            return .jpeg(storedPhoto(at: API.Path.memoryFile(id, path[2])))
        default:
            break
        }
        return .error(404, "Not found")
    }

    // MARK: Plumbing

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
        data.flatMap { try? API.makeDecoder().decode(T.self, from: $0) }
    }

    /// The parts of a `multipart/form-data` body by name.
    private static func multipart(_ body: Data?, request: URLRequest) -> [String: Data] {
        guard let body,
              let type = request.value(forHTTPHeaderField: "Content-Type"),
              let boundary = type.components(separatedBy: "boundary=").last
        else { return [:] }
        let separator = Data("--\(boundary)".utf8)
        let headerEnd = Data("\r\n\r\n".utf8)
        var parts: [String: Data] = [:]
        var cursor = body.startIndex
        while let start = body.range(of: separator, in: cursor..<body.endIndex) {
            guard let next = body.range(of: separator, in: start.upperBound..<body.endIndex) else { break }
            let part = body[start.upperBound..<next.lowerBound]
            if let split = part.range(of: headerEnd) {
                let headers = String(decoding: part[part.startIndex..<split.lowerBound], as: UTF8.self)
                var content = part[split.upperBound..<part.endIndex]
                if content.suffix(2) == Data("\r\n".utf8) { content = content.dropLast(2) }
                if let name = headers.firstMatch(of: /name="([^"]+)"/)?.1 {
                    parts[String(name)] = Data(content)
                }
            }
            cursor = next.lowerBound
        }
        return parts
    }

    // MARK: Photos

    private func storedPhoto(at path: String) -> Data? {
        uploads[path] ?? rendered[path]
    }

    /// An uploaded photo, or a sample one (drawn once, then kept).
    private func photo(at path: String) async -> Data? {
        if let stored = storedPhoto(at: path) { return stored }
        guard let sample = samples[path] else { return nil }
        let data = await Self.render(sample)
        rendered[path] = data
        return data
    }

    @concurrent
    private nonisolated static func render(_ sample: Sample) async -> Data {
        switch sample {
        case let .back(picture): MomentComposer.jpeg(DemoPhotos.back(picture), maxPixel: 1200)
        case let .front(picture): MomentComposer.jpeg(DemoPhotos.front(picture), maxPixel: 600)
        case let .composite(picture, thumbnail):
            MomentComposer.jpeg(MomentComposer.composite(back: DemoPhotos.back(picture), front: DemoPhotos.front(picture),
                                                         height: thumbnail ? 400 : 1200),
                                maxPixel: thumbnail ? 400 : 1200)
        }
    }
}

/// Sample photos for the demo: a sky, a sun and something in front, in a few colour moods; the "selfie"
/// is a smiley on a soft gradient. Drawn, so the app needs no photo assets and nobody's pictures.
nonisolated enum DemoPhotos {
    private static let moods: [(top: UIColor, bottom: UIColor)] = [
        (UIColor(red: 0.98, green: 0.62, blue: 0.38, alpha: 1), UIColor(red: 0.55, green: 0.24, blue: 0.52, alpha: 1)),
        (UIColor(red: 0.45, green: 0.74, blue: 0.98, alpha: 1), UIColor(red: 0.18, green: 0.42, blue: 0.70, alpha: 1)),
        (UIColor(red: 0.62, green: 0.86, blue: 0.62, alpha: 1), UIColor(red: 0.16, green: 0.46, blue: 0.36, alpha: 1)),
        (UIColor(red: 0.99, green: 0.84, blue: 0.48, alpha: 1), UIColor(red: 0.92, green: 0.44, blue: 0.32, alpha: 1)),
        (UIColor(red: 0.74, green: 0.68, blue: 0.96, alpha: 1), UIColor(red: 0.30, green: 0.26, blue: 0.58, alpha: 1)),
        (UIColor(red: 0.56, green: 0.90, blue: 0.92, alpha: 1), UIColor(red: 0.10, green: 0.50, blue: 0.62, alpha: 1)),
    ]

    private static let scenes = ["mountain.2.fill", "sailboat.fill", "tree.fill", "cup.and.saucer.fill", "building.2.fill",
                                 "bicycle", "leaf.fill", "pawprint.fill", "fork.knife", "beach.umbrella.fill",
                                 "tent.fill", "camera.macro"]

    static func back(_ picture: Int) -> UIImage {
        let size = CGSize(width: 900, height: 1200)
        let mood = moods[picture % moods.count]
        return draw(size, top: mood.top, bottom: mood.bottom) { context in
            // The sun.
            let sun = CGRect(x: size.width * (0.55 + Double(picture % 3) * 0.1), y: size.height * 0.16, width: 190, height: 190)
            UIColor.white.withAlphaComponent(0.55).setFill()
            context.fillEllipse(in: sun)
            // The thing in front, big and dark like a silhouette.
            let name = scenes[picture % scenes.count]
            let configuration = UIImage.SymbolConfiguration(pointSize: 420, weight: .regular)
            if let symbol = UIImage(systemName: name, withConfiguration: configuration)?
                .withTintColor(UIColor.black.withAlphaComponent(0.42), renderingMode: .alwaysOriginal) {
                let width = size.width * 0.78
                let height = width * symbol.size.height / symbol.size.width
                symbol.draw(in: CGRect(x: (size.width - width) / 2, y: size.height - height - 110, width: width, height: height))
            }
        }
    }

    static func front(_ picture: Int) -> UIImage {
        let size = CGSize(width: 450, height: 600)
        let mood = moods[(picture + 3) % moods.count]
        return draw(size, top: mood.bottom, bottom: mood.top) { _ in
            let configuration = UIImage.SymbolConfiguration(pointSize: 260, weight: .regular)
            if let face = UIImage(systemName: "face.smiling.inverse", withConfiguration: configuration)?
                .withTintColor(UIColor.white.withAlphaComponent(0.9), renderingMode: .alwaysOriginal) {
                let width = size.width * 0.62
                face.draw(in: CGRect(x: (size.width - width) / 2, y: size.height * 0.3, width: width, height: width))
            }
        }
    }

    private static func draw(_ size: CGSize, top: UIColor, bottom: UIColor, _ content: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1]) {
                context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width * 0.3, y: size.height),
                                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            content(context)
        }
    }
}
