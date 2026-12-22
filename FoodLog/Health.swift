import Foundation
import HealthKit

/// Writes what you log into Apple Health's nutrition data. A day whose entries changed is rewritten:
/// this app's samples for that day are deleted, then the current ones saved, so edits and deletions carry over.
/// Reads back the active calories you burn, which raise the day's calorie goal, and your weigh-ins, for Trends and a weight goal.
@Observable
final class Health {
    static let shared = Health()
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "healthOn") }
    private(set) var error: String?
    /// Active calories burned by day, for the days looked at so far.
    private(set) var burned: [String: Double] = [:]
    /// Weigh-ins for the days last looked at, oldest first, in the unit the Health app shows (lb, kg, st).
    private(set) var weighIns: [(date: Date, value: Double)] = []
    private(set) var weightUnit = "kg"

    /// Our nutrients and Health's types for them. Health has no trans fat.
    private static let ids: [String: HKQuantityTypeIdentifier] = [
        "kcal": .dietaryEnergyConsumed, "protein": .dietaryProtein, "carbs": .dietaryCarbohydrates,
        "fibre": .dietaryFiber, "sugars": .dietarySugar, "fat": .dietaryFatTotal, "satFat": .dietaryFatSaturated,
        "cholesterol": .dietaryCholesterol, "sodium": .dietarySodium, "potassium": .dietaryPotassium,
        "calcium": .dietaryCalcium, "iron": .dietaryIron, "magnesium": .dietaryMagnesium, "zinc": .dietaryZinc,
        "selenium": .dietarySelenium, "vitA": .dietaryVitaminA, "vitC": .dietaryVitaminC, "vitD": .dietaryVitaminD,
        "vitE": .dietaryVitaminE, "vitK": .dietaryVitaminK, "thiamin": .dietaryThiamin, "riboflavin": .dietaryRiboflavin,
        "niacin": .dietaryNiacin, "b6": .dietaryVitaminB6, "folate": .dietaryFolate, "b12": .dietaryVitaminB12,
    ]
    private static let reads: Set<HKObjectType> = [HKQuantityType(.activeEnergyBurned), HKQuantityType(.bodyMass)]
    private let hk = HKHealthStore()
    private var queue: Task<Void, Never>?
    private var askedToRead = false

    /// Asks Health for permission to write. True once it allows at least calories.
    func connect() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { error = "This device has no Apple Health."; return false }
        do {
            try await hk.requestAuthorization(toShare: Set(Self.ids.values.map { HKQuantityType($0) }), read: Self.reads)
        } catch {
            self.error = error.localizedDescription
            return false
        }
        let ok = hk.authorizationStatus(for: HKQuantityType(.dietaryEnergyConsumed)) == .sharingAuthorized
        error = ok ? nil : "Health didn't allow it. In the Health app, tap your picture, then Apps, Forkstead, and turn on Dietary Energy."
        return ok
    }

    /// Writes each day from `from` to today whose entries changed since they were last written.
    // ponytail: looks at the last 60 days; an older day edited later stays as it was in Health.
    func sync(_ entries: [Entry], from: String) {
        guard Self.isOn, HKHealthStore.isHealthDataAvailable() else { return }
        let days = HealthPlan.days(entries, from: from, to: Day.string(.now))
        let previous = queue
        queue = Task {
            await previous?.value
            var done = UserDefaults.standard.dictionary(forKey: "healthDays") as? [String: String] ?? [:]
            for (day, es) in days.sorted(by: { $0.key < $1.key }) {
                let fp = HealthPlan.fingerprint(es)
                guard fp != done[day] ?? "" else { continue }
                do {
                    try await write(day, es)
                    done[day] = fp
                    error = nil
                } catch {
                    self.error = "Apple Health: \(error.localizedDescription)"
                    break
                }
            }
            UserDefaults.standard.set(done, forKey: "healthDays")
        }
    }

    /// Loads the active calories Health has for these days: Apple's Move calories, from a watch or the phone.
    /// Health doesn't say whether reading was refused, so then every day reads 0.
    /// False when Health couldn't be read at all, as while the iPhone is locked.
    @discardableResult
    func loadBurned(_ days: ClosedRange<String>) async -> Bool {
        guard await canRead() else { return false }
        let cal = Calendar.current
        let start = cal.startOfDay(for: Day.date(days.lowerBound)), end = cal.startOfDay(for: Day.date(Day.add(1, to: days.upperBound)))
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.activeEnergyBurned), predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
        guard let stats = try? await query.result(for: hk) else { return false }
        var got: [String: Double] = [:], d = days.lowerBound
        while d <= days.upperBound { got[d] = 0; d = Day.add(1, to: d) }
        for s in stats.statistics() { got[Day.string(s.startDate)] = s.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0 }
        burned.merge(got) { $1 }
        return true
    }

    /// For a weight goal: the last weigh-in, a usual day's active calories (from the 14 full days before today), and
    /// whether Health shows pounds. nil when Health is off or couldn't be read.
    func body() async -> (weight: (kg: Double, at: Date)?, active: Double?, pounds: Bool)? {
        let today = Day.string(.now), mass = HKQuantityType(.bodyMass)
        let days = (1...14).map { Day.add(-$0, to: today) }
        let last = HKSampleQueryDescriptor(predicates: [.quantitySample(type: mass)], sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1)
        guard await loadBurned(days.last!...today), let found = try? await last.result(for: hk) else { return nil }
        return (found.first.map { ($0.quantity.doubleValue(for: .gramUnit(with: .kilo)), $0.startDate) },
                HealthPlan.usual(days.map { burned[$0] ?? 0 }), await massUnit() == .pound())
    }

    private func massUnit() async -> HKUnit {
        let mass = HKQuantityType(.bodyMass)
        return (try? await hk.preferredUnits(for: [mass]))?[mass] ?? .gramUnit(with: .kilo)
    }

    /// Loads the weigh-ins Health has for these days.
    func loadWeight(_ days: ClosedRange<String>) async {
        guard await canRead() else { return }
        let cal = Calendar.current, mass = HKQuantityType(.bodyMass)
        let start = cal.startOfDay(for: Day.date(days.lowerBound)), end = cal.startOfDay(for: Day.date(Day.add(1, to: days.upperBound)))
        let unit = await massUnit()
        let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: mass, predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await query.result(for: hk) else { return }
        weightUnit = unit.unitString
        weighIns = samples.map { ($0.startDate, $0.quantity.doubleValue(for: unit)) }
    }

    /// Once a launch, asks for any reads added since the switch was turned on: iOS shows its sheet only for new ones.
    private func canRead() async -> Bool {
        guard Self.isOn, HKHealthStore.isHealthDataAvailable() else { return false }
        if !askedToRead {
            askedToRead = true
            try? await hk.requestAuthorization(toShare: [], read: Self.reads)
        }
        return true
    }

    private func write(_ day: String, _ es: [Entry]) async throws {
        let allowed = Self.ids.filter { hk.authorizationStatus(for: HKQuantityType($0.value)) == .sharingAuthorized }
        let start = Calendar.current.startOfDay(for: Day.date(day))
        let range = HKQuery.predicateForSamples(withStart: start, end: Calendar.current.date(byAdding: .day, value: 1, to: start),
                                                options: .strictStartDate)
        for id in allowed.values { _ = try await hk.deleteObjects(of: HKQuantityType(id), predicate: range) }
        let samples = es.flatMap { e in
            let t = HealthPlan.time(e.meal, on: day)
            return HealthPlan.amounts(e).compactMap { key, v -> HKQuantitySample? in
                guard let id = allowed[key] else { return nil }
                let unit = FoodFile.nutrient(key).unit
                return HKQuantitySample(type: HKQuantityType(id),
                                        quantity: HKQuantity(unit: HKUnit(from: unit == "µg" ? "mcg" : unit), doubleValue: v),
                                        start: t, end: t, metadata: [HKMetadataKeyFoodType: e.name, "FoodLogMeal": e.meal.title])
            }
        }
        if !samples.isEmpty { try await hk.save(samples) }
    }
}
