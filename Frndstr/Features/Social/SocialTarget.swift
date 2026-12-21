import FrndstrAPI
import Foundation

/// The moment a comment thread or reactions list belongs to, live, public or in Journal (M10.3).
/// Its ID is the same in all three, so the conversation is too.
struct SocialTarget: Hashable {
    let id: UUID
    /// The moment's sender. They may delete any comment.
    let owner: UserDTO
    /// Shown above the conversation.
    let caption: String?
    let date: Date

    init(moment: MomentDTO) {
        self.init(id: moment.id, owner: moment.sender, caption: moment.caption, date: moment.createdAt)
    }

    init(publicMoment moment: PublicMomentDTO) {
        self.init(id: moment.id, owner: moment.owner, caption: moment.caption, date: moment.takenAt)
    }

    /// One of your own moments in Journal.
    init(memory: ArchivedMoment, owner: UserDTO) {
        self.init(id: memory.id, owner: owner, caption: memory.caption, date: memory.createdAt)
    }

    init(id: UUID, owner: UserDTO, caption: String?, date: Date) {
        self.id = id
        self.owner = owner
        self.caption = caption
        self.date = date
    }
}

extension APIClient {
    func comments(for target: SocialTarget) async throws -> [CommentDTO] {
        try await comments(forMoment: target.id)
    }

    func addComment(_ text: String, to target: SocialTarget) async throws -> CommentDTO {
        try await addComment(text, toMoment: target.id)
    }

    func deleteComment(_ comment: CommentDTO, from target: SocialTarget) async throws {
        try await deleteComment(comment.id, fromMoment: target.id)
    }

    func reactions(for target: SocialTarget) async throws -> [ReactionDTO] {
        try await reactions(forMoment: target.id)
    }
}
