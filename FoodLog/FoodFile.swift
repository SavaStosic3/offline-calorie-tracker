import Foundation

/// The Canadian Nutrient File, built into the app as cnf.json by scripts/build_cnf.py.
struct FoodFile: Decodable {
    struct Nutrient: Decodable { let key: String, name: String, unit: String }
    /// An everyday food's simple name, more words to find it by, and its place among them (scripts/simple_names.txt).
    struct Simple: Decodable { let n: String, w: String, o: Int }
    struct Row: Decodable {
        let id: Int, name: String
        let simple: Simple?
        /// Per 100 g, in the order of `nutrients`. nil means the file doesn't say (unknown, not zero).
        let v: [Double?]
        let measures: [Measure]
        enum CodingKeys: String, CodingKey { case id, name, v, m, simple = "s" }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(Int.self, forKey: .id)
            name = try c.decode(String.self, forKey: .name)
            simple = try c.decodeIfPresent(Simple.self, forKey: .simple)
            v = try c.decode([Double?].self, forKey: .v)
            // Each measure is ["name", grams].
            var list = try c.nestedUnkeyedContainer(forKey: .m)
            var out: [Measure] = []
            while !list.isAtEnd {
                var pair = try list.nestedUnkeyedContainer()
                out.append(Measure(name: try pair.decode(String.self), grams: try pair.decode(Double.self)))
            }
            measures = out
        }
        /// Found by its simple name, the words that go with it and the nutrient file's own name.
        var searchItem: SearchItem {
            SearchItem(ref: "cnf:\(id)", name: simple?.n ?? name, brand: nil, own: false,
                       also: simple.map { $0.w + " " + name } ?? "", simple: simple?.o)
        }
    }

    let nutrients: [Nutrient]
    let foods: [Row]

    static let shared: FoodFile = {
        let url = Bundle.main.url(forResource: "cnf", withExtension: "json")!
        return try! JSONDecoder().decode(FoodFile.self, from: Data(contentsOf: url))
    }()

    private static let byId = Dictionary(uniqueKeysWithValues: shared.foods.map { ($0.id, $0) })
    static let searchItems = shared.foods.map(\.searchItem)

    private static func row(_ ref: String) -> Row? { ref.hasPrefix("cnf:") ? Int(ref.dropFirst(4)).flatMap { byId[$0] } : nil }

    /// A food from the file by reference ("cnf:<code>").
    static func food(_ ref: String) -> Food? { row(ref).map(shared.food) }

    /// What the nutrient file itself calls a food that has a simple name.
    static func fullName(_ ref: String) -> String? { row(ref).flatMap { $0.simple == nil ? nil : $0.name } }

    func food(_ row: Row) -> Food {
        var per100: [String: Double] = [:]
        for (n, v) in zip(nutrients, row.v) { if let v { per100[n.key] = v } }
        return Food(ref: "cnf:\(row.id)", name: row.simple?.n ?? row.name, per100: per100, measures: Food.distinct(row.measures), source: "cnf")
    }

    /// Display name and unit for a nutrient key. The file is Canadian, so "Fibre" is spelled as this phone's region does.
    static func nutrient(_ key: String) -> Nutrient {
        let n = shared.nutrients.first { $0.key == key }!
        return key == "fibre" && Locale.current.region == .unitedStates ? Nutrient(key: key, name: "Fiber", unit: n.unit) : n
    }

    /// The CSV export's nutrient columns.
    static let csvColumns = Nutrients.all.map { let n = nutrient($0); return "\(n.name) (\(n.unit))" }
}
