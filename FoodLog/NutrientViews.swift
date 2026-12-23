import SwiftUI

/// One nutrient: amount, and the share of its target with a bar.
struct NutrientRow: View {
    let key: String
    let amount: Double?          // nil: no food lists it, so unknown
    let target: Target?

    var body: some View {
        let n = FoodFile.nutrient(key)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(n.name).font(.subheadline.weight(.medium))
                Spacer()
                Text(amount.map { format($0, n.unit) } ?? "unknown").font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(amount == nil ? .secondary : .primary)
                if let amount, let target {
                    Text(percent(amount / target.value)).font(.caption.weight(.bold)).monospacedDigit()
                        .foregroundStyle(color(key, target.status(amount), text: true)).frame(minWidth: 46, alignment: .trailing)
                }
            }
            if let amount, let target {
                Bar(progress: amount / target.value, color: color(key, target.status(amount)), height: 6)
            }
            if let target { Text("Target " + target.label(n.unit)).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

/// Energy and the macros in their own colours; anything over its limit in red.
func color(_ key: String, _ s: Target.Status, text: Bool = false) -> Color {
    s != .over && ["kcal", "protein", "carbs", "fat"].contains(key) ? hue(key, text: text) : color(s, text: text)
}

var nutrientGroups: [(name: String, icon: String, color: Color, keys: [String])] {
    let theme = Look.shared.theme
    return [
        ("Energy and macros", "flame.fill", hue("kcal", text: true), Nutrients.macros),
        ("Minerals", "atom", theme.color({ $0.text($0.protein) }, or: .teal), Nutrients.minerals),
        ("Vitamins", "pills.fill", theme.color({ $0.text($0.fat) }, or: .purple), Nutrients.vitamins),
    ]
}

func groupHeader(_ name: String, _ icon: String, _ color: Color) -> some View {
    Label { Text(name) } icon: { Image(systemName: icon).foregroundStyle(color) }.foregroundStyle(color).font(.subheadline.weight(.semibold)).textCase(nil)
}

func color(_ s: Target.Status, text: Bool = false) -> Color {
    let (pick, system): ((Palette) -> Int, Color) = switch s {
    case .under: ({ $0.carbs }, .teal)
    case .on: ({ $0.good }, .green)
    case .over: ({ $0.over }, .red)
    }
    return Look.shared.theme.color({ text ? $0.text(pick($0)) : pick($0) }, or: system)
}

extension Target {
    func label(_ unit: String) -> String {
        switch kind {
        case .goal: format(value, unit)
        case .min: "at least " + format(value, unit)
        case .max: "at most " + format(value, unit)
        }
    }
}

/// Every nutrient as a percentage of its target. Of a day, each opens the foods it came from.
struct MicrosView: View {
    let totals: Totals
    let targets: [String: Target]
    var entries: [Entry]? = nil      // the day's; nil for a single food

    var body: some View {
        Rows {
            ForEach(nutrientGroups, id: \.name) { g in
                FoldingSection(name: g.name, icon: g.icon, color: g.color) {
                    ForEach(g.keys, id: \.self) { key in
                        let row = NutrientRow(key: key, amount: entries?.isEmpty == true ? 0 : totals.amounts[key], target: targets[key])
                        if let entries {
                            NavigationLink { SourcesView(key: key, row: row, entries: entries) } label: { row }
                        } else {
                            row
                        }
                    }
                }
            }
            if entries != nil {
                Section {} footer: { Text("Foods don't always list every vitamin and mineral, so your real totals can be higher.") }
            }
        }
        .page("Nutrients")
    }
}

/// A section that folds away with a tap on its header, and stays that way.
struct FoldingSection<Content: View>: View {
    let name: String, icon: String, color: Color
    let content: Content
    @AppStorage private var folded: Bool

    init(name: String, icon: String, color: Color, @ViewBuilder content: () -> Content) {
        self.name = name; self.icon = icon; self.color = color; self.content = content()
        _folded = AppStorage(wrappedValue: false, "folded " + name)
    }

    var body: some View {
        Section {
            if !folded { content }
        } header: {
            Button { withAnimation { folded.toggle() } } label: {
                HStack {
                    groupHeader(name, icon, color)
                    Spacer()
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(folded ? -90 : 0))
                }
                .padding(.vertical, 6).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(folded ? "Closed" : "Open")
        }
    }
}

/// The day's foods that gave the most of a nutrient.
struct SourcesView: View {
    let key: String
    let row: NutrientRow
    let entries: [Entry]

    var body: some View {
        let days = Summary(entries, from: entries.first?.date ?? "", to: entries.first?.date ?? "")
        let top = entries.isEmpty ? [] : days.sources(key, limit: .max)
        let silent = Set(entries.filter { $0.amount(key) == nil }.map(\.foodKey)).count
        Rows {
            Section { row }
            Section {
                ForEach(top, id: \.ref) { SourceRow(name: $0.name, amount: $0.amount, total: days.all.amounts[key] ?? 0, key: key) }
                if top.isEmpty { Text(entries.isEmpty ? "Nothing logged." : "No food this day has any.").foregroundStyle(.secondary) }
            } header: {
                Text("Where it came from")
            } footer: {
                if silent > 0 { Text(silent == 1 ? "1 food doesn't list it." : "\(silent) foods don't list it.") }
            }
        }
        .page(FoodFile.nutrient(key).name)
    }
}

/// A food, how much of a nutrient it gave, and its share of all of it.
struct SourceRow: View {
    let name: String, amount: Double, total: Double, key: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.subheadline)
                Spacer()
                Text("\(format(amount, FoodFile.nutrient(key).unit)) · \(percent(amount / total))")
                    .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }
            Bar(progress: amount / total, color: hue(key), height: 6)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
