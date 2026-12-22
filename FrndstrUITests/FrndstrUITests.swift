import XCTest

/// The core flows, against the demo server: start it with `server/scripts/demo.sh` (port 8090, demo / demodemo).
/// The app signs in by itself (`-uiTestDemoLogin`) and opens a tab directly (`-uiTestTab`), see `UITestLaunch`.
/// Tests leave public/private as they find it or don't depend on it, so they can run again any time;
/// only `testDeletingPublicMemoryMakesItPrivate` uses up one demo memory per run (`demo.sh --reset` brings them back).
final class FrndstrUITests: XCTestCase {
    private static let bundleID = "cloud.mallwitz.frndstr"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: Tabs

    @MainActor
    func testFourTabs() throws {
        let app = launch(.moments)
        let tabs = app.tabBars.buttons
        XCTAssertEqual(tabs.count, 4)
        for name in ["Moments", "Friends", "Journal", "Settings"] {
            XCTAssertTrue(tabs[name].exists, "\(name) tab missing")
        }
    }

    // MARK: Friends

    @MainActor
    func testFilterByFriendAndBack() throws {
        let app = launch(.friends)
        let cards = publicMomentCards(in: app)
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 20))

        let ben = bubble("Ben", in: app)
        ben.tap()
        waitUntil("Ben's bubble is selected and only Ben's moments show") {
            ben.isSelected && !headers(of: cards).isEmpty && headers(of: cards).allSatisfy { $0.hasPrefix("Ben,") }
        }

        ben.tap()
        waitUntil("everyone's moments show again") {
            !ben.isSelected && headers(of: cards).contains { !$0.hasPrefix("Ben,") }
        }
    }

    @MainActor
    func testFeedLoadsMoreWhileScrollingAndRefreshes() throws {
        let app = launch(.friends)
        let cards = publicMomentCards(in: app)
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 20))

        // Pull to refresh: the feed is still there afterwards, no error.
        let scroll = app.scrollViews.firstMatch
        scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.1, thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Couldn't load"].exists)

        // One page is 12 (`API.PublicMoments.pageSize`); the demo seed has more, so scrolling must load page two.
        var seen = Set<String>()
        for _ in 0..<40 where seen.count <= 12 {
            seen.formUnion(headers(of: cards))
            scroll.swipeUp(velocity: .fast)
        }
        seen.formUnion(headers(of: cards))
        XCTAssertGreaterThan(seen.count, 12, "only \(seen.count) public moments after scrolling to the end")
    }

    @MainActor
    func testAddFriendsOpens() throws {
        let app = launch(.friends)
        let add = app.buttons["addFriendsButton"]
        XCTAssertTrue(add.waitForExistence(timeout: 20))
        // "+" is pinned on the right, so it's on screen no matter how many friends there are.
        XCTAssertTrue(app.windows.firstMatch.frame.contains(add.frame))
        add.tap()
        // The friends list: requests to accept or people to add.
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'accept-' OR identifier BEGINSWITH 'add-'"))
        XCTAssertTrue(row.firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    func testMakeOwnCardPrivateFromFeed() throws {
        let app = launch(.journal)
        // Make sure there's one of your own to make private.
        openNewestSingleMemory(in: app)
        if togglePublic(in: app) == "Make private" { _ = togglePublic(in: app) }
        closeMemory(in: app)

        app.tabBars.buttons["Friends"].tap()
        bubble("You", in: app).tap()
        let cards = publicMomentCards(in: app)
        waitUntil("only your own public moments show") {
            !headers(of: cards).isEmpty && headers(of: cards).allSatisfy { $0.hasPrefix("You,") }
        }
        let before = headers(of: cards)

        let card = cards.firstMatch
        let header = card.staticTexts.firstMatch.label
        card.buttons["publicMomentMenu"].tap()
        let makePrivate = app.buttons["togglePublicButton"].firstMatch
        XCTAssertTrue(makePrivate.waitForExistence(timeout: 5))
        XCTAssertEqual(makePrivate.label, "Make private")
        makePrivate.tap()

        waitUntil("the card is gone from the feed") {
            let now = headers(of: cards)
            return !now.contains(header) && now.count == before.count - 1
                || before.count == 1 && app.descendants(matching: .any)["publicFeedEmpty"].exists
        }
    }

    /// Tapping a friend's name on a moment opens the Friends tab with them selected (M10c).
    @MainActor
    func testTappingAFriendShowsTheirMomentsInFriends() throws {
        let app = launch(.moments)
        let sender = app.buttons["momentSenderLink"].firstMatch
        XCTAssertTrue(sender.waitForExistence(timeout: 20), "no moment from a friend in the demo data")
        let name = sender.label.components(separatedBy: ",").first ?? ""
        sender.tap()

        XCTAssertTrue(app.tabBars.buttons["Friends"].isSelected)
        let bubble = bubble(name, in: app)
        waitUntil("\(name) is selected in the friends bar") { bubble.isSelected }
    }

    // MARK: Reactions & comments (M10.3)

    /// On a friend's public moment: react, comment, see it in the thread, and take both back again.
    @MainActor
    func testReactAndCommentOnAPublicMoment() throws {
        let app = launch(.friends)
        let cards = publicMomentCards(in: app)
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 20))
        // A friend's card (not your own "You, …").
        let card = try XCTUnwrap(cards.allElementsBoundByIndex.first { !$0.staticTexts.firstMatch.label.hasPrefix("You,") },
                                 "no friend's public moment in the demo feed")

        // React with the first emoji of the palette, then take it back.
        let react = card.buttons["momentReactButton"]
        XCTAssertTrue(react.waitForExistence(timeout: 5))
        let before = react.label
        react.tap()
        let emoji = app.popovers.buttons.firstMatch
        XCTAssertTrue(emoji.waitForExistence(timeout: 5))
        let picked = emoji.label
        emoji.tap()
        if before == "Your reaction \(picked)" {
            // It was already ours, so that took it back; pick it again.
            waitUntil("the reaction is gone") { react.label == "React" }
            react.tap()
            app.popovers.buttons[picked].tap()
        }
        waitUntil("the button shows the new reaction") { react.label == "Your reaction \(picked)" }

        // Comment, see it in the conversation, delete it again.
        card.buttons["momentCommentsButton"].tap()
        let field = app.textFields["commentField"].exists ? app.textFields["commentField"] : app.textViews["commentField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let text = "UI test \(Int.random(in: 1000...9999))"
        field.tap()
        field.typeText(text)
        app.buttons["sendCommentButton"].tap()
        let comment = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(comment.waitForExistence(timeout: 10))
        comment.press(forDuration: 1)
        app.buttons["Delete"].firstMatch.tap()
        waitUntil("the comment is gone") { !comment.exists }
        app.buttons["Done"].firstMatch.tap()

        // Leave the reaction as it was.
        if !before.hasPrefix("Your reaction") {
            react.tap()
            app.popovers.buttons[picked].tap()
            waitUntil("the reaction is taken back") { react.label == "React" }
        }
    }

    // MARK: Account (M11)

    /// Settings › Delete account asks for the password; a wrong one keeps the account and says why.
    @MainActor
    func testDeleteAccountNeedsThePassword() throws {
        let app = launch(.settings)
        let delete = app.buttons["deleteAccountButton"]
        for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        let password = app.secureTextFields["deleteAccountPassword"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        password.tap()
        password.typeText("not-the-password")
        app.buttons["confirmDeleteAccountButton"].tap()
        XCTAssertTrue(app.staticTexts["That's not your password."].waitForExistence(timeout: 10))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.tabBars.buttons["Settings"].exists, "still signed in")
    }

    // MARK: Demo mode (M11.3)

    /// "Try the demo" on the connect screen: sample friends, moments, the Friends feed and Journal, with
    /// no server at all; commenting works; leaving goes back to the connect screen.
    @MainActor
    func testTryTheBuiltInDemo() throws {
        let app = XCUIApplication(bundleIdentifier: Self.bundleID)
        app.launchArguments = ["-uiTestSignedOut"]
        app.launch()
        let tryDemo = app.buttons["tryDemoButton"]
        XCTAssertTrue(tryDemo.waitForExistence(timeout: 20))
        tryDemo.tap()

        // Moments: friends' moments, today's still locked.
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["momentSenderLink"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["lockedMoment"].firstMatch.exists)

        // Friends: public moments with conversations; add a comment to one.
        app.tabBars.buttons["Friends"].tap()
        let cards = publicMomentCards(in: app)
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 10))
        let card = try XCTUnwrap(cards.allElementsBoundByIndex.first { !$0.staticTexts.firstMatch.label.hasPrefix("You,") })
        card.buttons["momentCommentsButton"].tap()
        let field = app.textFields["commentField"].exists ? app.textFields["commentField"] : app.textViews["commentField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Hello from the demo")
        app.buttons["sendCommentButton"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Hello from the demo'")).firstMatch
            .waitForExistence(timeout: 10))
        app.buttons["Done"].firstMatch.tap()

        // Journal: the sample memories come "back from the backup".
        app.tabBars.buttons["Journal"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "memoryDay").firstMatch.waitForExistence(timeout: 20))

        // Leaving the demo goes back to the start.
        app.tabBars.buttons["Settings"].tap()
        let leave = app.buttons["logoutButton"]
        for _ in 0..<6 where !leave.isHittable { app.swipeUp() }
        leave.tap()
        app.buttons["Leave the demo"].firstMatch.tap()
        XCTAssertTrue(tryDemo.waitForExistence(timeout: 10))
    }

    // MARK: Report & block (M11.2)

    /// A friend's public moment can be reported from its "…" menu.
    @MainActor
    func testReportAFriendsPublicMoment() throws {
        let app = launch(.friends)
        let cards = publicMomentCards(in: app)
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 20))
        let card = try XCTUnwrap(cards.allElementsBoundByIndex.first { !$0.staticTexts.firstMatch.label.hasPrefix("You,") },
                                 "no friend's public moment in the demo feed")
        card.buttons["publicMomentMenu"].tap()
        let report = app.buttons["Report…"]
        XCTAssertTrue(report.waitForExistence(timeout: 5))
        report.tap()
        let spam = app.buttons["Spam"]
        XCTAssertTrue(spam.waitForExistence(timeout: 5))
        spam.tap()
        XCTAssertTrue(app.staticTexts["Thanks for reporting"].waitForExistence(timeout: 10))
        app.buttons["OK"].tap()
    }

    /// Blocking Emil (who asked to be friends) drops his request; Settings › Blocked people unblocks him.
    /// Emil sends his request again at the end, so the demo data stays as it was.
    @MainActor
    func testBlockAndUnblockSomeone() async throws {
        let app = launch(.friends)
        app.buttons["addFriendsButton"].tap()
        let accept = app.buttons["accept-emil"]
        XCTAssertTrue(accept.waitForExistence(timeout: 15), "Emil's request is missing (demo.sh --reset)")
        addTeardownBlock { try? await Self.requestFriendship(from: "emil", to: "demo") }

        app.staticTexts["Emil"].firstMatch.press(forDuration: 1)
        app.buttons["Block Emil"].tap()
        let confirm = app.buttons["Block"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(accept.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.buttons["add-emil"].exists, "blocked people aren't offered to add")

        app.tabBars.buttons["Settings"].tap()
        app.buttons["blockedPeopleLink"].tap()
        let unblock = app.buttons["unblock-emil"]
        XCTAssertTrue(unblock.waitForExistence(timeout: 10))
        unblock.tap()
        XCTAssertTrue(unblock.waitForNonExistence(timeout: 10))
    }

    /// Signs in as `username` over the API (all demo accounts use "demodemo") and sends `other` a friend request.
    private static func requestFriendship(from username: String, to other: String) async throws {
        let base = URL(string: "http://localhost:8090/api")!
        func request(_ path: String, method: String = "GET", token: String? = nil, json: [String: String]? = nil) async throws -> Data {
            var request = URLRequest(url: base.appending(path: path))
            request.httpMethod = method
            request.setValue("99999", forHTTPHeaderField: "Frndstr-Build")
            if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            if let json {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONSerialization.data(withJSONObject: json)
            }
            return try await URLSession.shared.data(for: request).0
        }
        let login = try JSONSerialization.jsonObject(
            with: try await request("auth/login", method: "POST", json: ["username": username, "password": "demodemo"])) as? [String: Any]
        let token = try XCTUnwrap(login?["token"] as? String)
        let users = try JSONSerialization.jsonObject(with: try await request("users", token: token)) as? [[String: Any]]
        let id = try XCTUnwrap(users?.first { $0["username"] as? String == other }?["id"] as? String)
        _ = try await request("friends/\(id)", method: "POST", token: token)
    }

    // MARK: Journal

    @MainActor
    func testJournalMakePublicFromMenu() throws {
        let app = launch(.journal)
        openNewestSingleMemory(in: app)
        let status = app.staticTexts["memoryStatus"]

        // Start from private, whatever the last run left.
        if togglePublic(in: app) == "Make private" {
            waitUntil("it says it's private again") { status.exists && status.label.hasPrefix("Private again") }
            XCTAssertFalse(app.descendants(matching: .any)["publicBadge"].exists)
            XCTAssertEqual(togglePublic(in: app), "Make public")
        }
        waitUntil("it says it's public and shows the badge") {
            status.exists && status.label.hasPrefix("Public.") && app.descendants(matching: .any)["publicBadge"].exists
        }
        // The menu now offers the way back.
        app.buttons["memoryMenu"].tap()
        XCTAssertEqual(app.buttons["togglePublicButton"].firstMatch.label, "Make private")
    }

    @MainActor
    func testJournalPlayerOffersMakePublicOrPrivate() throws {
        let app = launch(.journal)
        let play = app.buttons.matching(identifier: "playMonthButton").allElementsBoundByIndex.last { $0.isHittable }
        try XCTUnwrap(play, "no month to play").tap()

        let more = app.buttons["playerMoreButton"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        let toggle = app.buttons["togglePublicButton"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let wasPublic = toggle.label == "Make private"
        toggle.tap()

        // The result shows as an alert and holds playback.
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 15))
        XCTAssertTrue(alert.label.hasPrefix(wasPublic ? "Private again" : "Public."), "unexpected message: \(alert.label)")
        alert.buttons.firstMatch.tap()
        app.buttons["closePlayerButton"].tap()
    }

    /// Uses up one demo memory per run; skipped once only a few are left (`demo.sh --reset` restores them).
    @MainActor
    func testDeletingPublicMemoryMakesItPrivate() throws {
        let app = launch(.journal)
        let days = app.descendants(matching: .any).matching(identifier: "memoryDay")
        XCTAssertTrue(days.firstMatch.waitForExistence(timeout: 40))
        try XCTSkipIf(days.count < 4, "Only \(days.count) single memories left; run server/scripts/demo.sh --reset")

        openNewestSingleMemory(in: app)
        if togglePublic(in: app) == "Make private" { _ = togglePublic(in: app) }
        waitUntil("it's public") { app.descendants(matching: .any)["publicBadge"].exists }
        closeMemory(in: app)

        app.tabBars.buttons["Friends"].tap()
        bubble("You", in: app).tap()
        let cards = publicMomentCards(in: app)
        waitUntil("your own public moments show") {
            !headers(of: cards).isEmpty && headers(of: cards).allSatisfy { $0.hasPrefix("You,") }
        }
        let before = headers(of: cards).count

        app.tabBars.buttons["Journal"].tap()
        openNewestSingleMemory(in: app)
        app.buttons["memoryMenu"].tap()
        app.buttons["Delete memory"].tap()
        app.buttons["Delete"].firstMatch.tap()

        app.tabBars.buttons["Friends"].tap()
        let scroll = app.scrollViews.firstMatch
        waitUntil("the deleted memory is gone from Friends", timeout: 30) {
            scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.1, thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
            sleep(2)
            return headers(of: cards).count == before - 1
                || before == 1 && app.descendants(matching: .any)["publicFeedEmpty"].exists
        }
    }

    // MARK: Settings

    @MainActor
    func testEditProfileOpensAndCloses() throws {
        let app = launch(.settings)
        let edit = app.buttons["editProfileButton"]
        XCTAssertTrue(edit.waitForExistence(timeout: 20))
        edit.tap()
        let name = app.textFields["displayNameField"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Demo")
        app.buttons["Cancel"].tap()
        waitUntil("the sheet is closed") { !name.exists && edit.isHittable }
    }

    // MARK: Moments

    @MainActor
    func testCameraOpensAndCloses() throws {
        let app = launch(.moments)
        let plus = app.buttons["newMomentButton"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20))
        plus.tap()
        let close = app.buttons["closeCaptureButton"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        waitUntil("the camera is closed") { !close.exists && plus.isHittable }
    }

    // MARK: Helpers

    // MARK: Version gate (M10.1)

    /// With a minimum build above this one, the app swaps everything for the update screen; once the
    /// minimum is lowered, "Try again" brings the tabs back. Sets the minimum through the demo server's
    /// admin dashboard (demo is its admin) and always puts it back to 0.
    @MainActor
    func testUpdateScreenWhenServerNeedsNewerBuild() async throws {
        let app = launch(.moments)
        addTeardownBlock { try? await Self.setMinimumBuild(0) }
        try await Self.setMinimumBuild(99_999)

        // The Friends tab loads for the first time, so its requests meet the new minimum.
        app.tabBars.buttons["Friends"].tap()
        XCTAssertTrue(app.staticTexts["Please update Frndstr"].waitForExistence(timeout: 20))
        // A SwiftUI `Link`: a link, not a button, to XCUITest.
        XCTAssertTrue(app.descendants(matching: .any)["openTestFlightButton"].exists)
        // The tabs cross-fade out, so give them a moment to go.
        let tabsGone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                                 object: app.tabBars.buttons["Settings"])
        await fulfillment(of: [tabsGone], timeout: 5)

        try await Self.setMinimumBuild(0)
        app.buttons["tryAgainButton"].tap()
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 20))
    }

    /// Logs in to the demo server's web dashboard like a browser and saves the minimum app build.
    /// Carries the session cookie by hand, so nothing depends on URLSession's cookie store.
    private static func setMinimumBuild(_ build: Int) async throws {
        let base = URL(string: "http://localhost:8090")!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration)
        var cookie: String?

        func send(_ path: String, form fields: [String: String]? = nil) async throws -> String {
            var request = URLRequest(url: base.appending(path: path))
            if let cookie { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
            if let fields {
                request.httpMethod = "POST"
                request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                var form = URLComponents()
                form.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
                // URLComponents leaves "+" alone, but a form body reads it as a space, and the CSRF
                // token is base64 (it often has a "+").
                let body = (form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
                request.httpBody = Data(body.utf8)
            }
            let (data, response) = try await session.data(for: request)
            if let setCookie = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Set-Cookie"),
               let pair = setCookie.split(separator: ";").first {
                cookie = String(pair)
            }
            return String(decoding: data, as: UTF8.self)
        }
        func csrf(_ page: String) throws -> String {
            guard let match = page.firstMatch(of: /name="csrf" value="([^"]+)"/) else {
                throw XCTSkip("Demo server's dashboard didn't load. Is server/scripts/demo.sh running?")
            }
            return String(match.1)
        }

        let loginToken = try csrf(try await send("login"))
        _ = try await send("login", form: ["username": "demo", "password": "demodemo", "csrf": loginToken])
        let dashboard = try await send("admin")
        _ = try await send("admin/settings/minimum-build", form: ["build": String(build), "csrf": try csrf(dashboard)])
    }

    private enum Tab: String { case moments, friends, journal, settings }

    @MainActor
    private func launch(_ tab: Tab) -> XCUIApplication {
        // By bundle ID: the target has no "Target Application" set; the app is installed as a test dependency.
        let app = XCUIApplication(bundleIdentifier: Self.bundleID)
        app.launchArguments = ["-uiTestDemoLogin", "-uiTestTab", tab.rawValue]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 40),
                      "Not signed in. Is the demo server running (server/scripts/demo.sh)?")
        return app
    }

    @MainActor
    private func publicMomentCards(in app: XCUIApplication) -> XCUIElementQuery {
        app.otherElements.matching(identifier: "publicMomentCard")
    }

    /// Each card's header reads "Name, date[, ·, place]"; "You, …" on your own.
    @MainActor
    private func headers(of cards: XCUIElementQuery) -> [String] {
        cards.allElementsBoundByIndex.compactMap { $0.exists ? $0.staticTexts.firstMatch.label : nil }
    }

    @MainActor
    private func bubble(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let bubble = app.buttons.matching(identifier: "friendFilterBubble").matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 20), "no \(name) in the friends bar")
        return bubble
    }

    /// Opens the newest day with exactly one memory (several open the player instead).
    @MainActor
    private func openNewestSingleMemory(in app: XCUIApplication) {
        let days = app.descendants(matching: .any).matching(identifier: "memoryDay")
        // Memories come back from the server backup on first sign-in.
        XCTAssertTrue(days.firstMatch.waitForExistence(timeout: 40), "no memories in Journal")
        let day = days.allElementsBoundByIndex.last { $0.isHittable }
        XCTAssertNotNil(day, "no memory on screen")
        day?.tap()
        XCTAssertTrue(app.buttons["memoryMenu"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func closeMemory(in app: XCUIApplication) {
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["memoryMenu"].waitForNonExistence(timeout: 5))
    }

    /// Taps "Make public" / "Make private" in the memory's menu; returns what it said, after it finished.
    @MainActor
    @discardableResult
    private func togglePublic(in app: XCUIApplication) -> String {
        app.buttons["memoryMenu"].tap()
        let toggle = app.buttons["togglePublicButton"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let label = toggle.label
        toggle.tap()
        let status = app.staticTexts["memoryStatus"]
        let expected = label == "Make public" ? "Public." : "Private again"
        waitUntil("\(label) finished") { status.exists && status.label.hasPrefix(expected) }
        return label
    }

    @MainActor
    private func waitUntil(_ description: String, timeout: TimeInterval = 15, _ condition: () -> Bool) {
        let deadline = Date.now.addingTimeInterval(timeout)
        while Date.now < deadline {
            if condition() { return }
            RunLoop.current.run(until: .now.addingTimeInterval(0.5))
        }
        XCTFail("Timed out waiting until \(description)")
    }
}
