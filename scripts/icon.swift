// Draws the app icon: swift scripts/icon.swift (from the folder that holds FoodLog.xcodeproj).
import SwiftUI
import UniformTypeIdentifiers

let s: CGFloat = 1024
let mark = ZStack {
    LinearGradient(colors: [Color(red: 1, green: 0.62, blue: 0.1), Color(red: 0.96, green: 0.36, blue: 0.05)],
                   startPoint: .top, endPoint: .bottom)
    Circle().stroke(.white.opacity(0.3), lineWidth: s * 0.065).padding(s * 0.16)
    Circle().trim(from: 0, to: 0.72).stroke(.white, style: StrokeStyle(lineWidth: s * 0.065, lineCap: .round))
        .rotationEffect(.degrees(-90)).padding(s * 0.16)
    Image(systemName: "fork.knife").font(.system(size: s * 0.3, weight: .semibold)).foregroundStyle(.white)
}.frame(width: s, height: s)

MainActor.assumeIsolated {
    let image = ImageRenderer(content: mark).cgImage!
    // App icons have no transparency: redraw without the alpha channel.
    let ctx = CGContext(data: nil, width: Int(s), height: Int(s), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: s, height: s))
    let url = URL(fileURLWithPath: "FoodLog/Assets.xcassets/AppIcon.appiconset/icon.png")
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dest))
}
