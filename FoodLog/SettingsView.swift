import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let store: Store
    @Environment(Unlock.self) private var unlock
    @State private var showingUnlock = false
    @State private var picking = false
    @State private var loading: LogData?      // read from a file, waiting for a yes
    @State private var notice: String?
    @AppStorage("healthOn") private var healthOn = false
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("highlight") private var highlight = Highlight.orange

    var body: some View {
        NavigationStack {
            Form {
                if Unlock.applies {
                    Button { showingUnlock = true } label: {
                        LabeledContent {
                            Text(unlock.owned ? "Unlocked" : "\(dayCount(unlock.daysLeft ?? 0)) left")
                        } label: {
                            Label(unlock.owned ? "Forkstead" : "Free trial", systemImage: unlock.owned ? "checkmark.seal" : "clock").tint(highlight.color)
                        }
                    }
                    .tint(.primary)
                    .sheet(isPresented: $showingUnlock) { UnlockView(unlock: unlock, store: store) }
                }
                Section {
                    NavigationLink { TargetsView(store: store) } label: {
                        LabeledContent {
                            Text(store.targets["kcal"]!.label("kcal"))
                        } label: {
                            Label("Daily targets", systemImage: "target")
                        }
                    }
                    NavigationLink { FoodsView(store: store) } label: {
                        LabeledContent {
                            Text(store.foods.count.formatted())
                        } label: {
                            Label("My foods", systemImage: "barcode")
                        }
                    }
                }
                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue.capitalized) }
                    }
                    .pickerStyle(.segmented)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Highlight color")
                        HighlightPicker(selection: $highlight)
                    }
                }
                Section {
                    Toggle(isOn: Binding(get: { healthOn }, set: { on in
                        guard on else { healthOn = false; return }
                        Task { if await Health.shared.connect() { healthOn = true; store.syncHealth() } }
                    })) {
                        Label { Text("Apple Health") } icon: { Image(systemName: "heart.fill").foregroundStyle(.pink) }
                    }
                    if let e = Health.shared.error { Text(e).font(.footnote).foregroundStyle(.red) }
                } footer: {
                    Text("Writes the calories, macros, vitamins and minerals you log to Health: the last 60 days, then each change as you make it. Reads the active calories you burn, which add to the day's calorie goal, and your weight, for Trends. Turning it off keeps what's already there.")
                }
                Section {
                    let day = Day.string(.now)
                    let all = "Forkstead export \(day).json", sheet = "Forkstead \(day).csv"
                    ShareLink(item: ExportFile(name: all, data: store.data), preview: SharePreview(all)) {
                        Label("Export everything", systemImage: "square.and.arrow.up")
                    }
                    ShareLink(item: CSVFile(name: sheet, entries: store.data.entries, columns: FoodFile.csvColumns), preview: SharePreview(sheet)) {
                        Label("Export log as a spreadsheet (CSV)", systemImage: "tablecells")
                    }
                    .disabled(store.data.entries.isEmpty)
                    Button { picking = true } label: { Label("Load from an export", systemImage: "square.and.arrow.down") }
                    if let n = notice { Text(n).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Your data")
                } footer: {
                    Text("Everything you log stays on this iPhone, so deleting the app deletes it. Export everything now and then, to Google Drive, iCloud Drive or anywhere else: that file holds your log, recipes, photos, foods, targets and groceries, and can be loaded back here or on a new phone. The spreadsheet has the log only and can't be loaded back.")
                }
                Section {
                    Text("No account, no ads and no tracking. The internet is used only when you scan a barcode you haven't saved or search Open Food Facts, which sends the barcode, or your words and country, and when you import a recipe, which opens its page.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Link("Privacy policy", destination: Pages.privacy)
                    Link("Terms of use", destination: Pages.terms)
                } header: {
                    Text("Privacy")
                }
                Section {
                    LabeledContent("Version", value: Bundle.main.version)
                    Link("Help and support", destination: Pages.support)
                    Link("Canadian Nutrient File", destination: URL(string: "https://food-nutrition.canada.ca/cnf-fce/")!)
                    Link("Open Food Facts", destination: URL(string: "https://world.openfoodfacts.org")!)
                } header: {
                    Text("About")
                } footer: {
                    Text("Food data: Canadian Nutrient File 2026, Health Canada (Open Government Licence – Canada); Open Food Facts (Open Database License). Nutrition data can be incomplete or wrong, and nothing here is medical advice.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
                notice = nil
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    loading = try LogData(export: Data(contentsOf: url))
                } catch {
                    notice = error.localizedDescription
                }
            }
            .alert("Load this export?", isPresented: Binding(get: { loading != nil }, set: { if !$0 { loading = nil } }), presenting: loading) { d in
                Button("Load") {
                    notice = store.load(d) ? "Loaded \(contents(d))." : store.error
                }
                Button("Cancel", role: .cancel) {}
            } message: { d in
                Text("It has \(contents(d)). They're added to what's here. Anything in both, targets included, takes the export's version.")
            }
        }
    }

    private func contents(_ d: LogData) -> String {
        func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n.formatted()) \(n == 1 ? one : many)" }
        return [count(d.entries.count, "logged item", "logged items"), count(d.recipes.count, "recipe", "recipes"),
                count(d.foods.count, "saved food", "saved foods")].formatted(.list(type: .and).locale(Locale(identifier: "en")))
    }
}

/// The website made from docs/, which the App Store listing links to as well.
enum Pages {
    static let site = URL(string: "https://savastosic3.github.io/offline-calorie-tracker/")!
    static let privacy = site.appending(path: "privacy"), terms = site.appending(path: "terms"), support = site.appending(path: "support")
}

/// Everything in the app as one JSON file, which "Load from an export" reads.
nonisolated struct ExportFile: Transferable {
    let name: String
    let data: LogData

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { try JSONEncoder().encode($0.data) }
            .suggestedFileName { $0.name }
    }
}

/// Every nutrient's target: tap one to change it, or set the vitamins and minerals to the recommended intakes.
struct TargetsView: View {
    let store: Store
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                Menu("Use recommended intakes") {
                    Button("For women") { store.setTargets(Target.women) }
                    Button("For men") { store.setTargets(Target.men) }
                }
            } footer: {
                Text("Sets \(FoodFile.nutrient("fibre").name.lowercased()), vitamins and minerals to the Dietary Reference Intakes for adults of 31 to 50. Needs differ with age, pregnancy and health; a doctor or dietitian can tell you yours. Sources are at the end of this list.")
            }
            ForEach(nutrientGroups, id: \.name) { g in
                Section {
                    ForEach(g.keys, id: \.self) { key in
                        let n = FoodFile.nutrient(key)
                        NavigationLink { TargetEditor(store: store, key: key) } label: {
                            LabeledContent(n.name, value: store.targets[key]!.label(n.unit))
                        }
                    }
                } header: {
                    groupHeader(g.name, g.icon, g.color)
                }
            }
            Section {
                Button("Reset all targets", role: .destructive) { confirmReset = true }
                    .confirmationDialog("Reset every target to its starting value?", isPresented: $confirmReset, titleVisibility: .visible) {
                        Button("Reset", role: .destructive) { store.resetTargets() }
                    }
            } footer: {
                Text("Targets start from a 2,000 kcal day, with macros as on food labels. Vitamins and minerals start from the higher of the recommended intakes for women and men.")
            }
            Section {
                Link("Recommended intakes, Health Canada", destination: URL(string: "https://www.canada.ca/en/health-canada/services/food-nutrition/healthy-eating/dietary-reference-intakes/tables.html")!)
                Link("Daily values, Health Canada", destination: URL(string: "https://www.canada.ca/en/health-canada/services/technical-documents-labelling-requirements/table-daily-values/nutrition-labelling.html")!)
                Link("Daily values, U.S. FDA", destination: URL(string: "https://www.fda.gov/food/nutrition-facts-label/daily-value-nutrition-and-supplement-facts-labels")!)
                Link("Healthy diet, World Health Organization", destination: URL(string: "https://www.who.int/news-room/fact-sheets/detail/healthy-diet")!)
            } header: {
                Text("Sources")
            } footer: {
                Text("Vitamins, minerals and the women's and men's \(FoodFile.nutrient("fibre").name.lowercased()) targets come from the recommended intakes. Protein and carbs come from the U.S. daily values, trans fat from the World Health Organization's limit, and the rest from Canada's daily values.")
            }
        }
        .navigationTitle("Daily targets")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TargetEditor: View {
    let store: Store
    let key: String
    @Environment(\.dismiss) private var dismiss
    @State private var kind: Target.Kind
    @State private var value: Double?

    init(store: Store, key: String) {
        self.store = store; self.key = key
        let t = store.targets[key]!
        _kind = State(initialValue: t.kind); _value = State(initialValue: t.value)
    }

    var body: some View {
        let n = FoodFile.nutrient(key)
        Form {
            Section {
                Picker("Kind", selection: $kind) {
                    Text("Goal").tag(Target.Kind.goal)
                    Text("At least").tag(Target.Kind.min)
                    Text("At most").tag(Target.Kind.max)
                }
                .pickerStyle(.segmented)
                HStack {
                    TextField("Amount", value: $value, format: .number).keyboardType(.decimalPad)
                    Text(n.unit).foregroundStyle(.secondary)
                }
            } footer: {
                Text("A goal is met within 10% either way. At least is met at or above the amount, at most at or below it.")
            }
        }
        .navigationTitle(n.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    store.setTargets([key: Target(kind: kind, value: value!)])
                    dismiss()
                }
                .disabled((value ?? 0) <= 0)
            }
        }
    }
}

/// The foods you scanned, picked from Open Food Facts or typed in: correct one's label, or delete it.
struct FoodsView: View {
    let store: Store
    @State private var query = ""

    var body: some View {
        let all = store.foods.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let foods = query.isEmpty ? all : all.filter { fold($0.name + " " + ($0.brand ?? "")).contains(fold(query)) }
        List {
            ForEach(foods, id: \.ref) { f in
                NavigationLink { FoodEditor(store: store, food: f) } label: { FoodRow(name: f.name, brand: f.brand, food: f) }
            }
            .onDelete { $0.map { foods[$0] }.forEach(store.delete) }
        }
        .overlay {
            if all.isEmpty {
                ContentUnavailableView("No foods yet", systemImage: "barcode.viewfinder",
                                       description: Text("Products you scan, or pick from Open Food Facts, show up here to correct or delete."))
            } else if foods.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .searchable(text: $query, prompt: "Search my foods")
        .navigationTitle("My foods")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FoodEditor: View {
    let store: Store
    let food: Food
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        LabelView(store: store, code: String(food.ref.dropFirst(5)), prefill: food, editing: true) { _ in dismiss() }
    }
}
