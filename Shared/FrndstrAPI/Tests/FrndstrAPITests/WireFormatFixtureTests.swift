import Foundation
import Testing
@testable import FrndstrAPI

// Fixtures of the JSON on the wire as of build 7 / API level 2 (M10.1), with only the fields that were
// required then. Released apps keep decoding exactly this, so if one of these fails, a change broke
// apps already on people's phones: make the new field optional, or keep the old one, instead of
// editing the fixture. See the compatibility rules in docs/PLAN.md (Decisions).

private let user = #"{"id":"0B2D3E4F-1111-4A5B-8C9D-000000000001","username":"anna","displayName":"Anna","createdAt":"2026-12-01T09:30:00Z"}"#

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try API.makeDecoder().decode(T.self, from: Data(json.utf8))
}

@Suite struct WireFormatFixtureTests {
    @Test func health() throws {
        let health = try decode(HealthResponse.self, #"{"status":"ok","instanceName":"Family","apiVersion":2}"#)
        #expect(health.apiVersion == 2)
    }

    @Test func userAndFriends() throws {
        let anna = try decode(UserDTO.self, user)
        #expect(anna.username == "anna" && anna.avatarPath == nil && anna.isAdmin == nil)
        let overview = try decode(FriendsOverview.self, #"{"friends":[\#(user)],"incoming":[],"outgoing":[]}"#)
        #expect(overview.friends == [anna])
    }

    @Test func config() throws {
        let config = try decode(InstanceConfig.self, #"{"instanceName":"Family","reactionEmojis":["❤️","😂"]}"#)
        #expect(config.momentWindow == nil)
    }

    @Test func liveMoments() throws {
        let locked = try decode(MomentDTO.self, #"""
            {"id":"0B2D3E4F-2222-4A5B-8C9D-000000000002","sender":\#(user),
             "createdAt":"2026-12-19T12:00:00Z","expiresAt":"2026-12-20T12:00:00Z","isLocked":true}
            """#)
        #expect(locked.isLocked && locked.backPath == nil && locked.location == nil)

        let open = try decode(MomentDTO.self, #"""
            {"id":"0B2D3E4F-2222-4A5B-8C9D-000000000003","sender":\#(user),"caption":"Lunch",
             "createdAt":"2026-12-19T12:00:00Z","expiresAt":"2026-12-20T12:00:00Z","isLocked":false,
             "backPath":"/api/moments/x/back","frontPath":"/api/moments/x/front",
             "location":{"latitude":53.55,"longitude":9.99,"placeName":"Hamburg, Germany"}}
            """#)
        #expect(open.caption == "Lunch" && open.location?.placeName == "Hamburg, Germany")
    }

    @Test func publicFeed() throws {
        let page = try decode(PublicFeedPage.self, #"""
            {"items":[{"id":"0B2D3E4F-3333-4A5B-8C9D-000000000004","owner":\#(user),
                       "takenAt":"2026-12-10T08:00:00Z","imagePath":"/api/public-moments/x/image",
                       "thumbnailPath":"/api/public-moments/x/thumb"}]}
            """#)
        #expect(page.items.count == 1 && page.nextCursor == nil && page.items[0].caption == nil)
    }

    @Test func streaks() throws {
        let streaks = try decode([StreakDTO].self, #"""
            [{"friend":\#(user),"count":4,"sentToday":true,"receivedToday":false,"graceUsedThisWeek":false}]
            """#)
        #expect(streaks[0].count == 4 && streaks[0].isAtRisk)
    }

    /// A newer server's event type must not stop this build from reading the rest of the inbox.
    @Test func unknownEventTypesDontBreakTheInbox() throws {
        let page = try decode(InboxPage.self, #"""
            {"events":[{"id":"0B2D3E4F-4444-4A5B-8C9D-000000000005","type":"somethingNew","createdAt":"2026-12-20T08:00:00Z"},
                       {"id":"0B2D3E4F-4444-4A5B-8C9D-000000000006","type":"comment","refID":"0B2D3E4F-2222-4A5B-8C9D-000000000002",
                        "text":"Nice","createdAt":"2026-12-20T08:01:00Z","aboutMoment":true}],
             "cursor":"1"}
            """#)
        #expect(page.events.map(\.type) == [.unknown, .comment])
        #expect(page.events[1].aboutMoment == true)
    }

    @Test func momentSocialPredictsReactionChanges() {
        let start = MomentSocial(reactions: [ReactionCount(emoji: "🔥", count: 2)], myReaction: "🔥", commentCount: 1)
        let switched = start.applying("❤️")
        #expect(switched.myReaction == "❤️" && switched.totalReactions == 2 && switched.commentCount == 1)
        #expect(Set(switched.reactions) == [ReactionCount(emoji: "🔥", count: 1), ReactionCount(emoji: "❤️", count: 1)])
        #expect(switched.applying(nil).reactions == [ReactionCount(emoji: "🔥", count: 1)])
    }

    /// What build 7 sends: the server must keep accepting it.
    @Test func requestsFromBuild7() throws {
        let moment = try decode(CreateMomentRequest.self, #"{"recipientIDs":["0B2D3E4F-1111-4A5B-8C9D-000000000001"]}"#)
        #expect(moment.recipientIDs.count == 1)
        let publish = try decode(MakePublicRequest.self, #"{"id":"0B2D3E4F-3333-4A5B-8C9D-000000000004","takenAt":"2026-12-10T08:00:00Z"}"#)
        #expect(publish.caption == nil && publish.location == nil)
    }
}
