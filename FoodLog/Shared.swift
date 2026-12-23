import SwiftUI

// What the app and its widgets both draw with.

extension Color {
    /// The icon's orange, deep enough for white text. The welcome and trial pages keep it whatever the highlight color is.
    static let brand = Color(red: 0.8, green: 0.28, blue: 0.03)
}

/// The colour of buttons, links, tabs and ticks. Nutrients keep their own, below.
enum Highlight: String, CaseIterable {
    case orange, red, pink, purple, indigo, blue, teal, green
    var color: Color {
        switch self {
        case .orange: .orange
        case .red: .red
        case .pink: .pink
        case .purple: .purple
        case .indigo: .indigo
        case .blue: .blue
        case .teal: .teal
        case .green: .green
        }
    }
}

extension EnvironmentValues {
    /// The theme everything below is drawn in.
    @Entry var theme = Theme.standard
}

nonisolated func rgb(_ hex: Int) -> Color {
    Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
}

/// Not on the main actor, because iOS asks for the side from any thread.
nonisolated func sided(light: Int, dark: Int) -> UIColor {
    UIColor { UIColor(rgb($0.userInterfaceStyle == .dark ? dark : light)) }
}

/// A theme's colors on whichever side is showing, and what Standard has in their place.
extension Theme {
    var page: Color { color(\.page, or: Color(.systemGroupedBackground)) }
    var card: Color { color(\.card, or: Color(.secondarySystemGroupedBackground)) }
    var ink: Color { color(\.ink, or: .primary) }
    var sub: Color { color(\.sub, or: .secondary) }
    var line: Color { color(\.line, or: Color(.separator)) }
    var onAccent: Color { color(\.onAccent, or: .white) }
    func accent(_ highlight: Highlight) -> Color { color(\.accent, or: highlight.color) }

    func color(_ pick: (Palette) -> Int, or system: Color) -> Color {
        palettes.map { Color(uiColor: sided(light: pick($0.light), dark: pick($0.dark))) } ?? system
    }

    /// Energy and the three macros keep one colour each, everywhere they appear. `text`: dark enough, or light enough, for words.
    func hue(_ key: String, text: Bool = false) -> Color {
        let system: Color = switch key {
        case "kcal": .orange
        case "protein": .green
        case "carbs": .blue
        case "fat": .pink
        default: .teal
        }
        return color({ text ? $0.text($0.hue(key)) : $0.hue(key) }, or: system)
    }

    func color(_ meal: Meal) -> Color {
        switch meal {
        case .breakfast: color(\.kcal, or: .orange)
        case .lunch: color(\.carbs, or: .yellow)
        case .dinner: color(\.fat, or: .indigo)
        case .snack: color(\.protein, or: .green)
        }
    }

    /// The system's own fonts come in more shapes than one.
    func design(title: Bool) -> Font.Design {
        self == .clementine || self == .smoothie ? .rounded : self == .fig && title ? .serif : .default
    }

    /// A widget's text, which doesn't grow with the iPhone's text size. `number`: in the shape Standard has for numbers.
    func font(_ size: CGFloat, _ weight: Font.Weight, number: Bool = false) -> Font {
        if let name = font(title: number || weight == .bold) { return .custom(name, fixedSize: size).weight(weight) }
        return .system(size: size, weight: weight, design: self == .standard && number ? .rounded : design(title: number || weight == .bold))
    }
}

extension Meal {
    var icon: String {
        switch self {
        case .breakfast: "sunrise.fill"
        case .lunch: "sun.max.fill"
        case .dinner: "moon.stars.fill"
        case .snack: "carrot.fill"
        }
    }
}

/// The icon's fork or knife. Drawn here, as in scripts/icon.swift, because Apple's symbols may not stand in for a logo.
nonisolated struct Cutlery: Shape {
    let knife: Bool

    func path(in r: CGRect) -> Path {
        let w = r.width * 2, h = r.height, x0 = r.minX - (knife ? r.width : 0)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x0 + x * w, y: r.minY + y * h) }
        func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Path {
            Path(roundedRect: CGRect(origin: at(x - width / 2, y), size: CGSize(width: width * w, height: height * h)), cornerRadius: width * w / 2)
        }
        if knife {
            var blade = Path()
            blade.move(to: at(0.86, 0.03))
            blade.addCurve(to: at(0.64, 0.56), control1: at(0.70, 0.06), control2: at(0.62, 0.30))
            blade.addLine(to: at(0.86, 0.56))
            blade.closeSubpath()
            return blade.union(bar(0.82, 0.4, 0.11, 0.6))
        }
        var head = Path()
        head.move(to: at(0.08, 0.27))
        head.addLine(to: at(0.44, 0.27))
        head.addLine(to: at(0.44, 0.34))
        head.addCurve(to: at(0.26, 0.54), control1: at(0.44, 0.46), control2: at(0.36, 0.54))
        head.addCurve(to: at(0.08, 0.34), control1: at(0.16, 0.54), control2: at(0.08, 0.46))
        return [0.12, 0.26, 0.40].reduce(head.union(bar(0.26, 0.4, 0.11, 0.6))) { $0.union(bar($1, 0, 0.08, 0.36)) }
    }
}
