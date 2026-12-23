import SwiftUI

// Rings, bars and the glass, drawn each theme's own way. The numbers beside them carry the meaning, so screen readers skip them all.

/// A ring filled to `progress` (past 1 it stays full), or what the theme has in its place: a wreath, a slice of fruit, a dial.
struct Ring: View {
    /// The diary's big one, a small one beside its name, or a widget's plate, which has a number in the middle in every theme.
    enum Kind { case big, small, plate }

    let progress: Double
    let color: Color
    var kind = Kind.big
    var half = ""               // the number at the bottom of the dial
    @Environment(\.theme) private var theme

    var body: some View {
        Dial(progress: progress, color: color, kind: kind, half: half, theme: theme)
            .aspectRatio(theme == .scale && kind == .small ? 1.6 : 1, contentMode: .fit)
            .padding(theme != .standard || kind == .plate ? 0 : kind == .big ? -6.5 : -3)      // Standard's stroke lies half outside
            .animation(.snappy, value: progress).accessibilityHidden(true)
    }
}

extension Theme {
    /// Whether a ring has room for its number inside.
    func holds(_ kind: Ring.Kind) -> Bool {
        kind == .plate || !(self == .scale || kind == .big && self == .smoothie || kind == .small && self == .citrus)
    }
}

/// The drawing itself. It's animatable, so a ring fills up instead of jumping.
private struct Dial: View, Animatable {
    var progress: Double
    let color: Color, kind: Ring.Kind, half: String, theme: Theme
    var animatableData: Double { get { progress } set { progress = newValue } }

    var body: some View {
        Canvas { c, size in
            let r = min(size.width, size.height) / 2, m = CGPoint(x: size.width / 2, y: size.height / 2), p = min(max(progress, 0), 1), small = kind == .small
            switch theme {
            case .olive where !small: wreath(c, m, r, p)
            case .salt: grains(c, m, r, p)
            case .citrus: slice(c, m, r, Array(repeating: color, count: small ? 8 : 10), lit: p, hole: small ? 0 : 0.64, theme: theme)
            case .smoothie: blob(c, m, r, p)
            case .scale where small: gauge(c, CGPoint(x: m.x, y: size.height - 4), min(size.width / 2, size.height - 4), min(max(progress, 0), 1.05))
            case .scale: scale(c, m, r, p)
            case .enamel:
                ring(c, m, r, p, r * 0.16, .butt)
                c.stroke(circle(m, r * 0.7), with: .color(color.opacity(0.18)), lineWidth: max(r * 0.024, 1))
            default: ring(c, m, r, p, r * (theme == .fig ? 0.13 : theme == .standard ? 0.21 : small ? 0.24 : 0.22), .round)
            }
        }
    }

    private func ring(_ c: GraphicsContext, _ m: CGPoint, _ r: CGFloat, _ p: Double, _ width: CGFloat, _ cap: CGLineCap) {
        let line = circle(m, r - width / 2)
        c.stroke(line, with: .color(color.opacity(0.18)), lineWidth: width)
        if p > 0 { c.stroke(arc(m, r - width / 2, 0, p), with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: p < 1 ? cap : .butt)) }
    }

    /// Olive: pairs of leaves on a stem.
    private func wreath(_ c: GraphicsContext, _ m: CGPoint, _ size: CGFloat, _ p: Double) {
        let s = size / 63, r = 52 * s, pairs = 17.0
        c.stroke(circle(m, r), with: .color(color.opacity(0.2)), lineWidth: 1.5 * s)
        c.stroke(arc(m, r, 0, p), with: .color(color), lineWidth: 1.5 * s)
        for i in 0..<Int(pairs) {
            for side in [1.0, -1] {
                let at = (Double(i) + (side > 0 ? 0.1 : 0.5)) / pairs
                var leaf = c
                leaf.translateBy(x: point(m, r, at).x, y: point(m, r, at).y)
                leaf.rotate(by: .degrees(at * 360 - side * 34))
                leaf.scaleBy(x: s, y: s)
                leaf.fill(Path { l in
                    l.move(to: .zero)
                    l.addCurve(to: CGPoint(x: 15.5, y: 0), control1: CGPoint(x: 3, y: -4.6), control2: CGPoint(x: 10, y: -5))
                    l.addCurve(to: .zero, control1: CGPoint(x: 10, y: 4.6), control2: CGPoint(x: 3, y: 4.2))
                }, with: .color(color.opacity(at < p ? 1 : 0.2)))
            }
        }
    }

    /// Salt & Pepper: a ring of peppercorns, two deep when it's big.
    private func grains(_ c: GraphicsContext, _ m: CGPoint, _ r: CGFloat, _ p: Double) {
        let small = kind == .small, dot = r * (small ? 0.076 : 0.04)
        for (row, n) in small ? [(0.9, 24)] : [(0.945, 48), (0.818, 42)] {
            for i in 0..<n {
                let at = (Double(i) + 0.5) / Double(n)
                c.fill(circle(point(m, r * row, at), dot), with: .color(color.opacity(at < p ? 1 : 0.18)))
            }
        }
    }

    /// Smoothie: a round glass seen from the side.
    private func blob(_ c: GraphicsContext, _ m: CGPoint, _ r: CGFloat, _ p: Double) {
        var c = c
        c.clip(to: circle(m, r))
        let box = CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)
        c.fill(Path(box), with: .color(color.opacity(0.16)))
        if p > 0 { c.fill(wave(box, top: box.maxY - box.height * p * 0.92, height: r * 0.2, phase: 0), with: .color(color.opacity(0.5))) }
    }

    /// Kitchen Scale: the dial, once around for the whole goal, where it stops. On a plate a pointer runs along the rim, clear of the number.
    private func scale(_ c: GraphicsContext, _ m: CGPoint, _ r: CGFloat, _ p: Double) {
        let s = r / 63, plate = kind == .plate
        if !plate {
            c.fill(circle(m, r), with: .color(theme.page.opacity(0.35)))
            c.stroke(circle(m, r - 1.5 * s), with: .color(theme.ink), lineWidth: 3 * s)
        }
        for i in 0..<40 {
            let at = Double(i) / 40, long = i % 10 == 0, passed = plate && at < p
            c.stroke(Path { $0.move(to: point(m, r - 6 * s, at)); $0.addLine(to: point(m, r - (long ? 15 : i % 2 == 0 ? 12 : 9.5) * s, at)) },
                     with: .color(passed ? color : theme.ink.opacity(plate ? 0.3 : 1)), lineWidth: (long || passed ? 2.5 : 1.2) * s)
        }
        if plate {
            c.stroke(Path { $0.move(to: point(m, r - 2 * s, p)); $0.addLine(to: point(m, r - 17 * s, p)) }, with: .color(theme.accent(.red)), style: StrokeStyle(lineWidth: 4 * s, lineCap: .round))
            return
        }
        for (label, y) in [("0", -1.0), (half, 1)] {
            c.draw(Text(label).font(theme.font(13 * s, .bold, number: true)).foregroundStyle(theme.ink), at: CGPoint(x: m.x, y: m.y + y * 39 * s))
        }
        needle(c, m, tip: point(m, r - 15 * s, p), tail: point(m, -13 * s, p), 3.5 * s)
    }

    /// Kitchen Scale: half a dial.
    private func gauge(_ c: GraphicsContext, _ m: CGPoint, _ r: CGFloat, _ p: Double) {
        let s = r / 30
        for i in 0...10 {
            let at = (Double(i) / 10 - 0.5) * 0.47
            c.stroke(Path { $0.move(to: point(m, r - s, at)); $0.addLine(to: point(m, r - (i % 5 == 0 ? 8 : 5) * s, at)) }, with: .color(theme.ink), lineWidth: 1.5 * s)
        }
        needle(c, m, tip: point(m, r - 9 * s, (p - 0.5) * 0.47), tail: m, 2.5 * s)
    }

    private func needle(_ c: GraphicsContext, _ m: CGPoint, tip: CGPoint, tail: CGPoint, _ width: CGFloat) {
        c.stroke(Path { $0.move(to: tail); $0.addLine(to: tip) }, with: .color(theme.accent(.red)), style: StrokeStyle(lineWidth: width, lineCap: .round))
        c.fill(circle(m, width * 1.6), with: .color(theme.accent(.red)))
        c.fill(circle(m, width * 0.55), with: .color(theme.card))
    }
}

/// A slice of fruit with a wedge for each color, the first ones lit up to `lit`. `hole`: room for a number, as a part of the radius.
private func slice(_ c: GraphicsContext, _ m: CGPoint, _ r: CGFloat, _ colors: [Color], lit: Double, hole: Double, theme: Theme) {
    let rind = r * 0.09, big = hole > 0, out = r - rind * 2.2, inner = big ? r * hole : r * 0.12, n = Double(colors.count)
    let pith = Color(uiColor: sided(light: 0xFFFBE9, dark: 0x343F18))
    c.fill(circle(m, r - rind / 2), with: .color(pith))
    c.stroke(circle(m, r - rind / 2), with: .color(colors[0]), lineWidth: rind)
    for (i, color) in colors.enumerated() {
        let pad = r * (big ? 0.041 : 0.06) / (2 * .pi), a = Double(i) / n, b = Double(i + 1) / n
        let wedge = Path { w in
            w.move(to: big ? point(m, inner, a + pad / inner) : point(m, inner, (a + b) / 2))
            w.addArc(center: m, radius: out, startAngle: turn(a + pad / out), endAngle: turn(b - pad / out), clockwise: false)
            if big { w.addArc(center: m, radius: inner, startAngle: turn(b - pad / inner), endAngle: turn(a + pad / inner), clockwise: true) }
            w.closeSubpath()
        }
        for strength in [0.22, 0.8 * min(max(lit * n - Double(i), 0), 1)] where strength > 0 {
            c.fill(wedge, with: .color(color.opacity(strength)))
        }
    }
    if big { c.fill(circle(m, inner - r * 0.06), with: .color(theme.card)) }
}

/// A bar filled to `progress`: rounded, or a theme's row of grains, ruler or enamel tray.
struct Bar: View {
    let progress: Double
    let color: Color
    var height: CGFloat = 8
    @Environment(\.theme) private var theme

    var body: some View {
        let p = min(max(progress, 0), 1)
        GeometryReader { g in
            switch theme {
            case .salt:
                let n = max(Int(g.size.width / 8), 8), step = g.size.width / CGFloat(n), dot = min(step * 0.62, g.size.height)
                HStack(spacing: step - dot) {
                    ForEach(0..<n, id: \.self) { i in Circle().fill(color.opacity((Double(i) + 0.5) / Double(n) < p ? 1 : 0.18)).frame(width: dot, height: dot) }
                }
                .frame(maxHeight: .infinity)
            case .scale:
                VStack(spacing: 0) {
                    ZStack(alignment: .leading) {
                        color.opacity(0.18)
                        color.frame(width: g.size.width * p)
                    }
                    .clipShape(.rect(cornerRadius: 1)).frame(height: g.size.height * 0.5)
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(0..<11) { i in
                            theme.ink.opacity(0.65).frame(width: 1, height: g.size.height * (i % 5 == 0 ? 0.5 : 0.3))
                            if i < 10 { Spacer(minLength: 0) }
                        }
                    }
                }
            case .enamel:
                ZStack(alignment: .leading) {
                    theme.card
                    color.frame(width: g.size.width * p)
                }
                .clipShape(.capsule).overlay { Capsule().strokeBorder(theme.accent(.blue), lineWidth: 1.5) }
            default:
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.18))
                    Capsule().fill(color).frame(width: g.size.width * p)
                }
            }
        }
        .frame(height: tall)
        .animation(.snappy, value: progress)
        .accessibilityHidden(true)
    }

    private var tall: CGFloat {
        switch theme {
        case .fig: height * 0.65
        case .smoothie, .enamel: height * 1.35
        case .scale: height * 1.6
        default: height
        }
    }
}

/// How protein, carbs and fat split the calories: a ring in three colors, or a theme's own.
struct Split: View {
    let parts: [(key: String, kcal: Double)]
    @Environment(\.theme) private var theme

    var body: some View {
        let total = max(parts.reduce(0) { $0 + $1.kcal }, 1)
        let ends = parts.indices.map { i in parts[...i].reduce(0) { $0 + $1.kcal } / total }
        let color = { (at: Double) in theme.hue(parts[ends.firstIndex { at < $0 } ?? parts.count - 1].key) }
        Canvas { c, size in
            let r = min(size.width, size.height) / 2, m = CGPoint(x: size.width / 2, y: size.height / 2)
            switch theme {
            case .citrus:
                slice(c, m, r, (0..<12).map { color((Double($0) + 0.5) / 12) }, lit: 1, hole: 0.64, theme: theme)
                c.stroke(circle(m, r * 0.955), with: .color(theme.hue("kcal")), lineWidth: r * 0.09)
            case .salt:
                for i in 0..<48 {
                    let at = (Double(i) + 0.5) / 48
                    for row in [0.935, 0.8] { c.fill(circle(point(m, r * row, at), r * 0.043), with: .color(color(at))) }
                }
            default:
                let width = r * (theme == .fig ? 0.16 : theme == .enamel ? 0.2 : theme == .standard ? 0.3 : 0.28), gap = 0.008
                for (i, end) in ends.enumerated() {
                    let from = i == 0 ? 0 : ends[i - 1]
                    if end - from > gap * 2 { c.stroke(arc(m, r - width / 2, from + gap, end - gap), with: .color(theme.hue(parts[i].key)), lineWidth: width) }
                }
                if theme == .enamel { c.stroke(circle(m, r * 0.67), with: .color(theme.line), lineWidth: 1.5) }
            }
        }
        .aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}

/// Smoothie's day: a glass filled to `progress`, in layers of the calories that came from fat, carbs and protein.
struct Glass: View, Animatable {
    var progress: Double
    let layers: [(key: String, kcal: Double)]       // from the top down
    @Environment(\.theme) private var theme
    var animatableData: Double { get { progress } set { progress = newValue } }

    var body: some View {
        Canvas { c, size in
            // Drawn 88 wide and 126 high, with 14 of that for the straw.
            let s = min(size.width / 88, size.height / 126)
            var c = c
            c.translateBy(x: (size.width - 88 * s) / 2, y: (size.height - 126 * s) / 2)
            c.scaleBy(x: s, y: s)
            c.stroke(Path { $0.move(to: CGPoint(x: 49, y: 102)); $0.addLine(to: CGPoint(x: 63, y: 2)) }, with: .color(theme.ink), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            let glass = Path { g in
                g.move(to: CGPoint(x: 3, y: 17)); g.addLine(to: CGPoint(x: 85, y: 17)); g.addLine(to: CGPoint(x: 77, y: 111))
                g.addQuadCurve(to: CGPoint(x: 63, y: 123), control: CGPoint(x: 75, y: 123)); g.addLine(to: CGPoint(x: 25, y: 123))
                g.addQuadCurve(to: CGPoint(x: 11, y: 111), control: CGPoint(x: 13, y: 123)); g.closeSubpath()
            }
            var inside = c
            inside.clip(to: glass)
            inside.fill(glass, with: .color(theme.card.opacity(0.75)))
            inside.fill(glass, with: .color(theme.hue("kcal").opacity(0.14)))
            let total = layers.reduce(0) { $0 + $1.kcal }, full = min(max(progress, 0), 1) * 100
            let box = CGRect(x: 0, y: 17, width: 88, height: 106)
            var level = full                                    // each layer starts where the ones above it end
            for (i, l) in (total > 0 ? layers : [(key: "kcal", kcal: 1)]).enumerated() where full > 0 && l.kcal > 0 {
                inside.fill(wave(box, top: box.maxY - level, height: 9, phase: i), with: .color(theme.hue(l.key)))
                level -= full * l.kcal / max(total, 1)
            }
            c.stroke(glass, with: .color(theme.ink), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
        }
        .aspectRatio(88 / 126, contentMode: .fit).accessibilityHidden(true)
    }
}

// MARK: Geometry. Places on a circle are in turns, clockwise from the top.

private func turn(_ at: Double) -> Angle { .degrees(at * 360 - 90) }
private func point(_ m: CGPoint, _ r: CGFloat, _ at: Double) -> CGPoint { CGPoint(x: m.x + r * sin(at * 2 * .pi), y: m.y - r * cos(at * 2 * .pi)) }
private func circle(_ m: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)) }
private func arc(_ m: CGPoint, _ r: CGFloat, _ from: Double, _ to: Double) -> Path {
    Path { $0.addArc(center: m, radius: r, startAngle: turn(from), endAngle: turn(to), clockwise: false) }
}

/// Everything in `box` below a wavy line at `top`. `phase`: which way the first wave goes.
private func wave(_ box: CGRect, top: CGFloat, height: CGFloat, phase: Int) -> Path {
    Path { w in
        let half = box.width / 2
        w.move(to: CGPoint(x: box.minX, y: top))
        for i in 0..<2 {
            let x = box.minX + half * CGFloat(i)
            w.addQuadCurve(to: CGPoint(x: x + half, y: top), control: CGPoint(x: x + half / 2, y: top + ((i + phase) % 2 == 0 ? -height : height)))
        }
        w.addLine(to: CGPoint(x: box.maxX, y: box.maxY)); w.addLine(to: CGPoint(x: box.minX, y: box.maxY)); w.closeSubpath()
    }
}
