import SwiftUI

/// The diary, recipes, groceries, trends and settings as tabs, sharing one store.
struct MainView: View {
    let store: Store
    @State private var tab = "today"
    @State private var adding: AddRequest?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView(selection: $tab) {
            TodayView(store: store, adding: $adding).tabItem { Label("Diary", systemImage: "fork.knife") }.tag("today")
            RecipesView(store: store).tabItem { Label("Recipes", systemImage: "book") }.tag("recipes")
            GroceriesView(store: store).tabItem { Label("Groceries", systemImage: "cart") }.tag("groceries")
            DashboardView(store: store).tabItem { Label("Trends", systemImage: "chart.xyaxis.line") }.tag("trends")
            SettingsView(store: store).tabItem { Label("Settings", systemImage: "gearshape") }.tag("settings")
        }
        .onChange(of: phase) { if phase == .active { store.rollDay() } }
        // A tap in a widget: forkstead://trends opens a tab, forkstead://add/scan/lunch a way to add food.
        .onOpenURL { url in
            let path = url.pathComponents.dropFirst()
            tab = url.host() == "add" ? "today" : url.host() ?? tab
            if tab == "today" { store.day = Day.string(.now) }
            if url.host() == "add", let start = path.first.flatMap(AddStart.init) {
                adding = AddRequest(start: start, meal: path.dropFirst().first.flatMap(Meal.init))
            }
        }
        // Tapping a number selects it, so typing replaces it.
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { n in
            guard let field = n.object as? UITextField, field.keyboardType == .decimalPad else { return }
            Task { field.selectAll(nil) }
        }
    }
}

struct AddRequest: Identifiable {
    let start: AddStart
    let meal: Meal?
    var id: String { start.rawValue + (meal?.rawValue ?? "") }
}

struct TodayView: View {
    let store: Store
    @Binding var adding: AddRequest?
    @State private var editing: Entry?
    @State private var copying: CopyRequest?
    @State private var calendar = false
    @AppStorage("healthOn") private var healthOn = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List {
                if let error = store.error { Text(error).foregroundStyle(.red) }
                let totals = Totals(store.dayEntries)
                let empty = store.dayEntries.isEmpty
                Section {
                    DaySummary(totals: totals, targets: store.targets, empty: empty,
                               burned: healthOn ? Health.shared.burned[store.day] ?? 0 : 0)
                    NavigationLink {
                        MicrosView(totals: totals, targets: store.targets, empty: empty)
                    } label: {
                        LabeledContent {
                            Text(totals.microsKnown.map { "data for \(percent($0))" } ?? "")
                        } label: {
                            Label("All nutrients", systemImage: "list.bullet.rectangle")
                        }
                    }
                    if store.data.entries.isEmpty && store.data.targets.isEmpty {   // a new user: 2,000 kcal is only a start
                        NavigationLink { TargetsView(store: store) } label: { Label("Set your targets", systemImage: "target") }
                    }
                }
                ForEach(Meal.allCases, id: \.self) { meal in
                    let items = store.dayEntries.filter { $0.meal == meal }
                    Section {
                        ForEach(items) { e in
                            Button { editing = e } label: {
                                EntryRow(entry: e, source: store.food(again: e).source)
                            }
                            .tint(.primary)
                        }
                        .onDelete { $0.map { items[$0] }.forEach(store.delete) }
                        if items.isEmpty {
                            Button { add(.search, to: meal) } label: { Label("Add food", systemImage: "plus") }
                                .foregroundStyle(.secondary)
                            let before = Day.add(-1, to: store.day)
                            let last = store.recent.filter { $0.date == before && $0.meal == meal }
                            if !last.isEmpty {
                                Button { store.copy(last, to: store.day, meal: meal) } label: {
                                    LabeledContent {
                                        Text(format(Totals(last).kcal, "kcal")).monospacedDigit()
                                    } label: {
                                        Label("Same as " + (["Today", "Yesterday"].contains(title(before)) ? title(before).lowercased() : "the day before"),
                                              systemImage: "arrow.counterclockwise")
                                    }
                                }
                                .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        header(meal, items)
                    }
                }
            }
            .contentMargins(.bottom, 80, for: .scrollContent)   // room for the add button
            .overlay(alignment: .bottomTrailing) { addButton }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { dayBar }
                if store.day != Day.string(.now) {
                    ToolbarItem(placement: .topBarTrailing) { Button("Today") { store.day = Day.string(.now) } }
                }
                if !store.dayEntries.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) { copyMenu(store.dayEntries, nil, "day") }
                }
            }
            .sheet(item: $copying) { CopySheet(store: store, request: $0) }
            .task(id: "\(store.day) \(healthOn) \(phase)") {     // again on coming back to the app: the day's burn grows
                if phase == .active { await Health.shared.loadBurned(store.day...store.day) }
            }
            .sheet(item: $adding) { AddSheet(store: store, start: $0.start, meal: $0.meal) }
            .sheet(item: $editing) { e in
                NavigationStack {
                    if e.ref == QuickAdd.ref {
                        QuickAddView(store: store, entry: e) { editing = nil }
                    } else {
                        LogView(store: store, food: store.food(editing: e), entry: e) { editing = nil }
                    }
                }
            }
        }
    }

    /// The meal travels inside the request: a sheet can read a stale copy of separate state.
    private func add(_ start: AddStart, to meal: Meal?) { adding = AddRequest(start: start, meal: meal) }

    private func header(_ meal: Meal, _ items: [Entry]) -> some View {
        HStack(spacing: 8) {
            Image(systemName: meal.icon).foregroundStyle(meal.color).frame(width: 22).accessibilityHidden(true)
            Text(meal.title).font(.headline).foregroundStyle(Color.primary)
            Spacer()
            if !items.isEmpty {
                Text(format(Totals(items).kcal, "kcal")).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(Color.primary)
                copyMenu(items, meal, meal.title.lowercased()).font(.title3)
            }
            Button { add(.search, to: meal) } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                .accessibilityLabel("Add to \(meal.title.lowercased())")
        }
        .textCase(nil)
        .padding(.bottom, 2)
    }

    /// Copy a meal (or, with no meal, the whole day) to today, or to a day you pick.
    private func copyMenu(_ es: [Entry], _ meal: Meal?, _ what: String) -> some View {
        Menu {
            if store.day != Day.string(.now) {
                Button {
                    store.copy(es, to: Day.string(.now), meal: meal)
                    store.day = Day.string(.now)
                } label: { Label("Copy \(what) to today", systemImage: "arrow.turn.down.right") }
            }
            Button { copying = CopyRequest(entries: es, meal: meal) } label: {
                Label("Copy \(what) to another day…", systemImage: "calendar")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Copy \(what)")
    }

    /// "‹ Today ›": the arrows step a day, the title opens a calendar.
    private var dayBar: some View {
        HStack(spacing: 18) {
            Button { store.day = Day.add(-1, to: store.day) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Previous day")
            Button { calendar = true } label: {
                HStack(spacing: 4) { Text(title(store.day)).font(.headline); Image(systemName: "chevron.down").font(.caption2.bold()) }
            }
            .tint(.primary)
            .popover(isPresented: $calendar) {
                DatePicker("Day", selection: Binding(get: { Day.date(store.day) },
                                                     set: { store.day = Day.string($0); calendar = false }),
                           displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().padding().frame(width: 340)
                    .presentationCompactAdaptation(.popover)
            }
            Button { store.day = Day.add(1, to: store.day) } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Next day")
        }
    }

    private var addButton: some View {
        Menu {
            Button { add(.search, to: nil) } label: { Label("Search foods and recipes", systemImage: "magnifyingglass") }
            Button { add(.scan, to: nil) } label: { Label("Scan a barcode", systemImage: "barcode.viewfinder") }
            Button { add(.quick, to: nil) } label: { Label("Quick add calories", systemImage: "bolt") }
        } label: {
            Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(Circle().fill(Color.accentColor).shadow(color: .black.opacity(0.25), radius: 6, y: 3))
        }
        .accessibilityLabel("Add food")
        .padding(20)
    }

    private func title(_ day: String) -> String {
        let d = Day.date(day)
        if Calendar.current.isDateInToday(d) { return "Today" }
        if Calendar.current.isDateInYesterday(d) { return "Yesterday" }
        if Calendar.current.isDateInTomorrow(d) { return "Tomorrow" }
        return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

struct CopyRequest: Identifiable {
    let id = UUID()
    let entries: [Entry]
    let meal: Meal?              // nil: a whole day, each food keeping its meal
}

/// Copies a meal, or a whole day, to the day you pick, then shows that day.
struct CopySheet: View {
    let store: Store
    let request: CopyRequest
    @State private var date: Date
    @State private var meal: Meal
    @Environment(\.dismiss) private var dismiss

    init(store: Store, request: CopyRequest) {
        self.store = store
        self.request = request
        let today = Day.string(.now)
        _date = State(initialValue: Day.date(store.day == today ? Day.add(1, to: today) : today))
        _meal = State(initialValue: request.meal ?? .breakfast)
    }

    var body: some View {
        let n = request.entries.count
        NavigationStack {
            Form {
                Section {
                    DatePicker("Day", selection: $date, displayedComponents: .date).datePickerStyle(.graphical)
                } footer: {
                    Text("\(n) \(n == 1 ? "food" : "foods") · \(format(Totals(request.entries).kcal, "kcal")). Copies use each food's current numbers.")
                }
                if request.meal != nil {
                    Section("Into") {
                        MealPicker(meal: $meal)
                    }
                }
            }
            .navigationTitle(request.meal.map { "Copy \($0.title.lowercased())" } ?? "Copy day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Copy") {
                        let day = Day.string(date)
                        store.copy(request.entries, to: day, meal: request.meal == nil ? nil : meal)
                        store.day = day
                        dismiss()
                    }
                }
            }
        }
    }
}

struct EntryRow: View {
    let entry: Entry
    let source: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SourceIcon(source: source)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name).lineLimit(2)
                if entry.ref != QuickAdd.ref {
                    Text([amountText(entry.qty, entry.unit), entry.brand].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                MacroLine(amount: entry.amount)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(entry.amount("kcal").map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "–")
                    .font(.headline).monospacedDigit()
                Text("kcal").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
