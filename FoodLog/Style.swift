import SwiftUI

/// Light, dark, or whatever the iPhone is set to.
enum Appearance: String, CaseIterable {
    case system, light, dark
    var scheme: ColorScheme? { self == .light ? .light : self == .dark ? .dark : nil }
}

/// "P 20 g  C 31 g  F 9 g", each letter in its macro's colour.
struct MacroLine: View {
    let amount: (String) -> Double?

    var body: some View {
        HStack(spacing: 8) {
            ForEach([("P", "protein"), ("C", "carbs"), ("F", "fat")], id: \.1) { letter, key in
                HStack(spacing: 2) {
                    Text(letter).bold().foregroundStyle(hue(key, text: true))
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
    var burned: Double = 0          // active calories from Apple Health, already in the calorie goal
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.theme) private var theme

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
        let eaten = amount("kcal") ?? 0, goal = targets["kcal"]?.value ?? 0
        let left = goal - eaten
        return VStack(spacing: 8) {
            let share = goal > 0 ? eaten / goal : 0
            Middle(kcal: eaten) {
                if theme == .smoothie { Glass(progress: share, layers: macroCalories { amount($0) }) }
                else { Ring(progress: share, color: hue("kcal"), half: (goal / 2).formatted(.number.precision(.fractionLength(0)))) }
            }
            Text(left >= 0 ? "\(format(left, "kcal")) left" : "\(format(-left, "kcal")) over")
                .font(.caption.weight(.medium)).foregroundStyle(left >= 0 ? .sub : color(.over, text: true))
            if burned >= 1 {
                HStack(spacing: 3) { Image(systemName: "figure.run"); Text("+\(format(burned, "kcal")) active") }
                    .font(.caption2).foregroundStyle(.secondary).padding(.top, -6)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func macro(_ key: String) -> some View {
        let n = FoodFile.nutrient(key), a = amount(key), t = targets[key]
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(n.name).font(.subheadline.weight(.semibold))
                if let a, let t, t.status(a) == .on { Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(color(.on)) }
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
                Ring(progress: share, color: color(a.flatMap { t?.status($0) } ?? .under), kind: .small)
                if theme.holds(.small) { text(share, t == nil || a == nil) }
            }
            .frame(width: 50, height: theme == .scale ? 34 : 50)
            if !theme.holds(.small) { text(share, t == nil || a == nil).padding(.top, -4) }
            Text(n.name).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            Text([a.map { format($0, n.unit) } ?? "unknown", t.map { $0.short(n.unit) }].compactMap { $0 }.joined(separator: " / "))
                .font(.caption2).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func text(_ share: Double, _ unknown: Bool) -> some View {
        Text(unknown ? "–" : percent(share)).font(.caption2.bold()).monospacedDigit().dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// The calories from protein, carbs and fat: 4, 4 and 9 a gram.
func macroCalories(_ amount: (String) -> Double?) -> [(key: String, kcal: Double)] {
    [("protein", 4.0), ("carbs", 4.0), ("fat", 9.0)].map { ($0.0, (amount($0.0) ?? 0) * $0.1) }
}

/// A big ring with the calories in it, or under it when the theme's drawing has no room.
struct Middle<Drawing: View>: View {
    let kcal: Double?
    var inside: Bool? = nil
    @ViewBuilder let drawing: Drawing
    @Environment(\.theme) private var theme

    var body: some View {
        let inside = inside ?? theme.holds(.big)
        let number = Text(kcal.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "–").font(.title2.bold()).monospacedDigit()
        let unit = Text("kcal").font(.caption).foregroundStyle(.secondary)
        VStack(spacing: 6) {
            ZStack {
                drawing
                // The ring doesn't grow, so neither can its text.
                if inside { VStack(spacing: 0) { number.minimumScaleFactor(0.6).lineLimit(1); unit }.frame(maxWidth: theme == .citrus ? 56 : theme == .standard ? nil : 62).dynamicTypeSize(...DynamicTypeSize.xLarge) }
            }
            .frame(width: 112, height: 112)
            if !inside { HStack(alignment: .firstTextBaseline, spacing: 4) { number; unit }.lineLimit(1).minimumScaleFactor(0.4) }
        }
    }
}

/// Where a food's numbers come from, as a small coloured tile.
struct SourceIcon: View {
    let source: String
    @Environment(\.theme) private var theme

    var body: some View {
        let (icon, pick, system): (String, (Palette) -> Int, Color) = switch source {
        case "cnf": ("leaf.fill", { $0.protein }, .green)
        case "off": ("barcode", { $0.carbs }, .blue)
        case "recipe": ("book.fill", { $0.accent }, .orange)
        case "quick": ("bolt.fill", { $0.fat }, .purple)
        default: ("square.and.pencil", { $0.sub }, .gray)      // a label typed in
        }
        let color = theme.color({ $0.text(pick($0)) }, or: system)
        Image(systemName: icon).font(.system(.footnote, weight: .semibold)).foregroundStyle(theme == .standard ? .white : color)
            .frame(width: 30, height: 30)
            .background(theme == .standard ? AnyShapeStyle(color.gradient) : AnyShapeStyle(color.opacity(theme == .salt || theme == .enamel ? 0 : 0.16)), in: shape)
            .overlay { if theme == .enamel { Circle().strokeBorder(color, lineWidth: 1.5) } }
            .accessibilityHidden(true)
    }

    private var shape: AnyShape {
        switch theme {
        case .olive: AnyShape(.leaf(12))
        case .enamel: AnyShape(.circle)
        default: AnyShape(.rect(cornerRadius: 8))
        }
    }
}

extension Shape where Self == UnevenRoundedRectangle {
    /// Olive's corners: two round, two almost square.
    static func leaf(_ r: CGFloat) -> Self { .rect(topLeadingRadius: r, bottomLeadingRadius: r / 4, bottomTrailingRadius: r, topTrailingRadius: r / 4) }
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

/// Calories in the middle, and how protein, carbs and fat split them as percentages.
struct MacroDonut: View {
    let amount: (String) -> Double?
    @Environment(\.theme) private var theme

    var body: some View {
        let parts = macroCalories(amount), total = parts.reduce(0) { $0 + $1.kcal }
        HStack(spacing: 24) {
            Middle(kcal: amount("kcal"), inside: theme != .smoothie) {
                if theme == .smoothie { Glass(progress: total > 0 ? 0.9 : 0, layers: parts) }
                else if total > 0 { Split(parts: parts) }
                else { Circle().stroke(Color.line, lineWidth: 14).padding(7) }
            }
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
    @Environment(\.theme) private var theme

    var body: some View {
        let each = { (k: String) in
            recipe.servings > 0 ? recipe.per100[k].map { $0 * recipe.weight / 100 / recipe.servings } : nil
        }
        let servings = recipe.servings == 1 ? "1 serving" : "\(recipe.servings.formatted()) servings"
        HStack(alignment: .top, spacing: 12) {
            let c = recipe.category.map(theme.color) ?? .sub
            Group {
                if let img = recipe.image {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Image(systemName: recipe.category?.icon ?? "fork.knife").font(.title3).foregroundStyle(c)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(c.opacity(0.15))
                }
            }
            .frame(width: 64, height: 64).modifier(Framed(color: c))
            VStack(alignment: .leading, spacing: 5) {
                Text(recipe.name).font(.headline)
                Text([servings, recipe.time].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    if let k = each("kcal") { Chip(text: format(k, "kcal"), color: hue("kcal", text: true)) }
                    if let p = each("protein") { Chip(text: format(p.rounded(), "g") + " protein", color: hue("protein", text: true)) }
                }
                if let tags = recipe.tags, !tags.isEmpty {
                    Text(tags.joined(separator: " · ")).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// A recipe's photo in the theme's shape: a leaf, or a round plate with a rim.
private struct Framed: ViewModifier {
    let color: Color
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        switch theme {
        case .olive: content.clipShape(.leaf(28))
        case .citrus: content.clipShape(.circle).overlay { Circle().strokeBorder(color, lineWidth: 3.5) }
        case .enamel: content.clipShape(.circle).padding(4).overlay { Circle().strokeBorder(Color.accent, lineWidth: 2.5) }.padding(-4)
        case .salt: content.clipShape(.rect(cornerRadius: 2))
        default: content.clipShape(.rect(cornerRadius: 10))
        }
    }
}

struct Chip: View {
    let text: String
    let color: Color
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(color).lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.7)
            .padding(.horizontal, 7).padding(.vertical, 3).background(color.opacity(0.13), in: .rect(cornerRadius: theme == .salt ? 3 : theme == .scale ? 5 : 20))
    }
}
