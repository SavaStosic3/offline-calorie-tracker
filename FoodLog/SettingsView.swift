import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let store: Store
    @Environment(Unlock.self) private var unlock
    @State private var showingUnlock = false
    @State private var picking = false
    @State private var loading: LogData?      // read from a file, waiting for a yes
    @State private var notice: String?
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some View {
        NavigationStack {
            Fields {
                if Unlock.applies {
                    Button { showingUnlock = true } label: {
                        LabeledContent {
                            Text(unlock.owned ? "Unlocked" : "\(dayCount(unlock.daysLeft ?? 0)) left")
                        } label: {
                            Label { Text(unlock.owned ? "Forkstead" : "Free trial").foregroundStyle(.ink) } icon: { Image(systemName: unlock.owned ? "checkmark.seal" : "clock") }.tint(.accent)
                        }
                    }
                    .tint(.ink)
                    .sheet(isPresented: $showingUnlock) { UnlockView(unlock: unlock, store: store) }
                }
                Section {
                    PlanLink(store: store)
                    NavigationLink { TargetsView(store: store) } label: {
                        LabeledContent {
                            Text(store.targets["kcal"]!.label("kcal") + (store.addsActive ? " + active" : ""))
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
                    .segmented()
                    NavigationLink(value: "theme") {
                        LabeledContent { Text(Look.shared.theme.name) } label: { Label("Theme", systemImage: "paintpalette") }
                    }
                }
                Section {
                    HealthToggle(store: store)
                } footer: {
                    Text("Saves what you log to Health, and reads your weight and active calories.")
                }
                Section {
                    let day = Day.string(.now)
                    let all = "Forkstead export \(day).json", sheet = "Forkstead \(day).csv"
                    ShareLink(item: ExportFile(name: all, data: store.data), preview: SharePreview(all)) {
                        Label("Export everything", systemImage: "square.and.arrow.up")
                    }
                    ShareLink(item: CSVFile(name: sheet, entries: store.data.entries, columns: FoodFile.csvColumns), preview: SharePreview(sheet)) {
                        Label("Export log (CSV)", systemImage: "tablecells")
                    }
                    .disabled(store.data.entries.isEmpty)
                    Button { picking = true } label: { Label("Load from an export", systemImage: "square.and.arrow.down") }
                    if let n = notice { Text(n).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Your data")
                } footer: {
                    Text("Your data stays on this iPhone, and deleting the app deletes it. Export now and then to keep a copy.")
                }
                Section {
                    Link("Privacy policy", destination: Pages.privacy)
                    Link("Terms of use", destination: Pages.terms)
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("No account, ads or tracking. The app goes online only to look up a barcode, search Open Food Facts or import a recipe.")
                }
                Section {
                    LabeledContent("Version", value: Bundle.main.version)
                    Link("Help and support", destination: Pages.support)
                    Link("Canadian Nutrient File", destination: URL(string: "https://food-nutrition.canada.ca/cnf-fce/")!)
                    Link("Open Food Facts", destination: URL(string: "https://world.openfoodfacts.org")!)
                } header: {
                    Text("About")
                } footer: {
                    Text("Food data: Canadian Nutrient File 2026, Health Canada (Open Government Licence – Canada); Open Food Facts (Open Database License). Data can be incomplete or wrong. Not medical advice.")
                }
            }
            .page("Settings")
            .navigationDestination(for: String.self) { _ in ThemesView() }      // here and not in its row, which is made anew with the theme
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

struct HealthToggle: View {
    let store: Store
    @AppStorage("healthOn") private var healthOn = false

    var body: some View {
        Toggle(isOn: Binding(get: { healthOn }, set: { on in
            Task {
                if on { guard await Health.shared.connect() else { return } }
                healthOn = on
                if on { store.syncHealth() }
                await store.updatePlan()
            }
        })) {
            Label { Text("Apple Health") } icon: { Image(systemName: "heart.fill").foregroundStyle(.pink) }
        }
        .toggleStyle(SwitchToggleStyle(tint: .track))
        if let e = Health.shared.error { Text(e).font(.footnote).foregroundStyle(.red) }
    }
}

/// The themes to pick from, each as a small diary in its own colors, font and drawings. The page itself shows the one that's chosen.
struct ThemesView: View {
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14, alignment: .top)], spacing: 18) {
                ForEach(Theme.allCases, id: \.self) { t in
                    let on = t == Look.shared.theme
                    Button { withAnimation { Look.shared.theme = t } } label: {
                        VStack(spacing: 8) {
                            ThemeCard(theme: t)
                                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(on ? .accent : .line, lineWidth: on ? 3 : 1) }
                            HStack(spacing: 5) {
                                if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(.accent) }
                                Text(t.name).foregroundStyle(.ink).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .font(.subheadline.weight(on ? .semibold : .regular))
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityLabel(t.name).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(16)
            if Look.shared.theme == .standard {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Highlight color").font(.subheadline.weight(.medium))
                    HighlightPicker(selection: Bindable(Look.shared).highlight)
                }
                .padding(16).background(Color.card, in: .rect(cornerRadius: 20)).padding([.horizontal, .bottom], 16)
            }
        }
        .background { Color.page.ignoresSafeArea() }
        .navigationTitle("Theme").navigationBarTitleDisplayMode(.inline)
    }
}

/// A day in a theme: the ring over three bars, on its page.
private struct ThemeCard: View {
    let theme: Theme

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if theme == .smoothie { Glass(progress: 0.72, layers: [("protein", 27), ("carbs", 45), ("fat", 28)]) }
                else { Ring(progress: 0.72, color: theme.hue("kcal")) }
            }
            .frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 7) {
                Text(1428.formatted()).font(theme.font(17, .bold, number: true)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                ForEach([("protein", 0.9), ("carbs", 0.65), ("fat", 0.5)], id: \.0) { Bar(progress: $1, color: theme.hue($0), height: 5) }
            }
        }
        .frame(minHeight: 66).padding(10).background(theme.card, in: .rect(cornerRadius: 13)).padding(9)
        .background(theme.page, in: .rect(cornerRadius: 20))
        .environment(\.theme, theme)
    }
}

/// A row of swatches, the chosen one ticked.
struct HighlightPicker: View {
    @Binding var selection: Highlight

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Highlight.allCases, id: \.self) { h in
                Button { selection = h } label: {
                    Circle().fill(h.color).frame(width: 30, height: 30)
                        .overlay { if h == selection { Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(.white) } }
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(h.rawValue.capitalized)
                .accessibilityAddTraits(h == selection ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Highlight color")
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
        Fields {
            Section { PlanLink(store: store) } footer: { Text("Sets your calories, protein, carbs and fat.") }
            Section {
                Menu {
                    Button("For women") { store.setTargets(Target.women) }
                    Button("For men") { store.setTargets(Target.men) }
                } label: {
                    Text("Use recommended intakes").foregroundStyle(.accent)
                }
            } footer: {
                Text("Sets \(FoodFile.nutrient("fibre").name.lowercased()), vitamins and minerals for adults of 31 to 50. Yours may differ with age, pregnancy or health.")
            }
            ForEach(nutrientGroups, id: \.name) { g in
                Section {
                    ForEach(g.keys, id: \.self) { key in
                        let n = FoodFile.nutrient(key)
                        NavigationLink {
                            if store.data.activePlan != nil && ["kcal", "protein", "carbs", "fat"].contains(key) { PlanView(store: store) }
                            else { TargetEditor(store: store, key: key) }
                        } label: {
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
                Text("The starting values are for a 2,000 kcal day.")
            }
            Section {
                Link("Recommended intakes, Health Canada", destination: URL(string: "https://www.canada.ca/en/health-canada/services/food-nutrition/healthy-eating/dietary-reference-intakes/tables.html")!)
                Link("Daily values, Health Canada", destination: URL(string: "https://www.canada.ca/en/health-canada/services/technical-documents-labelling-requirements/table-daily-values/nutrition-labelling.html")!)
                Link("Daily values, U.S. FDA", destination: URL(string: "https://www.fda.gov/food/nutrition-facts-label/daily-value-nutrition-and-supplement-facts-labels")!)
                Link("Healthy diet, World Health Organization", destination: URL(string: "https://www.who.int/news-room/fact-sheets/detail/healthy-diet")!)
            } header: {
                Text("Sources")
            } footer: {
                Text("Vitamins, minerals and the women's and men's \(FoodFile.nutrient("fibre").name.lowercased()) targets come from the recommended intakes, protein and carbs from the U.S. daily values, trans fat from the World Health Organization, and the rest from Canada's daily values.")
            }
        }
        .page("Daily targets")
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
        Fields {
            Section {
                Picker("Kind", selection: $kind) {
                    Text("Goal").tag(Target.Kind.goal)
                    Text("At least").tag(Target.Kind.min)
                    Text("At most").tag(Target.Kind.max)
                }
                .segmented()
                HStack {
                    TextField("Amount", value: $value, format: .number).keyboardType(.decimalPad)
                    Text(n.unit).foregroundStyle(.secondary)
                }
            } footer: {
                Text("A goal is met within 10% either way.")
            }
        }
        .page(n.name)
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
        Rows {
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
        .page("My foods")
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
