import Foundation

/// A food you scanned or entered.
nonisolated struct FoodDoc: Codable, Equatable, Sendable {
    var name: String
    var brand: String?
    var per100: [String: Double]
    var measures: [Measure]
    var source: String
}

/// Everything you've logged and saved. An export is this as JSON.
nonisolated struct LogData: Codable, Equatable, Sendable {
    var version = 1
    var foods: [String: FoodDoc] = [:]        // by barcode or id
    var recipes: [String: Recipe] = [:]
    var entries: [Entry] = []                 // oldest first
    var targets: [String: Target] = [:]       // only the ones you changed; the rest are `Target.defaults`
    var groceries = Groceries()
    var plan: Plan?                           // the weight goal; nil until one is set up

    /// The weight goal while it sets the targets.
    var activePlan: Plan? { plan?.on == true ? plan : nil }

    struct Unreadable: LocalizedError {
        let errorDescription: String?
    }

    /// Reads an export. It comes from outside the app, so its days are checked: they name files and drive the calendar.
    init(export: Data) throws {
        struct Header: Decodable { let version: Int }
        guard let v = try? JSONDecoder().decode(Header.self, from: export).version else {
            throw Unreadable(errorDescription: "This file isn't a Forkstead export.")
        }
        guard v == 1 else { throw Unreadable(errorDescription: "This export is from a newer version of Forkstead. Update the app, then try again.") }
        do { self = try JSONDecoder().decode(LogData.self, from: export) }
        catch { throw Unreadable(errorDescription: "This export is damaged, so nothing was loaded.") }
        guard entries.allSatisfy({ Day.isValid($0.date) }) else {
            throw Unreadable(errorDescription: "This export has a day that isn't a date, so nothing was loaded.")
        }
    }

    init() {}

    /// Adds an export to what's here. The same item in both takes the export's version; nothing else is removed.
    mutating func merge(_ b: LogData) {
        foods.merge(b.foods) { $1 }
        recipes.merge(b.recipes) { $1 }
        targets.merge(b.targets) { $1 }
        groceries.recipes.merge(b.groceries.recipes) { $1 }
        groceries.items += b.groceries.items.filter { !groceries.items.contains($0) }
        groceries.done += b.groceries.done.filter { !groceries.done.contains($0) }
        plan = b.plan ?? plan
        put(b.entries)
    }

    /// Adds entries, each replacing the one with its id.
    mutating func put(_ es: [Entry]) {
        let new = Dictionary(es.map { ($0.id, $0) }) { $1 }
        entries = (entries.filter { new[$0.id] == nil } + new.values).sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    }
}

/// The data as JSON files in one folder: a file for each kind of thing, and one for each month of the log, so logging
/// a meal rewrites only that month.
nonisolated struct Files: Sendable {
    let folder: URL

    static func month(_ e: Entry) -> String { "log-" + e.date.prefix(7) }

    /// Everything saved, and the names of files that couldn't be read. Those are set aside under a new name, never
    /// overwritten.
    // ponytail: reads the whole log at launch; load older months on demand if years of entries make it slow.
    func load() -> (data: LogData, damaged: [String]) {
        var d = LogData(), damaged: [String] = []
        func read<T: Decodable>(_ name: String, _ type: T.Type) -> T? {
            let url = url(name)
            guard has(name) else { return nil }
            if let data = try? Data(contentsOf: url), let v = try? JSONDecoder().decode(T.self, from: data) { return v }
            damaged.append(name)
            try? FileManager.default.moveItem(at: url, to: folder.appending(path: "\(name).damaged-\(UUID().uuidString)"))
            return nil
        }
        d.foods = read("foods", [String: FoodDoc].self) ?? [:]
        d.recipes = read("recipes", [String: Recipe].self) ?? [:]
        d.targets = read("targets", [String: Target].self) ?? [:]
        d.groceries = read("groceries", Groceries.self) ?? Groceries()
        d.plan = read("plan", Plan.self)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for n in names.sorted() where n.hasPrefix("log-") && n.hasSuffix(".json") {
            d.entries += read(String(n.dropLast(5)), [Entry].self) ?? []
        }
        d.entries.sort { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        return (d, damaged)
    }

    func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url(name).path) }

    func save(_ value: some Encodable, _ name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url(name), options: .atomic)
    }

    private func url(_ name: String) -> URL { folder.appending(path: name + ".json") }
}
