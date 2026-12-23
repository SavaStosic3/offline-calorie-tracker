import Foundation
import WidgetKit

/// Your food data, all of it in files on this phone.
@Observable
final class Store {
    private(set) var data: LogData { didSet { if data.foods != oldValue.foods { foods = Self.foods(data.foods) } } }
    private(set) var foods: [String: Food]         // your own foods by id (the barcode, for scanned ones)
    var day = Day.string(.now)
    var error: String?

    @ObservationIgnored private var today = Day.string(.now)
    private let files = Files(folder: .applicationSupportDirectory.appending(path: "Food Log"))

    var recipes: [String: Recipe] { data.recipes }
    var targets: [String: Target] { Target.defaults.merging(data.targets) { $1 } }
    /// Active calories by day, which raise the calorie goal. A weight goal that goes by your own words for how active you are has them in already.
    var burned: [String: Double] { addsActive ? Health.shared.burned : [:] }
    var addsActive: Bool { Health.isOn && (data.activePlan == nil || data.activePlan?.active != nil) }
    var groceries: Groceries { data.groceries }
    var dayEntries: [Entry] { data.entries.filter { $0.date == day } }
    /// The last 60 days: recent and frequent foods, last amounts, Apple Health.
    // ponytail: widen if favourites drop off.
    var recent: [Entry] { let from = recentFrom; return data.entries.filter { $0.date >= from } }
    private var recentFrom: String { Day.add(-60, to: today) }

    init() {
        let new = !files.has("recipes")
        let (data, damaged) = files.load()
        self.data = data
        foods = Self.foods(data.foods)
        if !damaged.isEmpty {
            error = "Some of your data couldn't be read (\(damaged.joined(separator: ", "))). It was set aside, not deleted. "
                + "If you have an export, load it in Settings."
        } else if !data.entries.isEmpty {
            syncHealth()   // finishes what a closed app left; an empty log must not clear days written earlier
        }
        if new { save(Starter.all.map { $0.recipe(FoodFile.food) }) }   // a first launch: the recipes that come with the app
    }

    private static func foods(_ docs: [String: FoodDoc]) -> [String: Food] {
        Dictionary(uniqueKeysWithValues: docs.map { id, d in
            (id, Food(ref: "food:" + id, name: d.name, brand: d.brand, per100: d.per100, measures: Food.distinct(d.measures), source: d.source))
        })
    }

    private func write(_ value: some Encodable, _ name: String) {
        do { try files.save(value, name) } catch { self.error = "Your last change couldn't be saved: \(error.localizedDescription)" }
    }

    /// On coming back to the app: a diary left on today moves on to the new day, so breakfast doesn't land on yesterday.
    func rollDay() {
        let now = Day.string(.now)
        guard now != today else { return }
        if day == today { day = now }
        today = now
    }

    func entries(in r: ClosedRange<String>) -> [Entry] { data.entries.filter { r.contains($0.date) } }

    /// Write the last 60 days to Apple Health.
    func syncHealth() { Health.shared.sync(recent, from: recentFrom) }

    /// Takes in the groceries ticked off in a widget, then saves what the widgets show.
    func updateWidgets() {
        let saved = Glance.load()
        if let ticked = saved?.ticked, !ticked.isEmpty {
            editGroceries { g in
                for id in ticked { if g.done.contains(id) { g.done.removeAll { $0 == id } } else { g.done.append(id) } }
            }
        }
        // Health answers a moment after the app opens; until then the last number stands.
        let burned = addsActive ? (saved?.burned ?? [:]).merging(Health.shared.burned) { $1 } : [:]
        let glance = Glance(data, targets: targets, burned: burned,
                            nutrients: Nutrients.all.map { let n = FoodFile.nutrient($0); return .init(key: $0, name: n.name, unit: n.unit) },
                            highlight: Look.shared.highlight.rawValue, theme: Look.shared.theme.rawValue, today: Day.string(.now))
        guard glance != saved else { return }
        try? glance.save()      // a widget a little behind isn't worth an error
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Export and load

    /// Adds an export to what's here. False when it couldn't all be saved; `error` says why.
    func load(_ export: LogData) -> Bool {
        error = nil
        let ids = Set(export.entries.map(\.id))
        let old = data.entries.filter { ids.contains($0.id) }.map(Files.month)   // an entry whose day differs leaves this month
        data.merge(export)
        applyPlan()
        write(data.foods, "foods")
        write(data.recipes, "recipes")
        write(data.targets, "targets")
        write(data.groceries, "groceries")
        if let p = data.plan { write(p, "plan") }
        writeLog(Set(export.entries.map(Files.month)).union(old))
        syncHealth()
        return error == nil
    }

    // MARK: Foods

    /// A food by reference, with its current numbers.
    func food(_ ref: String) -> Food? {
        if ref.hasPrefix("food:") { return foods[String(ref.dropFirst(5))] }
        if ref.hasPrefix("recipe:") { return recipes[String(ref.dropFirst(7))]?.food }
        return FoodFile.food(ref)
    }

    /// The food to log again from an earlier entry: current numbers if the food still exists, else the entry's own.
    func food(again e: Entry) -> Food {
        food(e.ref) ?? Food(ref: e.ref, name: e.name, brand: e.brand, per100: e.per100,
                            measures: e.unit == "g" ? [] : [Measure(name: e.unit, grams: e.unitGrams)],
                            source: e.ref == QuickAdd.ref ? "quick" : "app")
    }

    /// The food behind an entry being edited: always the entry's own numbers, so past days stay as logged.
    func food(editing e: Entry) -> Food {
        var f = food(again: e)
        f.per100 = e.per100
        f.measures = Food.distinct((e.unit == "g" ? [] : [Measure(name: e.unit, grams: e.unitGrams)]) + f.measures)
        return f
    }

    var searchItems: [SearchItem] {
        recipes.values.map { SearchItem(ref: "recipe:" + $0.id, name: $0.name, brand: "Recipe", own: true) }
            + foods.values.map { SearchItem(ref: $0.ref, name: $0.name, brand: $0.brand, own: true) } + FoodFile.searchItems
    }

    /// The last time this food was logged, for its amount.
    func last(_ ref: String) -> Entry? { recent.last { $0.ref == ref } }

    @discardableResult
    func saveFood(_ f: Food, id: String) -> Food {
        data.foods[id] = FoodDoc(name: f.name, brand: f.brand, per100: f.per100, measures: f.measures, source: f.source)
        write(data.foods, "foods")
        var saved = f
        saved.ref = "food:" + id
        return saved
    }

    /// Entries and recipes that used it keep their own numbers.
    func delete(_ f: Food) {
        data.foods[String(f.ref.dropFirst(5))] = nil
        write(data.foods, "foods")
    }

    enum Lookup { case found(Food), unknown(prefill: Food?), failed(String) }

    /// A barcode: your own foods first (works offline), then Open Food Facts. A product found there with
    /// calories is saved as yours, so the next scan doesn't need the network.
    func lookup(_ code: String) async -> Lookup {
        if let f = foods[code] { return .found(f) }
        let r = await askOFF(URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code)?fields=\(Self.offFields)")!, timeout: 10,
                             ok: [200, 404], offline: "No connection, so this barcode can't be looked up yet.")
        guard let data = r.data else { return .failed(r.problem) }
        guard let f = OpenFoodFacts.parse(data, code: code) else { return .unknown(prefill: nil) }
        guard f.per100["kcal"] != nil else { return .unknown(prefill: f) }
        return .found(saveFood(f, id: code))
    }

    private static let offFields = "code,product_name,brands,serving_size,serving_quantity,nutriments"

    /// A reply from Open Food Facts, or why there isn't one.
    private func askOFF(_ url: URL, timeout: Double, ok: [Int] = [200], offline: String) async -> (data: Data?, problem: String) {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue("Forkstead/\(Bundle.main.version) (iOS app)", forHTTPHeaderField: "User-Agent")   // they ask apps to say who they are
        guard let (data, resp) = try? await URLSession.private.data(for: req) else { return (nil, offline) }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 { return (nil, "Open Food Facts is busy. Try again in a minute.") }
        return ok.contains(status) ? (data, "") : (nil, "Open Food Facts didn't answer (\(status)).")
    }

    /// Open Food Facts products matching a search: those sold in this phone's country, or anywhere when none are.
    // ponytail: the country tag is the region's English name ("en:united-states"); a name Open Food Facts spells
    // differently finds nothing there, and the search falls back to everywhere.
    func searchOFF(_ query: String) async -> (foods: [Food], error: String?) {
        let words = String(query.map { $0.isLetter || $0.isNumber ? $0 : " " })   // their search reads : " ( as syntax
        let country = Locale.current.region.flatMap { Locale(identifier: "en").localizedString(forRegionCode: $0.identifier) }
            .map { #" countries:"en:"# + $0.lowercased().replacingOccurrences(of: " ", with: "-") + #"""# }
        for filter in [country, ""].compactMap({ $0 }) {
            var c = URLComponents(string: "https://search.openfoodfacts.org/search")!
            c.queryItems = [URLQueryItem(name: "q", value: words + filter), URLQueryItem(name: "page_size", value: "30"),
                            URLQueryItem(name: "fields", value: Self.offFields)]
            let r = await askOFF(c.url!, timeout: 15, offline: "No connection, so Open Food Facts can't be searched.")
            guard let data = r.data else { return ([], r.problem) }
            let foods = OpenFoodFacts.parseSearch(data)
            if !foods.isEmpty { return (foods, nil) }
        }
        return ([], nil)
    }

    /// A product picked from an Open Food Facts search becomes yours, as if scanned, unless you already have it.
    func keep(_ f: Food) -> Food {
        let code = String(f.ref.dropFirst(5))
        return foods[code] ?? saveFood(f, id: code)
    }

    // MARK: Recipes

    func save(_ r: Recipe) { save([r]) }

    func save(_ rs: [Recipe]) {
        for r in rs { data.recipes[r.id] = r }
        write(data.recipes, "recipes")
    }

    func delete(_ r: Recipe) {
        data.recipes[r.id] = nil
        write(data.recipes, "recipes")
    }

    // MARK: Targets

    func setTargets(_ ts: [String: Target]) {
        data.targets.merge(ts) { $1 }
        write(data.targets, "targets")
    }

    func resetTargets() {
        data.targets = [:]
        applyPlan()
        write(data.targets, "targets")
    }

    /// The day's target: calories burned raise the calorie goal.
    func target(_ key: String, on day: String) -> Target {
        let t = targets[key]!
        return key == "kcal" ? t.raised(by: burned[day] ?? 0, least: data.activePlan?.least) : t
    }

    // MARK: Weight goal

    func save(_ p: Plan) {
        data.plan = p
        write(p, "plan")
        applyPlan()
        write(data.targets, "targets")
    }

    /// Takes in the last weigh-in and how active you've been from Apple Health, then sets the targets that follow.
    func updatePlan() async {
        guard data.activePlan != nil else { return }
        let body = await Health.shared.body()
        guard var p = data.activePlan else { return }       // it may have changed in the meantime
        if let body {
            if let w = body.weight { p.weigh(w.kg, at: w.at) }
            p.active = body.active
        } else if !Health.isOn {
            p.active = nil
        }
        if p != data.plan || p.targets(Self.year)?.contains(where: { data.targets[$0] != $1 }) == true { save(p) }
    }

    static var year: Int { Day.calendar.component(.year, from: .now) }

    private func applyPlan() {
        if let ts = data.activePlan?.targets(Self.year) { data.targets.merge(ts) { $1 } }
    }

    // MARK: Groceries

    func editGroceries(_ change: (inout Groceries) -> Void) {
        change(&data.groceries)
        data.groceries.dropOldTicks(recipes)
        write(data.groceries, "groceries")
    }

    // MARK: Entries

    func save(_ e: Entry) { save([e]) }

    private func save(_ es: [Entry]) {
        let ids = Set(es.map(\.id))
        let months = Set((data.entries.filter { ids.contains($0.id) } + es).map(Files.month))   // an entry moved to another day leaves its old month
        data.put(es)
        writeLog(months)
        syncHealth()
    }

    /// Logs entries again on `day`, each in `meal` or its own meal, with the foods' current numbers.
    func copy(_ es: [Entry], to day: String, meal: Meal?) {
        save(es.enumerated().map { i, e in
            let at = Date.now.addingTimeInterval(Double(i) / 1000)   // keeps their order
            return e.copied(to: day, meal: meal, at: at).updated(from: food(again: e))
        })
    }

    func delete(_ e: Entry) {
        data.entries.removeAll { $0.id == e.id }
        writeLog([Files.month(e)])
        syncHealth()
    }

    private func writeLog(_ months: Set<String>) {
        for m in months { write(data.entries.filter { Files.month($0) == m }, m) }
    }
}

extension Bundle {
    var version: String { infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
}

extension URLSession {
    /// Keeps no cookies or cached pages once the app closes.
    static let `private` = URLSession(configuration: .ephemeral)
}
