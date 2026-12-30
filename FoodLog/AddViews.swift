import SwiftUI
import AVFoundation
import PhotosUI
import VisionKit

enum AddStart: String, Identifiable { case search, scan, quick; var id: String { rawValue } }
enum Step: Hashable { case scan, quick, log(Food), label(code: String, prefill: Food?) }

/// Adding food: search (with recent and frequent foods) or scan, then the amount.
/// With `pick`, the food and amount become a recipe ingredient instead of a log entry.
/// For a line of an imported recipe, search starts with its words, the amount with what it says,
/// and a guessed food opens straight away (Back goes to the search).
struct AddSheet: View {
    let store: Store
    let start: AddStart
    let query: String
    let line: IngredientLine?
    let pick: ((Ingredient) -> Void)?
    let meal: Meal?
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Step]

    init(store: Store, start: AddStart, query: String = "", line: IngredientLine? = nil, guess: Food? = nil,
         pick: ((Ingredient) -> Void)? = nil, meal: Meal? = nil) {
        self.store = store; self.start = start; self.query = query; self.line = line; self.pick = pick; self.meal = meal
        _path = State(initialValue: guess.map { [.log($0)] } ?? [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                switch start {
                case .scan: ScanView(store: store, path: $path)
                case .quick: QuickAddView(store: store, entry: nil, meal: meal) { dismiss() }
                case .search: SearchView(store: store, path: $path, query: query, quick: pick == nil)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .scan: ScanView(store: store, path: $path)
                case .quick: QuickAddView(store: store, entry: nil, meal: meal) { dismiss() }
                case .log(let food): LogView(store: store, food: food, entry: nil, pick: pick, line: line, meal: meal) { dismiss() }
                case .label(let code, let prefill):
                    LabelView(store: store, code: code, prefill: prefill) { path.removeLast(); path.append(.log($0)) }
                }
            }
        }
    }
}

struct SearchView: View {
    let store: Store
    @Binding var path: [Step]
    @State var query = ""
    var quick = true                // offer quick add (not when picking a recipe ingredient)
    @State private var show = 0     // recent, frequent, recipes
    @State private var off: (query: String, foods: [Food])?   // the last Open Food Facts search
    @State private var offBusy = false
    @State private var offError: String?

    var body: some View {
        Rows {
            if query.isEmpty {
                Picker("Show", selection: $show) {
                    Text("Recent").tag(0)
                    Text("Frequent").tag(1)
                    Text("Recipes").tag(2)
                }
                .segmented()
                if show == 2 {
                    let recipes = store.recipes.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                    if recipes.isEmpty { Text("Recipes you make in the Recipes tab show up here.").foregroundStyle(.secondary) }
                    ForEach(recipes) { r in row(r.name, nil, r.food) { path.append(.log(r.food)) } }
                } else {
                    let list = show == 1 ? frequentFoods(store.recent) : recentFoods(store.recent)
                    if list.isEmpty { Text("Foods you log show up here.").foregroundStyle(.secondary) }
                    ForEach(list) { e in
                        let f = store.food(again: e)
                        row(e.name, e.brand, f, Measure(name: amountText(e.qty, e.unit), grams: e.grams)) { path.append(.log(f)) }
                    }
                }
            } else {
                let found = search(query, in: store.searchItems)
                if found.isEmpty { Text("No match in your foods, your recipes or the nutrient file.").foregroundStyle(.secondary) }
                ForEach(found, id: \.ref) { i in
                    let f = store.food(i.ref)
                    row(i.name, f?.source == "recipe" ? nil : i.brand, f) { if let f { path.append(.log(f)) } }
                }
                Section("Packaged foods") {
                    if let off, off.query == query {
                        ForEach(off.foods, id: \.ref) { f in row(f.name, f.brand, f) { path.append(.log(store.keep(f))) } }
                        if off.foods.isEmpty { Text("Open Food Facts has nothing with calories for this.").foregroundStyle(.secondary) }
                    } else if offBusy {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Button(action: searchOFF) { Label("Search Open Food Facts", systemImage: "globe") }
                    }
                    if let offError { Text(offError).foregroundStyle(.secondary) }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search foods")
        .onSubmit(of: .search, searchOFF)
        .onChange(of: query) { offError = nil }
        .page("Add food")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { path.append(.scan) } label: { Image(systemName: "barcode.viewfinder") }.accessibilityLabel("Scan")
            }
            if quick {
                ToolbarItem(placement: .primaryAction) {
                    Button { path.append(.quick) } label: { Image(systemName: "bolt") }.accessibilityLabel("Quick add calories")
                }
            }
        }
    }

    /// Searched only when asked: Open Food Facts limits how often an app may search.
    private func searchOFF() {
        let asked = query
        guard !asked.trimmingCharacters(in: .whitespaces).isEmpty, !offBusy, off?.query != asked else { return }
        offBusy = true
        offError = nil
        Task {
            let r = await store.searchOFF(asked)
            off = r.error == nil ? (asked, r.foods) : nil
            offError = r.error
            offBusy = false
        }
    }

    private func row(_ name: String, _ brand: String?, _ food: Food?, _ portion: Measure? = nil,
                     _ action: @escaping () -> Void) -> some View {
        Button(action: action) { FoodRow(name: name, brand: brand, food: food, portion: portion) }.tint(.ink)
    }
}

struct ScanView: View {
    let store: Store
    @Binding var path: [Step]
    @State private var typed = ""
    @State private var busy = false
    @State private var message: String?
    @State private var failed: String?
    @State private var active = true
    @State private var allowed: Bool?       // the camera; nil until iOS has the answer

    var body: some View {
        VStack(spacing: 0) {
            if !DataScannerViewController.isSupported {
                ContentUnavailableView("No camera scanning here", systemImage: "barcode.viewfinder",
                                       description: Text("Type the number under the barcode instead."))
            } else if allowed == nil {
                Color.black
            } else if allowed == true, DataScannerViewController.isAvailable {
                Scanner { if active { handle($0) } }
            } else {
                ContentUnavailableView {
                    Label("The camera is off for Forkstead", systemImage: "barcode.viewfinder")
                } description: {
                    Text("Allow it in the iPhone's Settings, or type the number under the barcode.")
                } actions: {
                    Link("Open Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
                }
            }
            Fields {
                Section {
                    HStack {
                        TextField("Or type the barcode", text: $typed).keyboardType(.numberPad)
                        Button("Look up") { handle(typed) }.disabled(typed.isEmpty || busy)
                    }
                    if busy { ProgressView("Looking up…") }
                    if let message { Text(message).foregroundStyle(.secondary) }
                    if let failed { Button("Add it from its label") { path.append(.label(code: failed, prefill: nil)) } }
                }
            }
            .frame(height: 220)
        }
        .page("Scan")
        .onAppear { active = true }
        .task { if DataScannerViewController.isSupported { allowed = await AVCaptureDevice.requestAccess(for: .video) } }
    }

    private func handle(_ raw: String) {
        guard !busy else { return }
        guard let code = normalizeBarcode(raw) else { message = "A grocery barcode has 8, 12 or 13 digits."; return }
        busy = true; active = false; message = nil; failed = nil
        closeKeyboard()     // or it comes back over this page's text box later
        Task {
            let result = await store.lookup(code)
            busy = false
            switch result {
            case .found(let food): path.append(.log(food))
            case .unknown(let prefill): path.append(.label(code: code, prefill: prefill))
            case .failed(let why): message = why; failed = code; active = true
            }
        }
    }
}

/// The camera, reading EAN-13 (which includes UPC-A) and EAN-8.
struct Scanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8])],
                                           isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        context.coordinator.onCode = onCode
        if !vc.isScanning { try? vc.startScanning() }
    }
    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onCode: (String) -> Void
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }
        func dataScanner(_ s: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let b) in items { if let v = b.payloadStringValue { onCode(v); return } }
        }
    }
}

/// How much, which meal, which day. Also edits or deletes a logged entry.
struct LogView: View {
    let store: Store
    let food: Food
    let entry: Entry?
    let pick: ((Ingredient) -> Void)?
    let line: IngredientLine?
    let done: () -> Void
    @State private var qty: Double?
    @State private var unit: String
    @State private var meal: Meal
    @State private var date: Date
    @State private var serving: Double?     // typed in, for a product that came without one

    init(store: Store, food: Food, entry: Entry?, pick: ((Ingredient) -> Void)? = nil, line: IngredientLine? = nil,
         meal: Meal? = nil, done: @escaping () -> Void) {
        self.store = store; self.food = food; self.entry = entry; self.pick = pick; self.line = line; self.done = done
        let units = ["g"] + food.measures.map(\.name)
        if let entry {
            _qty = State(initialValue: entry.qty); _unit = State(initialValue: entry.unit)
            _meal = State(initialValue: entry.meal); _date = State(initialValue: Day.date(entry.date))
            return
        }
        // What the recipe line says; else the amount you used last time; else one serving; else 100 g.
        if let line, let a = RecipeImport.amount(line, food) {
            _qty = State(initialValue: a.qty); _unit = State(initialValue: a.unit)
        } else if let last = store.last(food.ref) {
            let known = units.contains(last.unit)
            _qty = State(initialValue: known ? last.qty : last.grams); _unit = State(initialValue: known ? last.unit : "g")
        } else if let m = food.measures.first {
            _qty = State(initialValue: 1); _unit = State(initialValue: m.name)
        } else {
            _qty = State(initialValue: 100); _unit = State(initialValue: "g")
        }
        _meal = State(initialValue: meal ?? Meal.at(.now)); _date = State(initialValue: Day.date(store.day))
    }

    /// Open Food Facts has no serving size for about one product in five.
    private var asksServing: Bool { entry == nil && food.source == "off" && food.measures.isEmpty }
    private var measures: [Measure] { serving.flatMap { $0 > 0 ? [.serving($0)] : nil } ?? food.measures }
    private var units: [Measure] { [Measure(name: "g", grams: 1)] + measures }
    private var grams: Double { (qty ?? 0) * (units.first { $0.name == unit }?.grams ?? 0) }

    var body: some View {
        Fields {
            Section {
                HStack(spacing: 12) {
                    SourceIcon(source: food.source)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(food.name).font(.headline)
                        if let brand = food.brand { Text(brand).font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
                MacroDonut(amount: amount)
            } footer: {
                if let line { Text("The recipe says: \(line.text)") }
            }
            Section {
                TextField("Amount", value: $qty, format: .number).keyboardType(.decimalPad)
                Picker("Unit", selection: $unit) {
                    ForEach(units, id: \.name) { Text($0.name).tag($0.name) }
                }.menu()
                if unit != "g" { LabeledContent("Weight", value: format(grams.rounded(), "g")) }
                if asksServing {
                    LabeledContent("One serving") {
                        HStack {
                            TextField("On the package", value: $serving, format: .number)
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).foregroundStyle(.ink)
                                .accessibilityLabel("In grams")
                            Text("g")
                        }
                    }
                }
            } header: {
                Text("Amount")
            } footer: {
                if asksServing { Text("This product came without a serving size. Type it once and it's remembered.") }
            }
            .onChange(of: serving) {
                guard let m = measures.first else { (qty, unit) = (100, "g"); return }
                if unit == "g" { qty = 1 }
                unit = m.name
            }
            if pick == nil {
                Section {
                    MealPicker(meal: $meal)
                    DatePicker("Day", selection: $date, displayedComponents: .date).tint(.track)
                }
            }
            Section {
                ForEach(["kcal", "protein", "carbs", "fat", "fibre", "satFat", "sodium"], id: \.self) { key in
                    NutrientRow(key: key, amount: amount(key), target: store.target(key, on: Day.string(date)))
                }
                NavigationLink {
                    MicrosView(totals: Totals([Ingredient(ref: food.ref, name: food.name, qty: grams, unit: "g", unitGrams: 1,
                                                          per100: food.per100)]),
                               targets: store.targets)
                } label: {
                    Label("All nutrients", systemImage: "list.bullet.rectangle")
                }
            } header: {
                Text("In this amount, of your daily targets")
            } footer: {
                Text(credit)
            }
            if let entry { DeleteEntry { store.delete(entry); done() } }
        }
        .page(pick != nil ? "Ingredient" : entry == nil ? "Log" : "Edit")
        .toolbar {
            if entry != nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: done) }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(pick != nil ? "Add" : entry == nil ? "Log" : "Save", action: save).disabled(grams <= 0)
            }
        }
    }

    private func amount(_ key: String) -> Double? { food.per100[key].map { $0 * grams / 100 } }

    private var credit: String {
        switch food.source {
        case "cnf": (FoodFile.fullName(food.ref).map { "“\($0)” in" } ?? "From") + " the Canadian Nutrient File 2026, Health Canada (Open Government Licence – Canada)."
        case "off": "From Open Food Facts (Open Database License). Correct it in Settings, My foods."
        case "recipe": "Calculated from the recipe's ingredients."
        case "quick": "Added without a food, so only what you gave is known."
        default: "Entered by hand. Correct it in Settings, My foods."
        }
    }

    private func save() {
        let m = units.first { $0.name == unit }!
        if measures != food.measures {
            var known = food
            known.measures = measures
            store.saveFood(known, id: String(food.ref.dropFirst(5)))
        }
        if let pick {
            pick(Ingredient(ref: food.ref, name: food.name, brand: food.brand, qty: qty ?? 0, unit: m.name,
                            unitGrams: m.grams, per100: food.per100))
            return done()
        }
        let now = Date.now
        var e = entry ?? Entry(id: UUID().uuidString, date: "", meal: meal, ref: food.ref, name: food.name, brand: food.brand,
                               qty: 0, unit: "", unitGrams: 0, per100: food.per100, createdAt: now, updatedAt: now)
        e.date = Day.string(date); e.meal = meal; e.qty = qty ?? 0; e.unit = m.name; e.unitGrams = m.grams; e.updatedAt = now
        store.save(e)
        if entry == nil { store.day = e.date }
        done()
    }
}

struct MealPicker: View {
    @Binding var meal: Meal

    var body: some View {
        Picker("Meal", selection: $meal) {
            ForEach(Meal.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .segmented()
    }
}

/// The last section when editing an entry.
struct DeleteEntry: View {
    let delete: () -> Void
    @State private var confirm = false

    var body: some View {
        Section { Button("Delete entry", role: .destructive) { confirm = true } }
            .confirmationDialog("Delete this entry?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: delete)
            }
    }
}

/// A nutrient typed in. Empty means unknown.
struct NutrientField: View {
    let key: String
    @Binding var value: Double?
    var prompt = ""

    var body: some View {
        let n = FoodFile.nutrient(key)
        HStack {
            Text(n.name)
            TextField(prompt, value: $value, format: .number)
                .accessibilityLabel(n.name).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            Text(n.unit).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
        }
    }
}

/// Calories and macros without a food: a meal out, or anything you can only estimate. Also edits one.
struct QuickAddView: View {
    let store: Store
    let entry: Entry?
    let done: () -> Void
    @State private var name: String
    @State private var values: [String: Double]
    @State private var meal: Meal
    @State private var date: Date

    init(store: Store, entry: Entry?, meal: Meal? = nil, done: @escaping () -> Void) {
        self.store = store; self.entry = entry; self.done = done
        _name = State(initialValue: entry.map { $0.name == QuickAdd.name ? "" : $0.name } ?? "")
        var values = entry.map { e in e.per100.mapValues { round3($0 * e.grams / 100) } } ?? [:]   // logged again as 2 servings: both
        if let v = values["kcal"], v == QuickAdd.kcal(values) { values["kcal"] = nil }   // counted from the macros: keep it so
        _values = State(initialValue: values)
        _meal = State(initialValue: entry?.meal ?? meal ?? Meal.at(.now))
        _date = State(initialValue: Day.date(entry?.date ?? store.day))
    }

    private var kcal: Double? { values["kcal"] ?? QuickAdd.kcal(values) }

    var body: some View {
        Fields {
            Section { TextField("What was it? (optional)", text: $name) }
            Section {
                ForEach(["kcal", "protein", "carbs", "fat"], id: \.self) { key in
                    NutrientField(key: key, value: $values[key],
                                  prompt: key == "kcal" ? kcal.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "" : "")
                }
            } footer: {
                Text("Leave calories empty to count them from the macros: 4 per gram of protein and carbs, 9 per gram of fat. Anything not given counts as unknown.")
            }
            Section {
                MealPicker(meal: $meal)
                DatePicker("Day", selection: $date, displayedComponents: .date).tint(.track)
            }
            if let entry { DeleteEntry { store.delete(entry); done() } }
        }
        .page(entry == nil ? "Quick add" : "Edit quick add")
        .toolbar {
            if entry != nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: done) }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(entry == nil ? "Log" : "Save", action: save).disabled((kcal ?? 0) <= 0)
            }
        }
    }

    private func save() {
        var amounts = values
        amounts["kcal"] = kcal
        let trimmed = name.trimmingCharacters(in: .whitespaces), now = Date.now
        let e = QuickAdd.entry(id: entry?.id ?? UUID().uuidString, name: trimmed.isEmpty ? QuickAdd.name : trimmed, amounts: amounts,
                               meal: meal, day: Day.string(date), created: entry?.createdAt ?? now, now: now)
        store.save(e)
        if entry == nil { store.day = e.date }
        done()
    }
}

/// The iPhone's own camera screen, for one photo.
struct Camera: UIViewControllerRepresentable {
    let onPhoto: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let vc = UIImagePickerController()
        vc.sourceType = .camera
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPhoto: onPhoto, close: dismiss) }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onPhoto: (Data) -> Void, close: DismissAction
        init(onPhoto: @escaping (Data) -> Void, close: DismissAction) { self.onPhoto = onPhoto; self.close = close }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let photo = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9) { onPhoto(photo) }
            close()
        }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { close() }
    }
}

/// A product's Nutrition Facts label: read from a photo or typed in, once for an unknown barcode, which is then known on
/// every later scan, or corrected for a food you already have (`editing`).
struct LabelView: View {
    let store: Store
    let code: String
    let prefill: Food?
    let editing: Bool
    let done: (Food) -> Void
    @State private var name: String
    @State private var brand: String
    @State private var serving = ""
    @State private var servingAmount: Double?
    @State private var ml = false
    @State private var values: [String: Double] = [:]
    @State private var shownFor = 100.0         // the grams `values` are for, while a food has no serving yet
    @State private var camera = false
    @State private var picked: PhotosPickerItem?
    @State private var reading = false
    @State private var photographed = false     // the numbers come from a photo, so they need a check
    @State private var photoNote = "The photo is read on this iPhone, with no connection, and isn't kept."

    /// The 13 values on a Canadian Nutrition Facts table, per serving.
    private static let label = ["kcal", "fat", "satFat", "transFat", "carbs", "fibre", "sugars", "protein",
                                "cholesterol", "sodium", "potassium", "calcium", "iron"]

    init(store: Store, code: String, prefill: Food?, editing: Bool = false, done: @escaping (Food) -> Void) {
        self.store = store; self.code = code; self.prefill = prefill; self.editing = editing; self.done = done
        _name = State(initialValue: prefill.map { $0.name.hasPrefix("Product ") ? "" : $0.name } ?? "")
        _brand = State(initialValue: prefill?.brand ?? "")
        // What's known already, per serving; a food with no serving is shown per 100 g.
        let m = prefill?.measures.first ?? (editing ? Measure(name: "", grams: 100) : nil)
        guard let prefill, let m else { return }
        _servingAmount = State(initialValue: m.grams)
        _ml = State(initialValue: m.name.lowercased().contains(#/\d\s*ml\b/#))
        let size = m.name.replacing(#/\s*\([^)]*\)\s*$/#, with: "")          // "2 slices (40 g)": the size has its own field
        _serving = State(initialValue: size.wholeMatch(of: #/[\d.,]+\s*(g|ml|mL)/#) != nil || size == "1 serving" ? "" : size)
        _values = State(initialValue: Self.values(prefill, in: m.grams))
    }

    private static func values(_ food: Food, in grams: Double) -> [String: Double] {
        food.per100.filter { label.contains($0.key) }.mapValues { round3($0 * grams / 100) }
    }

    var body: some View {
        Fields {
            Section {
                TextField("Name", text: $name)
                TextField("Brand (optional)", text: $brand)
            } footer: {
                Text(editing ? "Days already logged and saved recipes keep the numbers they had."
                             : "Barcode \(code) isn't known yet. Add its label once and it's recognized from then on.")
            }
            Section {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button(action: openCamera) { Label("Take a photo of the label", systemImage: "camera") }
                }
                PhotosPicker(selection: $picked, matching: .images) { Label("Choose a photo of it", systemImage: "photo") }
                if reading { ProgressView("Reading the label…") }
            } header: {
                Text("Fill in from a photo")
            } footer: {
                Text(photoNote)
            }
            .disabled(reading)
            Section("Serving size, as on the label") {
                TextField("Description (optional), e.g. 2 slices", text: $serving)
                HStack {
                    TextField("Amount", value: $servingAmount, format: .number).keyboardType(.decimalPad)
                    Picker("Unit", selection: $ml) { Text("g").tag(false); Text("mL").tag(true) }
                        .segmented().frame(width: 110)
                }
            }
            .onChange(of: servingAmount) {
                // Known per 100 g only: giving it a serving changes what's shown, not the food, until you change a line.
                guard editing, let prefill, prefill.measures.isEmpty, let g = servingAmount, g > 0,
                      values == Self.values(prefill, in: shownFor) else { return }
                values = Self.values(prefill, in: g)
                shownFor = g
            }
            Section {
                if photographed, let doubt = LabelReader.doubt(values, amount: servingAmount) {
                    Label(doubt, systemImage: "exclamationmark.triangle").labelStyle(.titleAndIcon).foregroundStyle(hue("kcal", text: true))
                }
                ForEach(Self.label, id: \.self) { NutrientField(key: $0, value: $values[$0], prompt: photographed ? "Not found" : "") }
            } header: {
                Text("Per serving")
            } footer: {
                Text("Leave a line empty if the label doesn't list it: it counts as unknown, not zero.")
            }
        }
        .page(editing ? "Edit food" : "New product")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (servingAmount ?? 0) <= 0 || values["kcal"] == nil)
            }
        }
        .fullScreenCover(isPresented: $camera) { Camera { photo in Task { await fill(from: photo) } }.ignoresSafeArea() }
        .task(id: picked) {
            guard let picked else { return }
            if let photo = try? await picked.loadTransferable(type: Data.self) { await fill(from: photo) }
            else { photoNote = "That photo couldn't be opened. If it's in iCloud, it has to be downloaded first." }
            self.picked = nil           // so the same photo can be picked again
        }
    }

    private func openCamera() {
        Task {
            if await AVCaptureDevice.requestAccess(for: .video) { camera = true }
            else { photoNote = "The camera is off for Forkstead. Allow it in the iPhone's Settings, or choose a photo." }
        }
    }

    private func fill(from photo: Data) async {
        reading = true
        let read = await LabelReader.read(photo)
        reading = false
        defer { AccessibilityNotification.Announcement(photoNote).post() }
        guard let read else {
            photoNote = "No nutrition label could be read there. Fill the picture with the label, straight on and in good light."
            return
        }
        // The first photo replaces what's here. The next ones add what it missed, unless they show another serving size.
        if !photographed || (servingAmount != nil && read.amount != nil && read.amount != servingAmount) {
            (values, serving, servingAmount) = ([:], "", nil)
        }
        photographed = true
        values.merge(read.values) { old, _ in old }         // it may have been corrected by hand
        if servingAmount == nil, let amount = read.amount { (serving, servingAmount, ml) = (read.serving, amount, read.ml) }
        photoNote = "Found \(values.count) of \(Self.label.count) lines. Check them against the label before you save."
            + (servingAmount == nil ? " The serving size wasn't readable, so type it in." : "")
            + (values.count < Self.label.count ? " Another photo adds what's missing." : "")
    }

    private func save() {
        // ponytail: mL counted as grams (density 1); fine for most drinks, off for oils and syrups.
        let g = servingAmount!
        let size = "\(g.formatted()) \(ml ? "mL" : "g")"
        let trimmed = serving.trimmingCharacters(in: .whitespaces)
        let brand = brand.trimmingCharacters(in: .whitespaces)
        let food = Food(ref: "food:" + code, name: name.trimmingCharacters(in: .whitespaces), brand: brand.isEmpty ? nil : brand,
                        per100: prefill?.per100 ?? [:], measures: prefill?.measures ?? [], source: "app")
            .relabelled(values, keys: Self.label,
                        serving: Measure(name: "\(trimmed.isEmpty ? "1 serving" : trimmed) (\(size))", grams: g))
        done(store.saveFood(food, id: code))
    }
}
