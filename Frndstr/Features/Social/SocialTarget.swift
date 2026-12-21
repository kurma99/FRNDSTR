import FrndstrAPI
import Foundation

/// What a comment thread or reactions list belongs to: a post, or a moment (live or public, M10.3).
/// Comments and reactions on a moment use the moment's ID, which is the same live, public and in Journal.
struct SocialTarget: Hashable {
    enum Kind: Hashable { case post, moment }

    let kind: Kind
    let id: UUID
    /// The post's author or the moment's sender. They may delete any comment.
    let owner: UserDTO
    /// Shown above the conversation.
    let caption: String?
    let date: Date

    init(post: PostDTO) {
        self.init(kind: .post, id: post.id, owner: post.author, caption: post.caption, date: post.createdAt)
    }

    init(moment: MomentDTO) {
        self.init(kind: .moment, id: moment.id, owner: moment.sender, caption: moment.caption, date: moment.createdAt)
    }

    init(publicMoment moment: PublicMomentDTO) {
        self.init(kind: .moment, id: moment.id, owner: moment.owner, caption: moment.caption, date: moment.takenAt)
    }

    /// One of your own moments in Journal.
    init(memory: ArchivedMoment, owner: UserDTO) {
        self.init(kind: .moment, id: memory.id, owner: owner, caption: memory.caption, date: memory.createdAt)
    }

    init(kind: Kind, id: UUID, owner: UserDTO, caption: String?, date: Date) {
        self.kind = kind
        self.id = id
        self.owner = owner
        self.caption = caption
        self.date = date
    }
}

extension APIClient {
    func comments(for target: SocialTarget) async throws -> [CommentDTO] {
        switch target.kind {
        case .post: try await comments(for: target.id)
        case .moment: try await comments(forMoment: target.id)
        }
    }

    func addComment(_ text: String, to target: SocialTarget) async throws -> CommentDTO {
        switch target.kind {
        case .post: try await addComment(text, to: target.id)
        case .moment: try await addComment(text, toMoment: target.id)
        }
    }

    func deleteComment(_ comment: CommentDTO, from target: SocialTarget) async throws {
        switch target.kind {
        case .post: try await deleteComment(comment.id)
        case .moment: try await deleteComment(comment.id, fromMoment: target.id)
        }
    }

    func reactions(for target: SocialTarget) async throws -> [ReactionDTO] {
        switch target.kind {
        case .post: try await reactions(for: target.id)
        case .moment: try await reactions(forMoment: target.id)
        }
    }
}
