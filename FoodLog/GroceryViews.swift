import SwiftUI

/// What to buy: the ingredients of the recipes you picked with the cart, added up by food, and items you typed in.
/// Tap a line to tick it off; ticked lines drop to the bottom.
struct GroceriesView: View {
    let store: Store
    @State private var item = ""
    @State private var confirmClear = false
    @FocusState private var typing: Bool

    var body: some View {
        let g = store.groceries
        let lines = GroceryList.lines(g, store.recipes)
        let picked = g.recipes.keys.compactMap { store.recipes[$0] }.sorted { $0.name < $1.name }
        NavigationStack {
            Rows {
                Section {
                    TextField("Add an item", text: $item)
                        .focused($typing).submitLabel(.done).onSubmit(add)
                    ForEach(lines) { l in
                        Button { toggle(l.id) } label: { GroceryRow(line: l) }
                            .tint(.ink)
                            .accessibilityAddTraits(l.done ? .isSelected : [])
                            .swipeActions {
                                if l.typed {
                                    Button("Delete", role: .destructive) {
                                        store.editGroceries { $0.items.removeAll { "item:" + $0 == l.id }; $0.done.removeAll { $0 == l.id } }
                                    }
                                    .tint(.red)   // the row's tint would make it black
                                }
                            }
                    }
                } header: {
                    Text("To buy")
                } footer: {
                    if lines.isEmpty { Text("Tap the cart on a recipe in Recipes, or type an item above.") }
                }

                if !picked.isEmpty {
                    Section {
                        ForEach(picked) { r in
                            let b = g.recipes[r.id] ?? 1
                            Stepper(value: Binding(get: { b }, set: { v in store.editGroceries { $0.recipes[r.id] = v } }), in: 1...9) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.name)
                                    Text((b > 1 ? "×\(b) · " : "") + { $0 == 1 ? "1 serving" : "\($0.formatted()) servings" }(r.servings * Double(b)))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { offsets in
                            let ids = offsets.map { picked[$0].id }
                            store.editGroceries { g in ids.forEach { g.recipes[$0] = nil } }
                        }
                    } header: {
                        Text("From recipes")
                    } footer: {
                        Text("Set more batches for meal prep. Swipe a recipe to take it off.")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .page("Groceries")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear") { confirmClear = true }.disabled(lines.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    let text = GroceryList.text(lines)
                    ShareLink(item: text) { Image(systemName: "square.and.arrow.up") }.disabled(text.isEmpty)
                }
            }
            .confirmationDialog("Clear the grocery list? Your recipes stay as they are.", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear list", role: .destructive) { store.editGroceries { $0 = Groceries() } }
            }
        }
    }

    private func add() {
        let t = item.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        store.editGroceries { $0.add(t) }
        item = ""
        typing = true   // ready for the next item; Done on an empty field closes the keyboard
    }

    private func toggle(_ id: String) {
        store.editGroceries { if let i = $0.done.firstIndex(of: id) { $0.done.remove(at: i) } else { $0.done.append(id) } }
    }
}

struct GroceryRow: View {
    let line: GroceryLine
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if theme == .citrus && line.done { Ring(progress: 1, color: hue("protein"), kind: .small).frame(width: 24, height: 24) } else {
                Image(systemName: line.done ? "checkmark.circle.fill" : "circle").font(.system(.title3))
                    .foregroundStyle(line.done ? .accent : .sub)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(line.name).strikethrough(line.done).foregroundStyle(line.done ? .secondary : .primary)
                if !line.done && !line.uses.isEmpty {
                    Text(line.uses.joined(separator: "\n")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if line.grams > 0 {
                Text(GroceryList.weight(line.grams)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
