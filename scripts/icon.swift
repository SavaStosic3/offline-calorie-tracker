// Draws the app icon: swift scripts/icon.swift (from the folder that holds FoodLog.xcodeproj).
import SwiftUI
import UniformTypeIdentifiers

/// Our own fork and knife. Drawn here because Apple doesn't allow its SF Symbols in app icons or logos.
struct Cutlery: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * w, y: r.minY + y * h) }
        func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Path {
            Path(roundedRect: CGRect(origin: at(x - width / 2, y), size: CGSize(width: width * w, height: height * h)), cornerRadius: width * w / 2)
        }
        // Fork: three tines on a round-bottomed head, and a handle.
        var head = Path()
        head.move(to: at(0.08, 0.27))
        head.addLine(to: at(0.44, 0.27))
        head.addLine(to: at(0.44, 0.34))
        head.addCurve(to: at(0.26, 0.54), control1: at(0.44, 0.46), control2: at(0.36, 0.54))
        head.addCurve(to: at(0.08, 0.34), control1: at(0.16, 0.54), control2: at(0.08, 0.46))
        var p = head.union(bar(0.26, 0.4, 0.11, 0.6))
        for x in [0.12, 0.26, 0.40] { p = p.union(bar(x, 0, 0.08, 0.36)) }
        // Knife: a blade with a straight back and a curved edge, and a handle.
        var blade = Path()
        blade.move(to: at(0.86, 0.03))
        blade.addCurve(to: at(0.64, 0.56), control1: at(0.70, 0.06), control2: at(0.62, 0.30))
        blade.addLine(to: at(0.86, 0.56))
        blade.closeSubpath()
        return p.union(blade.strokedPath(StrokeStyle(lineWidth: 0.03 * w, lineJoin: .round))).union(blade).union(bar(0.82, 0.4, 0.11, 0.6))
    }
}

let s: CGFloat = 1024
let mark = ZStack {
    LinearGradient(colors: [Color(red: 1, green: 0.62, blue: 0.1), Color(red: 0.96, green: 0.36, blue: 0.05)],
                   startPoint: .top, endPoint: .bottom)
    Circle().stroke(.white.opacity(0.3), lineWidth: s * 0.065).padding(s * 0.16)
    Circle().trim(from: 0, to: 0.72).stroke(.white, style: StrokeStyle(lineWidth: s * 0.065, lineCap: .round))
        .rotationEffect(.degrees(-90)).padding(s * 0.16)
    Cutlery().fill(.white).frame(width: s * 0.31, height: s * 0.38)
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
