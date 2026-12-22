import SwiftUI
import Charts

/// Light, dark, or whatever the iPhone is set to.
enum Appearance: String, CaseIterable {
    case system, light, dark
    var scheme: ColorScheme? { self == .light ? .light : self == .dark ? .dark : nil }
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

/// A row of swatches, the chosen one ticked.
struct HighlightPicker: View {
    @Binding var selection: Highlight

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Highlight.allCases, id: \.self) { h in
                Button { selection = h } label: {
                    Circle().fill(h.color).frame(width: 30, height: 30)
                        .overlay { if h == selection { Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(.white) } }
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(h.rawValue.capitalized)
                .accessibilityAddTraits(h == selection ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Highlight color")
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

/// "P 20 g  C 31 g  F 9 g", each letter in its macro's colour.
struct MacroLine: View {
    let amount: (String) -> Double?

    var body: some View {
        HStack(spacing: 8) {
            ForEach([("P", "protein"), ("C", "carbs"), ("F", "fat")], id: \.1) { letter, key in
                HStack(spacing: 2) {
                    Text(letter).bold().foregroundStyle(hue(key))
                    Text(amount(key).map { format($0, "g") } ?? "–").foregroundStyle(.secondary)
                }
            }
        }
        .font(.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// The top of the diary: a calorie ring, the three macros as bars, and three nutrients to watch as small rings.
struct DaySummary: View {
    let totals: Totals
    let targets: [String: Target]
    let empty: Bool
    var burned: Double = 0          // active calories from Apple Health: they raise the calorie goal
    @Environment(\.dynamicTypeSize) private var type

    private func amount(_ key: String) -> Double? { empty ? 0 : totals.amounts[key] }

    var body: some View {
        // At large text sizes the columns are too narrow for the numbers, so they stack.
        let big = type >= .xxLarge
        let row = big ? AnyLayout(VStackLayout(spacing: 22)) : AnyLayout(HStackLayout(spacing: 22))
        let rings = big ? AnyLayout(VStackLayout(spacing: 22)) : AnyLayout(HStackLayout(alignment: .top))
        VStack(spacing: 18) {
            row {
                calories
                VStack(spacing: 14) { ForEach(["protein", "carbs", "fat"], id: \.self, content: macro) }
            }
            Divider()
            rings { ForEach(["fibre", "satFat", "sodium"], id: \.self, content: watch) }
        }
        .padding(.vertical, 8)
    }

    private var calories: some View {
        let eaten = amount("kcal") ?? 0, goal = (targets["kcal"]?.value ?? 0) + burned
        let left = goal - eaten
        return VStack(spacing: 8) {
            ZStack {
                Ring(progress: goal > 0 ? eaten / goal : 0, color: hue("kcal"), width: 13)
                VStack(spacing: 0) {
                    Text(eaten.formatted(.number.precision(.fractionLength(0)))).font(.title2.bold()).monospacedDigit()
                    Text("kcal").font(.caption).foregroundStyle(.secondary)
                }
                .dynamicTypeSize(...DynamicTypeSize.xLarge)     // the ring doesn't grow, so neither can its text
            }
            .frame(width: 112, height: 112)
            Text(left >= 0 ? "\(format(left, "kcal")) left" : "\(format(-left, "kcal")) over")
                .font(.caption.weight(.medium)).foregroundStyle(left >= 0 ? Color.secondary : Color.red)
            if burned >= 1 {
                Label("+\(format(burned, "kcal")) active", systemImage: "figure.run")
                    .font(.caption2).foregroundStyle(.secondary).labelStyle(.titleAndIcon).padding(.top, -6)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func macro(_ key: String) -> some View {
        let n = FoodFile.nutrient(key), a = amount(key), t = targets[key]
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(n.name).font(.subheadline.weight(.semibold))
                if let a, let t, t.status(a) == .on { Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(.green) }
                Spacer()
                Text(a.map { format($0.rounded(), n.unit) } ?? "unknown").font(.subheadline).monospacedDigit()
                if let t { Text("/ " + t.short(n.unit)).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Bar(progress: t.map { (a ?? 0) / $0.value } ?? 0, color: hue(key))
        }
        .accessibilityElement(children: .combine)
    }

    private func watch(_ key: String) -> some View {
        let n = FoodFile.nutrient(key), a = amount(key), t = targets[key]
        let share = t.map { (a ?? 0) / $0.value } ?? 0
        return VStack(spacing: 6) {
            ZStack {
                Ring(progress: share, color: color(a.flatMap { t?.status($0) } ?? .under), width: 6)
                Text(t == nil || a == nil ? "–" : percent(share)).font(.caption2.bold()).monospacedDigit()
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            .frame(width: 50, height: 50)
            Text(n.name).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            Text([a.map { format($0, n.unit) } ?? "unknown", t.map { $0.short(n.unit) }].compactMap { $0 }.joined(separator: " / "))
                .font(.caption2).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Where a food's numbers come from, as a small coloured tile.
struct SourceIcon: View {
    let source: String

    var body: some View {
        let (icon, color): (String, Color) = switch source {
        case "cnf": ("leaf.fill", .green)
        case "off": ("barcode", .blue)
        case "recipe": ("book.fill", .orange)
        case "quick": ("bolt.fill", .purple)
        default: ("square.and.pencil", .gray)      // a label typed in
        }
        Image(systemName: icon).font(.footnote.weight(.semibold)).foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}

/// A food in a list: its source, name, and calories for `portion` (the amount last logged),
/// else per serving for a recipe and per 100 g for anything else.
struct FoodRow: View {
    let name: String
    let brand: String?
    let food: Food?
    var portion: Measure? = nil

    var body: some View {
        let m = portion ?? (food?.source == "recipe" ? food?.measures.first : nil) ?? Measure(name: "100 g", grams: 100)
        HStack(spacing: 12) {
            SourceIcon(source: food?.source ?? "app")
            VStack(alignment: .leading, spacing: 2) {
                Text(name).lineLimit(4)
                Text([brand, food == nil ? nil : portion == nil ? "per \(m.name)" : m.name].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let kcal = food?.per100["kcal"] {
                VStack(alignment: .trailing, spacing: 0) {
                    Text((kcal * m.grams / 100).formatted(.number.precision(.fractionLength(0))))
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                    Text("kcal").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Calories in the middle, and how protein, carbs and fat split them (4, 4 and 9 kcal a gram) as percentages.
struct MacroDonut: View {
    let amount: (String) -> Double?

    var body: some View {
        let parts = [("protein", 4.0), ("carbs", 4.0), ("fat", 9.0)].map { (key: $0.0, kcal: (amount($0.0) ?? 0) * $0.1) }
        let total = parts.reduce(0) { $0 + $1.kcal }
        HStack(spacing: 24) {
            ZStack {
                if total > 0 {
                    Chart(parts, id: \.key) {
                        SectorMark(angle: .value("Calories", $0.kcal), innerRadius: .ratio(0.7), angularInset: 1.5)
                            .cornerRadius(3).foregroundStyle(hue($0.key))
                    }
                    .chartLegend(.hidden)
                    .accessibilityHidden(true)
                } else {
                    Ring(progress: 0, color: .gray, width: 14)
                }
                VStack(spacing: 0) {
                    Text(amount("kcal").map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "–")
                        .font(.title2.bold()).monospacedDigit()
                    Text("kcal").font(.caption).foregroundStyle(.secondary)
                }
                .dynamicTypeSize(...DynamicTypeSize.xLarge)     // the ring doesn't grow, so neither can its text
            }
            .frame(width: 112, height: 112)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(parts, id: \.key) { p in
                    HStack(spacing: 8) {
                        Circle().fill(hue(p.key)).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(FoodFile.nutrient(p.key).name).font(.subheadline.weight(.semibold))
                            Text([amount(p.key).map { format($0, "g") } ?? "unknown", total > 0 && amount(p.key) != nil ? percent(p.kcal / total) : nil]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }
}

/// A recipe in the list: its category, how many servings, and calories and protein a serving.
struct RecipeCard: View {
    let recipe: Recipe

    var body: some View {
        let each = { (k: String) in
            recipe.servings > 0 ? recipe.per100[k].map { $0 * recipe.weight / 100 / recipe.servings } : nil
        }
        let servings = recipe.servings == 1 ? "1 serving" : "\(recipe.servings.formatted()) servings"
        HStack(alignment: .top, spacing: 12) {
            let c = recipe.category?.color ?? .gray
            Group {
                if let img = recipe.image {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Image(systemName: recipe.category?.icon ?? "fork.knife").font(.title3).foregroundStyle(c)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(c.opacity(0.15))
                }
            }
            .frame(width: 64, height: 64).clipShape(.rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 5) {
                Text(recipe.name).font(.headline)
                Text([servings, recipe.time].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    if let k = each("kcal") { Chip(text: format(k, "kcal"), color: hue("kcal")) }
                    if let p = each("protein") { Chip(text: format(p.rounded(), "g") + " protein", color: hue("protein")) }
                }
                if let tags = recipe.tags, !tags.isEmpty {
                    Text(tags.joined(separator: " · ")).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct Chip: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(color)
            .padding(.horizontal, 7).padding(.vertical, 3).background(color.opacity(0.13), in: .capsule)
    }
}
