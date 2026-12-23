import AppIntents
import SwiftUI
import WidgetKit

// The widgets' looks: the welcome page's table seen from above, with the day on a plate.
// A tinted or clear Home Screen drops the backgrounds and paints everything in one colour, so nothing here relies on them.

/// One widget at one moment.
nonisolated struct Moment: TimelineEntry {
    let date: Date
    let glance: Glance
}

extension Moment {
    var day: String { Day.string(date) }
    var meal: Meal { .at(date) }
    var theme: Theme { glance.theme.flatMap(Theme.init) ?? .standard }
    var highlight: Highlight { Highlight(rawValue: glance.highlight) ?? .orange }
    var accent: Color { theme.accent(highlight) }
    var over: Color { theme.color(\.over, or: .red) }
    var card: AnyShapeStyle { theme == .standard ? AnyShapeStyle(.background) : AnyShapeStyle(theme.card) }

    /// The ring on a plate. In Standard it's the highlight color, orange a shade deeper, like the cloth.
    var plate: Color { theme.color(\.kcal, or: highlight == .orange ? Color(red: 0.95, green: 0.42, blue: 0.06) : highlight.color) }

    func amount(_ key: String) -> Double? { glance.amount(key, day) }
    func progress(_ key: String) -> Double { glance.progress(key, day) }
    func rest(_ key: String) -> (number: String?, words: String, over: Bool) { glance.rest(key, day) }
    /// "640 kcal left"
    func left(_ key: String) -> String { let r = rest(key); return [r.number, r.words].compactMap { $0 }.joined(separator: " ") }
    func nutrient(_ key: String) -> Glance.Nutrient { glance.nutrients.first { $0.key == key } ?? .init(key: key, name: key.capitalized, unit: "g") }
}

/// Where a tap leads. A widget's links always open its own app, so this needs no registered URL scheme.
func link(_ path: String) -> URL { URL(string: "forkstead://" + path)! }

// MARK: The table

/// A tablecloth in the theme's color or Standard's highlight color, or in a nutrient's own.
struct Cloth: View {
    let m: Moment
    var key: String? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let color = key.map { m.theme.hue($0) } ?? m.highlight.color
        ZStack {
            // A color that can be read on a white card can carry white text.
            if let light = m.theme.palettes?.light { rgb(key.map { light.text(light.hue($0)) } ?? m.theme.cloth!); LinearGradient(colors: [.clear, .black.opacity(0.2)], startPoint: .top, endPoint: .bottom) }
            else if color == .orange { LinearGradient(colors: [Color(red: 0.96, green: 0.47, blue: 0.09), .brand], startPoint: .top, endPoint: .bottom) }
            else { color; LinearGradient(colors: [.black.opacity(0.16), .black.opacity(0.4)], startPoint: .top, endPoint: .bottom) }
            if scheme == .dark { Color.black.opacity(0.5) }
        }
    }
}

/// A plate with a ring filled to `progress`, and something in the middle.
struct PlateRing<Middle: View>: View {
    let progress: Double
    let color: Color
    var size: CGFloat
    @ViewBuilder let middle: Middle
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.theme) private var theme

    var body: some View {
        let line = size * 0.085
        ZStack {
            if mode == .fullColor {
                Dish(size: size)
                Ring(progress: progress, color: color, kind: .plate).padding(size * 0.08)
            } else {
                Group {
                    Circle().stroke(color.opacity(0.2), lineWidth: line)
                    Circle().trim(from: 0, to: min(max(progress, 0), 1)).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90)).widgetAccentable()
                }
                .padding(size * 0.12)
            }
            middle.frame(width: size * (theme == .citrus ? 0.42 : theme == .standard ? 0.6 : 0.5))
        }
        .frame(width: size, height: size)
    }
}

/// An empty plate: china by day, slate at night, or a theme's own.
struct Dish: View {
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.theme) private var theme

    var body: some View {
        let dark = scheme == .dark
        Circle().fill(theme.color(\.line, or: dark ? Color(red: 0.17, green: 0.16, blue: 0.16) : Color(red: 0.97, green: 0.95, blue: 0.91)))
            .shadow(color: .black.opacity(0.28), radius: size * 0.06, y: size * 0.04)
            .overlay { Circle().fill(theme.color(\.card, or: dark ? Color(red: 0.12, green: 0.11, blue: 0.11) : .white)).padding(size * 0.055) }
            .frame(width: size, height: size)
    }
}

/// A big number over small words, for the middle of a plate.
struct PlateText: View {
    let number: String, words: String, size: CGFloat
    var over = false
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: -size * 0.01) {
            Text(number).font(theme.font(size * 0.25, .bold, number: true)).monospacedDigit()
            Text(words).font(theme.font(max(size * 0.095, 10), .semibold)).foregroundStyle(theme == .smoothie ? theme.ink : over ? theme.color(\.over, or: .red) : theme.sub)
        }
        .foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// The day's calories on a plate.
struct CaloriePlate: View {
    let m: Moment
    let size: CGFloat

    var body: some View {
        let r = m.rest("kcal")
        PlateRing(progress: m.progress("kcal"), color: r.over ? m.over : m.plate, size: size) {
            PlateText(number: r.number ?? "–", words: r.words, size: size, over: r.over)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(m.left("kcal"))
    }
}

/// The plate laid between the icon's fork and knife.
struct Setting<Plate: View>: View {
    let size: CGFloat
    @ViewBuilder let plate: Plate

    var body: some View {
        HStack(spacing: size * 0.05) {
            Cutlery(knife: false).fill(.white).frame(width: size * 0.13, height: size * 0.66)
            plate
            Cutlery(knife: true).fill(.white).frame(width: size * 0.13, height: size * 0.66)
        }
    }
}

// MARK: Today

struct TodaySmall: View {
    let m: Moment

    var body: some View {
        GeometryReader { g in
            let size = g.size.height * 0.68
            VStack(spacing: 0) {
                Setting(size: size) { CaloriePlate(m: m, size: size) }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    ForEach(["protein", "carbs", "fat"], id: \.self) { key in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 0) {
                                Text(m.nutrient(key).name.prefix(1)).bold()
                                Spacer(minLength: 2)
                                Text(m.amount(key).map { number($0.rounded(), "g") } ?? "–").monospacedDigit()
                            }
                            .font(m.theme.font(11, .medium)).lineLimit(1).minimumScaleFactor(0.7)
                            Line(progress: m.progress(key), color: .white, height: 4)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(m.nutrient(key).name), \(m.amount(key).map { format($0.rounded(), "g") } ?? "not listed")")
                    }
                }
                .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(14)
        .widgetURL(link("today"))
    }
}

/// A rounded bar. The app's own animates and has no accented form.
struct Line: View {
    let progress: Double
    let color: Color
    var height: CGFloat = 7

    var body: some View {
        GeometryReader { g in
            Capsule().fill(color.opacity(0.22))
            Capsule().fill(color).frame(width: max(g.size.width * min(max(progress, 0), 1), progress > 0 ? height : 0)).widgetAccentable()
        }
        .frame(height: height).accessibilityHidden(true)
    }
}

/// "Protein  62 / 120 g" over a bar in the macro's colour.
struct MacroBar: View {
    let m: Moment
    let key: String

    var body: some View {
        let n = m.nutrient(key), t = m.glance.target(key, m.day)
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(n.name).font(m.theme.font(13, .semibold))
                Spacer(minLength: 4)
                Text(m.amount(key).map { number($0.rounded(), "g") } ?? "–").font(m.theme.font(15, .bold, number: true))
                Text(t.map { "/ " + format($0.value, "g") } ?? "g").font(m.theme.font(11, .medium)).foregroundStyle(.secondary)
            }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Line(progress: m.progress(key), color: m.theme.hue(key))
        }
        .accessibilityElement(children: .combine)
    }
}

/// The left of the medium widget, and the top of the large one, is cloth; the rest is a card lying on it.
struct Table: View {
    let m: Moment
    let edge: Edge
    let part: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { g in
            let side = edge == .leading
            Cloth(m: m)
            UnevenRoundedRectangle(topLeadingRadius: 24, bottomLeadingRadius: side ? 24 : 0, topTrailingRadius: side ? 0 : 24, style: .continuous)
                .fill(m.theme.color(\.card, or: scheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.12) : .white))
                .padding(side ? .leading : .top, (side ? g.size.width : g.size.height) * part)
        }
    }
}

struct TodayMedium: View {
    static let part = 0.44
    let m: Moment

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                CaloriePlate(m: m, size: min(g.size.height * 0.8, g.size.width * Self.part - 18)).frame(width: g.size.width * Self.part)
                VStack(spacing: 0) {
                    MacroBar(m: m, key: "protein")
                    Spacer(minLength: 6)
                    MacroBar(m: m, key: "carbs")
                    Spacer(minLength: 6)
                    MacroBar(m: m, key: "fat")
                }
                .foregroundStyle(m.theme.ink, m.theme.sub).padding(.horizontal, 18).padding(.vertical, 22)
            }
            .frame(maxHeight: .infinity)
        }
        .widgetURL(link("today"))
    }
}

struct TodayLarge: View {
    static let part = 0.4
    let m: Moment

    var body: some View {
        GeometryReader { g in
            let top = g.size.height * Self.part, plate = top * 0.8
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Setting(size: plate) { CaloriePlate(m: m, size: plate) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.date, format: .dateTime.weekday(.wide)).font(m.theme.font(19, .bold))
                        Text("\(format(m.amount("kcal") ?? 0, "kcal")) eaten").font(m.theme.font(14, .medium))
                        if let b = m.glance.burned[m.day], b >= 1 { Label("\(format(b, "kcal")) active", systemImage: "figure.run").font(m.theme.font(12, .medium)) }
                        Streak(m: m).padding(.top, 2)
                    }
                    .foregroundStyle(.white).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.leading, 14)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).frame(height: top)
                VStack(spacing: 0) {
                    HStack(spacing: 14) { ForEach(["protein", "carbs", "fat"], id: \.self, content: macro) }
                    Spacer(minLength: 8)
                    ForEach(Meal.allCases, id: \.self) { meal in
                        Divider()
                        row(meal).frame(maxHeight: .infinity)
                    }
                }
                .foregroundStyle(m.theme.ink, m.theme.sub).padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 8)
            }
        }
        .widgetURL(link("today"))
    }

    private func macro(_ key: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(m.nutrient(key).name).font(m.theme.font(12, .semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(m.amount(key).map { number($0.rounded(), "g") } ?? "–").font(m.theme.font(18, .bold, number: true))
                Text(m.glance.target(key, m.day).map { "/ " + format($0.value, "g") } ?? "g").font(m.theme.font(11, .medium)).foregroundStyle(.secondary)
            }
            .monospacedDigit()
            Line(progress: m.progress(key), color: m.theme.hue(key), height: 6)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }

    private func row(_ meal: Meal) -> some View {
        let kcal = m.glance.days[m.day]?.meals[meal.rawValue]
        return Link(destination: link("add/search/\(meal.rawValue)")) {
            HStack(spacing: 10) {
                Image(systemName: meal.icon).font(.system(size: 14)).foregroundStyle(m.theme.color(meal)).frame(width: 22)
                Text(meal.title).font(m.theme.font(14, .medium))
                Spacer()
                if let kcal { Text(format(kcal, "kcal")).font(m.theme.font(14, .semibold)).monospacedDigit() }
                Image(systemName: "plus.circle.fill").font(.system(size: 18)).symbolRenderingMode(.hierarchical).foregroundStyle(m.accent).widgetAccentable()
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityLabel("Add to \(meal.title.lowercased())" + (kcal.map { ", \(format($0, "kcal")) so far" } ?? ""))
    }
}

/// "12 days in a row", once there's a row.
struct Streak: View {
    let m: Moment

    var body: some View {
        let n = m.glance.streak(m.day)
        if n > 1 { Label("\(n) days in a row", systemImage: "flame.fill").font(m.theme.font(12, .semibold)) }
    }
}

// MARK: Log food

struct LogSmall: View {
    let m: Moment

    var body: some View {
        GeometryReader { g in
            VStack(spacing: 0) {
                Setting(size: g.size.height * 0.62) {
                    LogPlate(icon: "plus", color: m.plate, size: g.size.height * 0.62)
                }
                Spacer(minLength: 0)
                Text("Add \(m.meal.title.lowercased())").font(m.theme.font(15, .bold))
                Text(m.left("kcal")).font(m.theme.font(12, .medium)).opacity(0.85).monospacedDigit()
            }
            .lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.white)
            .frame(maxWidth: .infinity)
        }
        .padding(14)
        .widgetURL(link("add/search/\(m.meal.rawValue)"))
        .accessibilityElement(children: .combine)
    }
}

struct LogPlate: View {
    let icon: String
    let color: Color
    let size: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        ZStack {
            if mode == .fullColor { Dish(size: size) } else { Circle().strokeBorder(.primary.opacity(0.4), lineWidth: 2) }
            Image(systemName: icon).font(.system(size: size * 0.38, weight: .semibold)).foregroundStyle(color).widgetAccentable()
        }
        .frame(width: size, height: size)
    }
}

struct LogMedium: View {
    let m: Moment

    var body: some View {
        GeometryReader { g in
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Add \(m.meal.title.lowercased())", systemImage: m.meal.icon).font(m.theme.font(16, .bold))
                    Spacer()
                    Text(m.left("kcal")).font(m.theme.font(13, .medium)).opacity(0.85).monospacedDigit()
                }
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    ForEach([("search", "magnifyingglass", "Search"), ("scan", "barcode.viewfinder", "Scan"), ("quick", "bolt.fill", "Quick add")], id: \.0) { start, icon, title in
                        Link(destination: link("add/\(start)/\(m.meal.rawValue)")) {
                            VStack(spacing: 7) {
                                LogPlate(icon: icon, color: m.plate, size: g.size.height * 0.56)
                                Text(title).font(m.theme.font(12, .semibold))
                            }
                            .frame(maxWidth: .infinity).contentShape(.rect)
                        }
                    }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.white)
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
    }
}

// MARK: This week

struct WeekView: View {
    let m: Moment
    let wide: Bool

    var body: some View {
        let days = (0..<7).map { Day.add($0 - 6, to: m.day) }
        let past = days.dropLast()          // today isn't over, so it has a bar but no say in the average
        let eaten = past.compactMap { m.glance.days[$0]?.amounts["kcal"] }
        let hits = past.filter { d in m.glance.days[d]?.amounts["kcal"].flatMap { m.glance.target("kcal", d)?.status($0) } == .on }.count
        let words = VStack(alignment: .leading, spacing: 2) {
            Text("This week").font(m.theme.font(14, .bold))
            Text(eaten.isEmpty ? "–" : number(eaten.reduce(0, +) / Double(eaten.count), "kcal"))
                .font(m.theme.font(wide ? 32 : 26, .bold, number: true)).monospacedDigit()
            Text(wide ? "kcal on an average day" : "kcal a day").font(m.theme.font(12, .medium)).foregroundStyle(.secondary)
            if wide {
                Spacer(minLength: 0)
                if !eaten.isEmpty { Label("\(hits) of \(eaten.count) on target", systemImage: "checkmark.circle.fill").font(m.theme.font(12, .semibold)).foregroundStyle(.secondary) }
                Streak(m: m).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7).accessibilityElement(children: .combine)
        Group {
            if wide { HStack(alignment: .top, spacing: 18) { words; bars(days) } }
            else { VStack(alignment: .leading, spacing: 8) { words; bars(days) } }
        }
        .foregroundStyle(m.theme.ink, m.theme.sub)
        .padding(16)
        .widgetURL(link("trends"))
    }

    /// A bar a day, against the calorie goal as a dashed line.
    private func bars(_ days: [String]) -> some View {
        let goal = m.glance.targets["kcal"]?.value ?? 0
        let top = max(days.compactMap { m.glance.days[$0]?.amounts["kcal"] }.max() ?? 0, goal * 1.15, 1)
        return VStack(spacing: 5) {
            GeometryReader { g in
                HStack(alignment: .bottom, spacing: wide ? 9 : 6) {
                    ForEach(days, id: \.self) { d in
                        let kcal = m.glance.days[d]?.amounts["kcal"] ?? 0
                        let status = m.glance.target("kcal", d)?.status(kcal) ?? .on
                        RoundedRectangle(cornerRadius: wide ? 6 : 4, style: .continuous)
                            .fill(kcal == 0 ? AnyShapeStyle(.primary.opacity(0.1)) : status == .over ? AnyShapeStyle(m.over) : AnyShapeStyle(m.theme.hue("kcal").opacity(status == .on ? 1 : 0.45)))
                            .frame(maxWidth: .infinity).frame(height: max(g.size.height * kcal / top, 5)).widgetAccentable()
                            .accessibilityElement().accessibilityLabel(Day.date(d).formatted(.dateTime.weekday(.wide)))
                            .accessibilityValue(kcal == 0 ? "nothing logged" : format(kcal, "kcal"))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                Path { p in p.move(to: CGPoint(x: 0, y: g.size.height * (1 - goal / top))); p.addLine(to: CGPoint(x: g.size.width, y: g.size.height * (1 - goal / top))) }
                    .stroke(.primary.opacity(0.4), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [3, 4]))
            }
            HStack(spacing: wide ? 9 : 6) {
                ForEach(days, id: \.self) { d in
                    Text(Day.date(d), format: .dateTime.weekday(.narrow)).font(m.theme.font(11, d == m.day ? .heavy : .medium))
                        .foregroundStyle(d == m.day ? .primary : .secondary).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
        }
    }
}

// MARK: One nutrient

struct NutrientSmall: View {
    let m: Moment
    let key: String

    var body: some View {
        let n = m.nutrient(key), r = m.rest(key)
        GeometryReader { g in
            let size = g.size.height * 0.68
            VStack(spacing: 0) {
                PlateRing(progress: m.progress(key), color: r.over ? m.over : m.theme.hue(key), size: size) {
                    PlateText(number: m.amount(key).map { number(n.unit == "g" ? $0.rounded() : $0, n.unit) } ?? "–", words: n.unit, size: size)
                }
                Spacer(minLength: 0)
                Text(n.name).font(m.theme.font(15, .bold))
                Text(m.left(key)).font(m.theme.font(12, .medium)).opacity(0.85).monospacedDigit()
            }
            .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
        }
        .padding(12)
        .widgetURL(link("today"))
        .accessibilityElement(children: .combine)
    }
}

// MARK: Groceries

/// Ticks a grocery off in the widget. The app takes it in when it next opens.
struct Tick: AppIntent {
    static let title: LocalizedStringResource = "Tick off a grocery"
    static let isDiscoverable = false
    @Parameter(title: "Item") var item: String

    init() {}
    init(_ id: String) { item = id }

    func perform() async throws -> some IntentResult {
        if var g = Glance.load() { g.tick(item); try g.save() }
        WidgetCenter.shared.reloadTimelines(ofKind: "Groceries")        // the other sizes too
        return .result()
    }
}

struct GroceriesList: View {
    let m: Moment
    let family: WidgetFamily

    var body: some View {
        let list = m.glance.list, left = list.filter { !$0.done }.count
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "cart.fill").font(.system(size: 13)).foregroundStyle(m.accent).widgetAccentable()
                Text("Groceries").font(m.theme.font(15, .bold)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if left > 0 { Text(left.formatted()).font(m.theme.font(15, .bold, number: true)).foregroundStyle(.secondary) }
            }
            if left == 0 {
                VStack(spacing: 6) {
                    Image(systemName: list.isEmpty ? "cart" : "checkmark.circle.fill").font(.system(size: 30)).foregroundStyle(m.accent)
                    Text(list.isEmpty ? "Nothing to buy" : "All done").font(m.theme.font(13, .medium)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { g in
                    let columns = family == .systemMedium ? 2 : 1, rows = max(Int(g.size.height / 25), 1)
                    HStack(alignment: .top, spacing: 18) {
                        ForEach(0..<columns, id: \.self) { c in
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(list.dropFirst(c * rows).prefix(rows)) { row($0).frame(height: g.size.height / CGFloat(rows)) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.top, 6)
            }
        }
        .foregroundStyle(m.theme.ink, m.theme.sub)
        .padding(16)
        .widgetURL(link("groceries"))
    }

    private func row(_ i: Glance.Item) -> some View {
        Button(intent: Tick(i.id)) {
            HStack(spacing: 8) {
                Image(systemName: i.done ? "checkmark.circle.fill" : "circle").font(.system(size: 17)).foregroundStyle(i.done ? AnyShapeStyle(m.accent) : AnyShapeStyle(.tertiary))
                Text(i.name).font(m.theme.font(14, .medium)).strikethrough(i.done).foregroundStyle(i.done ? .secondary : .primary)
                Spacer(minLength: 0)
                if family == .systemLarge { Text(i.amount).font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit() }
            }
            .lineLimit(1).frame(maxHeight: .infinity).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel([i.name, i.amount].filter { !$0.isEmpty }.joined(separator: ", ")).accessibilityAddTraits(i.done ? .isSelected : [])
    }
}

// MARK: Lock Screen

/// A ring with the calories left, or how much of a nutrient you've had.
struct LockRing: View {
    let m: Moment
    let key: String

    var body: some View {
        let r = m.rest(key), n = m.nutrient(key)
        Gauge(value: min(m.progress(key), 1)) {
            EmptyView()
        } currentValueLabel: {
            VStack(spacing: -2) {
                Text((key == "kcal" ? r.number : m.amount(key).map { number(n.unit == "g" ? $0.rounded() : $0, n.unit) + (n.unit == "g" ? "g" : "") }) ?? "–")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text(key == "kcal" ? (r.over ? "over" : "left") : n.name).font(.system(size: 9, weight: .semibold))
            }
            .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 2)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .privacySensitive()
        .widgetURL(link("today"))
        .accessibilityElement(children: .ignore).accessibilityLabel("\(m.nutrient(key).name), \(m.left(key))")
    }
}

struct LockToday: View {
    let m: Moment

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(m.rest("kcal").number ?? "–").font(.system(size: 22, weight: .bold, design: .rounded)).widgetAccentable()
                Text(m.rest("kcal").words).font(.system(size: 13, weight: .semibold))
            }
            HStack(spacing: 8) {
                ForEach(["protein", "carbs", "fat"], id: \.self) { key in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(m.nutrient(key).name.prefix(1)) \(m.amount(key).map { number($0.rounded(), "g") } ?? "–")").font(.system(size: 12, weight: .medium)).monospacedDigit()
                        Line(progress: m.progress(key), color: .primary, height: 4)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(m.nutrient(key).name), \(m.amount(key).map { format($0.rounded(), "g") } ?? "not listed")")
                }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
        .privacySensitive()
        .widgetURL(link("today"))
    }
}

struct LockGroceries: View {
    let m: Moment

    var body: some View {
        let left = m.glance.list.filter { !$0.done }
        VStack(alignment: .leading, spacing: 1) {
            Label(left.isEmpty ? "Groceries" : "\(left.count) to buy", systemImage: "cart.fill").font(.system(size: 14, weight: .bold)).widgetAccentable()
            if left.isEmpty { Text("Nothing to buy") }
            ForEach(left.prefix(2)) { Text($0.name) }
        }
        .font(.system(size: 14)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(link("groceries"))
    }
}

struct LockScan: View {
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: "barcode.viewfinder").font(.system(size: 26, weight: .medium)).widgetAccentable()
        }
        .widgetURL(link("add/scan"))
        .accessibilityElement().accessibilityLabel("Scan a barcode")
    }
}

// MARK: Sample

nonisolated extension Glance {
    /// What the widget gallery shows.
    static let sample: Glance = {
        let today = Day.string(.now)
        var g = Glance()
        g.targets = Target.defaults.merging(["protein": .min(120), "carbs": .goal(230), "fat": .goal(65)]) { $1 }
        g.nutrients = [("kcal", "Calories", "kcal"), ("protein", "Protein", "g"), ("carbs", "Carbs", "g"), ("fat", "Fat", "g"), ("fibre", "Fibre", "g"), ("sodium", "Sodium", "mg")]
            .map { .init(key: $0, name: $1, unit: $2) }
        for (i, kcal) in [1840.0, 2050, 1410, 1960, 2380, 1905].enumerated() { g.days[Day.add(i - 6, to: today)] = Eaten(amounts: ["kcal": kcal]) }
        g.days[today] = Eaten(amounts: ["kcal": 1284, "protein": 86, "carbs": 142, "fat": 38, "fibre": 19, "sodium": 1420], meals: ["breakfast": 412, "lunch": 648, "snack": 224])
        (g.run, g.runEnd) = (12, today)
        g.groceries = [("Bananas", ""), ("Chicken breast", "900 g"), ("Eggs", "450 g"), ("Greek yogurt", "750 g"), ("Olive oil", ""), ("Red onion", "220 g"),
                       ("Rolled oats", "180 g"), ("Spinach", "300 g"), ("Sweet potatoes", "1.2 kg")].map { Item(id: $0, name: $0, amount: $1, done: false) }
        return g
    }()

    /// In the theme the app has.
    func dressed(like mine: Glance?) -> Glance {
        var g = self
        if let mine { (g.highlight, g.theme) = (mine.highlight, mine.theme) }
        return g
    }

    /// Before the app has been opened: the starting targets, and nothing eaten.
    var emptied: Glance {
        var g = self
        (g.targets, g.days, g.run, g.groceries) = (Target.defaults, [:], 0, [])
        return g
    }
}
