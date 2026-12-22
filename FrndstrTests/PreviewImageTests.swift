import FrndstrAPI
import SwiftUI
import Testing
import UIKit
@testable import Frndstr

/// Renders fixed views with `PreviewData` into PNGs (light and dark), attached to the test results so a
/// layout can be looked at without the simulator. No comparison with reference images: the tests only
/// check that something was drawn.
@MainActor
@Suite struct PreviewImageTests {
    /// iPhone 17/18 Pro width in points.
    private static let width: CGFloat = 402

    @Test func friendsBar() throws {
        // Wider than a phone, so the whole row (you, four friends, "+") is in the picture.
        try render("friends-bar", width: 620) {
            FriendsBar(me: PreviewData.me, friends: PreviewData.friends, incomingCount: 1,
                       filter: .constant(PreviewData.anna.id), scrolls: false)
        }
    }

    @Test func publicMomentCards() throws {
        try render("public-moment-own-live") {
            PublicMomentCard(moment: PreviewData.ownLivePublic, isOwn: true, showsMenu: false) {}
                .padding(.horizontal, 16)
        }
        try render("public-moment-own-public") {
            PublicMomentCard(moment: PreviewData.ownPublic, isOwn: true, showsMenu: false) {}
                .padding(.horizontal, 16)
        }
        try render("public-moment-friend") {
            PublicMomentCard(moment: PreviewData.publicMoments[1], isOwn: false, showsMenu: false) {}
                .padding(.horizontal, 16)
        }
    }

    @Test func emptyStates() throws {
        try render("empty-feed-everyone") { PublicFeedEmptyState(user: nil) }
        try render("empty-feed-you") { PublicFeedEmptyState(user: PreviewData.me, isMe: true) }
        try render("empty-feed-friend") { PublicFeedEmptyState(user: PreviewData.dani) }
        try render("locked-moment") {
            LockedMomentPlaceholder(senderName: PreviewData.anna.displayName)
                .padding(.horizontal, 16)
        }
    }

    // MARK: Helpers

    private func render(_ name: String, width: CGFloat = PreviewImageTests.width, @ViewBuilder _ content: () -> some View) throws {
        let view = content()
        for scheme in [ColorScheme.light, .dark] {
            let renderer = ImageRenderer(content: view
                .frame(width: width)
                .padding(.vertical, 16)
                .background(Color(.systemBackground))
                .previewEnvironment()
                .environment(\.colorScheme, scheme))
            renderer.scale = 2
            // Read on the main actor first: `#require` would evaluate the property access in its own closure.
            let rendered = renderer.cgImage
            let image = UIImage(cgImage: try #require(rendered, "\(name) didn't render"), scale: renderer.scale, orientation: .up)
            #expect(image.size.width == width, "\(name)")
            #expect(Self.colorCount(in: image) > 2, "\(name) looks blank")
            let data = image.pngData()
            let png = try #require(data)
            Attachment.record(png, named: "\(name)-\(scheme == .dark ? "dark" : "light").png")
        }
    }

    /// Distinct colours on a coarse grid: a blank (or single-colour) image has one or two.
    private static func colorCount(in image: UIImage) -> Int {
        guard let cgImage = image.cgImage, let data = cgImage.dataProvider?.data as Data? else { return 0 }
        let bytesPerPixel = cgImage.bitsPerPixel / 8
        var colors = Set<UInt32>()
        for y in stride(from: 0, to: cgImage.height, by: max(1, cgImage.height / 40)) {
            for x in stride(from: 0, to: cgImage.width, by: max(1, cgImage.width / 40)) {
                let offset = y * cgImage.bytesPerRow + x * bytesPerPixel
                colors.insert(UInt32(data[offset]) << 16 | UInt32(data[offset + 1]) << 8 | UInt32(data[offset + 2]))
            }
        }
        return colors.count
    }
}
