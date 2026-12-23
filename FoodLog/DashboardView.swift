import SwiftUI
import Charts
import UniformTypeIdentifiers

/// How you're doing over a range of days. Days with nothing logged are gaps, not zeros.
struct DashboardView: View {
    let store: Store
    @State private var span = 30                     // days back from today; 0 for custom dates
    @State private var from = Calendar.current.date(byAdding: .day, value: -29, to: .now)!
    @State private var to = Date.now
    @State private var trend = "kcal"
    @State private var source = "satFat"
    @AppStorage("healthOn") private var healthOn = false

    private static let trendKeys = ["kcal", "protein", "satFat", "fibre", "sodium"]
        + Nutrients.all.filter { !["kcal", "protein", "satFat", "fibre", "sodium"].contains($0) }

    private var range: ClosedRange<String> {
        if span == 0 { return Day.string(min(from, to))...Day.string(max(from, to)) }
        let today = Day.string(.now)
        return Day.add(1 - span, to: today)...today
    }

    var body: some View {
        let r = range
        let s = Summary(store.entries(in: r), from: r.lowerBound, to: r.upperBound)
        NavigationStack {
            Rows {
                if let error = store.error { Text(error).foregroundStyle(.red) }
                Section {
                    Picker("Range", selection: $span) {
                        Text("Today").tag(1)
                        Text("7 days").tag(7)
                        Text("30 days").tag(30)
                        Text("90 days").tag(90)
                        Text("Custom").tag(0)
                    }
                    .segmented()
                    if span == 0 {
                        DatePicker("From", selection: $from, in: ...Date.now, displayedComponents: .date).tint(.track)
                        DatePicker("To", selection: $to, in: ...Date.now, displayedComponents: .date).tint(.track)
                    }
                } footer: {
                    Text("\(s.totals.count) of \(s.days.count) days logged. Averages leave out the others.")
                }
                if s.totals.isEmpty {
                    Text("Nothing logged in these days.").foregroundStyle(.secondary)
                } else {
                    macros(s)
                    sources(s)
                    trendChart(s)
                    if healthOn { weight(s) }
                    micros(s)
                }
            }
            .page("Trends")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    let name = "Forkstead \(r.lowerBound) to \(r.upperBound).csv"
                    ShareLink(item: CSVFile(name: name, entries: s.entries, columns: FoodFile.csvColumns), preview: SharePreview(name)) {
                        Label("Export CSV", systemImage: "square.and.arrow.up")
                    }
                    .disabled(s.entries.isEmpty)
                }
            }
            .task(id: "\(r) \(healthOn)") {
                await Health.shared.loadBurned(r)
                await Health.shared.loadWeight(r)
            }
        }
    }

    private func macros(_ s: Summary) -> some View {
        Section {
            MacroDonut { s.average($0) }.padding(.vertical, 6)
            ForEach(Nutrients.macros, id: \.self) { key in
                let t = target(key, s)
                VStack(alignment: .leading, spacing: 0) {
                    NutrientRow(key: key, amount: s.average(key), target: t)
                    Text(days(s.count(key) { store.target(key, on: $0) }, t.kind)).font(.caption).foregroundStyle(.secondary)
                    if key == "kcal", s.average(key) != nil { balance(s) }
                }
            }
        } header: {
            Text("Calories and macros, average day")
        }
    }

    /// The target over these days. The calorie goal differs by day with what was burned, so it's the logged days' average.
    private func target(_ key: String, _ s: Summary) -> Target {
        var t = store.targets[key]!
        if key == "kcal", !s.totals.isEmpty { t.value = s.totals.keys.reduce(0) { $0 + store.target(key, on: $1).value } / Double(s.totals.count) }
        return t
    }

    /// "1,240 kcal over your goal in all · 177 a day", added up over the logged days, each day's goal
    /// raised by the active calories burned that day.
    private func balance(_ s: Summary) -> some View {
        let total = s.balance("kcal") { store.target("kcal", on: $0) }
        let logged = s.totals.filter { $0.value.amounts["kcal"] != nil }.keys
        let active = logged.reduce(0) { $0 + (store.burned[$1] ?? 0) }
        let perDay = abs(total) / Double(max(logged.count, 1))
        return VStack(alignment: .leading, spacing: 1) {
            Text("\(format(abs(total), "kcal")) \(total > 0 ? "over" : "under") your goal in all · \(perDay.formatted(.number.precision(.fractionLength(0)))) a day")
                .font(.caption.weight(.semibold)).monospacedDigit()
                .foregroundStyle(total > 0 ? color(.over, text: true) : .sub)
            if active >= 1 {
                Text("Includes \(format(active, "kcal")) of active calories, from Apple Health").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 2)
    }

    /// Weigh-ins from Apple Health over the same days as the calorie trend above.
    private func weight(_ s: Summary) -> some View {
        let w = Health.shared.weighIns, unit = Health.shared.weightUnit
        let cal = Calendar.current
        let start = cal.startOfDay(for: Day.date(s.days.first!)), end = cal.startOfDay(for: Day.date(Day.add(1, to: s.days.last!)))
        let one = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
        return Section {
            if let first = w.first, let last = w.last {
                LabeledContent(w.count == 1 ? "Weigh-in" : "\(first.value.formatted(one)) → \(last.value.formatted(one)) \(unit)") {
                    Text(w.count == 1 ? "\(last.value.formatted(one)) \(unit)" : "\((last.value - first.value).formatted(one.sign(strategy: .always()))) \(unit)")
                        .monospacedDigit()
                }
                Chart(w, id: \.date) { p in
                    LineMark(x: .value("Day", p.date), y: .value("Weight", p.value)).interpolationMethod(.monotone)
                    PointMark(x: .value("Day", p.date), y: .value("Weight", p.value)).symbolSize(24)
                }
                .foregroundStyle(Look.shared.theme.color(\.fat, or: .indigo))
                .chartXScale(domain: start...end)
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxisLabel(unit)
                .frame(height: 180)
            } else {
                Text("No weigh-ins in Apple Health for these days.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Weight")
        } footer: {
            Text("From Apple Health.")
        }
    }

    private func days(_ c: [Target.Status: Int], _ kind: Target.Kind) -> String {
        let on = c[.on, default: 0], under = c[.under, default: 0], over = c[.over, default: 0]
        switch kind {
        case .goal: return "Days on target \(on) · under \(under) · over \(over)"
        case .min: return "Days reached \(on) · under \(under)"
        case .max: return "Days within \(on) · over \(over)"
        }
    }

    private func sources(_ s: Summary) -> some View {
        let top = s.sources(source)
        return Section {
            Picker("Nutrient", selection: $source) {
                ForEach(Nutrients.all, id: \.self) { Text(FoodFile.nutrient($0).name).tag($0) }
            }.menu()
            ForEach(top, id: \.ref) { SourceRow(name: $0.name, amount: $0.amount, total: s.all.amounts[source] ?? 0, key: source) }
            if top.isEmpty { Text("No food in these days lists it.").foregroundStyle(.secondary) }
        } header: {
            Text("Top sources")
        } footer: {
            Text("The foods that gave the most in these days.")
        }
    }

    private func trendChart(_ s: Summary) -> some View {
        let n = FoodFile.nutrient(trend), t = target(trend, s)
        let points = s.days.compactMap { d in
            s.totals[d].flatMap { day in day.amounts[trend].map { (day: Day.date(d), value: $0, status: store.target(trend, on: d).status($0), macros: macroCalories { day.amounts[$0] }) } }
        }
        let theme = Look.shared.theme, top = max(points.map(\.value).max() ?? 0, t.value, 1)
        let cal = Calendar.current
        let start = cal.startOfDay(for: Day.date(s.days.first!)), end = cal.startOfDay(for: Day.date(Day.add(1, to: s.days.last!)))
        return Section {
            Picker("Nutrient", selection: $trend) {
                ForEach(Self.trendKeys, id: \.self) { Text(FoodFile.nutrient($0).name).tag($0) }
            }.menu()
            Chart {
                switch theme {
                case .salt where s.days.count <= 31:        // a grain for each eleventh of the tallest day; more days than a month would be thousands
                    ForEach(points, id: \.day) { p in
                        ForEach(0..<max(Int((p.value / top * 11).rounded()), 1), id: \.self) { i in
                            PointMark(x: .value("Day", p.day, unit: .day), y: .value(n.name, (Double(i) + 0.5) * top / 11))
                                .symbolSize(s.days.count > 7 ? 26 : 70).foregroundStyle(color(trend, p.status))
                                .accessibilityHidden(i > 0).accessibilityLabel(p.day.formatted(date: .abbreviated, time: .omitted)).accessibilityValue(format(p.value, n.unit))      // one a day, with the real amount
                        }
                    }
                case .smoothie:
                    // Calories in the layers of the glass, and any other nutrient in one.
                    let layers = points.map { p in
                        let total = trend == "kcal" ? p.macros.reduce(0) { $0 + $1.kcal } : 0
                        return (p, total > 0 ? p.macros.reversed().map { ($0.key, p.value * $0.kcal / total) } : [(trend, p.value)])
                    }
                    // Poured together when every day has every layer. An area would run straight across a day that doesn't.
                    let whole = points.count > 1 && points.count == cal.dateComponents([.day], from: points.first!.day, to: points.last!.day).day! + 1
                        && layers.allSatisfy { $0.1.count == layers[0].1.count }
                    ForEach(layers, id: \.0.day) { p, parts in
                        ForEach(parts, id: \.0) { key, value in
                            let x = PlottableValue.value("Day", p.day, unit: .day), y = PlottableValue.value(n.name, value)
                            Plot {
                                if whole { AreaMark(x: x, y: y).interpolationMethod(.monotone) } else { BarMark(x: x, y: y) }
                            }
                            .foregroundStyle(by: .value("From", key))
                            .accessibilityHidden(key != parts[0].0).accessibilityLabel(p.day.formatted(date: .abbreviated, time: .omitted)).accessibilityValue(format(p.value, n.unit))      // the day's, once
                        }
                    }
                case .scale:
                    ForEach(points, id: \.day) { p in
                        LineMark(x: .value("Day", p.day, unit: .day), y: .value(n.name, p.value)).foregroundStyle(hue(trend)).accessibilityHidden(true)
                        PointMark(x: .value("Day", p.day, unit: .day), y: .value(n.name, p.value))
                            .symbolSize(s.days.count > 31 ? 6 : 26).foregroundStyle(color(trend, p.status))
                    }
                default:
                    ForEach(points, id: \.day) { p in
                        BarMark(x: .value("Day", p.day, unit: .day), y: .value(n.name, p.value))
                            .cornerRadius(3).foregroundStyle(color(trend, p.status))
                    }
                }
                RuleMark(y: .value("Target", t.value))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: theme == .scale ? [] : [4])).foregroundStyle(theme == .scale ? .accent : .sub)
            }
            .chartForegroundStyleScale { (key: String) in hue(key) }.chartLegend(.hidden)
            .chartXScale(domain: start...end)
            .chartYAxisLabel(n.unit)
            .frame(height: 200)
        } header: {
            Text("Trend")
        } footer: {
            Text(theme == .scale ? "The red line is your target." : "The dashed line is your target.")
        }
    }

    @ViewBuilder
    private func micros(_ s: Summary) -> some View {
        let status = { (k: String) in s.average(k).map { store.targets[k]!.status($0) } }
        let groups: [(String, String, Color, [String])] = [
            ("Vitamins and minerals: low", "arrow.down.circle.fill", color(.under, text: true), Nutrients.micros.filter { status($0) == .under }),
            ("Vitamins and minerals: high", "exclamationmark.circle.fill", color(.over, text: true), Nutrients.micros.filter { status($0) == .over }),
            ("Vitamins and minerals: on target", "checkmark.circle.fill", color(.on, text: true), Nutrients.micros.filter { status($0) == .on }),
            ("Vitamins and minerals: no data", "questionmark.circle.fill", .sub, Nutrients.micros.filter { status($0) == nil }),
        ]
        ForEach(groups.filter { !$0.3.isEmpty }, id: \.0) { g in
            Section {
                ForEach(g.3, id: \.self) { key in
                    NutrientRow(key: key, amount: s.average(key), target: store.targets[key])
                }
            } header: {
                groupHeader(g.0, g.1, g.2)
            }
        }
    }
}

/// The range's logged items as a CSV file, made when it's shared.
nonisolated struct CSVFile: Transferable {
    let name: String
    let entries: [Entry]
    let columns: [String]

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data(csv($0.entries, columns: $0.columns).utf8) }
            .suggestedFileName { $0.name }
    }
}
