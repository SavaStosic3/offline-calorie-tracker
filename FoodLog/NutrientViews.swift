import SwiftUI

/// One nutrient: amount, the share of its target with a bar, and (when given) how complete its data is.
struct NutrientRow: View {
    let key: String
    let amount: Double?          // nil: no food lists it, so unknown
    let target: Target?
    var known: Double? = nil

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
                        .foregroundStyle(barColor(target.status(amount))).frame(minWidth: 46, alignment: .trailing)
                }
            }
            if let amount, let target {
                Bar(progress: amount / target.value, color: barColor(target.status(amount)), height: 6)
            }
            let caption = [target.map { "Target " + $0.label(n.unit) }, known.map { "data for \(percent($0)) of calories" }]
                .compactMap { $0 }.joined(separator: " · ")
            if !caption.isEmpty { Text(caption).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }

    private func barColor(_ s: Target.Status) -> Color { color(key, s) }
}

/// Energy and the macros in their own colours; anything over its limit in red.
func color(_ key: String, _ s: Target.Status) -> Color {
    s == .over ? .red : ["kcal", "protein", "carbs", "fat"].contains(key) ? hue(key) : color(s)
}

let nutrientGroups: [(name: String, icon: String, color: Color, keys: [String])] = [
    ("Energy and macros", "flame.fill", .orange, Nutrients.macros),
    ("Minerals", "atom", .teal, Nutrients.minerals),
    ("Vitamins", "pills.fill", .purple, Nutrients.vitamins),
]

func groupHeader(_ name: String, _ icon: String, _ color: Color) -> some View {
    Label(name, systemImage: icon).foregroundStyle(color).font(.subheadline.weight(.semibold)).textCase(nil)
}

func color(_ s: Target.Status) -> Color {
    switch s {
    case .under: .teal
    case .on: .green
    case .over: .red
    }
}

extension Target {
    func short(_ unit: String) -> String {
        switch kind {
        case .goal: format(value, unit)
        case .min: "≥ " + format(value, unit)
        case .max: "≤ " + format(value, unit)
        }
    }

    func label(_ unit: String) -> String {
        switch kind {
        case .goal: format(value, unit)
        case .min: "at least " + format(value, unit)
        case .max: "at most " + format(value, unit)
        }
    }
}

func percent(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0))) }

/// Every nutrient as a percentage of its target, with how complete its data is.
struct MicrosView: View {
    let totals: Totals
    let targets: [String: Target]
    let empty: Bool
    var food = false             // one food: what it lists is known, the rest unknown, so no data notes

    var body: some View {
        List {
            if !food {
                Section {
                    if let k = totals.microsKnown {
                        Text("On average, vitamin and mineral data is known for \(percent(k)) of the calories eaten. A food that doesn't list a nutrient counts as unknown, not zero, so a total can be higher than shown.")
                            .font(.callout).foregroundStyle(.secondary)
                    } else {
                        Text("Nothing logged.").foregroundStyle(.secondary)
                    }
                }
            }
            ForEach(nutrientGroups, id: \.name) { g in
                Section {
                    ForEach(g.keys, id: \.self) { key in
                        NutrientRow(key: key, amount: empty ? 0 : totals.amounts[key], target: targets[key],
                                    known: empty || food ? nil : totals.known[key])
                    }
                } header: {
                    groupHeader(g.name, g.icon, g.color)
                }
            }
        }
        .navigationTitle("Nutrients")
        .navigationBarTitleDisplayMode(.inline)
    }

}
