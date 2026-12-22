# Friendster — Dev Journal

Newest entries on top. For each session: what was done, decisions made (and why), problems, next steps.

---

## 2026-12-22 — M11.3: built-in demo mode

**Done**
- `Core/DemoServer.swift`: a pretend server inside the app. `APIClient` (all requests, uploads and downloads) and `ImagePipeline` send anything for `demo.frndstr.invalid` there instead of the network. It speaks the real DTOs, parses multipart uploads, and keeps changes in memory.
- Sample data: you plus Anna, Ben, Cleo and Dani as friends, Emil asking to be friends, Finn to add. There are three live moments (two from today, locked until you share yours) and a dozen public moments with reactions and comments. Eight Journal days come "back from the backup". Photos are drawn (gradient, sun, an SF Symbol; a smiley selfie) and composited with `MomentComposer`.
- When you send a moment, two friends react and comment a few seconds later.
- "Try the demo" on the connect screen; Settings shows "Demo, on this iPhone", and "Leave the demo" replaces Log out. Leaving also deletes the demo's Journal and outbox.
- UI test `testTryTheBuiltInDemo` (connect screen → demo → comment → Journal → leave). Launch flags `-uiTestSignedOut` and `-uiTestBuiltInDemo`.
- Fix: the image test of a friend's public card now hides its menu (since M11.2 friends' cards have one, and `ImageRenderer` crashes on a glass `Menu`). That crash had taken down the whole unit-test host. 75 app tests pass.

**Decisions**
- Hook in at `APIClient`/`ImagePipeline` rather than with a `URLProtocol`: upload bodies aren't reliably visible to a `URLProtocol`, and this keeps the demo path obvious.
- No bundled photos: drawn images keep the app small and contain nobody's pictures.

## 2026-12-22 — M11.1 + M11.2: delete account, report & block

**Done**
- Delete account in Settings (password required, the last admin is guarded); `DELETE /api/me`.
- Blocks: `blocks` table, `/api/blocks` (list / block / unblock). Blocking unfriends, removes each other's live moments from both inboxes and rejects friend requests both ways. It also hides comments, reactions and notifications in both directions and removes the person from the user list.
- Reports: `POST /api/reports` (moment, comment or person, with a reason), only for things the reporter can see. A new Reports section at the top of the dashboard shows them, with "Delete comment" / "Remove moment" and "Dismiss".
- App: a "…" menu on friends' moment cards and on public cards; Report / Block in a comment's context menu and in the friends list (long press). Settings › Blocked people lets you unblock. Feeds reload after a block (`AppModel.blocksRevision`).
- Tests: `SafetyTests` (2, 71 server tests total). UI tests report a public moment and block then unblock Emil; the test re-sends Emil's request over the API, so the demo data stays the same.

**Decisions**
- Blocking hides people **both ways**: it's simpler to reason about, and it's what people expect from "block".
- Report reasons are sent in English, so any admin can read them.
- No new `FriendshipStatus` case for blocked people (older builds would fail to decode it); a blocked request is a 403.

## 2026-12-21 — M10.3: reactions & comments on moments

**Done**
- Server: `moment_reactions` + `moment_comments` keyed by the moment's ID, `MomentSocialController` (react / remove / list reactions, list / add / delete comments), summaries on `MomentDTO.social` and `PublicMomentDTO.social`, cleanup in the janitor, on make-private and on memory delete, takeout of comments/reactions on your public moments. 4 new server tests (63 total).
- App: comment sheet and reactions list moved to `Features/Social/` with a `SocialTarget` (post or moment); `MomentSocialBar` (full on friends' and public cards, compact counts on your own small cards); notification texts for moments. Preview "Moment social bar"; UI test reacting + commenting on a friend's public moment against the demo server. 71 app tests pass.

**Decisions**
- **Everyone who sees the moment sees the whole conversation** and can join in, the sender too; reactions and comments **come along** when a moment goes public (user's choices, 2026-12-20).
- **One ID for everything**: the archive ID is the live moment's ID (`clientID`) and the public moment's ID, so reactions and comments just hang off it; nothing is copied when a moment goes public.
- **No new event types**: `comment` / `reaction` plus an optional `aboutMoment`. A new enum case would have made build 7 fail to decode the whole inbox (all notifications gone). The app now also decodes unknown types as `.unknown` and skips them, so later builds can add types safely.
- **Who's told**: the owner on reactions; the owner and everyone who commented before on comments, so replies reach the conversation.

**Follow-ups the same day (after the user's answers)**
- **Conversations are kept for good**: a private moment's conversation is hidden after 24h, not deleted, and returns when the moment goes public, even weeks later. Only deleting the memory or the owner's account removes it (`owner_id` on both tables, cascading).
- Comment/reaction notifications are **on by default**.
- The Friends feed reloads when the session changes, so an error from an old token doesn't stick (found by the UI test after `demo.sh --reset`).
- Build 7 uploaded to TestFlight.

- The bar is in the story player and the Journal player too (`StoryPlayer.footer`); the player holds while it's in use. New `GET /api/moments/:id/social` for Journal, and the owner can always open their own moment's conversation.

**Next**
- Build 7 upload once the Apple agreement is accepted; M10.3 goes into build 8 after that.
- M10c cleanup.

---

## 2026-12-20 — M10.1: version gate (plus M10.2 follow-ups)

**Done**
- **Version gate.** The app sends `Frndstr-Build` (its `CFBundleVersion`) with every request, `ImagePipeline` included. The server's `ClientBuildGate` answers builds below the admin's minimum (Settings › Minimum app build, 0 = off) with `426 Upgrade Required`; `/api/health` stays open. A 426 anywhere switches the whole app to `UpdateRequiredView` (Open TestFlight / Try again). The app also checks `/api/health`'s `apiVersion` on launch and when connecting: a server below `API.version` (now 2) gets "Your server needs an update". The dashboard's People table shows each person's last build (`users.client_build`).
- `WireFormatFixtureTests`: today's wire JSON, required fields only. Compatibility rules in PLAN §7.
- M10.2 follow-ups: "+" pinned on the left of the friends bar, a thick ring + check mark for the selected friend; deleting a memory now also deletes its public copy on the server (queued while offline, also with backup off); streaks remember the caller's time zone on every request (M10.5).
- The UI test target had to be recreated by hand in Xcode: the tool-made one never reached `project.pbxproj`.

**Problems**
- `AddUserClientBuild` first sat at the end of the migration list and broke fresh databases: `AddUserAdmin` loads full `User` rows before the column exists. Now it runs right after `AddUserTimeZone`; existing servers simply run it next (checked on the demo data).
- The gate's UI test failed three times for test reasons, not app reasons: a container `accessibilityIdentifier` overrode the buttons' own (fixed with `.accessibilityElement(children: .contain)`); a SwiftUI `Link` is a link, not a button, to XCUITest; and the base64 CSRF token's "+" was sent unescaped in the form body, so the dashboard login failed whenever the token had one.
- A Mac restart clears `/tmp`, so the demo server reseeds and the simulator's saved token answers 401. `UITestLaunch` now checks the saved session and signs in again.

**Decisions**
- **Header without `X-`**: `Frndstr-Build`, like `Frndstr-Time-Zone`.
- **No header = too old** once a minimum is set: builds ≤ 6 don't send it, and those are the ones to stop.
- **Images are gated too**: an outdated app is better stopped everywhere than half-working. Post videos (AVPlayer, no header) would be blocked as well; they go away with posts in M10c.

**Next**
- TestFlight build 7 (bump `CURRENT_PROJECT_VERSION` to 7), deploy the server, then set the minimum app build to 7.
- M10.3 reactions & comments on moments (two open questions), M10c cleanup.

---

## 2026-12-20 — M10.2: faster UI verification (and the first real check of M10b)

**Done**
- `Core/PreviewData.swift` (Debug only): people, friends, live/locked moments, public moments, streaks and a throwaway Journal archive, all real `FrndstrAPI` DTOs. Models get small `#if DEBUG` `init(preview:)`s; `FriendsFeedView` takes an optional feed model + filter, `MemoriesView` an optional archive, `MemoryDetailView` a starting status. `RemoteImage` serves `preview/…` paths synchronously, so previews and `ImageRenderer` show photos without a server.
- 15 `#Preview`s (Moments, Friends, Journal, send step, Settings), all rendered with `RenderPreview` in light, dark and AX 3.
- `PreviewImageTests`: friends bar, public moment cards (own live / own public / friend's), empty states and the locked placeholder as PNG attachments, light + dark.
- `FrndstrUITests` with `-uiTestDemoLogin` / `-uiTestTab` (`Core/UITestLaunch.swift`): 10 flows against `demo.sh`, all green. The demo seed got 12 older public moments so the feed has a second page.
- "How to verify UI" in PLAN §5.

**M10b, checked in the app for the first time**
- Works: feed cards with "Public" / "Friends see it in …" badges, the "…" › Make private on your own card (card disappears), filtering by a person and back, loading more while scrolling, pull to refresh, Journal Make public / private in the menu (status message + badge) and in the player (alert), deleting a public memory makes it private.
- Only seen in previews: the "Keep public" toggle in the send step (sending needs the photo picker in the simulator).
- Problems found (not fixed):
  - Large text (AX 3): the Friends card header wraps the date into a narrow column and cuts the place ("Kiel, G…"); the Moments status card breaks "Today's moment time" into syllables; Journal weekday headers wrap ("MO/N"); the send button truncates ("Send to all frien…", fixed 30 pt height).
  - With four friends the "+" (Add friends) is off screen at the end of the bar, and the selected person's ring (yellow gradient vs. grey) is easy to miss.
  - From reading the code, not reproduced: deleting a memory only makes it private if Journal already knows it's public (`PublicMoments.shared.ids`, loaded when Journal opens). If that load failed (offline), the public copy stays on the server and can then only be made private from the Friends card.

**Decisions**
- **Previews over simulator tapping**: a preview renders in ~2 s and can be checked in light/dark/large text by overriding the canvas variants, so no extra `#Preview` per theme is needed.
- **Tiny test hooks instead of workarounds in tests**: `ImageRenderer` crashes on a `Menu` (AttributeGraph precondition) and draws nothing for a `ScrollView`, so `PublicMomentCard(showsMenu:)` and `FriendsBar(scrolls:)` exist; app behavior is unchanged with the defaults.
- **UI tests launch the app by bundle ID**: the UI test target has no "Target Application" set; the app is still built and installed as a test dependency. Tests tolerate leftover public/private state instead of resetting the server.
- **UI-test mode skips the notification prompt** (it would cover the app); everything else behaves as in a normal Debug build.

**Problems**
- Xcode didn't write the new target to disk until it was saved by hand, and the target had to be added to the test plan in Xcode (the tools can't edit test plans).
- `ImageRenderer.uiImage` returned an image without a `CGImage` inside the test host; reading `renderer.cgImage` works.
- A preview thunk failed with "ambiguous use of `__designTimeSelection`" on an inline `Menu` with modifiers; moving the menu into its own property fixed it.

---

## 2026-12-19 — M10b: public moments replace Highlights

**Done**
- Server: `public_moments` (ID = the moment's archive ID) with `GET /api/feed?user=&before=&limit=` (newest first, cursor = last ID, compared in SQL like the post feed), `GET/POST /api/public-moments`, `DELETE /api/public-moments/:id`, photos at `/api/public-moments/:id/{image,thumb}`. Friends only; friends get each one 24h after it was taken, the owner right away. Takeout writes `public-moments/` + `public-moments.json`; account deletion and the dashboard storage know about them; the demo seed has 11 (two of Demo's, one of Anna's still live).
- Migration `MoveHighlightsToPublicMoments`: every highlighted moment becomes a public moment (once, even if it was in several highlights), files are copied over, the place comes from the Memories backup when there is one, then the highlight tables and folder are dropped. Highlight endpoints, DTOs, `Highlights.swift` and the profile row are gone.
- App: "Keep public" in the send step (off by default, travels with the outbox so offline moments go public once sent); "Make public / Make private" in Journal (detail and player) with a "Public" / "Friends see it in …" badge; Friends feed cards (avatar, name, date, place, composite, caption) with the person filter, paging on scroll and pull to refresh; your own cards can be made private from their "…" menu. Deleting a public memory makes it private too.
- Tests: server `PublicMomentTests` (friends only, 24h rule incl. photos, pagination with equal times, user filter, idempotent public/private, migration), takeout and seed updated; app and API coding tests for the new pieces.

**Decisions**
- **Composite only, no dual photo on the server**: what friends saw is the composite, and that's what the Journal shows too. Keeping the two separate photos would double the storage for a rearrange gesture nobody needs in a feed, and migrated Highlights only had composites anyway.
- **The archive ID is the public moment's ID**: making one public twice (retry, outbox plus Journal) is a no-op without extra bookkeeping, and Journal only needs the list of IDs to know what's public. Same approach as the Memories backup.
- **The 24h rule is a query on `taken_at`**, not a stored "visible from" column: one source of truth; future dates are clamped to now on upload.
- **Highlights are migrated, then dropped**: files are copied before the rows go in, so a failed migration can simply run again; the empty tables come back on revert. Highlight titles and covers are lost on purpose: there are no collections any more.
- **"Keep public" is per moment and off by default**: it's a choice each time, not a setting.

**Not checked yet**
- The new screens weren't tapped through in the simulator (stopped on request); only build, unit/server tests and curl against the demo server.

---

## 2026-10-02 — Full-image viewer, location source, two-photo moment posts

**Done**
- Full-screen uncropped viewer for post media (tap the photo).
- Post location: says whether it comes from the photo or the current position, and follows photo changes.
- Moment → post: two photos (big, then small) instead of the composite.
- Friend list → profile opened behind the list; fixed.

**Decisions**
- **Feed stays cropped, viewer shows everything**: the feed keeps a calm, even rhythm (Instagram-style), and nothing is lost because a tap shows the full image.
- **Moment posts use both original photos**: in the feed the composite cropped the small photo further, and the separate photos are what you'd want to save anyway.

**Problems**
- SwiftUI puts value-based pushes (`NavigationLink(value:)`) *below* view-based ones (`NavigationLink { … }`) in the same stack. Rule from now on: inside the app's stacks, only value-based links for screens that link further.

---

## 2026-10-02 — Memories backup on the server

**Problem**
- After installing the TestFlight build, all earlier Memories were gone. The bundle ID had changed (`cloud.mallwitz.friendster` → `cloud.mallwitz.frndstr`), so iOS treated it as a new app with an empty container, and Memories only lived on the phone. The old ones weren't rescued (decided not worth it).

**Done**
- Private owner-only Memories backup on the server (`memory_backups` + `data/media/memories/{owner}/{id}/`) with two-way sync in the app (`MemoryBackup`), a Settings switch (on by default), server-side delete when a memory is deleted, cleanup on account deletion, dashboard storage.
- Verified with uninstall → reinstall → login → Memories restored.

**Decisions**
- **The phone uploads its archive copy** instead of the server keeping the moment's files at expiry: one code path for new and old memories, the composite is exactly what the phone shows, and turning backup off simply stops uploads.
- **Sync by archive ID, no conflict handling needed**: memories never change after they're taken, only appear or get deleted. Deletes are queued until the server confirms, so a deleted memory doesn't come back from the server.
- **On by default**: losing Memories is the worse failure, and it's the user's own server.

---

## 2026-10-02 — Moments polish before TestFlight

**Done**
- The shared moment time on the Moments card is blurred until tapped.
- Moments can carry a location, all the way through: DTOs, server (new `AddMomentLocation` migration), send step, Memories archive, story player, cards, Photos save and takeout. The post a moment turns into keeps the place.
- Memories calendar: oldest month at the top, newest at the bottom, opens at the bottom.
- The location permission text now mentions moments too, since App Review checks that it matches what the app does.

**Decisions**
- **Moment location is on by default** (posts stay opt-in). Moments are only for friends, and "where were you" is part of the BeReal-style moment. It can be switched off per moment or in Settings › Moment defaults.
- **The place stays hidden while a moment is locked**, just like the photos, so it can't give anything away before you've posted.
- **The lookup starts as soon as the moment flow opens**, so the place is usually ready by the send step. Sending waits for a lookup that is still running (at most the 15 s location timeout).
- **Memories read like a timeline** (top = oldest): scrolling up goes back in time, which matches the calendar inside each month.

**Notes**
- `swift test` inside `~/Documents` fails to codesign the test bundle ("resource fork, Finder information, or similar detritus not allowed"). Use `--scratch-path /tmp/…`.

---

## 2026-09-29 — Getting ready for GitHub and TestFlight

**Done**
- Removed personal data: real names in tests/docs → neutral ones (Anna, Alex), home city in test data → Hamburg, the "Created by" header, the tracked `xcuserdata`. No photos were ever in git (only the app icon). History restarted as a single commit so older commits can't leak anything; the old history is kept outside the repo as a git bundle.
- MIT LICENSE ("The Friendster contributors"), root README (vibe-coded warning first), server README (prebuilt image, new endpoints).
- GitHub Actions for tests and a multi-arch Docker image on ghcr.io.
- Running the CI steps locally in `swift:6.2-noble` found a Linux-only bug: the feed cursor (a date sent as text) lost a few ulps, so the last post of a page showed up again on the next one. The feed cursor is now the last post's ID, compared against its stored date inside SQL; the inbox cursor got a 0.1 ms margin against double notifications. 35/35 server tests pass on macOS and Linux; the Docker image builds and answers `/api/health`.
- Bundle ID `cloud.mallwitz.friendster` (from the domain mallwitz.cloud; can't change once the app exists in App Store Connect), privacy manifest, `ITSAppUsesNonExemptEncryption = NO`.

**Notes**
- The privacy manifest isn't about data shared with the developer: Apple requires every app to declare its "required reason" APIs (here only UserDefaults) and what it collects (nothing, since the only server is the user's own).
- `ITSAppUsesNonExemptEncryption` is unrelated to plain HTTP: it answers the export-compliance question (the app only uses the system's standard HTTPS/crypto), so TestFlight doesn't ask on every upload.

---

## 2026-09-28 — Plan change

**Decisions**
- "New post" stays in the tab bar (reverses that M6.1 item).
- New milestone M6.2: reactions/comments on the right of the post card, download only in the "…" menu, editable captions, Instagram-style moment highlights on profiles, tap a profile avatar to see that person's live moments, pinch to resize the small moment photo, tap left/right in the Memories player.

- Highlights: only highlighted moments stay on the server (uploaded from the sender's archive), friends-only, can't be saved by viewers, included in the takeout.
- Takeout becomes one zip that also contains your moments.

**Done (M6.2)**
- Feed: reactions + comments moved right, download button removed (still in "…"); "Edit caption" in "…" with `PATCH /api/posts/{id}`.
- Moments: pinch to resize the small photo (`MomentLayout.insetSize`, server column `inset_size`); shared `StoryPlayer` (tap left/right, swipe, hold to pause) used by Memories, live moments and highlights; ringed profile avatar opens the person's live moments.
- Highlights end to end: `highlights` + `highlight_items` tables, `HighlightController`, friends-only photos, account deletion + storage stats + takeout include them. App: covers row on the profile, player, editor (name, pick from Memories, cover, remove, delete).
- One "Download my data" zip: server zip nested + `moments/` + `moments.json` (captions embedded into `moment.jpg`).
- Tests: 35 server, 42 app, 2 API package — all green.

**Decision (after trying it)**
- Adding a highlight never needed the moment to be seen. But a live moment added to a highlight would have reached *all* friends early, so friends now only get a highlighted moment 24h after it was taken; the editor marks the ones still hidden.

**Final round**
- "Editing doesn't work" was the local dev server still running a build from the day before (no `PATCH /api/posts` or highlight routes → 404). Rebuilt and restarted it on the same data (backup `friendster.sqlite.bak-*`); everything worked afterwards.
- Moments tab reworked into an Instagram-style stories row (you first, then friends) with "+" in the top right, and more Liquid Glass (tinted status card, glass streak/today cards, glass badges).
- Simulator walkthrough by a UI agent: all checks passed. Small fixes: highlight titles wrap to two lines, red delete icon, better contrast on the yellow card.
- Memories and the highlight picker only contain moments sent **from this iPhone** (the archive is per device), so moments sent from another phone don't show up there.

**Notes**
- iOS can't unzip, so the server zip stays nested inside the takeout instead of being merged.
- Server tests: the repo sits in an iCloud-synced folder, whose Finder metadata breaks codesigning of the test bundle. Use `swift test --scratch-path "$TMPDIR/friendster-server-build"` (with `DEVELOPER_DIR` pointing at Xcode).
- Not yet checked by hand in the simulator: gestures, highlight editor, live-moment ring.

---

## 2026-09-27 (night 3) — M7 admin dashboard, M8 takeout

**Decisions (asked and answered)**
- The web is an admin dashboard, admin-only login with the normal credentials.
- Admin account is created in the browser on first start.
- Reaction emoji and moment time window move from the app to the web.
- Takeout: own posts only, with comments/reactions on them inside posts.json.

**Done**
- Leaf dashboard: setup, login, storage stats (per kind and per user), people management (log out everywhere, reset password, admin toggle with last-admin guard, delete with all data), invites, settings, unposted-upload cleanup. Sessions in memory (admins log in again after a restart), CSRF tokens on every form.
- Takeout zip built with `zip`; photos get caption/GPS/date via exiftool (both added to the Docker image). App: Settings › Your data (posts from the server, Memories zipped on the phone via NSFileCoordinator).
- App admin editors removed; admins get "Open admin dashboard".
- Verified in the Linux container and in Safari on the simulator (phone layout fixes applied). 33 server tests, 38 app tests.

**Notes**
- During the UI check the test agent briefly made a test account admin and reverted it; no other data changed.
- Takeout is built synchronously per request; fine for family-sized libraries.

**Next**
- M8 rest: backup/restore docs, TestFlight, Liquid Glass app icon. M9 APNs.

---

## 2026-09-27 (night 2) — M5 local notifications, M6 streaks

**Decisions (asked and answered)**
- Daily reminder: shared random family time, default window 9–21, admin can change it.
- Streak: both must send; one missed day per calendar week is forgiven.
- Notifications ON by default: new moments, new family posts (+ both reminders). OFF: comments/reactions, friend requests.

**Done**
- Server: `events` + `/api/inbox`, event hooks in moments/posts/comments/reactions/friends/janitor, shared moment time (stored per day in `instance_settings`, race-safe), admin window endpoint, `moment_days` + `StreakCalculator` + `/api/streaks`. 30 server tests; Docker OK.
- App: `Notifier` (inbox sync → local notifications, moment-time + streak reminders, tap routing), background refresh task, Notifications settings, admin window editor, streak badges/section, today's moment time on the Moments card. Cancelled requests no longer show error alerts. Feeds refresh when returning to the app. 38 app tests.

**Notes**
- Moments sent before this version aren't in the streak history (the table starts now).
- Background refresh timing is up to iOS; APNs (M9) is the real fix.
- DST: the moment time is computed as minutes after midnight, so on the two DST switch days it can be off by an hour (harmless).

**Next**
- M7 web viewer, M8 takeout + ops + app icon.

---

## 2026-09-27 (very late) — M4.1 Memories calendar & playback

**Done**
- Memories is now a calendar: month sections (newest first), MON … SUN header (weeks start Monday regardless of locale), date numbers, thumbnail on days with moments, count badge for several, gold outline for today.
- Archive saves a 360 px thumbnail per moment; older ones get theirs generated on first display.
- Play button per month → full-screen player: 3 s per moment, segmented progress bar, swipe left/right, touch-and-hold to pause, swipe down or X to close, closes after the last one. Tapping a day with several moments starts the player at that day.
- 32 app tests (calendar offsets, same-day ordering, progress fill, on-demand thumbnails). Simulator walkthrough passed.

---

## 2026-09-27 (late night) — Moment editing, delayed posts, yellow theme, dark mode

**Done**
- Flow is now capture → **edit** (drag inset with corner snapping, switch, flip selfie/back, caption) → **share** (All friends / Selected friends + list, share-as-post, save to Photos). Edit and share choices survive Back/Next.
- Layout is sent to the server; recipients see the sender's arrangement and can rearrange it locally. The composite follows the same layout.
- Share as post is delayed: the composite is uploaded with the moment, the server's janitor publishes it when the moment expires and backdates it to the capture time. Verified by a server test and on real data.
- Yellow primary colour, adaptive gold/yellow tint, Settings › Appearance (System/Light/Dark), Settings › Moment defaults.
- Library picking for moments is Simulator-only; on devices without camera permission there's an "Open Settings" button.
- 21 server tests, 28 app tests, Docker build OK. Simulator walkthrough passed (the Back/Next state loss it found was fixed and re-verified).

**Decisions**
- Released moment-posts keep the capture time as their date, so they appear where they belong chronologically (about 24h down the feed when published).

**Open**
- Real-device camera still untested.

---

## 2026-09-27 (night) — M4 Moments, admin palette, theme, likes removed

**Done**
- Server: `moments` + `moment_recipients`, multipart upload (two JPEGs + JSON), friends-only recipients, BeReal lock (today's received moments hidden until you post today, enforced on the photo URLs too), view/screenshot tracking, `MomentJanitor` purge (rows + files). Admin flag (earliest user migrated to admin, first sign-up on fresh servers), `admin` CLI, `instance_settings` with the reaction palette, `GET /api/config`, `PUT /api/admin/reactions`. 19 server tests; Docker image builds.
- App: Moments tab with badge, capture (multi-cam / sequential / photo-picker fallback), send screen with recipient picker, caption, opt-in "Also share as a post", "Save to my Photos"; received cards with lock, swap, time left; "Your moments" with seen count and screenshot notice; per-account Memories. Admin reaction-palette editor. Likes removed. New theme with an app-wide accent tint. 22 app unit tests.
- Simulator walkthrough (an admin and a second test account) covered the whole flow; bugs it found were fixed: Memories not loading (percent-encoded path), inset swap on local images, composite not matching the 3:4 preview, feed cropping 3:4 posts to 4:5, misleading camera text, shared archive between accounts, blue system tint leftovers.

**Decisions**
- The composite is always 3:4 (both photos center-cropped), so the post matches what you saw.
- Share-as-post is decided when sending and posts immediately; the post is permanent, unlike the moment.
- Memories are per account and never uploaded.

**Open**
- Real multi-cam capture and screenshot detection are untested (Simulator has no camera; simulated screenshots don't fire the notification).
- Viewed-moment badge state is per device, not per account.
- Not re-checked after the last fixes (the device sessions kept closing): login placeholder contrast, white close button on the camera screen, per-account Memories in the UI.
- Liquid Glass app icon (added to M8).

**Next**
- M5 local notifications.

---

## 2026-09-27 (evening) — M2 + M3 implemented

**Done**
- Server: reactions, comments, post deletion (files removed), profiles (`/api/users/:id` with counts + friendship status), name edit, avatars (versioned file names bust caches), friend requests, optional post location + capture date. Additive migrations upgraded the existing M1 database in place. 15 server tests pass; Docker image builds.
- App: action row (like, reaction picker, comments, save), double-tap like with heart burst, reaction list, comments sheet with glass composer, "…" menu with delete, profile with counts + friend button, edit profile (photo + name), Friends screen with request badge, Settings (save defaults, server, log out).
- M3: `MetadataWriter` losslessly embeds caption (IPTC/XMP/TIFF/EXIF), GPS and date into JPEGs and caption/location/date into videos; `PhotoSaver` uses add-only Photos access and also sets the asset's location/date. Opt-in location on posts. New unit-test target `FriendsterTests` (18 tests).
- Simulator run with 4 accounts; Apple Photos showed caption, map pin and date of a saved photo.

**Decisions**
- One reaction per person per post; fixed palette so the server can validate.
- Location only when the author opts in; place name shown on the post.
- No "Friendster" album in Photos (would need full library access).
- Opaque material for half-height sheets: Liquid Glass let bright photos make the text unreadable.

**Problems & fixes**
- `String(localized:)` doesn't apply `^[…](inflect: true)` → go through `AttributedString`.
- Location failed on first use: the timeout ran while the permission alert was up → timeout starts only after the prompt is answered; the update stream is restarted if it ends.
- Overlay badges don't render in Liquid Glass toolbars → `.badge(_:)`.
- Confirmation dialogs attached to parents pointed at the wrong place / didn't show from a closing `Menu` → anchor on the button, present after the menu closes.
- Xcode crashed mid-session; nothing was lost.

**Open**
- Friends list row separator only spans the accessory button (cosmetic).
- Real iPhone + home server over Tailscale still untested.

**Next**
- M4 Moments, including choosing recipients before sending.

---

## 2026-09-27 — M0 + M1 implemented

**Done**
- `Shared/FriendsterAPI`: dependency-free DTOs, endpoint paths, limits, ISO-8601 coders (+ round-trip test).
- `server/`: Vapor 4.122 + Fluent/SQLite. Invite-only register/login, hashed bearer tokens, `invite` CLI, first-boot invite logged. Streamed media upload, ffprobe/ffmpeg thumbnails, H.264 remux/transcode with rotation handling, range-capable media serving (`?token=` for AVPlayer). Cursor-paginated feed with `?author=`. 9 Swift Testing tests pass. Dockerfile + compose; the image builds.
- iOS app (target iOS 26): connect screen (URL + port, HTTP allowed via ATS), login/sign-up with Liquid Glass controls over an animated brand gradient, Instagram-style tab bar (Home / New Post sheet / Profile), feed with carousel (4:5–1.91:1 clamp, 1/N counter, dots), muted-autoplay looping video, profile grid, compose sheet (PhotosPicker up to 10 items + camera, background preparation, upload progress, discard confirmation).
- End-to-end run in the simulator against the local server, driven by a UI agent: two users, multi-item post, single post, profiles, logout/login.

**Decisions**
- **Phone prepares media before upload**: photos become upright JPEGs (≤2048 px) with **all metadata stripped** (no GPS leaks until M3's opt-in); videos go to H.264 MP4 ≤1080p with location metadata filtered out. The server still transcodes anything that isn't H.264, so non-app uploads (e.g. the web in M7) work too.
- **Two-step upload** (`POST /api/media` per file, then `POST /api/posts` with IDs): large videos stream to disk instead of sitting in memory, and a failed upload doesn't lose the whole post.
- **Media auth**: Bearer header, or `?token=` on media routes only (AVPlayer can't set headers).
- **Custom image loader** instead of `AsyncImage(request:)`, which needs iOS 27 (our target is 26).
- **Upload limits (provisional)**: 180 s video, 250 MB per file, 10 items per post.
- Deployment target lowered from the template's 27.0 to **26.0**, as decided.

**Problems & fixes**
- Command-line tools' `swift test` is broken → use `DEVELOPER_DIR=/Applications/Xcode.app/...`.
- iCloud-synced folder adds xattrs that break test-bundle signing → build with `--scratch-path /tmp/...`.
- `Invite()` silently used Fluent's empty initializer → explicit `Invite(code:)`.
- `PhotosPickerItem.itemIdentifier` is nil without photo library access → the compose model keys on the item itself.
- Linux compiler choked on the rotation expression → explicit types.
- The AddInfoPlist tool wrote ATS as an array → fixed to a dictionary with `plutil`.

**Open**
- Container verified locally (`docker compose up`, register, image + video upload with ffmpeg in the container, feed, range requests, `invite` command). Not yet tested: the real home server and a real iPhone over Tailscale.
- Console warning `glassEffect() tried to update multiple times per frame` (cosmetic, from the compose sheet/tab bar).
- The simulator tries IPv6 `::1` before IPv4 when connecting to `localhost`; harmless.

**Next**
- M2: reactions, comments, delete own post, friend requests.

---

## 2026-09-26 — Planning

**Done**
- Defined the goals and wrote [PLAN.md](PLAN.md): server/phone split, architecture, data model, milestones M0–M9.

**Decisions**
- **Server = shared state + short-lived relay; phone = capture, metadata, personal archive.** Moments are deleted from the server after 24h, so "I keep it, my friends don't" happens naturally: the sender's copy lives on the phone.
- **Vapor + SQLite + Leaf in one container.** One language across app and server, shared DTOs, a single `docker compose`, and trivial backups (just copy `./data`).
- **Local notifications first, APNs later (M9).** The server exposes an event inbox that the app polls. APNs will push the same events later, so nothing needs to be redesigned. Accepted downside: alerts about new photos can be delayed until the app is opened or iOS grants a background refresh.
- **Plain HTTP allowed** (`NSAllowsArbitraryLoads`) so Tailscale setups work without certificates.
- **No E2E encryption**: the server is trusted, which keeps thumbnails, the web viewer and takeout simple.
- **Feed visible to everyone on the server**: it's invite-only family anyway.
- **Moments:** unlimited per day, recipients picked per send, and you must post today before you can see friends' moments from today.
- **Minimum iOS 26**: newest SwiftUI / Liquid Glass, no compatibility code.
- **Monorepo for now.** `server/` is self-contained so it can be split with `git subtree split`. `FriendsterAPI` becomes its own tiny repo at that point.

**Open questions**
- Upload limits, location visibility, streak timezone rule, auth reset flow (see PLAN §7).

**Next**
- Start M0: repo layout, FriendsterAPI package, Vapor skeleton + compose, invite/register/login, iOS onboarding.
