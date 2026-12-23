import AppIntents
import SwiftUI
import WidgetKit

@main
struct ForksteadWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        LogWidget()
        WeekWidget()
        NutrientWidget()
        GroceriesWidget()
    }
}

/// The app saves what widgets show each time it's opened or left. In between, the meal and the day still turn on time.
nonisolated struct Provider: TimelineProvider {
    static func now(_ preview: Bool) -> Moment { Moment(date: .now, glance: preview ? .sample.dressed(like: Glance.load()) : Glance.load() ?? Glance.sample.emptied) }

    static func timeline() -> Timeline<Moment> {
        let first = now(false)
        return Timeline(entries: [first] + Meal.changes(after: first.date).map { Moment(date: $0, glance: first.glance) }, policy: .atEnd)
    }

    func placeholder(in context: Context) -> Moment { Self.now(true) }
    func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) { completion(Self.now(context.isPreview)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) { completion(Self.timeline()) }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Today", provider: Provider()) { TodayView(m: $0).environment(\.theme, $0.theme) }
            .configurationDisplayName("Today")
            .description("Calories left, and your protein, carbs and fat.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
            .contentMarginsDisabled()
    }
}

private struct TodayView: View {
    let m: Moment
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .systemMedium: TodayMedium(m: m).containerBackground(for: .widget) { Table(m: m, edge: .leading, part: TodayMedium.part) }
        case .systemLarge: TodayLarge(m: m).containerBackground(for: .widget) { Table(m: m, edge: .top, part: TodayLarge.part) }
        case .accessoryCircular: LockRing(m: m, key: "kcal").containerBackground(.clear, for: .widget)
        case .accessoryRectangular: LockToday(m: m).containerBackground(.clear, for: .widget)
        case .accessoryInline: Label(m.left("kcal"), systemImage: "fork.knife").containerBackground(.clear, for: .widget).widgetURL(link("today"))
        default: TodaySmall(m: m).containerBackground(for: .widget) { Cloth(m: m) }
        }
    }
}

struct LogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Log", provider: Provider()) { LogView(m: $0).environment(\.theme, $0.theme) }
            .configurationDisplayName("Log food")
            .description("Search, scan or quick-add, straight into the meal it's time for.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
            .contentMarginsDisabled()
    }
}

private struct LogView: View {
    let m: Moment
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular: LockScan().containerBackground(.clear, for: .widget)
        case .systemMedium: LogMedium(m: m).containerBackground(for: .widget) { Cloth(m: m) }
        default: LogSmall(m: m).containerBackground(for: .widget) { Cloth(m: m) }
        }
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Week", provider: Provider()) { WeekFamily(m: $0).environment(\.theme, $0.theme) }
            .configurationDisplayName("This week")
            .description("The last 7 days of calories against your goal.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}

private struct WeekFamily: View {
    let m: Moment
    @Environment(\.widgetFamily) private var family
    var body: some View { WeekView(m: m, wide: family == .systemMedium).containerBackground(m.card, for: .widget) }
}

struct GroceriesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Groceries", provider: Provider()) { GroceriesFamily(m: $0).environment(\.theme, $0.theme) }
            .configurationDisplayName("Groceries")
            .description("What's left to buy. Tap an item to tick it off.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
            .contentMarginsDisabled()
    }
}

private struct GroceriesFamily: View {
    let m: Moment
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryRectangular { LockGroceries(m: m).containerBackground(.clear, for: .widget) }
        else { GroceriesList(m: m, family: family).containerBackground(m.card, for: .widget) }
    }
}

// MARK: The nutrient widget, which can be set to any of the 27

struct NutrientChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Nutrient"
    static let description = IntentDescription("The nutrient to show.")
    @Parameter(title: "Nutrient", optionsProvider: Names()) var name: String?

    struct Names: DynamicOptionsProvider {
        func results() async throws -> [String] { (Glance.load() ?? .sample).nutrients.map(\.name) }
        func defaultResult() async -> String? { "Protein" }
    }
}

nonisolated struct NutrientProvider: AppIntentTimelineProvider {
    nonisolated struct Entry: TimelineEntry { let m: Moment, key: String; var date: Date { m.date } }

    private func entry(_ m: Moment, _ c: NutrientChoice) -> Entry { Entry(m: m, key: m.glance.nutrients.first { $0.name == c.name }?.key ?? "protein") }
    func placeholder(in context: Context) -> Entry { Entry(m: Provider.now(true), key: "protein") }
    func snapshot(for choice: NutrientChoice, in context: Context) async -> Entry { entry(Provider.now(context.isPreview), choice) }
    func timeline(for choice: NutrientChoice, in context: Context) async -> Timeline<Entry> {
        let t = Provider.timeline()
        return Timeline(entries: t.entries.map { entry($0, choice) }, policy: t.policy)
    }
}

struct NutrientWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Nutrient", intent: NutrientChoice.self, provider: NutrientProvider()) { NutrientView(m: $0.m, key: $0.key).environment(\.theme, $0.m.theme) }
            .configurationDisplayName("One nutrient")
            .description("Protein, fibre, sodium, iron or any other you track. Touch and hold it to choose.")
            .supportedFamilies([.systemSmall, .accessoryCircular])
            .contentMarginsDisabled()
    }
}

private struct NutrientView: View {
    let m: Moment
    let key: String
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryCircular { LockRing(m: m, key: key).containerBackground(.clear, for: .widget) }
        else { NutrientSmall(m: m, key: key).containerBackground(for: .widget) { Cloth(m: m, key: key) } }
    }
}
