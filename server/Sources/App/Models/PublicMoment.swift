import Fluent
import FrndstrAPI
import Vapor

/// A moment its sender keeps public: their friends see it in the Friends feed once its 24 hours are over.
/// Unlike moments it's kept; the owner's phone uploads the composite from its archive.
final class PublicMoment: Model, @unchecked Sendable {
    static let schema = "public_moments"

    /// The moment's ID in the owner's on-device archive.
    @ID(key: .id) var id: UUID?
    @Parent(key: "owner_id") var owner: User
    @OptionalField(key: "caption") var caption: String?
    @Field(key: "taken_at") var takenAt: Date
    @OptionalField(key: "latitude") var latitude: Double?
    @OptionalField(key: "longitude") var longitude: Double?
    @OptionalField(key: "place_name") var placeName: String?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(id: UUID, ownerID: UUID, caption: String?, takenAt: Date, location: PostLocation?) {
        self.id = id
        self.$owner.id = ownerID
        self.caption = caption
        self.takenAt = takenAt
        self.latitude = location?.latitude
        self.longitude = location?.longitude
        self.placeName = location?.placeName
    }

    var location: PostLocation? {
        guard let latitude, let longitude else { return nil }
        return PostLocation(latitude: latitude, longitude: longitude, placeName: placeName)
    }

    /// Needs `owner` loaded.
    func toDTO() throws -> PublicMomentDTO {
        let id = try requireID()
        return PublicMomentDTO(id: id, owner: try owner.toDTO(), caption: caption, takenAt: takenAt, location: location,
                               imagePath: API.Path.publicMomentFile(id, "image"),
                               thumbnailPath: API.Path.publicMomentFile(id, "thumb"))
    }

    static func directoryRoot(_ mediaDirectory: String) -> String { "\(mediaDirectory)/public-moments" }

    /// Holds `image.jpg` (the composite) and `thumb.jpg`.
    static func directory(for id: UUID, in app: Application) -> String {
        "\(directoryRoot(app.appConfig.mediaDirectory))/\(id.uuidString)"
    }
}
