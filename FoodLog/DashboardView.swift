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
            List {
                if let error = store.error { Text(error).foregroundStyle(.red) }
                Section {
                    Picker("Range", selection: $span) {
                        Text("Today").tag(1)
                        Text("7 days").tag(7)
                        Text("30 days").tag(30)
                        Text("90 days").tag(90)
                        Text("Custom").tag(0)
                    }
                    .pickerStyle(.segmented)
                    if span == 0 {
                        DatePicker("From", selection: $from, in: ...Date.now, displayedComponents: .date)
                        DatePicker("To", selection: $to, in: ...Date.now, displayedComponents: .date)
                    }
                } footer: {
                    Text("\(s.totals.count) of \(s.days.count) days logged. Days with nothing logged are left out of averages and counts.")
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
            .navigationTitle("Trends")
            .navigationBarTitleDisplayMode(.inline)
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
                let t = store.targets[key]!
                VStack(alignment: .leading, spacing: 0) {
                    NutrientRow(key: key, amount: s.average(key), target: t, known: key == "kcal" ? nil : s.all.known[key])
                    Text(days(s.count(key, t), t.kind)).font(.caption).foregroundStyle(.secondary)
                    if key == "kcal", s.average(key) != nil { balance(s, t.value, burned: healthOn ? Health.shared.burned : [:]) }
                }
            }
        } header: {
            Text("Calories and macros, average day")
        } footer: {
            Text("An average is over the logged days whose foods list the nutrient. \"Data for\" is the share of calories from foods that list it.")
        }
    }

    /// "1,240 kcal over your goal in all · 177 a day", added up over the logged days, each day's goal
    /// raised by the active calories burned that day.
    private func balance(_ s: Summary, _ goal: Double, burned: [String: Double]) -> some View {
        let total = s.balance("kcal", goal, plus: burned)
        let logged = s.totals.filter { $0.value.amounts["kcal"] != nil }.keys
        let active = logged.reduce(0) { $0 + burned[$1, default: 0] }
        let perDay = abs(total) / Double(max(logged.count, 1))
        return VStack(alignment: .leading, spacing: 1) {
            Text("\(format(abs(total), "kcal")) \(total > 0 ? "over" : "under") your goal in all · \(perDay.formatted(.number.precision(.fractionLength(0)))) a day")
                .font(.caption.weight(.semibold)).monospacedDigit()
                .foregroundStyle(total > 0 ? Color.red : Color.secondary)
            if active >= 1 {
                Text("Your goal plus \(format(active, "kcal")) of active calories, from Apple Health").font(.caption).foregroundStyle(.secondary)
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
                .foregroundStyle(Color.indigo)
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
            Text("From Apple Health, to set against the calories above.")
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
        let unit = FoodFile.nutrient(source).unit
        let total = s.all.amounts[source] ?? 0
        let top = s.sources(source)
        return Section {
            Picker("Nutrient", selection: $source) {
                ForEach(Nutrients.all, id: \.self) { Text(FoodFile.nutrient($0).name).tag($0) }
            }
            ForEach(top, id: \.ref) { src in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(src.name).font(.subheadline)
                        Spacer()
                        Text("\(format(src.amount, unit)) · \(percent(src.amount / total))")
                            .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Bar(progress: src.amount / total, color: hue(source), height: 6)
                }
                .padding(.vertical, 2)
            }
            if top.isEmpty { Text("No food in these days lists it.").foregroundStyle(.secondary) }
        } header: {
            Text("Top sources")
        } footer: {
            Text("The foods that gave the most over the whole range, and their share of it.")
        }
    }

    private func trendChart(_ s: Summary) -> some View {
        let n = FoodFile.nutrient(trend), t = store.targets[trend]!
        let points = s.days.compactMap { d in s.totals[d]?.amounts[trend].map { (day: Day.date(d), value: $0) } }
        let cal = Calendar.current
        let start = cal.startOfDay(for: Day.date(s.days.first!)), end = cal.startOfDay(for: Day.date(Day.add(1, to: s.days.last!)))
        return Section {
            Picker("Nutrient", selection: $trend) {
                ForEach(Self.trendKeys, id: \.self) { Text(FoodFile.nutrient($0).name).tag($0) }
            }
            Chart {
                ForEach(points, id: \.day) { p in
                    BarMark(x: .value("Day", p.day, unit: .day), y: .value(n.name, p.value))
                        .cornerRadius(3).foregroundStyle(color(trend, t.status(p.value)))
                }
                RuleMark(y: .value("Target", t.value))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4])).foregroundStyle(Color.secondary)
            }
            .chartXScale(domain: start...end)
            .chartYAxisLabel(n.unit)
            .frame(height: 200)
        } header: {
            Text("Trend")
        } footer: {
            Text("A bar a logged day; the dashed line is the target. Empty days are gaps.")
        }
    }

    @ViewBuilder
    private func micros(_ s: Summary) -> some View {
        let status = { (k: String) in s.average(k).map { store.targets[k]!.status($0) } }
        let groups: [(String, String, Color, [String])] = [
            ("Vitamins and minerals: low", "arrow.down.circle.fill", .teal, Nutrients.micros.filter { status($0) == .under }),
            ("Vitamins and minerals: high", "exclamationmark.circle.fill", .red, Nutrients.micros.filter { status($0) == .over }),
            ("Vitamins and minerals: on target", "checkmark.circle.fill", .green, Nutrients.micros.filter { status($0) == .on }),
            ("Vitamins and minerals: no data", "questionmark.circle.fill", .gray, Nutrients.micros.filter { status($0) == nil }),
        ]
        ForEach(groups.filter { !$0.3.isEmpty }, id: \.0) { g in
            Section {
                ForEach(g.3, id: \.self) { key in
                    NutrientRow(key: key, amount: s.average(key), target: store.targets[key], known: s.all.known[key])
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
