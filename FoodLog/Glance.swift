import Foundation

/// What the widgets show: a small copy of the latest days, which the app saves in the folder it shares with them.
/// Like the log itself, it never leaves the iPhone.
nonisolated struct Glance: Codable, Equatable, Sendable {
    struct Eaten: Codable, Equatable, Sendable {
        var amounts: [String: Double] = [:]    // by nutrient; a missing one is unknown, not 0
        var meals: [String: Double] = [:]      // kcal by meal
    }
    struct Nutrient: Codable, Equatable, Sendable { var key: String, name: String, unit: String }
    struct Item: Codable, Equatable, Identifiable, Sendable { var id: String, name: String, amount: String, done: Bool }

    var targets: [String: Target] = [:]
    var days: [String: Eaten] = [:]            // the last 7 days, and days logged ahead; only those with something logged
    var burned: [String: Double] = [:]         // active calories by day, when Apple Health is on
    var least: Double?                         // the lowest calorie goal a weight goal allows
    var run = 0, runEnd = ""                   // days logged in a row, and the last of them
    var nutrients: [Nutrient] = []
    var groceries: [Item] = []
    var ticked: Set<String> = []               // groceries ticked or unticked in a widget since the app last looked
    var highlight = ""
    var theme: String?                         // missing in a file from before there were any

    init() {}

    init(_ data: LogData, targets: [String: Target], burned: [String: Double], nutrients: [Nutrient], highlight: String, theme: String, today: String) {
        let from = Day.add(-6, to: today)
        self.targets = targets
        self.nutrients = nutrients
        (self.highlight, self.theme) = (highlight, theme)
        self.burned = burned.filter { $0.key >= from }
        least = data.activePlan?.least
        days = Dictionary(grouping: data.entries.filter { $0.date >= from }, by: \.date).mapValues { es in
            Eaten(amounts: Totals(es).amounts, meals: Dictionary(grouping: es, by: \.meal.rawValue).mapValues { Totals($0).kcal })
        }
        let logged = Set(data.entries.map(\.date))
        runEnd = logged.contains(today) ? today : Day.add(-1, to: today)
        while logged.contains(Day.add(-run, to: runEnd)) { run += 1 }
        groceries = GroceryList.lines(data.groceries, data.recipes).map {
            Item(id: $0.id, name: $0.name, amount: $0.grams > 0 ? GroceryList.weight($0.grams) : "", done: $0.done)
        }
    }

    // MARK: The shared file

    /// "group." and the app's bundle ID, from the app or its widget extension. nil in a build that isn't signed for it.
    private static let file: URL? = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: "group." + (Bundle.main.bundleIdentifier ?? "").replacing(#/\.widget$/#, with: ""))?.appending(path: "glance.json")

    static func load() -> Glance? {
        file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Glance.self, from: $0) }
    }

    func save() throws {
        if let file = Self.file { try JSONEncoder().encode(self).write(to: file, options: .atomic) }
    }

    // MARK: Reading it

    /// The day's amount: 0 before anything is logged, nil when no food logged lists it.
    func amount(_ key: String, _ day: String) -> Double? { days[day].map { $0.amounts[key] } ?? 0 }

    /// The day's target. Calories burned raise the calorie goal.
    func target(_ key: String, _ day: String) -> Target? {
        key == "kcal" ? targets[key]?.raised(by: burned[day, default: 0], least: least) : targets[key]
    }

    func progress(_ key: String, _ day: String) -> Double {
        guard let a = amount(key, day), let t = target(key, day), t.value > 0 else { return 0 }
        return a / t.value
    }

    /// How far there is to go, as a number and the words after it: "640" and "kcal left", or just "On target".
    func rest(_ key: String, _ day: String) -> (number: String?, words: String, over: Bool) {
        let unit = nutrients.first { $0.key == key }?.unit ?? ""
        guard let a = amount(key, day) else { return (nil, "Not listed", false) }
        guard let t = target(key, day) else { return (number(a, unit), unit, false) }
        let gap = t.value - a
        if key != "kcal" && t.kind != .max && t.status(a) == .on { return (nil, "On target", false) }
        if gap < 0 && t.kind != .min { return (number(-gap, unit), unit + " over", true) }
        return (number(gap, unit), unit + (key == "kcal" || t.kind == .max ? " left" : " to go"), false)
    }

    /// Days logged in a row up to `day`, or up to the day before while nothing is logged yet.
    func streak(_ day: String) -> Int {
        if runEnd == day { return run }
        return runEnd == Day.add(-1, to: day) ? run + (days[day] == nil ? 0 : 1) : 0
    }

    /// What's left to buy, then what's ticked off.
    var list: [Item] { groceries.filter { !$0.done } + groceries.filter(\.done) }

    /// Ticks a grocery off, or back on, until the app takes it in.
    mutating func tick(_ id: String) {
        guard let i = groceries.firstIndex(where: { $0.id == id }) else { return }
        groceries[i].done.toggle()
        ticked.formSymmetricDifference([id])
    }
}
