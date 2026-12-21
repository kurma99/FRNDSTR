import CoreLocation
import Foundation
import FrndstrAPI
import Photos

enum PhotoSaverError: LocalizedError {
    case notAuthorized

    var errorDescription: String? {
        String(localized: "Frndstr isn't allowed to add to your photo library. You can change this in Settings › Privacy › Photos.")
    }
}

/// Adds the app's own images (your moments) to the photo library, with caption, place and date written in.
/// Uses add-only access, so Frndstr never reads the user's library.
enum PhotoSaver {
    /// Saves an image the app already has (e.g. the sender's own moment).
    static func saveImage(_ data: Data, metadata: SaveMetadata) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw PhotoSaverError.notAuthorized }
        let tagged = try MetadataWriter.writeImage(data, metadata: metadata)
        let location = metadata.location.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: tagged, options: nil)
            request.creationDate = metadata.date
            request.location = location
        }
    }
}
