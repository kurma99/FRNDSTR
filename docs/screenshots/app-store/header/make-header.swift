// Renders the App Store header (5244 × 2950) and search results asset (3840 × 2560) from the 6.3" screenshots:
//   swift docs/screenshots/app-store/header/make-header.swift
// Same brand gradient and wordmark font as the app (Theme.swift). Everything important stays in the
// middle, since the App Store crops the header differently per device and orientation.
import AppKit
import SwiftUI

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let shots = root.deletingLastPathComponent().appending(path: "6.3")

let brand: [Color] = [
    Color(red: 0.82, green: 0.87, blue: 0.45), Color(red: 0.98, green: 0.88, blue: 0.42),
    Color(red: 0.98, green: 0.79, blue: 0.32), Color(red: 0.96, green: 0.65, blue: 0.33),
]
let ink = Color(red: 0.17, green: 0.14, blue: 0.04)

func screenshot(_ name: String) -> Image {
    Image(nsImage: NSImage(contentsOf: shots.appending(path: name))!)
}

/// A screenshot in a simple dark iPhone frame.
struct Phone: View {
    let image: Image
    let height: CGFloat

    var body: some View {
        let width = height * 1206 / 2622
        image
            .resizable()
            .frame(width: width, height: height)
            .clipShape(.rect(cornerRadius: width * 0.13))
            .padding(width * 0.035)
            .background(.black, in: .rect(cornerRadius: width * 0.16))
            .shadow(color: .black.opacity(0.28), radius: 40, y: 24)
    }
}

/// `size` in points (rendered at 3×). The search results asset is 3:2 and shown small, so it uses
/// bigger phones and only the wordmark.
struct Header: View {
    var size = CGSize(width: 1748, height: 983.333)
    var showsTagline = true
    var phoneHeight: CGFloat = 840
    var titleY: CGFloat = -330
    var phonesY: CGFloat = 380

    var body: some View {
        ZStack {
            MeshGradient(
                width: 3, height: 3,
                points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.58, 0.42], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
                colors: [brand[0], brand[1], brand[2], brand[1], brand[2], brand[3], brand[2], brand[3], brand[3]]
            )

            VStack(spacing: 6) {
                Text("Frndstr")
                    .font(.custom("SnellRoundhand-Black", size: 170))
                if showsTagline {
                    Text("Daily moments with your friends, on your own server.")
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .opacity(0.85)
                }
            }
            .foregroundStyle(ink)
            .offset(y: titleY)

            // Three phones fanned out, running off the bottom edge.
            let side = phoneHeight * 0.905
            ZStack {
                Phone(image: screenshot("2-friends.png"), height: side)
                    .rotationEffect(.degrees(-8))
                    .offset(x: -phoneHeight * 0.43, y: phoneHeight * 0.083)
                Phone(image: screenshot("3-journal.png"), height: side)
                    .rotationEffect(.degrees(8))
                    .offset(x: phoneHeight * 0.43, y: phoneHeight * 0.083)
                Phone(image: screenshot("1-moments.png"), height: phoneHeight)
            }
            .offset(y: phonesY)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

@MainActor
func render(_ view: some View, to name: String) {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 3
    guard let cgImage = renderer.cgImage else { fatalError("rendering failed") }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    let out = root.appending(path: name)
    try! rep.representation(using: .png, properties: [:])!.write(to: out)
    print("\(rep.pixelsWide) × \(rep.pixelsHigh) → \(out.path)")
}

MainActor.assumeIsolated {
    // 1748 × 983.3 pt → 5244 × 2950 px
    render(Header(), to: "header-5244x2950.png")
    // 1280 × 853.3 pt → 3840 × 2560 px
    render(Header(size: CGSize(width: 1280, height: 853.333), showsTagline: false, phoneHeight: 900,
                  titleY: -300, phonesY: 330),
           to: "search-results-3840x2560.png")
}
