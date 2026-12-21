import FrndstrAPI
import SwiftUI

/// Under a moment (live or public, M10.3): your reaction, who reacted, and the conversation.
/// Reacting updates right away and is corrected by the server's answer; `onChange` hands the
/// new state to whoever owns the moment (`MomentsModel`, `PublicFeedModel`).
struct MomentSocialBar: View {
    let target: SocialTarget
    let social: MomentSocial
    /// Small cards (your own moments in the Moments tab): only the counts, tapping opens the conversation.
    var compact = false
    /// Tells a story player to hold the current moment while the picker or a sheet is open.
    var onPresentingChange: (Bool) -> Void = { _ in }
    var onChange: (MomentSocial) -> Void

    @Environment(AppModel.self) private var app
    @State private var showPicker = false
    @State private var showReactions = false
    @State private var showComments = false

    var body: some View {
        Group {
            if compact { compactRow } else { fullRow }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showComments) {
            CommentsView(target: target) { count in
                var updated = social
                updated.commentCount = count
                onChange(updated)
            }
        }
        .sheet(isPresented: $showReactions) {
            ReactionsListView(target: target)
        }
        .onChange(of: showPicker || showComments || showReactions) { _, presenting in
            onPresentingChange(presenting)
        }
    }

    private var compactRow: some View {
        Button { showComments = true } label: {
            HStack(spacing: 8) {
                if social.totalReactions > 0 {
                    Text("\(social.reactions.prefix(2).map(\.emoji).joined()) \(social.totalReactions)")
                }
                Label("\(social.commentCount)", systemImage: "bubble.right")
            }
            .font(.caption.weight(.medium))
        }
        .accessibilityLabel(Text("^[\(social.totalReactions) reaction](inflect: true), ^[\(social.commentCount) comment](inflect: true)"))
        .accessibilityIdentifier("momentCommentsButton")
    }

    private var fullRow: some View {
        HStack(spacing: 14) {
            reactButton
            if social.totalReactions > 0 {
                Button { showReactions = true } label: {
                    HStack(spacing: 4) {
                        Text(social.reactions.prefix(3).map(\.emoji).joined())
                        Text(social.totalReactions, format: .number).fontWeight(.semibold)
                    }
                    .font(.subheadline)
                }
                .accessibilityLabel(Text("^[\(social.totalReactions) reaction](inflect: true)"))
                .accessibilityIdentifier("momentReactionSummary")
            }
            Spacer()
            Button { showComments = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "bubble.right")
                    if social.commentCount > 0 {
                        Text(social.commentCount, format: .number).fontWeight(.semibold)
                    }
                }
                .font(.title3)
            }
            .accessibilityLabel(Text("^[\(social.commentCount) comment](inflect: true)"))
            .accessibilityIdentifier("momentCommentsButton")
        }
    }

    /// Shows your emoji; tap to pick, change, or tap the same one again to take it back.
    private var reactButton: some View {
        Button { showPicker = true } label: {
            Group {
                if let emoji = social.myReaction {
                    Text(emoji)
                } else {
                    Image(systemName: "face.smiling")
                }
            }
            .font(.title3)
        }
        .accessibilityLabel(social.myReaction.map { "Your reaction \($0)" } ?? "React")
        .accessibilityIdentifier("momentReactButton")
        .popover(isPresented: $showPicker) {
            ReactionPicker(emojis: app.reactionEmojis, selected: social.myReaction) { emoji in
                showPicker = false
                react(emoji == social.myReaction ? nil : emoji)
            }
            .presentationCompactAdaptation(.popover)
        }
    }

    private func react(_ emoji: String?) {
        guard let client = app.client else { return }
        let before = social
        onChange(social.applying(emoji))
        Task {
            do {
                let updated = if let emoji {
                    try await client.react(toMoment: target.id, with: emoji)
                } else {
                    try await client.removeReaction(fromMoment: target.id)
                }
                onChange(updated)
            } catch {
                onChange(before)
                app.handle(error)
            }
        }
    }
}

/// Row of emoji reactions in a glass capsule.
struct ReactionPicker: View {
    let emojis: [String]
    let selected: String?
    let onPick: (String) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(emojis, id: \.self) { emoji in
                Button {
                    onPick(emoji)
                } label: {
                    Text(emoji)
                        .font(.system(size: 30))
                        .padding(6)
                        .background {
                            if emoji == selected {
                                Circle().fill(.tint.opacity(0.25))
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(emoji)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }
}


#if DEBUG
#Preview("Moment social bar") {
    let moment = PreviewData.postedFeed.received[0]
    VStack(alignment: .leading, spacing: 24) {
        MomentSocialBar(target: SocialTarget(moment: moment), social: moment.social!) { _ in }
        MomentSocialBar(target: SocialTarget(moment: moment), social: MomentSocial()) { _ in }
        MomentSocialBar(target: SocialTarget(moment: moment), social: moment.social!, compact: true) { _ in }
            .frame(width: 150, alignment: .leading)
    }
    .padding()
    .previewEnvironment()
}
#endif
