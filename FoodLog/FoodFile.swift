import Foundation

/// The Canadian Nutrient File, built into the app as cnf.json by scripts/build_cnf.py.
struct FoodFile: Decodable {
    struct Nutrient: Decodable { let key: String, name: String, unit: String }
    struct Row: Decodable {
        let id: Int, name: String
        /// Per 100 g, in the order of `nutrients`. nil means the file doesn't say (unknown, not zero).
        let v: [Double?]
        let measures: [Measure]
        enum CodingKeys: String, CodingKey { case id, name, v, m }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(Int.self, forKey: .id)
            name = try c.decode(String.self, forKey: .name)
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
    }

    let nutrients: [Nutrient]
    let foods: [Row]

    static let shared: FoodFile = {
        let url = Bundle.main.url(forResource: "cnf", withExtension: "json")!
        return try! JSONDecoder().decode(FoodFile.self, from: Data(contentsOf: url))
    }()

    private static let byId = Dictionary(uniqueKeysWithValues: shared.foods.map { ($0.id, $0) })
    static let searchItems = shared.foods.map { SearchItem(ref: "cnf:\($0.id)", name: $0.name, brand: nil, own: false) }

    /// A food from the file by reference ("cnf:<code>").
    static func food(_ ref: String) -> Food? {
        guard ref.hasPrefix("cnf:"), let id = Int(ref.dropFirst(4)), let row = byId[id] else { return nil }
        return shared.food(row)
    }

    func food(_ row: Row) -> Food {
        var per100: [String: Double] = [:]
        for (n, v) in zip(nutrients, row.v) { if let v { per100[n.key] = v } }
        return Food(ref: "cnf:\(row.id)", name: row.name, per100: per100, measures: Food.distinct(row.measures), source: "cnf")
    }

    /// Display name and unit for a nutrient key. The file is Canadian, so "Fibre" is spelled as this phone's region does.
    static func nutrient(_ key: String) -> Nutrient {
        let n = shared.nutrients.first { $0.key == key }!
        return key == "fibre" && Locale.current.region == .unitedStates ? Nutrient(key: key, name: "Fiber", unit: n.unit) : n
    }

    /// The CSV export's nutrient columns.
    static let csvColumns = Nutrients.all.map { let n = nutrient($0); return "\(n.name) (\(n.unit))" }
}
