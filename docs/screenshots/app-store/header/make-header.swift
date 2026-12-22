// Renders the App Store header (5244 × 2950) from the 6.3" screenshots:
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

struct Header: View {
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
                Text("Daily moments with your friends, on your own server.")
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .opacity(0.85)
            }
            .foregroundStyle(ink)
            .offset(y: -330)

            // Three phones fanned out, running off the bottom edge.
            ZStack {
                Phone(image: screenshot("2-friends.png"), height: 760)
                    .rotationEffect(.degrees(-8))
                    .offset(x: -360, y: 70)
                Phone(image: screenshot("3-journal.png"), height: 760)
                    .rotationEffect(.degrees(8))
                    .offset(x: 360, y: 70)
                Phone(image: screenshot("1-moments.png"), height: 840)
            }
            .offset(y: 380)
        }
        .frame(width: 1748, height: 983.333)
        .clipped()
    }
}

MainActor.assumeIsolated {
    let renderer = ImageRenderer(content: Header())
    renderer.scale = 3   // 1748 × 983.3 pt → 5244 × 2950 px
    guard let cgImage = renderer.cgImage else { fatalError("rendering failed") }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    let out = root.appending(path: "header-5244x2950.png")
    try! rep.representation(using: .png, properties: [:])!.write(to: out)
    print("\(rep.pixelsWide) × \(rep.pixelsHigh) → \(out.path)")
}
