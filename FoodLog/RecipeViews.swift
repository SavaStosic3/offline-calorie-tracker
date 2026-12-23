import PhotosUI
import SwiftUI

extension Starter {
    static let all: [Starter] = try! JSONDecoder().decode(
        [Starter].self, from: Data(contentsOf: Bundle.main.url(forResource: "starters", withExtension: "json")!))
}

extension Recipe {
    /// Your photo of the dish or, for a starter recipe, the one that comes with the app (named as the recipe).
    var image: UIImage? { photo.flatMap(UIImage.init(data:)) ?? stock }
    var stock: UIImage? { UIImage(named: name + ".jpg") }
}

extension UIImage {
    /// A JPEG at most `side` pixels on its longer side.
    // ponytail: photos live in the recipes' file, which is written whole, so they stay small; give them their own files for full size.
    func jpeg(side: CGFloat = 600) -> Data? {
        let s = min(1, side / max(size.width, size.height))
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        let box = CGRect(x: 0, y: 0, width: (size.width * s).rounded(), height: (size.height * s).rounded())
        return UIGraphicsImageRenderer(size: box.size, format: f).image { _ in draw(in: box) }.jpegData(compressionQuality: 0.7)
    }
}

/// Your recipes by category: make, import, edit, duplicate or delete them, and add them to the grocery list with the cart.
/// They're logged from here, or from search and recent foods like any food.
struct RecipesView: View {
    let store: Store
    @State private var paste = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var draft: Draft?
    @FocusState private var pasting: Bool

    var body: some View {
        NavigationStack {
            Rows {
                NavigationLink(value: "new") { Label("New recipe", systemImage: "plus") }
                Section {
                    TextField("Paste a recipe link or its ingredient list", text: $paste, axis: .vertical)
                        .lineLimit(1...8).textInputAutocapitalization(.never).autocorrectionDisabled().focused($pasting)
                    Button { Task { await importRecipe() } } label: {
                        if busy { ProgressView() } else { Label("Import", systemImage: "square.and.arrow.down") }
                    }
                    .disabled(busy || paste.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let problem { Text(problem).foregroundStyle(.secondary) }
                } header: {
                    Text("Import")
                } footer: {
                    Text("You check each ingredient before saving.")
                }
                let groups = Dictionary(grouping: store.recipes.values, by: \.category)
                ForEach(Meal.allCases.map(Optional.some) + [nil], id: \.self) { c in
                    if let rs = groups[c] {
                        Section {
                            ForEach(rs.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { r in
                                NavigationLink(value: r) {
                                    HStack(alignment: .top) {
                                        RecipeCard(recipe: r)
                                        Spacer()
                                        let on = store.groceries.recipes[r.id] != nil
                                        Button { store.editGroceries { $0.recipes[r.id] = on ? nil : 1 } } label: {
                                            Image(systemName: on ? "cart.fill" : "cart.badge.plus").font(.title3).foregroundStyle(on ? .accent : .sub)
                                                .frame(width: 44, height: 44)
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                }
                                // VoiceOver reads the row as one button, so the cart is an action on it.
                                .accessibilityAction(named: store.groceries.recipes[r.id] != nil ? "Take off the grocery list" : "Add to the grocery list") {
                                    store.editGroceries { $0.recipes[r.id] = $0.recipes[r.id] == nil ? 1 : nil }
                                }
                            }
                        } header: {
                            Text(c?.title ?? "Other").font(.headline).foregroundStyle(.ink).textCase(nil)
                        }
                    }
                }
                let missing = Starter.all.filter { s in !store.recipes.values.contains { $0.id == s.id || $0.name == s.name } }
                if !missing.isEmpty {
                    Section {
                        Button { store.save(missing.map { $0.recipe(FoodFile.food) }) } label: {
                            Label("Bring back \(missing.count) deleted \(missing.count == 1 ? "recipe" : "recipes")", systemImage: "arrow.uturn.backward")
                        }
                    } footer: {
                        Text("Recipes that came with the app.")
                    }
                }
            }
            .page("Recipes")
            .navigationDestination(item: $draft) { RecipeView(store: store, recipe: nil, draft: $0) }
            // Not in their rows: another theme makes those anew, and an open recipe may hold unsaved changes.
            .navigationDestination(for: Recipe.self) { RecipeView(store: store, recipe: $0) }
            .navigationDestination(for: String.self) { _ in RecipeView(store: store, recipe: nil) }
        }
    }

    /// A link: the recipe on that page. Anything else: an ingredient list.
    private func importRecipe() async {
        let s = paste.trimmingCharacters(in: .whitespacesAndNewlines)
        problem = nil
        pasting = false     // or the keyboard covers the answer, and comes back after saving
        guard let url = RecipeImport.link(s) else {
            let t = RecipeImport.text(s)
            if t.lines.isEmpty { problem = "No ingredient lines found." } else { draft = Draft(t, source: nil); paste = "" }
            return
        }
        busy = true
        defer { busy = false }
        do {
            let (data, resp) = try await URLSession.private.data(for: URLRequest(url: url, timeoutInterval: 15))
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status) else {
                problem = "That site doesn't let apps read its pages (\(status)). Copy the ingredient list from it and paste that here instead."
                return
            }
            guard let t = RecipeImport.page(String(decoding: data, as: UTF8.self)), !t.lines.isEmpty else {
                problem = "No recipe found on that page. Copy the ingredient list from it and paste that here instead."
                return
            }
            draft = Draft(t, source: url.absoluteString)
            paste = ""
        } catch {
            problem = "The page didn't load. Check the link and your connection."
        }
    }

}

/// An imported recipe before you check it: lines with a food and an amount are ingredients, the rest wait in `check`.
struct Draft: Hashable {
    struct Check: Hashable { var line: IngredientLine; var guess: Food? }
    var recipe: Recipe
    var check: [Check] = []

    init(_ t: RecipeText, source: String?) {
        recipe = Recipe(id: UUID().uuidString, name: t.name, servings: 4,
                        notes: source.map { "From \($0)" } ?? "")
        for text in t.lines {
            let l = RecipeImport.line(text)
            let food = RecipeImport.match(l.name, in: FoodFile.searchItems).flatMap(FoodFile.food)
            if let food, let a = RecipeImport.amount(l, food) {
                recipe.ingredients.append(Ingredient(ref: food.ref, name: food.name, qty: a.qty, unit: a.unit,
                                                     unitGrams: a.unitGrams, per100: food.per100, note: text))
            } else {
                check.append(Check(line: l, guess: food))
            }
        }
        recipe.servings = t.servings(total: Totals(recipe.ingredients).kcal)
    }
}

/// Make, edit or log a recipe. Its nutrition per serving and per 100 g follows the ingredients as you change them.
struct RecipeView: View {
    let store: Store
    let isNew: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var r: Recipe
    @State private var steps: String             // edited as text, saved as a list
    @State private var tags: String
    @State private var check: [Draft.Check]      // an imported recipe's lines still to check
    @State private var choosing: Choice?
    @State private var confirmDelete = false
    @State private var picked: PhotosPickerItem?
    @State private var confirmDiscard = false
    @State private var logging = false
    @State private var logged = false
    @State private var original: Recipe?         // as opened, to tell whether anything changed; nil for an import

    /// What the add sheet is for: a new ingredient, another food for ingredient i, or line i of `check`.
    private enum Target { case add, swap(Int), check(Int) }
    private struct Choice: Identifiable { let id = UUID(); let target: Target }

    init(store: Store, recipe: Recipe?, draft: Draft? = nil) {
        self.store = store
        isNew = recipe == nil
        let r = draft?.recipe ?? recipe ?? Recipe(id: UUID().uuidString, name: "", servings: 4)
        _original = State(initialValue: draft == nil ? r : nil)
        _r = State(initialValue: r)
        _steps = State(initialValue: r.steps?.joined(separator: "\n\n") ?? "")
        _tags = State(initialValue: r.tags?.joined(separator: ", ") ?? "")
        _check = State(initialValue: draft?.check ?? [])
    }

    var body: some View {
        let food = r.food
        let serving = food.measures.first?.grams ?? 0
        let image = r.image ?? original?.stock     // a starter's photo survives a new name
        Fields {
            if !isNew {
                Section {
                    Button { logging = true } label: {
                        Label(logged ? "Logged" : "Log this recipe", systemImage: logged ? "checkmark.circle.fill" : "plus.circle.fill")
                    }
                    .disabled(changed || food.per100.isEmpty)
                } footer: {
                    if changed { Text("Save your changes to log it.") }
                }
            }
            Section {
                if let img = image {
                    Image(uiImage: img).resizable().scaledToFill()
                        .frame(height: 200).frame(maxWidth: .infinity).clipped()
                        .listRowInsets(EdgeInsets())
                }
                PhotosPicker(selection: $picked, matching: .images) {
                    Label(image == nil ? "Add photo" : "Change photo", systemImage: "photo")
                }
                if r.photo != nil { Button("Remove photo", role: .destructive) { r.photo = nil } }
            }
            .onChange(of: picked) { _, item in
                Task {
                    if let d = try? await item?.loadTransferable(type: Data.self) { r.photo = UIImage(data: d)?.jpeg() }
                }
            }

            Section {
                TextField("Name", text: $r.name)
                LabeledContent("Servings") {
                    TextField("Servings", value: $r.servings, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).foregroundStyle(.ink)
                }
                LabeledContent("Cooked weight") {
                    HStack {
                        TextField("optional", value: $r.cookedGrams, format: .number)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).foregroundStyle(.ink)
                        Text("g").foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("Weigh the cooked dish to log it by the grams you eat. Without it, the ingredients' raw weight is used.")
            }

            Section {
                Picker("Category", selection: $r.category) {
                    Text("None").tag(Meal?.none)
                    ForEach(Meal.allCases, id: \.self) { Text($0.title).tag(Meal?.some($0)) }
                }.menu()
                LabeledContent("Serving") { TextField("e.g. 2 muffins", text: text(\.serving)).multilineTextAlignment(.trailing).foregroundStyle(.ink) }
                LabeledContent("Time") { TextField("e.g. 25 min", text: text(\.time)).multilineTextAlignment(.trailing).foregroundStyle(.ink) }
                LabeledContent("Tags") { TextField("separated by commas", text: $tags).multilineTextAlignment(.trailing).foregroundStyle(.ink) }
            }

            if !check.isEmpty {
                Section {
                    ForEach(check.indices, id: \.self) { j in
                        Button { choosing = Choice(target: .check(j)) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(check[j].line.text)
                                Text(check[j].guess.map { "\($0.name) · how much?" } ?? "No match found")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .tint(.ink)
                    }
                    .onDelete { check.remove(atOffsets: $0) }
                } header: {
                    Text("To check")
                } footer: {
                    Text("Tap a line to choose its food and amount, or swipe it away. Lines left here aren't saved.")
                }
            }

            Section {
                ForEach(r.ingredients.indices, id: \.self) { i in
                    let g = r.ingredients[i]
                    VStack(alignment: .leading, spacing: 4) {
                        Button { choosing = Choice(target: .swap(i)) } label: { Text(g.name).multilineTextAlignment(.leading).foregroundStyle(.accent) }
                            .buttonStyle(.borderless)
                        if let note = g.note { Text(note).font(.caption).foregroundStyle(.secondary) }
                        HStack {
                            TextField("Amount", value: qty(i), format: .number).keyboardType(.decimalPad).frame(width: 70)
                            Text(g.unit == "g" ? "g" : "× \(g.unit)").foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            Text(g.amount("kcal").map { format($0.rounded(), "kcal") } ?? "– kcal").foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { r.ingredients.remove(atOffsets: $0) }
                Button { choosing = Choice(target: .add) } label: { Label("Add ingredient", systemImage: "plus") }
            } header: {
                Text("Ingredients")
            } footer: {
                if r.ingredients.contains(where: { $0.note?.contains("(scan") == true }) {
                    Text("Tap a food to change it. One marked “scan” stands in for a packaged product: tap it and scan yours for its exact numbers.")
                } else if !r.ingredients.isEmpty {
                    Text("Tap a food to change it.")
                }
            }

            Section {
                if serving > 0 && !r.ingredients.isEmpty {
                    Grid(alignment: .trailing, verticalSpacing: 8) {
                        GridRow {
                            Text("").gridColumnAlignment(.leading)
                            Text("Serving"); Text("100 g")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        ForEach(Nutrients.glance, id: \.self) { key in
                            let n = FoodFile.nutrient(key)
                            GridRow {
                                Text(n.name)
                                Text(food.per100[key].map { format($0 * serving / 100, n.unit) } ?? "unknown")
                                Text(food.per100[key].map { format($0, n.unit) } ?? "unknown")
                            }
                            .foregroundStyle(food.per100[key] == nil ? .secondary : .primary)
                        }
                    }
                } else {
                    Text("Add ingredients and the number of servings.").foregroundStyle(.secondary)
                }
            } header: {
                Text("Nutrition")
            } footer: {
                if serving > 0 && !r.ingredients.isEmpty {
                    Text("A serving is \(format(serving.rounded(), "g")) of \(format(r.weight.rounded(), "g")). Each ingredient keeps the numbers it had when added, and days already logged keep theirs.")
                }
            }

            Section("Steps") {
                // A text editor takes Return as a new line but doesn't grow, so a copy of its text underneath sets its height.
                ZStack(alignment: .topLeading) {
                    Text(steps.isEmpty ? "One step per line" : steps)
                        .foregroundStyle(steps.isEmpty ? Color(.placeholderText) : .clear)
                        .padding(.vertical, 8).padding(.horizontal, 5)
                    TextEditor(text: $steps).scrollContentBackground(.hidden)
                }
            }

            Section("Notes") {
                TextField("Notes (optional)", text: $r.notes, axis: .vertical).lineLimit(3...)
            }

            if !isNew {
                Section {
                    Button("Duplicate") {
                        var copy = final
                        copy.id = UUID().uuidString
                        copy.name += " (copy)"
                        copy.photo = copy.photo ?? original?.stock?.jpeg()
                        store.save(copy)
                        dismiss()
                    }
                    Button("Delete recipe", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Duplicate saves a copy with the changes on this screen and leaves this recipe as it was.")
                }
                .confirmationDialog("Delete this recipe? Days already logged keep their numbers.",
                                    isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) { store.delete(r); dismiss() }
                }
            }
        }
        .page(isNew ? "New recipe" : "Recipe")
        .navigationBarBackButtonHidden(changed)
        .toolbar {
            if changed {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { confirmDiscard = true }
                        .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                            Button("Discard", role: .destructive) { dismiss() }
                            Button("Keep editing", role: .cancel) {}
                        }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { store.save(final); dismiss() }
                    .disabled(r.name.trimmingCharacters(in: .whitespaces).isEmpty || r.servings <= 0 || r.ingredients.isEmpty)
            }
        }
        .sheet(isPresented: $logging) {
            NavigationStack {
                LogView(store: store, food: food, entry: nil) { logging = false; logged = true }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { logging = false } } }
            }
        }
        .sheet(item: $choosing) { c in
            AddSheet(store: store, start: .search, query: query(c.target), line: line(c.target), guess: guess(c.target)) { pick($0, c.target) }
        }
    }

    private var changed: Bool {
        guard let o = original else { return true }
        return r != o || steps != o.steps?.joined(separator: "\n\n") ?? "" || tags != o.tags?.joined(separator: ", ") ?? ""
    }

    /// The recipe as it will be saved: steps one per line, tags split at commas.
    private var final: Recipe {
        var f = r
        let st = steps.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let tg = tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        f.steps = st.isEmpty ? nil : st
        f.tags = tg.isEmpty ? nil : tg
        if f.photo == nil, f.image == nil { f.photo = original?.stock?.jpeg() }   // renamed: it no longer finds the app's photo by name
        return f
    }

    /// A text field for an optional detail: empty means not set.
    private func text(_ k: WritableKeyPath<Recipe, String?>) -> Binding<String> {
        Binding(get: { r[keyPath: k] ?? "" }, set: { r[keyPath: k] = $0.isEmpty ? nil : $0 })
    }

    /// The recipe's words for a choice. Swapping keeps the ingredient's weight, so the new food starts at the same grams.
    private func line(_ t: Target) -> IngredientLine? {
        switch t {
        case .add: return nil
        case .swap(let i):
            guard r.ingredients.indices.contains(i), let note = r.ingredients[i].note else { return nil }
            var l = RecipeImport.line(note.components(separatedBy: " · ")[0])
            l.text = note; l.grams = r.ingredients[i].grams
            return l
        case .check(let j): return check.indices.contains(j) ? check[j].line : nil
        }
    }

    /// Search starts with the line's food ("tamari or soy sauce" searches for "tamari").
    private func query(_ t: Target) -> String { line(t)?.name.components(separatedBy: " or ").first ?? "" }

    private func guess(_ t: Target) -> Food? {
        guard case .check(let j) = t, check.indices.contains(j) else { return nil }
        return check[j].guess
    }

    private func pick(_ g: Ingredient, _ t: Target) {
        var g = g
        switch t {
        case .add:
            r.ingredients.append(g)
        case .swap(let i) where r.ingredients.indices.contains(i):
            g.note = r.ingredients[i].note?.replacingOccurrences(of: #" \(scan the \w+\)"#, with: "", options: .regularExpression)
            r.ingredients[i] = g
        case .check(let j) where check.indices.contains(j):
            g.note = check[j].line.text
            r.ingredients.append(g); check.remove(at: j)
        default: break
        }
    }

    /// An ingredient's amount, safe while a row is being deleted.
    private func qty(_ i: Int) -> Binding<Double> {
        Binding(get: { r.ingredients.indices.contains(i) ? r.ingredients[i].qty : 0 },
                set: { if r.ingredients.indices.contains(i) { r.ingredients[i].qty = $0 } })
    }
}
