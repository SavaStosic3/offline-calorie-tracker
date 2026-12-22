import Foundation

// The app's plain logic: no UI. Checked on the Mac by scripts/check/main.swift.

/// A serving or household measure, with its weight in grams.
nonisolated struct Measure: Codable, Hashable, Sendable {
    var name: String
    var grams: Double
}

/// Anything that can be logged.
nonisolated struct Food: Hashable, Sendable {
    var ref: String                    // "cnf:<food code>" or "food:<id>"
    var name: String
    var brand: String? = nil
    var per100: [String: Double]       // per 100 g, keyed as in cnf.json; a missing key is unknown, not 0
    var measures: [Measure] = []
    var source: String                 // cnf (nutrient file), off (Open Food Facts), recipe, quick, app (typed in)

    /// Measures with distinct names, never "g" (grams are always offered on their own).
    static func distinct(_ ms: [Measure]) -> [Measure] {
        var seen: Set<String> = ["g"]
        return ms.filter { $0.grams > 0 && seen.insert($0.name).inserted }
    }

    /// This food with what its label says for one serving. A `keys` nutrient missing from `values` becomes unknown;
    /// nutrients outside `keys` (vitamins from Open Food Facts) and the food's other measures stay.
    func relabelled(_ values: [String: Double], keys: [String], serving: Measure) -> Food {
        var f = self
        for k in keys { f.per100[k] = values[k].map { round3($0 * 100 / serving.grams) } }
        f.measures = Food.distinct([serving] + measures.dropFirst())
        return f
    }
}

/// An amount of something with known nutrients per 100 g: a logged entry or a recipe ingredient.
nonisolated protocol Portion {
    var per100: [String: Double] { get }
    var grams: Double { get }
}

extension Portion {
    /// How much of a nutrient this has; nil when the food doesn't say.
    nonisolated func amount(_ key: String) -> Double? { per100[key].map { $0 * grams / 100 } }
}

/// One logged item. It keeps its own nutrients as logged, so editing a food later doesn't change past days.
nonisolated struct Entry: Codable, Identifiable, Hashable, Sendable, Portion {
    var id: String
    var date: String                   // the day, yyyy-MM-dd
    var meal: Meal
    var ref: String
    var name: String
    var brand: String?
    var qty: Double
    var unit: String                   // "g" or a measure's name
    var unitGrams: Double
    var per100: [String: Double]
    var createdAt: Date
    var updatedAt: Date

    var grams: Double { qty * unitGrams }

    /// What tells one food from another. Quick adds all share a reference, so their name tells them apart.
    var foodKey: String { ref == QuickAdd.ref ? ref + ":" + name : ref }

    /// This entry logged again on `day`, in `meal` or its own meal: a new id, made at `now`.
    func copied(to day: String, meal: Meal?, at now: Date) -> Entry {
        var c = self
        c.id = UUID().uuidString
        c.date = day
        c.meal = meal ?? self.meal
        c.createdAt = now
        c.updatedAt = now
        return c
    }

    /// This entry with the food's current numbers. A measure keeps its count and takes its current weight:
    /// a recipe's serving weighs something else once the recipe has changed.
    func updated(from f: Food) -> Entry {
        var c = self
        c.per100 = f.per100
        if let m = f.measures.first(where: { $0.name == unit }) { c.unitGrams = m.grams }
        return c
    }
}

/// One ingredient of a recipe, with its food's nutrients as they were when added.
nonisolated struct Ingredient: Codable, Hashable, Sendable, Portion {
    var ref: String
    var name: String
    var brand: String?
    var qty: Double
    var unit: String
    var unitGrams: Double
    var per100: [String: Double]
    var note: String?                  // the recipe's own words, as in "Eggs, large · 8 eggs"

    var grams: Double { qty * unitGrams }
}

/// A dish made from ingredients, logged by servings or by grams of the cooked dish.
nonisolated struct Recipe: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var servings: Double
    var cookedGrams: Double?           // the cooked dish weighed; without it, the ingredients' raw weight
    var notes = ""
    var ingredients: [Ingredient] = []
    // Optional so recipes saved before these existed still load.
    var category: Meal?
    var serving: String?               // what a serving is, as in "2 muffins"
    var time: String?
    var tags: [String]?
    var steps: [String]?
    var photo: Data?                   // a small JPEG of the dish; without it, a starter shows the app's own

    var weight: Double { cookedGrams ?? ingredients.reduce(0) { $0 + $1.grams } }

    /// Per 100 g of the dish. A nutrient no ingredient lists stays unknown.
    // ponytail: a nutrient one ingredient lists counts as known for the whole dish in data completeness;
    // store per-nutrient known shares if that overstates it.
    var per100: [String: Double] {
        weight > 0 ? Totals(ingredients).amounts.mapValues { round3($0 * 100 / weight) } : [:]
    }

    /// The recipe as something to log. The serving keeps one name so "the amount you used last time" survives edits.
    var food: Food {
        Food(ref: "recipe:" + id, name: name, per100: per100,
             measures: servings > 0 && weight > 0 ? [Measure(name: "1 serving", grams: weight / servings)] : [],
             source: "recipe")
    }
}

/// A recipe that ships with the app (starters.json). Ingredients are weights of nutrient-file foods, as
/// ["Eggs, large", "8 eggs", 400, 125]: the words, the measure for cooking, grams as bought, the food code.
nonisolated struct Starter: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        var name: String, measure: String, grams: Double, code: Int
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            name = try c.decode(String.self); measure = try c.decode(String.self)
            grams = try c.decode(Double.self); code = try c.decode(Int.self)
        }
    }
    var name: String
    var category: Meal
    var servings: Double
    var serving: String
    var time: String
    var tags: [String]
    var approx: [Double]               // the list's own guess per serving: kcal, protein, fibre, saturated fat
    var ingredients: [Item]
    var steps: [String]

    /// The same on every phone, so loading an export doesn't double the recipes that come with the app.
    var id: String { "starter:" + name }

    func recipe(_ food: (String) -> Food?) -> Recipe {
        Recipe(id: id, name: name, servings: servings,
               ingredients: ingredients.compactMap { i in
                   food("cnf:\(i.code)").map { f in
                       Ingredient(ref: f.ref, name: f.name, qty: i.grams, unit: "g", unitGrams: 1, per100: f.per100,
                                  note: "\(i.name) · \(i.measure)")
                   }
               },
               category: category, serving: serving, time: time, tags: tags, steps: steps)
    }
}

/// The recipes on the grocery list, the items typed in, and the lines ticked off.
nonisolated struct Groceries: Codable, Hashable, Sendable {
    var recipes: [String: Int] = [:]   // recipe id → batches
    var items: [String] = []           // typed in, in the order added
    var done: [String] = []            // ids of the lines ticked off

    /// Add an item typed in. One already on the list is wanted again, so its tick comes off.
    mutating func add(_ item: String) {
        if !items.contains(item) { items.append(item) }
        done.removeAll { $0 == "item:" + item }
    }

    /// Forget ticks for lines no longer on the list, so a recipe added again next week starts unticked.
    mutating func dropOldTicks(_ all: [String: Recipe]) {
        guard recipes.isEmpty || !all.isEmpty else { return }   // the recipes couldn't be read
        let ids = Set(GroceryList.lines(self, all).map(\.id))
        done.removeAll { !ids.contains($0) }
    }
}

/// One line to buy: a food added up across the recipes, or an item typed in.
nonisolated struct GroceryLine: Identifiable, Hashable, Sendable {
    var id: String                     // the food's reference, or "item:" and the words typed
    var name: String
    var grams = 0.0                    // 0 for an item typed in
    var uses: [String] = []            // "8 eggs · Veggie Egg Muffins ×2"
    var done = false
    var typed: Bool { id.hasPrefix("item:") }
}

nonisolated enum GroceryList {
    /// Lines to buy, by name, ticked ones last. Recipes no longer saved are left out.
    // ponytail: merges only the same food; a scanned tofu and the food file's tofu stay two lines.
    static func lines(_ g: Groceries, _ recipes: [String: Recipe]) -> [GroceryLine] {
        var byRef: [String: GroceryLine] = [:]
        var full: [String: String] = [:]   // the words before the comma was cut: "Blueberries, frozen"
        let picked = g.recipes.compactMap { id, b in recipes[id].map { ($0, max(b, 1)) } }.sorted { $0.0.name < $1.0.name }
        for (r, b) in picked {
            for i in r.ingredients {
                let w = words(i)
                var l = byRef[i.ref] ?? GroceryLine(id: i.ref, name: w.name)
                if w.name.count < l.name.count { l.name = w.name }
                if full[i.ref].map({ w.full.count < $0.count }) ?? true { full[i.ref] = w.full }
                l.grams += i.grams * Double(b)
                l.uses.append("\(w.amount) · \(r.name)" + (b > 1 ? " ×\(b)" : ""))
                byRef[i.ref] = l
            }
        }
        // Two foods that cut to the same name, as fresh and frozen blueberries, keep their fuller words.
        let names = Dictionary(grouping: byRef.values, by: { $0.name.lowercased() })
        for (ref, l) in byRef where names[l.name.lowercased()]!.count > 1 { byRef[ref]!.name = full[ref] ?? l.name }
        let typed = g.items.map { GroceryLine(id: "item:" + $0, name: $0) }
        return (byRef.values + typed)
            .map { var l = $0; l.name = l.name.prefix(1).uppercased() + l.name.dropFirst(); l.done = g.done.contains(l.id); return l }
            .sorted { ($0.done ? 1 : 0, $0.name.localizedLowercase, $0.id) < ($1.done ? 1 : 0, $1.name.localizedLowercase, $1.id) }
    }

    /// The recipe's own words for an ingredient: "Red onion" and "1/2 onion" from a starter's "Red onion, sliced · 1/2 onion",
    /// "rolled oats" and the whole line from an imported "2 cups rolled oats, rinsed", else the food's name and amount.
    /// `full` keeps what follows the comma, to tell apart two foods that cut to the same name.
    static func words(_ i: Ingredient) -> (name: String, full: String, amount: String) {
        let fallback = (i.name, i.name, amountText(i.qty, i.unit))
        guard let note = i.note?.replacingOccurrences(of: #"\s*\(scan the \w+\)"#, with: "", options: .regularExpression),
              !note.isEmpty else { return fallback }
        let parts = note.components(separatedBy: " · ")
        if parts.count > 1 {
            let name = parts[0].components(separatedBy: ",")[0].trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? fallback : (name, parts[0], parts.dropFirst().joined(separator: " · "))
        }
        let name = RecipeImport.line(note).name
        return (name.isEmpty ? i.name : name, name.isEmpty ? i.name : name, note)
    }

    static func weight(_ g: Double) -> String {
        g >= 1000 ? (g / 1000).formatted(.number.precision(.fractionLength(0...1))) + " kg" : "\(max(1, Int(g.rounded()))) g"
    }

    /// What's left to buy, one per line, for Reminders, Notes or a message.
    static func text(_ lines: [GroceryLine]) -> String {
        lines.filter { !$0.done }.map { $0.grams > 0 ? "\($0.name), \(weight($0.grams))" : $0.name }.joined(separator: "\n")
    }
}

/// "120 g", "1 large" or "2 × 1 large".
nonisolated func amountText(_ qty: Double, _ unit: String) -> String {
    let q = qty.formatted(.number.precision(.fractionLength(0...2)))
    if unit == "g" { return "\(q) g" }
    if qty == 1 { return unit.first?.isNumber == true ? unit : "1 \(unit)" }
    return "\(q) × \(unit)"
}

nonisolated enum Meal: String, Codable, CaseIterable, Hashable, Sendable {
    case breakfast, lunch, dinner, snack
    var title: String { rawValue.capitalized }

    /// The meal for a time of day.
    static func at(_ date: Date, _ cal: Calendar = Day.calendar) -> Meal {
        let m = cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
        switch m {
        case 240..<630: return .breakfast    // 4:00 to 10:30
        case 630..<870: return .lunch        // to 14:30
        case 1020..<1260: return .dinner     // 17:00 to 21:00
        default: return .snack
        }
    }

    /// When the meal or the day next changes, until the end of tomorrow.
    static func changes(after now: Date, _ cal: Calendar = Day.calendar) -> [Date] {
        [0, 1, 2].flatMap { day in
            [(0, 0), (4, 0), (10, 30), (14, 30), (17, 0), (21, 0)].compactMap { h, m in
                cal.date(bySettingHour: h, minute: m, second: 0, of: cal.date(byAdding: .day, value: day, to: now)!)
            }
        }
        .filter { $0 > now && $0 <= cal.startOfDay(for: cal.date(byAdding: .day, value: 2, to: now)!) }
    }
}

/// Days as yyyy-MM-dd in the phone's time zone, in the Gregorian calendar whatever calendar the phone shows.
nonisolated enum Day {
    static var calendar: Calendar { Calendar(identifier: .gregorian) }
    static func string(_ d: Date, _ cal: Calendar = Day.calendar) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func date(_ s: String, _ cal: Calendar = Day.calendar) -> Date {
        let p = s.split(separator: "-").compactMap { Int($0) }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))!
    }
    /// Whether text from outside the app is a real day, so `date` can read it.
    static func isValid(_ s: String) -> Bool {
        s.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil && string(date(s)) == s
    }
    static func add(_ days: Int, to s: String, _ cal: Calendar = Day.calendar) -> String {
        string(cal.date(byAdding: .day, value: days, to: date(s, cal))!, cal)
    }
}

/// A grocery barcode as stored: digits only, UPC-A (12) padded to EAN-13. nil if it isn't 8, 12 or 13 digits.
nonisolated func normalizeBarcode(_ raw: String) -> String? {
    let d = raw.filter(\.isNumber)
    switch d.count {
    case 8, 13: return d
    case 12: return "0" + d
    default: return nil
    }
}

nonisolated func number(_ v: Double, _ unit: String) -> String {
    v.formatted(.number.precision(.fractionLength(0...(unit == "g" || v < 10 ? 1 : 0))))
}

nonisolated func format(_ v: Double, _ unit: String) -> String { number(v, unit) + " " + unit }

nonisolated func percent(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0))) }

nonisolated func round3(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }

nonisolated enum OpenFoodFacts {
    /// Their nutrient name, ours, and the factor from their grams to our unit.
    static let nutrients: [(String, String, Double)] = [
        ("energy-kcal", "kcal", 1), ("proteins", "protein", 1), ("carbohydrates", "carbs", 1), ("fiber", "fibre", 1),
        ("sugars", "sugars", 1), ("fat", "fat", 1), ("saturated-fat", "satFat", 1), ("trans-fat", "transFat", 1),
        ("cholesterol", "cholesterol", 1e3), ("sodium", "sodium", 1e3), ("potassium", "potassium", 1e3),
        ("calcium", "calcium", 1e3), ("iron", "iron", 1e3), ("magnesium", "magnesium", 1e3), ("zinc", "zinc", 1e3),
        ("selenium", "selenium", 1e6), ("vitamin-a", "vitA", 1e6), ("vitamin-c", "vitC", 1e3), ("vitamin-d", "vitD", 1e6),
        ("vitamin-e", "vitE", 1e3), ("vitamin-k", "vitK", 1e6), ("vitamin-b1", "thiamin", 1e3), ("vitamin-b2", "riboflavin", 1e3),
        ("vitamin-pp", "niacin", 1e3), ("vitamin-b6", "b6", 1e3), ("vitamin-b9", "folate", 1e6), ("vitamin-b12", "b12", 1e6),
    ]

    /// The product in an API v2 reply, or nil when Open Food Facts doesn't know the barcode.
    /// A product without calories still comes back (name and brand only), so the label form can start from it.
    static func parse(_ data: Data, code: String) -> Food? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (root["status"] as? Int) == 1, let p = root["product"] as? [String: Any] else { return nil }
        return product(p, code: code)
    }

    /// The products with calories in a reply from search.openfoodfacts.org, best match first, each once.
    static func parseSearch(_ data: Data) -> [Food] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hits = root["hits"] as? [[String: Any]] else { return [] }
        var seen: Set<String> = []
        return hits.compactMap { p in (p["code"] as? String).map { product(p, code: $0) } }
            .filter { $0.per100["kcal"] != nil && seen.insert($0.ref).inserted }
    }

    private static func product(_ p: [String: Any], code: String) -> Food {
        let n = p["nutriments"] as? [String: Any] ?? [:]
        var per100: [String: Double] = [:]
        for (theirs, ours, factor) in nutrients {
            if let v = number(n[theirs + "_100g"]) { per100[ours] = round3(v * factor) }
        }
        if per100["kcal"] == nil, let kj = number(n["energy_100g"]) { per100["kcal"] = round3(kj / 4.184) }   // some list only kJ
        var measures: [Measure] = []
        if let g = number(p["serving_quantity"]), g > 0 {
            measures.append(Measure(name: (p["serving_size"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "1 serving", grams: g))
        }
        let name = (p["product_name"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        // "Ferrero, Nutella" from the product API; ["xx:Ferrero"] from search.
        let first = (p["brands"] as? String)?.split(separator: ",").first.map(String.init) ?? (p["brands"] as? [String])?.first
        let brand = first.map { $0.replacing(#/^[a-z]{2}:/#, with: "").trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
        return Food(ref: "food:" + code, name: name.isEmpty ? "Product \(code)" : name, brand: brand,
                    per100: per100, measures: measures, source: "off")
    }

    private static func number(_ v: Any?) -> Double? {
        switch v {
        case let d as Double: return d
        case let i as Int: return Double(i)
        case let s as String: return Double(s)
        default: return nil
        }
    }
}

/// One food in search: a reference, what to show, and the text to match.
nonisolated struct SearchItem: Hashable, Sendable {
    var ref: String
    var name: String
    var brand: String?
    var own: Bool                      // scanned or entered by you, rather than from the nutrient file
    var key: String

    init(ref: String, name: String, brand: String?, own: Bool) {
        self.ref = ref; self.name = name; self.brand = brand; self.own = own
        key = fold(name + " " + (brand ?? ""))
    }
}

nonisolated func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

/// Every word must appear. Your own foods first, then names whose first word is the first word asked, then shorter names.
nonisolated func search(_ query: String, in items: [SearchItem], limit: Int = 60) -> [SearchItem] {
    let found = match(query, in: items, limit: limit)
    guard found.isEmpty else { return found }
    let canadian = americanWords.reduce(fold(query)) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
    return canadian == fold(query) ? [] : match(canadian, in: items, limit: limit)
}

/// What Americans type and the Canadian Nutrient File's words for it, tried when nothing matches as typed.
nonisolated private let americanWords = ["bell pepper": "pepper sweet", "heavy cream": "cream whipping", "fiber": "fibre",
                                         "flavor": "flavour", "american cheese": "cheese processed", "jello": "gelatin dessert"]

nonisolated private func match(_ query: String, in items: [SearchItem], limit: Int) -> [SearchItem] {
    // ponytail: plural "s" dropped from words over 3 letters ("eggs" finds "Egg"); real stemming if that falls short.
    let words = fold(query).split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        .map { $0.count > 3 && $0.hasSuffix("s") ? String($0.dropLast()) : String($0) }
    guard let first = words.first else { return [] }
    func score(_ i: SearchItem) -> (Int, Int, Int) {
        let firstWord = i.key.prefix { $0.isLetter || $0.isNumber }
        return (i.own ? 0 : 1, firstWord == first || firstWord == first + "s" ? 0 : i.key.hasPrefix(first) ? 1 : 2, i.name.count)
    }
    return items.filter { i in words.allSatisfy { i.key.contains($0) } }
        .map { (score($0), $0) }.sorted { $0.0 < $1.0 }   // scored once each, not on every comparison
        .prefix(limit).map(\.1)
}

/// The latest entry of each food, newest first.
nonisolated func recentFoods(_ entries: [Entry], limit: Int = 25) -> [Entry] {
    var seen: Set<String> = []
    return entries.sorted { $0.createdAt > $1.createdAt }.filter { seen.insert($0.foodKey).inserted }.prefix(limit).map { $0 }
}

/// The latest entry of each food, most often logged first.
nonisolated func frequentFoods(_ entries: [Entry], limit: Int = 25) -> [Entry] {
    let counts = Dictionary(entries.map { ($0.foodKey, 1) }, uniquingKeysWith: +)
    return recentFoods(entries, limit: .max)
        .enumerated().sorted { (counts[$0.element.foodKey]!, -$0.offset) > (counts[$1.element.foodKey]!, -$1.offset) }
        .prefix(limit).map(\.element)
}

// MARK: Targets and totals

nonisolated enum Nutrients {
    /// Every tracked nutrient, in the order of cnf.json.
    static let all = ["kcal", "protein", "carbs", "fibre", "sugars", "fat", "satFat", "transFat", "cholesterol",
                      "sodium", "potassium", "calcium", "iron", "magnesium", "zinc", "selenium",
                      "vitA", "vitC", "vitD", "vitE", "vitK", "thiamin", "riboflavin", "niacin", "b6", "folate", "b12"]
    static let macros = Array(all[0..<9])
    static let minerals = Array(all[9..<16])
    static let vitamins = Array(all[16...])
    /// Minerals and vitamins: a day's micro data completeness is the average over these.
    static let micros = minerals + vitamins
    /// On Today at a glance.
    static let glance = ["kcal", "protein", "carbs", "fat", "satFat", "fibre", "sodium"]
}

nonisolated struct Target: Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable { case goal, min, max }
    enum Status: Sendable { case under, on, over }

    var kind: Kind
    var value: Double

    /// Where an amount lands. A goal counts as on target within 10% either way.
    func status(_ v: Double) -> Status {
        switch kind {
        case .min: return v >= value ? .on : .under
        case .max: return v <= value ? .on : .over
        case .goal: return v < value * 0.9 ? .under : v > value * 1.1 ? .over : .on
        }
    }

    func short(_ unit: String) -> String {
        switch kind {
        case .goal: format(value, unit)
        case .min: "≥ " + format(value, unit)
        case .max: "≤ " + format(value, unit)
        }
    }

    static func goal(_ v: Double) -> Target { Target(kind: .goal, value: v) }
    static func min(_ v: Double) -> Target { Target(kind: .min, value: v) }
    static func max(_ v: Double) -> Target { Target(kind: .max, value: v) }

    /// Recommended daily intakes (Dietary Reference Intakes, adults 31 to 50): fibre, minerals and vitamins.
    static let women = intakes(fibre: 25, potassium: 2600, iron: 18, magnesium: 320, zinc: 8, vitA: 700, vitC: 75, vitK: 90,
                               thiamin: 1.1, riboflavin: 1.1, niacin: 14)
    static let men = intakes(fibre: 38, potassium: 3400, iron: 8, magnesium: 420, zinc: 11, vitA: 900, vitC: 90, vitK: 120,
                             thiamin: 1.2, riboflavin: 1.3, niacin: 16)

    private static func intakes(fibre: Double, potassium: Double, iron: Double, magnesium: Double, zinc: Double, vitA: Double,
                                vitC: Double, vitK: Double, thiamin: Double, riboflavin: Double, niacin: Double) -> [String: Target] {
        ["fibre": fibre, "potassium": potassium, "calcium": 1000, "iron": iron, "magnesium": magnesium, "zinc": zinc, "selenium": 55,
         "vitA": vitA, "vitC": vitC, "vitD": 15, "vitE": 15, "vitK": vitK, "thiamin": thiamin, "riboflavin": riboflavin,
         "niacin": niacin, "b6": 1.3, "folate": 400, "b12": 2.4].mapValues(Target.min)
    }

    /// Starting targets for anyone: a 2,000 kcal day with the daily values food labels use, and for vitamins and
    /// minerals the higher of the women's and men's intakes.
    static let defaults: [String: Target] = women.merging(men) { $0.value > $1.value ? $0 : $1 }.merging([
        "kcal": .goal(2000), "protein": .min(50), "carbs": .goal(275), "fat": .goal(75), "fibre": .min(28), "sugars": .max(100),
        "satFat": .max(20), "transFat": .max(2), "cholesterol": .max(300), "sodium": .max(2300),
    ]) { $1 }
}

/// Totals for a group of entries, such as a day.
nonisolated struct Totals: Sendable {
    /// The sum of what the foods list. A food that doesn't list a nutrient adds nothing to it;
    /// a nutrient no food lists is missing (unknown), not 0.
    var amounts: [String: Double] = [:]
    /// The share of the calories that come from foods listing each nutrient, 0 to 1. Empty when there are no calories.
    var known: [String: Double] = [:]
    var kcal: Double

    init(_ entries: [some Portion]) {
        kcal = entries.reduce(0) { $0 + ($1.amount("kcal") ?? 0) }
        for key in Nutrients.all {
            var sum = 0.0, cal = 0.0, listed = false
            for e in entries {
                guard let v = e.amount(key) else { continue }
                sum += v; cal += e.amount("kcal") ?? 0; listed = true
            }
            if listed { amounts[key] = sum }
            if kcal > 0 { known[key] = cal / kcal }
        }
    }

    /// How complete the vitamin and mineral data is: the average of their `known`. nil with no calories.
    var microsKnown: Double? {
        kcal > 0 ? Nutrients.micros.reduce(0) { $0 + (known[$1] ?? 0) } / Double(Nutrients.micros.count) : nil
    }
}

// MARK: Ranges of days

/// A range of days, totalled by day. Days with nothing logged are gaps: left out of averages and counts.
nonisolated struct Summary: Sendable {
    let days: [String]                 // every day in the range, oldest first
    let totals: [String: Totals]       // by day, logged days only
    let all: Totals                    // the whole range: its `known` is how complete the range's data is
    let entries: [Entry]

    init(_ entries: [Entry], from: String, to: String, _ cal: Calendar = Day.calendar) {
        var days: [String] = [], d = from
        while d <= to { days.append(d); d = Day.add(1, to: d, cal) }
        self.days = days
        self.entries = entries.filter { $0.date >= from && $0.date <= to }
        totals = Dictionary(grouping: self.entries, by: \.date).mapValues { Totals($0) }
        all = Totals(self.entries)
    }

    /// A logged day on average, over the days whose foods list the nutrient. nil when none do.
    func average(_ key: String) -> Double? {
        let v = totals.values.compactMap { $0.amounts[key] }
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }

    /// Each logged day's amount minus `target` (plus that day's `extra`, such as calories burned), added up:
    /// above 0 is how far over it the range went in all.
    func balance(_ key: String, _ target: Double, plus extra: [String: Double] = [:]) -> Double {
        totals.compactMap { day, t in t.amounts[key].map { $0 - target - extra[day, default: 0] } }.reduce(0, +)
    }

    /// How many logged days landed under, on and over a target.
    func count(_ key: String, _ t: Target) -> [Target.Status: Int] {
        totals.values.compactMap { $0.amounts[key].map(t.status) }.reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }

    /// The foods that supplied most of a nutrient over the range, largest first.
    func sources(_ key: String, limit: Int = 10) -> [(ref: String, name: String, amount: Double)] {
        var sum: [String: Double] = [:], name: [String: String] = [:]
        for e in entries {
            guard let v = e.amount(key), v > 0 else { continue }
            sum[e.foodKey, default: 0] += v; name[e.foodKey] = e.name
        }
        return sum.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(limit).map { ($0.key, name[$0.key]!, $0.value) }
    }
}

/// Logged items as CSV, one row each, in day and meal order. A nutrient the food doesn't list is left empty, not 0.
nonisolated func csv(_ entries: [Entry], columns: [String] = Nutrients.all) -> String {
    func field(_ s: String) -> String {
        s.contains { ",\"\n\r".contains($0) } ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
    func number(_ v: Double) -> String { String(round3(v)) }
    func order(_ e: Entry) -> (String, Int, Date) { (e.date, Meal.allCases.firstIndex(of: e.meal)!, e.createdAt) }
    let head = ["date", "meal", "food", "brand", "amount", "unit", "grams"] + columns
    let rows = entries.sorted { order($0) < order($1) }.map { e in
        [e.date, e.meal.rawValue, e.name, e.brand ?? "", number(e.qty), e.unit, number(e.grams)].map(field)
            + Nutrients.all.map { e.amount($0).map(number) ?? "" }
    }
    return ([head.map(field)] + rows).map { $0.joined(separator: ",") + "\n" }.joined()
}

// MARK: Recipe import

/// A recipe read from a web page or pasted text, before its ingredients are matched to foods.
nonisolated struct RecipeText: Hashable, Sendable {
    var name = ""
    var servings: Double?
    var lines: [String] = []
}

/// One ingredient line taken apart: "1 cup (120 g) flour, sifted" is 120 g of "flour".
nonisolated struct IngredientLine: Hashable, Sendable {
    var text: String                   // as written
    var qty: Double?                   // the number at the start: a count, as in "2 eggs"
    var grams: Double?                 // when the line gives a weight
    var ml: Double?                    // when it gives a volume
    var name: String                   // the food, as in "all-purpose flour"
}

nonisolated enum RecipeImport {
    /// The schema.org Recipe that recipe sites put in their pages for search engines. nil when there isn't one.
    static func page(_ html: String) -> RecipeText? {
        for chunk in html.components(separatedBy: "application/ld+json").dropFirst() {
            guard let open = chunk.firstIndex(of: ">"), let close = chunk.range(of: "</script>"), open < close.lowerBound else { continue }
            // Some sites leave line breaks inside strings, which JSON doesn't allow.
            let json = chunk[chunk.index(after: open)..<close.lowerBound].components(separatedBy: .controlCharacters).joined(separator: " ")
            guard let v = try? JSONSerialization.jsonObject(with: Data(json.utf8)), let r = recipe(in: v) else { continue }
            let lines = ((r["recipeIngredient"] ?? r["ingredients"]) as? [Any] ?? []).compactMap { ($0 as? String).map(clean) }
            return RecipeText(name: clean(r["name"] as? String ?? ""), servings: servings(r["recipeYield"]), lines: lines.filter { !$0.isEmpty })
        }
        return nil
    }

    /// The link in what was pasted, on its own or shared with a title ("Best chili https://…"), always as https:
    /// iOS doesn't load plain http. nil for more than one line, or a line with no link.
    static func link(_ s: String) -> URL? {
        guard !s.contains(where: \.isNewline), let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue),
              let url = d.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))?.url,
              ["http", "https"].contains(url.scheme?.lowercased()), var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        c.scheme = "https"
        return c.url
    }

    /// Pasted text: an ingredient a line. Bullets go; so do headings like "Ingredients" or "For the sauce:".
    // ponytail: any other line counts as an ingredient; paste the ingredient list, not the whole recipe.
    static func text(_ s: String) -> RecipeText {
        RecipeText(lines: s.split(whereSeparator: \.isNewline)
            .map { clean(String($0)).trimmingCharacters(in: CharacterSet(charactersIn: "•·-–*▢□☐ ")) }
            .filter { !$0.isEmpty && !$0.hasSuffix(":") && fold($0) != "ingredients" })
    }

    static func line(_ text: String) -> IngredientLine {
        var s = text
        for (f, v) in fractions { s = s.replacingOccurrences(of: f, with: " " + v) }
        s = fold(s).replacingOccurrences(of: "⁄", with: "/")
        // Notes in parentheses come out, but an amount in one is kept: "1 can (398 ml)", "1 cup (120 g)".
        var notes: [String] = []
        while let o = s.firstIndex(of: "("), let c = s[o...].firstIndex(of: ")") {
            notes.append(String(s[s.index(after: o)..<c]))
            s.removeSubrange(o...c)
        }
        let t = tokens(s)
        var i = 0, qty: Double?, grams: Double?, ml: Double?
        if i < t.count, let n = number(t[i]) {
            qty = n; i += 1
            if i < t.count, t[i].contains("/"), let f = number(t[i]) { qty = n + f; i += 1 }   // 1 1/2
        } else if i < t.count, t[i] == "a" || t[i] == "an" {
            qty = 1; i += 1
        }
        if i < t.count, ["heaped", "heaping", "level", "scant", "generous", "rounded"].contains(t[i]) { i += 1 }
        if i < t.count, let u = unit(t[i]) {
            switch u { case .g(let f): grams = (qty ?? 1) * f; case .ml(let f): ml = (qty ?? 1) * f }
            i += 1
        }
        switch notes.lazy.compactMap(amount).first {
        case .g(let g)?: grams = g * (grams == nil && ml == nil ? qty ?? 1 : 1); ml = nil   // a weight beats a cup
        case .ml(let v)? where grams == nil && ml == nil: ml = v * (qty ?? 1)
        default: break
        }
        var name = t[i...].joined(separator: " ")
        if name.hasPrefix("of ") { name.removeFirst(3) }
        for end in [";", " for ", " to taste", " to serve"] { if let r = name.range(of: end) { name = String(name[..<r.lowerBound]) } }
        // What follows a comma is a note ("flour, sifted"), unless only descriptions came before it ("boneless, skinless thighs").
        let pieces = name.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        name = pieces.first { words($0).contains { !stop.contains($0) } } ?? pieces.first ?? ""
        return IngredientLine(text: text, qty: qty, grams: grams, ml: ml, name: name)
    }

    /// The nutrient-file food for an ingredient name, as "cnf:<code>". Common ingredients come from `aliases`;
    /// anything else is the top search result for its words.
    // ponytail: the search fallback is a guess, which is why each imported line is shown for checking.
    static func match(_ name: String, in items: [SearchItem]) -> String? {
        // "Tamari or soy sauce": the first choice a common ingredient fits, else a search on each in turn.
        // Words the nutrient file never uses (brands like "Mutti") are left out.
        let choices = name.components(separatedBy: " or ").map { n in
            let all = words(n), named = all.filter { !stop.contains($0) }
            return (all: all, named: named.count, core: named.filter { w in aliasVocab.contains(w) || items.contains { $0.key.contains(w) } })
        }.filter { !$0.core.isEmpty }
        // An alias fits when it has every word that matters and no word the line lacks: "unsalted butter" fits
        // "2 tbsp unsalted butter, softened", "butter" fits it too, and the longer one wins. Neither fits "peanut butter".
        for c in choices {
            let (allSet, coreSet) = (Set(c.all), Set(c.core))
            if let best = aliasWords.filter({ coreSet.isSubset(of: $0.words) && $0.words.isSubset(of: allSet) })
                .max(by: { ($0.words.count, -$0.id) < ($1.words.count, -$1.id) }) { return "cnf:\(best.id)" }
        }
        // A search drops leading words one at a time, but never down to one word of several:
        // "sauce" alone, from "tzatziki sauce", finds something unrelated.
        for c in choices {
            let fewest = c.named == 1 ? 1 : 2
            guard c.core.count >= fewest else { continue }
            for q in [c.all] + (fewest...c.core.count).reversed().map({ Array(c.core.suffix($0)) }) {
                if let hit = search(q.joined(separator: " "), in: items, limit: 1).first { return hit.ref }
            }
        }
        return nil
    }

    /// How much of the food the line means, as an amount in one of the food's units (grams or a measure). nil when
    /// the line says too little (no amount) or the food can't convert it (a cup of something with no volume measure).
    static func amount(_ l: IngredientLine, _ food: Food) -> (qty: Double, unit: String, unitGrams: Double)? {
        let lw = words(l.text)
        if let g = l.grams { return (r1(g), "g", 1) }
        if let ml = l.ml {
            // Grams per ml from the food's volume measures, preferring one that says what the line says ("packed", "shredded").
            let per = food.measures.compactMap { m -> (g: Double, extra: [String])? in
                guard let p = parts(m), p.words.first == "ml" else { return nil }
                return (m.grams / p.n, Array(p.words.dropFirst()))
            }.max { score($0.extra) < score($1.extra) }
            func score(_ extra: [String]) -> (Int, Int) { (extra.filter(lw.contains).count, -extra.count) }
            return per.map { (r1(ml * $0.g), "g", 1) }
        }
        guard let n = l.qty else { return nil }
        // A count: the food's "1 clove", "1 large egg" or "1 medium". Words the food's own name has don't count,
        // so "1 cherry tomato" doesn't fit "4 tomatoes". Size words are fine extras; a measure with another word
        // ("1 leaf") needs the line to say it, and a line that says "can" or "sprig" needs a measure that does.
        let own = Set(words(food.name)), line = Set(lw).subtracting(own), needs = line.intersection(containers)
        // Only measures of one ("1/2 fillet" of salmon is half a side of the fish, not half a portion).
        let best = food.measures.compactMap { m -> (m: Measure, score: (Int, Int, Int, Int))? in
            guard let p = parts(m), p.n == 1, let w = p.words.first, !["ml", "g", "l"].contains(w), !p.words.contains("serving") else { return nil }
            let mw = Set(p.words).subtracting(own), extra = mw.subtracting(line)
            let matched = mw.intersection(line).count, odd = extra.subtracting(sizes).count
            guard needs.isSubset(of: mw), matched > 0 || odd == 0 else { return nil }
            return (m, (-odd, matched, mw.contains("medium") ? 1 : 0, -extra.count))
        }.max { $0.score < $1.score }
        return best.map { (n, $0.m.name, $0.m.grams) }
    }

    // MARK: Pieces

    static func clean(_ s: String) -> String {
        entities(s.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression))
            .replacingOccurrences(of: "((", with: "(").replacingOccurrences(of: "))", with: ")")  // WP Recipe Maker doubles them
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Words for matching: folded, letters only, plurals made singular.
    static func words(_ s: String) -> [String] {
        fold(s).split(whereSeparator: { !$0.isLetter }).map { w in
            let w = String(w)
            if w.count > 4 && w.hasSuffix("ies") { return w.dropLast(3) + "y" }
            if w.hasSuffix("oes") { return String(w.dropLast(2)) }
            return w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") ? String(w.dropLast()) : w
        }
    }

    private enum Unit { case g(Double), ml(Double) }

    // ponytail: a cup is 240 ml, between the US (237) and metric (250) cups; a stick is of butter.
    private static let weights: [String: Double] = ["g": 1, "gram": 1, "gr": 1, "kg": 1000, "kgs": 1000, "kilogram": 1000,
        "oz": 28.35, "ounce": 28.35, "lb": 453.6, "lbs": 453.6, "pound": 453.6, "stick": 113.4]
    private static let volumes: [String: Double] = ["ml": 1, "milliliter": 1, "millilitre": 1, "l": 1000, "liter": 1000,
        "litre": 1000, "cup": 240, "c": 240, "tbsp": 15, "tbs": 15, "tbl": 15, "tablespoon": 15, "tsp": 5, "teaspoon": 5,
        "pinch": 0.3, "pinches": 0.3, "dash": 0.6, "dashes": 0.6]
    private static let fractions = ["½": "1/2", "⅓": "1/3", "⅔": "2/3", "¼": "1/4", "¾": "3/4", "⅕": "1/5", "⅙": "1/6",
                                    "⅛": "1/8", "⅜": "3/8", "⅝": "5/8", "⅞": "7/8"]
    private static let sizes: Set<String> = ["small", "medium", "large", "extra", "whole", "fruit"]
    private static let containers: Set<String> = ["can", "tin", "jar", "package", "packet", "bag", "box", "container",
        "bunch", "head", "handful", "sprig", "piece", "block", "slice", "strip", "fillet", "cube", "leaf", "stalk", "clove",
        "wedge", "ring"]

    private static func unit(_ token: String) -> Unit? {
        let t = token.trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
        let s = words(t).first ?? t
        if let f = weights[t] ?? weights[s] { return .g(f) }
        if let f = volumes[t] ?? volumes[s] { return .ml(f) }
        return nil
    }

    /// The first amount in a note: "398 ml" or "about 2 cups".
    private static func amount(_ note: String) -> Unit? {
        let t = tokens(note)
        for j in t.indices.dropLast() {
            guard let n = number(t[j]), let u = unit(t[j + 1]) else { continue }
            switch u { case .g(let f): return .g(n * f); case .ml(let f): return .ml(n * f) }
        }
        return nil
    }

    /// Splits on spaces, after "2-3" becomes "2" and "500g" or "14-ounce" become two tokens.
    private static func tokens(_ s: String) -> [String] {
        s.replacingOccurrences(of: #"(\d)\s*(-|–|to)\s*[\d./]+"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(\d)-?(?=[a-z])"#, with: "$1 ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func number(_ t: String) -> Double? {
        if let d = Double(t), d.isFinite { return d }
        let p = t.split(separator: "/")
        guard p.count == 2, let a = Double(p[0]), let b = Double(p[1]), b > 0 else { return nil }
        return a / b
    }

    /// A measure's name taken apart: "250 ml chopped" is 250 and ["ml", "chopped"]. nil when it doesn't start with a number.
    private static func parts(_ m: Measure) -> (n: Double, words: [String])? {
        var name = fold(m.name)
        while let o = name.firstIndex(of: "("), let c = name[o...].firstIndex(of: ")") { name.removeSubrange(o...c) }
        let t = tokens(name)
        guard let first = t.first, let n = number(first), n > 0 else { return nil }
        return (n, words(t.dropFirst().joined(separator: " ")))
    }

    private static func r1(_ v: Double) -> Double { (v * 10).rounded() / 10 }

    private static func recipe(in v: Any) -> [String: Any]? {
        if let d = v as? [String: Any] {
            let type = d["@type"]
            if type as? String == "Recipe" || (type as? [Any])?.contains(where: { $0 as? String == "Recipe" }) == true { return d }
            return d.values.lazy.compactMap(recipe).first
        }
        return (v as? [Any])?.lazy.compactMap(recipe).first
    }

    /// "4", 4, "4 servings", "Serves 4-6" or ["4", "4 servings"]: the first number.
    private static func servings(_ v: Any?) -> Double? {
        switch v {
        case let n as Double: return n > 0 ? n : nil
        case let s as String: return s.split(whereSeparator: { !$0.isNumber }).first.flatMap { Double($0) }.flatMap { $0 > 0 ? $0 : nil }
        case let a as [Any]: return a.lazy.compactMap(servings).first
        default: return nil
        }
    }

    private static func entities(_ s: String) -> String {
        var out = "", rest = Substring(s)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            rest = rest[rest.index(after: amp)...]
            if let semi = rest.prefix(8).firstIndex(of: ";"), let c = entity(rest[..<semi]) {
                out.append(c)
                rest = rest[rest.index(after: semi)...]
            } else {
                out.append("&")
            }
        }
        return out + rest
    }

    private static func entity(_ n: Substring) -> Character? {
        let named: [Substring: Character] = ["amp": "&", "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": " ",
            "frac12": "½", "frac14": "¼", "frac34": "¾", "deg": "°", "ndash": "–", "rsquo": "’", "lsquo": "‘", "eacute": "é"]
        if let c = named[n] { return c }
        guard n.hasPrefix("#") else { return nil }
        let d = n.dropFirst()
        let code = d.hasPrefix("x") || d.hasPrefix("X") ? UInt32(d.dropFirst(), radix: 16) : UInt32(d)
        return code.flatMap(Unicode.Scalar.init).map(Character.init)
    }

    /// Words that describe an ingredient rather than name it.
    private static let stop: Set<String> = ["of", "and", "or", "a", "an", "the", "fresh", "freshly", "large", "medium", "small",
        "extra", "virgin", "chopped", "diced", "minced", "sliced", "grated", "shredded", "crushed", "finely", "roughly",
        "coarsely", "thinly", "cut", "into", "inch", "piece", "peeled", "seeded", "cored", "trimmed", "packed", "firmly",
        "lightly", "softened", "melted", "room", "temperature", "cold", "warm", "divided", "plus", "more", "optional", "about",
        "can", "canned", "jar", "package", "bag", "box", "container", "boneless", "skinless", "uncooked", "raw", "ground",
        "kosher", "sea", "salted", "pure", "organic", "ripe", "clove", "sprig", "bunch", "stalk", "head", "handful", "pinch",
        "dash", "to", "taste", "for", "serving", "garnish", "beaten", "whisked", "sifted", "drained", "rinsed", "halved",
        "quartered", "cubed", "mashed", "juiced", "zested", "cooked", "frozen", "thawed", "dried", "dry", "slice", "strip",
        "fillet", "block", "floret", "wedge", "ring", "cube", "plain", "boiled", "store", "bought", "homemade", "prepared",
        "elbow", "long", "short", "grain", "sharp", "mild", "old", "aged", "heaped", "heaping", "level", "serve", "tin"]

    /// Common recipe ingredients and the nutrient-file food each one means.
    static let aliases: [String: Int] = [
        // Baking
        "flour": 4501, "all purpose flour": 4501, "plain flour": 4501, "white flour": 4501, "whole wheat flour": 4500,
        "cake flour": 4446, "sugar": 4318, "white sugar": 4318, "granulated sugar": 4318, "caster sugar": 4318,
        "brown sugar": 4317, "light brown sugar": 4317, "dark brown sugar": 4317, "powdered sugar": 4319, "icing sugar": 4319,
        "confectioner sugar": 4319, "baking powder": 4003, "baking soda": 4005, "vanilla": 216, "vanilla extract": 216,
        "cornstarch": 4419, "corn starch": 4419, "cocoa": 4223, "cocoa powder": 4223, "chocolate chip": 4148,
        "semisweet chocolate chip": 4148, "yeast": 4008, "active dry yeast": 4008, "honey": 4294, "maple syrup": 4326,
        "oat": 4421, "rolled oat": 4421,
        // Dairy and eggs
        "egg": 125, "butter": 118, "unsalted butter": 92, "milk": 61, "whole milk": 113, "skim milk": 114, "buttermilk": 124,
        "cream": 136, "heavy cream": 138, "whipping cream": 138, "heavy whipping cream": 138, "half and half": 150,
        "sour cream": 152, "cream cheese": 28, "yogurt": 6961, "plain yogurt": 6961, "greek yogurt": 7469,
        "cheddar": 7737, "cheddar cheese": 7737, "mozzarella": 111, "mozzarella cheese": 111, "parmesan": 40,
        "parmesan cheese": 40, "feta": 108, "feta cheese": 108,
        // Oils, sauces, liquids
        "oil": 451, "olive oil": 422, "vegetable oil": 451, "canola oil": 451, "sesame oil": 424, "coconut oil": 420,
        "salt": 214, "salt and pepper": 214, "pepper": 198, "black pepper": 198, "soy sauce": 3403,
        "worcestershire sauce": 1133, "ketchup": 2494, "mayonnaise": 531, "mustard": 4970, "yellow mustard": 4970,
        "dijon mustard": 4970, "vinegar": 14, "white vinegar": 14, "cider vinegar": 13, "apple cider vinegar": 13,
        "red wine vinegar": 6195, "balsamic vinegar": 6196, "lemon juice": 1589, "lime juice": 1594, "sriracha": 7593,
        "salsa": 1025, "tahini": 2593, "peanut butter": 6289, "coconut milk": 2565, "water": 2933,
        "chicken broth": 6541, "chicken stock": 6541, "beef broth": 927, "beef stock": 927, "vegetable broth": 7374,
        "vegetable stock": 7374,
        // Spices and herbs
        "garlic powder": 188, "onion powder": 194, "chili powder": 177, "paprika": 196, "smoked paprika": 196, "cumin": 182,
        "cinnamon": 178, "nutmeg": 193, "oregano": 195, "basil": 212, "dried basil": 171, "thyme": 210, "fresh thyme": 215,
        "rosemary": 204, "fresh rosemary": 4723, "parsley": 2405, "dried parsley": 197, "cilantro": 2067,
        "fresh coriander": 2067, "coriander": 181, "ginger": 2091, "ground ginger": 189, "bay leaf": 172, "cayenne": 199,
        "cayenne pepper": 199, "red pepper flake": 199, "crushed red pepper": 199, "chili flake": 199,
        // Vegetables and fruit
        "garlic": 2394, "onion": 2401, "yellow onion": 2401, "white onion": 2401, "red onion": 2401, "sweet onion": 5414,
        "green onion": 2144, "scallion": 2144, "shallot": 2326, "tomato": 2460, "cherry tomato": 2460, "diced tomato": 2462,
        "whole tomato": 2462, "canned tomato": 2462, "crushed tomato": 4736, "tomato paste": 6579, "tomato sauce": 2465,
        "potato": 2505, "sweet potato": 2240, "carrot": 2380, "celery": 2386, "bell pepper": 2484, "red bell pepper": 2484,
        "green bell pepper": 2413, "yellow bell pepper": 2344, "jalapeno": 4860, "mushroom": 2399, "spinach": 2213,
        "baby spinach": 2213, "kale": 2395, "broccoli": 2374, "cabbage": 2361, "zucchini": 2225, "cucumber": 2363,
        "romaine": 2116, "lettuce": 2116, "corn": 2388, "pea": 2151, "avocado": 1511, "lemon": 1587, "lemon zest": 1592,
        "lime": 1593, "apple": 1696, "banana": 1704, "raisin": 1745,
        // Meat, fish, grains, beans, nuts
        "chicken": 841, "chicken breast": 841, "chicken thigh": 853, "ground beef": 2690, "lean ground beef": 2683,
        "ground turkey": 815, "ground pork": 6121, "bacon": 1936, "italian sausage": 1152, "salmon": 3182,
        "salmon fillet": 3182, "shrimp": 3211, "tofu": 3418, "firm tofu": 3418, "rice": 4471, "white rice": 4471,
        "long grain white rice": 4471, "brown rice": 4496, "cooked rice": 4523, "quinoa": 4495, "pasta": 4515,
        "spaghetti": 4515, "penne": 4515, "macaroni": 4515, "egg noodle": 4512, "black bean": 3254, "kidney bean": 7081,
        "chickpea": 7060, "garbanzo bean": 7060, "lentil": 3392, "walnut": 2590, "pecan": 2582, "almond": 2534,
        "sesame seed": 2521,
        // British names, and more
        "chilli powder": 177, "hot chilli powder": 177, "hot chili powder": 177, "minced beef": 2690, "lean minced beef": 2683,
        "soured cream": 152, "can tomato": 2462, "tin tomato": 2462, "long grain rice": 4471, "beef stock cube": 968,
        "beef bouillon cube": 968, "bouillon cube": 968, "chicken stock cube": 973, "chicken bouillon cube": 973,
        "mustard powder": 192, "powdered mustard": 192, "dry mustard": 192, "hamburger bun": 3985, "bread crumb": 4069,
    ]
    private static let aliasWords = aliases.map { (words: Set(words($0.key)), id: $0.value) }
    private static let aliasVocab = aliasWords.reduce(into: Set<String>()) { $0.formUnion($1.words) }
}

/// Calories and macros with no food behind them, logged as an entry of exactly those amounts.
nonisolated enum QuickAdd {
    static let ref = "quick"
    static let name = "Quick add"

    /// Calories from the macros: 4 per gram of protein and carbs, 9 per gram of fat. nil with none given.
    static func kcal(_ v: [String: Double]) -> Double? {
        let parts = [("protein", 4.0), ("carbs", 4.0), ("fat", 9.0)].compactMap { k, f in v[k].map { $0 * f } }
        return parts.isEmpty ? nil : parts.reduce(0, +)
    }

    /// One 100 g "serving", so the per-100 g numbers are the amounts themselves. A nutrient not given stays unknown.
    static func entry(id: String, name: String, amounts: [String: Double], meal: Meal, day: String,
                      created: Date, now: Date) -> Entry {
        Entry(id: id, date: day, meal: meal, ref: ref, name: name, brand: nil, qty: 1, unit: "serving", unitGrams: 100,
              per100: amounts, createdAt: created, updatedAt: now)
    }
}

/// What Apple Health gets: each nutrient of each entry, at a time of day set by its meal.
nonisolated enum HealthPlan {
    /// Changes whenever one of the day's entries is added, edited or removed.
    static func fingerprint(_ es: [Entry]) -> String {
        es.map { "\($0.id)@\($0.updatedAt.timeIntervalSince1970)" }.sorted().joined(separator: ",")
    }

    /// Every day from `from` to `to` with its entries, an empty day included (its old samples must go).
    static func days(_ entries: [Entry], from: String, to: String, _ cal: Calendar = Day.calendar) -> [String: [Entry]] {
        var out = Dictionary(grouping: entries.filter { (from...to).contains($0.date) }, by: \.date)
        var d = from
        while d <= to {
            if out[d] == nil { out[d] = [] }
            d = Day.add(1, to: d, cal)
        }
        return out
    }

    static func time(_ meal: Meal, on day: String, _ cal: Calendar = Day.calendar) -> Date {
        let (h, m) = switch meal {
        case .breakfast: (8, 0)
        case .lunch: (12, 30)
        case .snack: (15, 30)
        case .dinner: (18, 30)
        }
        return cal.date(bySettingHour: h, minute: m, second: 0, of: Day.date(day, cal))!
    }

    /// The entry's nutrients in their own units, leaving out what it doesn't list or has none of.
    static func amounts(_ e: Entry) -> [String: Double] {
        e.per100.compactMapValues { $0 > 0 ? $0 * e.grams / 100 : nil }
    }
}

/// Days left in the 7-day trial, a part day counting as one. 0 once it's over.
func trialDaysLeft(from start: Date, now: Date) -> Int {
    max(0, Int((start.addingTimeInterval(7 * 86400).timeIntervalSince(now) / 86400).rounded(.up)))
}

func dayCount(_ n: Int) -> String { n == 1 ? "1 day" : "\(n) days" }
