import FrndstrAPI
import SwiftUI

/// Plays a month's moments one after another, story style (see `StoryPlayer` for the controls).
struct MemoriesPlayerView: View {
    let startIndex: Int
    let archive: MomentArchive

    static let secondsPerMoment: Double = 3

    @Environment(AppModel.self) private var app
    @State private var memories: [ArchivedMoment]
    @State private var pendingDelete: ArchivedMoment?
    @State private var message: String?
    /// Reactions and comment counts from the server, per memory, loaded as each one comes on screen.
    @State private var socials: [UUID: MomentSocial] = [:]
    @State private var isSocialOpen = false

    init(memories: [ArchivedMoment], startIndex: Int, archive: MomentArchive) {
        _memories = State(initialValue: memories)
        self.startIndex = startIndex
        self.archive = archive
    }

    var body: some View {
        StoryPlayer(items: memories, startIndex: startIndex, secondsPerItem: Self.secondsPerMoment,
                    onShow: loadSocial, isHeld: pendingDelete != nil || message != nil || isSocialOpen) { memory in
            ArchivedMomentPhotos(memory: memory, archive: archive)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(memory.caption ?? String(localized: "Moment"))
                .accessibilityValue(Text(memory.createdAt, format: .dateTime.day().month().year()))
        } header: { memory in
            VStack(alignment: .leading, spacing: 6) {
                StoryHeader(date: memory.createdAt, caption: memory.caption, place: memory.location?.placeName)
                if PublicMoments.shared.isPublic(memory.id) {
                    PublicBadge(takenAt: memory.createdAt)
                }
            }
        } actions: { memory in
            // Days with several moments open here, so this is where duplicates get removed.
            Button("Save to Photos", systemImage: "square.and.arrow.down") {
                Task { message = await archive.saveToPhotos(memory) }
            }
            Button("Save both photos separately", systemImage: "square.and.arrow.down.on.square") {
                Task { message = await archive.saveToPhotos(memory, separately: true) }
            }
            PublicToggleButton(isPublic: PublicMoments.shared.isPublic(memory.id)) {
                Task { message = await PublicMoments.shared.toggle(memory, archive: archive, using: app) }
            }
            Button("Delete memory", systemImage: "trash", role: .destructive) { pendingDelete = memory }
        }
        .footer { memory in
            if let social = socials[memory.id], let me = app.currentUser, showsSocial(social, for: memory) {
                MomentSocialBar(target: SocialTarget(memory: memory, owner: me), social: social,
                                onPresentingChange: { isSocialOpen = $0 }) { socials[memory.id] = $0 }
                    .foregroundStyle(.white)
            }
        }
        .confirmationDialog("Delete this memory?", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible, presenting: pendingDelete) { memory in
            Button("Delete", role: .destructive) {
                archive.deleteEverywhere(memory, using: app)
                memories.removeAll { $0.id == memory.id }
            }
        } message: { _ in
            Text("It's removed from this iPhone and from your backup on the server, so it can't be recovered.")
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {}
    }

    /// Public ones always (friends can react there); private ones only if they had a conversation,
    /// which only you see now.
    private func showsSocial(_ social: MomentSocial, for memory: ArchivedMoment) -> Bool {
        PublicMoments.shared.isPublic(memory.id) || social.totalReactions > 0 || social.commentCount > 0
    }

    /// Older servers (404) and memories the server doesn't know simply show no bar.
    private func loadSocial(_ memory: ArchivedMoment) {
        guard socials[memory.id] == nil, let client = app.client else { return }
        Task {
            if let social = try? await client.momentSocial(memory.id) { socials[memory.id] = social }
        }
    }
}

/// An archived moment as its two photos, so tapping the small one switches them. The composite shows
/// until both are decoded (and stays if one of them is missing).
struct ArchivedMomentPhotos: View {
    let memory: ArchivedMoment
    let archive: MomentArchive

    @State private var photos: (back: UIImage, front: UIImage)?

    var body: some View {
        Group {
            if let photos {
                MomentPhotos(source: .local(back: photos.back, front: photos.front), layout: memory.layout,
                             canRearrange: false)
            } else {
                ArchivedMomentImage(memory: memory, archive: archive)
            }
        }
        .task(id: memory.id) {
            async let back = LocalImage.load(archive.fileURL(for: memory.id, .back), maxPixel: 1600)
            async let front = LocalImage.load(archive.fileURL(for: memory.id, .front), maxPixel: 1200)
            if let back = await back, let front = await front { photos = (back, front) }
        }
    }
}

/// An archived moment's composite; the thumbnail shows instantly, the full image replaces it once decoded.
struct ArchivedMomentImage: View {
    let memory: ArchivedMoment
    let archive: MomentArchive

    var body: some View {
        ZStack {
            LocalImage(url: archive.thumbnailURL(for: memory.id), maxPixel: 360)
            LocalImage(url: archive.fileURL(for: memory.id, .composite), maxPixel: 1600)
        }
    }
}
