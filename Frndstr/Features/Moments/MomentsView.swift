import FrndstrAPI
import SwiftUI
import UIKit

/// Moments tab: today's status, streaks, then friends' moments (locked until you post) and your own.
/// "+" in the top right takes a new moment; the friends bar lives in the Friends tab.
struct MomentsView: View {
    let model: MomentsModel
    let friends: FriendsModel

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let outbox = MomentOutbox.shared
    @State private var showCapture = false
    /// Unlocked received moments currently on screen (for screenshot reports).
    @State private var visibleIDs: Set<UUID> = []
    /// The moment time the user last revealed, so the reveal survives relaunches but not the next day's time.
    @AppStorage("moments.revealedTime") private var revealedTime: Double = 0

    private var hasFriends: Bool { !(friends.hasLoaded && friends.overview.friends.isEmpty) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    statusCard
                    if model.streaks.contains(where: { $0.count > 0 }) { streakSection }
                    receivedSection
                    if !outbox.entries.isEmpty { waitingSection }
                    if !model.sent.isEmpty { sentSection }
                }
                .padding(.vertical, 12)
            }
            // The same large title as Friends, Journal and Settings.
            .navigationTitle("Moments")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New moment", systemImage: "plus") { showCapture = true }
                        .accessibilityIdentifier("newMomentButton")
                }
            }
            .refreshable {
                await outbox.flush(using: app)
                await model.refresh(using: app)
            }
            // A waiting moment went out (connection back): show it under today's moments.
            .onChange(of: outbox.entries.count) { old, new in
                if new < old { Task { await model.refresh(using: app) } }
            }
            // Also after blocking someone (M11.2): their moments are gone.
            .task(id: app.blocksRevision) {
                await model.refresh(using: app)
                await friends.refresh(using: app)
            }
            .task {
                // iOS can't prevent screenshots; tell the sender instead.
                for await _ in NotificationCenter.default.notifications(named: UIApplication.userDidTakeScreenshotNotification) {
                    model.reportScreenshot(of: visibleIDs, using: app)
                }
            }
            .fullScreenCover(isPresented: $showCapture) {
                MomentFlowView(model: model, friends: friends)
            }
            .frndstrDestinations()
        }
    }

    // MARK: Sections

    /// The shared moment time stays blurred (it's meant to be a surprise) until tapped once,
    /// or until it has passed. Tapping only reveals; it never hides the time again.
    private func momentTimeLabel(_ time: Date) -> some View {
        let formatted = time.formatted(date: .omitted, time: .shortened)
        let isTimeRevealed = time <= .now || revealedTime == time.timeIntervalSinceReferenceDate
        return Button {
            withAnimation(.smooth) { revealedTime = time.timeIntervalSinceReferenceDate }
        } label: {
            Label {
                // At large text sizes the time goes under the words instead of breaking them up.
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 4))
                layout {
                    Text(time > .now ? "Today's moment time:" : "Today's moment time was")
                    HStack(spacing: 4) {
                        Text(formatted)
                            .blur(radius: isTimeRevealed ? 0 : 6)
                        if !isTimeRevealed {
                            Image(systemName: "eye")
                        }
                    }
                }
            } icon: {
                Image(systemName: "bell.badge")
            }
            .font(.footnote.weight(.medium))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Replaces the visible text, so VoiceOver can't read the blurred time.
        .accessibilityLabel(isTimeRevealed
                            ? Text(time > .now ? "Today's moment time: \(formatted)" : "Today's moment time was \(formatted)")
                            : Text("Reveal today's moment time"))
        .accessibilityIdentifier("momentTimeLabel")
    }

    /// Yellow-tinted Liquid Glass card: today's status and the shared moment time.
    private var statusCard: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: model.hasPostedToday ? "checkmark.seal.fill" : "camera.aperture")
                .font(.system(size: 30))
                .foregroundStyle(Theme.onPrimary)
                .frame(width: 52, height: 52)
                .glassEffect(.regular.tint(Theme.primary), in: .circle)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.hasPostedToday ? "You shared your moment today" : "Time for your moment")
                    .font(.headline)
                Text(model.hasPostedToday
                     ? "Tap + to share another whenever you like."
                     : hasFriends ? "Your friends' moments unlock once you share yours."
                                  : "Until you add friends, your moments are just for you.")
                    .font(.subheadline)
                    // Grey is too faint on the yellow glass.
                    .foregroundStyle(.primary.opacity(0.75))
                if let time = model.momentTime {
                    momentTimeLabel(time)
                }
                if !model.hasPostedToday {
                    Button { showCapture = true } label: {
                        Label("Take your moment", systemImage: "camera.fill").font(.headline)
                    }
                    .primaryButtonStyle()
                    .padding(.top, 4)
                    .accessibilityIdentifier("takeMomentButton")
                }
                if !hasFriends {
                    NavigationLink(value: FriendsDestination()) {
                        Label("Add friends", systemImage: "person.badge.plus")
                    }
                    .buttonStyle(.glass)
                    .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .glassEffect(.regular.tint(Theme.primary.opacity(0.28)), in: .rect(cornerRadius: 28))
        .padding(.horizontal, 16)
    }

    private var streakSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Streaks").font(.headline).padding(.horizontal, 16)
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(model.streaks.filter { $0.count > 0 }) { streak in
                            VStack(spacing: 6) {
                                AvatarView(user: streak.friend, size: 48)
                                Text(streak.friend.displayName)
                                    .font(.caption)
                                    .lineLimit(1)
                                StreakBadge(streak: streak)
                                if streak.isAtRisk {
                                    Text(streak.sentToday ? "Waiting for them" : "Send today")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                            .frame(width: 84)
                            .padding(.vertical, 10)
                            .glassEffect(.regular, in: .rect(cornerRadius: 20))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        }
        .accessibilityIdentifier("streakSection")
    }

    private var waitingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Waiting to send").font(.headline).padding(.horizontal, 16)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(outbox.entries) { entry in
                        WaitingMomentCard(entry: entry, thumbnail: app.currentUser.map {
                            MomentArchive.forUser($0.id).thumbnailURL(for: entry.id)
                        }) {
                            outbox.discard(entry.id)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        }
        .accessibilityIdentifier("waitingSection")
    }

    private var sentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Today's moments").font(.headline).padding(.horizontal, 16)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(model.sent) { moment in
                        SentMomentCard(moment: moment) { model.updateSocial($0, for: moment.id) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder
    private var receivedSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("From friends").font(.headline).padding(.horizontal, 16)
            if model.hasLoaded && model.received.isEmpty {
                Text("Nothing yet today. Moments from friends show up here for 24 hours.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }
            ForEach(model.received) { moment in
                ReceivedMomentCard(moment: moment) { model.updateSocial($0, for: moment.id) }
                    .padding(.horizontal, 16)
                    .onScrollVisibilityChange(threshold: 0.5) { visible in
                        guard !moment.isLocked else { return }
                        if visible {
                            visibleIDs.insert(moment.id)
                            model.markViewed(moment, using: app)
                        } else {
                            visibleIDs.remove(moment.id)
                        }
                    }
            }
        }
    }
}

/// Round avatar with a story ring, like Instagram: gradient = new, grey = seen, lock = post first,
/// thick gradient + check mark = selected (the Friends feed filter).
struct StoryBubble: View {
    enum RingState { case unseen, seen, locked, empty, selected }

    let user: UserDTO
    let title: String
    let state: RingState
    var showsAdd = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                AvatarView(user: user, size: 62, showsRing: false)
                    .padding(4)
                    .overlay { ring }
                    .overlay(alignment: .bottomTrailing) {
                        if showsAdd {
                            Image(systemName: "plus")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Theme.onPrimary)
                                .frame(width: 22, height: 22)
                                .glassEffect(.regular.tint(Theme.primary), in: .circle)
                        } else if state == .selected {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Theme.onPrimary)
                                .frame(width: 24, height: 24)
                                .glassEffect(.regular.tint(Theme.primary), in: .circle)
                        } else if state == .locked {
                            Image(systemName: "lock.fill")
                                .font(.caption2.weight(.bold))
                                .frame(width: 22, height: 22)
                                .glassEffect(.regular, in: .circle)
                        }
                    }
                Text(title)
                    .font(.caption.weight(state == .selected ? .semibold : .regular))
                    .lineLimit(1)
                    .frame(maxWidth: 76)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityState)
    }

    @ViewBuilder
    private var ring: some View {
        switch state {
        case .unseen, .locked:
            Circle().strokeBorder(Theme.brandGradient, lineWidth: 3)
        case .selected:
            Circle().strokeBorder(Theme.brandGradient, lineWidth: 5)
        case .seen:
            Circle().strokeBorder(.secondary.opacity(0.4), lineWidth: 1.5)
        case .empty:
            Circle().strokeBorder(.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
        }
    }

    private var accessibilityState: String {
        switch state {
        case .unseen: String(localized: "New moments")
        case .seen: String(localized: "Seen")
        case .locked: String(localized: "Locked until you share yours")
        case .empty: String(localized: "No moment yet, tap to take one")
        case .selected: String(localized: "Selected, tap again to show everyone")
        }
    }
}

// MARK: - Cards

private struct ReceivedMomentCard: View {
    let moment: MomentDTO
    var onSocialChange: (MomentSocial) -> Void

    @State private var reporting: ReportSubject?
    @State private var blocking: UserDTO?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                PersonLink(user: moment.sender) {
                    HStack(spacing: 10) {
                        AvatarView(user: moment.sender, size: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(moment.sender.displayName).font(.subheadline.weight(.semibold))
                            Group {
                                if let place = moment.location?.placeName, !moment.isLocked {
                                    Text("\(moment.createdAt, format: .relative(presentation: .named)) · \(place)")
                                } else {
                                    Text(moment.createdAt, format: .relative(presentation: .named))
                                }
                            }
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1)
                        }
                    }
                }
                .accessibilityIdentifier("momentSenderLink")
                Spacer()
                TimeLeftBadge(expiresAt: moment.expiresAt)
                // Not in Xcode previews, where a glass `Menu` crashes (see `PublicMomentCard.showsMenu`).
                if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" {
                    moreMenu
                }
            }

            if moment.isLocked {
                LockedMomentPlaceholder(senderName: moment.sender.displayName)
            } else if let back = moment.backPath, let front = moment.frontPath {
                MomentPhotos(source: .remote(back: back, front: front), layout: moment.layout)
            }

            if let caption = moment.caption, !moment.isLocked {
                Text(caption).font(.subheadline)
            }

            // Reactions and the conversation (M10.3); not on locked ones, and not from older servers.
            if let social = moment.social, !moment.isLocked {
                MomentSocialBar(target: SocialTarget(moment: moment), social: social, onChange: onSocialChange)
            }
        }
        .safetyDialogs(reporting: $reporting, blocking: $blocking)
        .accessibilityElement(children: .contain)
    }

    /// Report or block (M11.2).
    private var moreMenu: some View {
        Menu {
            // A locked moment can't be reported yet (the server doesn't show it); its sender can be blocked.
            SafetyMenuItems(subject: moment.isLocked ? nil : .moment(moment.id, by: moment.sender),
                            person: moment.sender, reporting: $reporting, blocking: $blocking)
        } label: {
            Label("More", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityIdentifier("momentMenu")
    }
}

/// Stands in for a friend's moment until you've shared your own today.
struct LockedMomentPlaceholder: View {
    let senderName: String

    var body: some View {
        Theme.brandGradient
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay(.ultraThinMaterial)
            .overlay {
                VStack(spacing: 10) {
                    Image(systemName: "lock.fill").font(.largeTitle)
                    Text("Share your own moment today to unlock this one from \(senderName)")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .foregroundStyle(.primary)
            }
            .clipShape(.rect(cornerRadius: 24))
            .accessibilityIdentifier("lockedMoment")
    }
}

/// A moment taken without a connection. It goes out by itself; one the server refused can be dropped
/// (it stays in Memories).
private struct WaitingMomentCard: View {
    let entry: OutboxEntry
    let thumbnail: URL?
    var onDiscard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LocalImage(url: thumbnail, maxPixel: 300)
                .aspectRatio(3 / 4, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 16))
                .frame(width: 150)
            if let caption = entry.caption {
                Text(caption).font(.caption).lineLimit(2)
            }
            Text(entry.takenAt, format: .dateTime.weekday().hour().minute())
                .font(.caption)
                .foregroundStyle(.secondary)
            if let failure = entry.failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(3)
                Button("Don't send", role: .destructive, action: onDiscard)
                    .font(.caption.weight(.medium))
            } else {
                Label("Sends when you're online", systemImage: "icloud.and.arrow.up")
                    .font(.caption.weight(.medium))
            }
        }
        .frame(width: 150, alignment: .leading)
        .padding(10)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .accessibilityIdentifier("waitingMoment")
    }
}

private struct SentMomentCard: View {
    let moment: MomentDTO
    var onSocialChange: (MomentSocial) -> Void

    private var recipients: [MomentRecipientDTO] { moment.recipients ?? [] }
    private var viewed: Int { recipients.filter { $0.viewedAt != nil }.count }
    private var screenshotters: [String] { recipients.filter { $0.screenshotAt != nil }.map(\.user.displayName) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let back = moment.backPath, let front = moment.frontPath {
                MomentPhotos(source: .remote(back: back, front: front), layout: moment.layout,
                             cornerRadius: 16, insetFraction: 0.34)
                    .frame(width: 150)
            }
            if let caption = moment.caption {
                Text(caption).font(.caption).lineLimit(2)
            }
            if let place = moment.location?.placeName {
                Label(place, systemImage: "mappin")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if recipients.isEmpty {
                Label("Just for you", systemImage: "person.fill")
                    .font(.caption.weight(.medium))
            } else {
                Label("Seen by \(viewed) of \(recipients.count)", systemImage: "eye")
                    .font(.caption.weight(.medium))
            }
            if !screenshotters.isEmpty {
                Label("\(screenshotters.formatted(.list(type: .and))) took a screenshot", systemImage: "camera.viewfinder")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .accessibilityIdentifier("screenshotNotice")
            }
            if let social = moment.social {
                MomentSocialBar(target: SocialTarget(moment: moment), social: social, compact: true,
                                onChange: onSocialChange)
            }
            TimeLeftBadge(expiresAt: moment.expiresAt)
        }
        .frame(width: 150, alignment: .leading)
        .padding(10)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

private struct TimeLeftBadge: View {
    let expiresAt: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let hours = max(0, Int(expiresAt.timeIntervalSince(context.date) / 3600))
            Text(hours >= 1 ? "\(hours)h left" : "<1h left")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .glassEffect(.regular, in: .capsule)
        }
    }
}

#if DEBUG
#Preview("Empty") {
    MomentsView(model: PreviewData.momentsModel(PreviewData.emptyFeed, streaks: []),
                friends: PreviewData.friendsModel(withFriends: false))
        .previewEnvironment()
}

#Preview("Posted") {
    MomentsView(model: PreviewData.momentsModel(PreviewData.postedFeed), friends: PreviewData.friendsModel())
        .previewEnvironment()
}

#Preview("Friends' moments locked") {
    MomentsView(model: PreviewData.momentsModel(PreviewData.lockedFeed), friends: PreviewData.friendsModel())
        .previewEnvironment()
}
#endif
