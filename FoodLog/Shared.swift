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

/// Energy and the three macros keep one colour each, everywhere they appear.
func hue(_ key: String) -> Color {
    switch key {
    case "kcal": .orange
    case "protein": .green
    case "carbs": .blue
    case "fat": .pink
    default: .teal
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
    var color: Color {
        switch self {
        case .breakfast: .orange
        case .lunch: .yellow
        case .dinner: .indigo
        case .snack: .green
        }
    }
}

/// A ring filled to `progress` (past 1 it stays full). The numbers beside it carry the meaning, so screen readers skip it.
struct Ring: View {
    let progress: Double
    let color: Color
    var width: CGFloat = 10

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: width)
            Circle().trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.snappy, value: progress)
        .accessibilityHidden(true)
    }
}

/// A thick rounded bar filled to `progress`.
struct Bar: View {
    let progress: Double
    let color: Color
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.18))
                Capsule().fill(color).frame(width: g.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: height)
        .animation(.snappy, value: progress)
        .accessibilityHidden(true)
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
