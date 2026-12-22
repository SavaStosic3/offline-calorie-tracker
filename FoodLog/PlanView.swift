import SwiftUI

/// The row that opens the weight goal.
struct PlanLink: View {
    let store: Store

    var body: some View {
        NavigationLink { PlanView(store: store) } label: {
            LabeledContent {
                Text(store.data.activePlan?.title ?? "Off")
            } label: {
                Label("Weight goal", systemImage: "figure")
            }
        }
    }
}

/// A weight goal: what it asks, and the daily calories and macros that follow. Nothing changes until it's saved.
struct PlanView: View {
    let store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("healthOn") private var healthOn = false
    @State private var plan: Plan
    @State private var looked = false        // Health has been read
    @FocusState private var typing: Bool

    init(store: Store) {
        self.store = store
        var new = Plan()
        new.pounds = Locale.current.measurementSystem == .us
        _plan = State(initialValue: store.data.plan ?? new)
    }

    var body: some View {
        let year = Store.year
        Form {
            Section {
                Picker("Goal", selection: $plan.goal) {
                    ForEach(Plan.Goal.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
                if plan.goal != .maintain {
                    number("Goal weight", weight($plan.goalWeight), unit: plan.pounds ? "lb" : "kg", prompt: "Optional")
                    Picker("Pace", selection: Binding(get: { plan.picked }, set: { plan.pace = $0 })) {
                        ForEach(plan.paces, id: \.self) { Text(plan.paceText($0)).tag($0) }
                    }
                }
            } footer: {
                if plan.reached, plan.goal == .maintain, let w = plan.goalWeight {
                    Text("You reached \(plan.text(w)), so your goal is now to maintain it.")
                }
            }
            result(year)
            if !healthOn {
                Section { HealthToggle(store: store) } footer: { Text("Keeps your weight and activity here up to date.") }
            }
            Section {
                number("Weight", Binding(get: { weight($plan.weight).wrappedValue }, set: { weight($plan.weight).wrappedValue = $0; plan.weighedAt = .now }),
                       unit: plan.pounds ? "lb" : "kg")
                if plan.pounds {
                    HStack {
                        Text("Height")
                        Spacer()
                        field("Feet", inches(feet: true), prompt: "0").frame(width: 34)
                        Text("ft").foregroundStyle(.secondary)
                        field("Inches", inches(feet: false), prompt: "0").frame(width: 34)
                        Text("in").foregroundStyle(.secondary)
                    }
                } else {
                    number("Height", $plan.height, unit: "cm")
                }
                HStack {
                    Text("Birth year")
                    TextField("Birth year", value: $plan.birthYear, format: .number.grouping(.never), prompt: Text("Year"))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing).focused($typing)
                }
                Picker("Sex", selection: $plan.sex) {
                    Text("Female").tag(Plan.Sex.female)
                    Text("Male").tag(Plan.Sex.male)
                    Text("Prefer not to say").tag(Plan.Sex.unsaid)
                }
                if let a = plan.active {
                    LabeledContent("Activity", value: "\(format(a, "kcal")) a day")
                } else {
                    Picker("Activity", selection: $plan.activity) {
                        Text("Mostly sitting").tag(Plan.Activity.low)
                        Text("Lightly active").tag(Plan.Activity.light)
                        Text("Active").tag(Plan.Activity.moderate)
                        Text("Very active").tag(Plan.Activity.high)
                    }
                }
                Picker("Units", selection: $plan.pounds) {
                    Text("kg, cm").tag(false)
                    Text("lb, ft").tag(true)
                }
            } header: {
                Text("About you")
            } footer: {
                if healthOn && looked { Text(fromHealth) }
            }
            if store.data.activePlan != nil {
                Section {
                    Button("Turn off", role: .destructive) {
                        var p = store.data.plan!
                        p.on = false
                        store.save(p)
                        dismiss()
                    }
                } footer: {
                    Text("Your targets stay as they are.")
                }
            }
            Section {
                Link("Calories: Mifflin-St Jeor equation", destination: URL(string: "https://pubmed.ncbi.nlm.nih.gov/2305711/")!)
                Link("Pace: CDC", destination: URL(string: "https://www.cdc.gov/healthy-weight-growth/losing-weight/index.html")!)
                Link("Protein: International Society of Sports Nutrition", destination: URL(string: "https://pubmed.ncbi.nlm.nih.gov/28642676/")!)
            } header: {
                Text("Sources")
            } footer: {
                Text("An estimate for healthy adults, not medical advice. If you're pregnant, or have a health condition or an eating disorder, ask a doctor first.")
            }
        }
        .navigationTitle("Weight goal")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    plan.on = true
                    if plan.goal != .maintain { plan.reached = false }
                    store.save(plan)
                    dismiss()
                }
                .disabled(plan.problem(year) != nil)
            }
            ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { typing = false } }
        }
        .task(id: healthOn) {
            guard let body = await Health.shared.body() else { plan.active = nil; return }
            if store.data.plan == nil { plan.pounds = body.pounds }
            if let w = body.weight { plan.weigh(w.kg, at: w.at) }
            plan.active = body.active
            looked = true
        }
    }

    @ViewBuilder
    private func result(_ year: Int) -> some View {
        Section {
            if let n = plan.numbers(year) {
                LabeledContent("Calories") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(format(n.usual, "kcal")).font(.headline).foregroundStyle(.primary)
                        if plan.active != nil { Text("\(format(n.kcal, "kcal")) + active calories").font(.caption) }
                    }
                }
                LabeledContent("Protein", value: format(n.protein, "g"))
                LabeledContent("Carbs", value: format(n.carbs, "g"))
                LabeledContent("Fat", value: format(n.fat, "g"))
                if let w = plan.weeks(year), let goal = plan.goalWeight {
                    LabeledContent(plan.text(goal), value: "around " + Date.now.addingTimeInterval(w * 7 * 86400).formatted(.dateTime.month(.wide).year()))
                }
            } else {
                Text(plan.problem(year) ?? "").foregroundStyle(.secondary)
            }
        } header: {
            Text(plan.active == nil ? "Your daily goal" : "Your goal on a usual day")
        } footer: {
            if let n = plan.numbers(year) {
                // The calories stop at the least that's safe to suggest, so the weight moves slower than asked.
                if plan.goal == .lose && n.usual == plan.least {
                    Text("\(format(n.usual, "kcal")) is the least we suggest, so you may lose weight more slowly than the pace you chose.")
                } else {
                    Text("Updates with your weight\(plan.active == nil ? "" : " and activity").")
                }
            }
        }
    }

    private var fromHealth: String {
        let weight = plan.weighedAt == .distantPast ? "No weight found in Apple Health." : "Weighed \(plan.weighedAt.formatted(date: .abbreviated, time: .omitted))."
        return weight + (plan.active == nil ? " No activity found in Apple Health, so choose how active you are." : " Activity is your average from Apple Health.")
    }

    private func number(_ name: String, _ value: Binding<Double?>, unit: String, prompt: String = "0") -> some View {
        HStack {
            Text(name)
            field(name, value, prompt: prompt)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private func field(_ name: String, _ value: Binding<Double?>, prompt: String) -> some View {
        TextField(name, value: value, format: .number.precision(.fractionLength(0...1)), prompt: Text(prompt))
            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($typing)
    }

    /// Kilograms, shown in the chosen unit.
    private func weight(_ kg: Binding<Double?>) -> Binding<Double?> {
        let unit = plan.pounds ? Plan.kgPerPound : 1
        return Binding(get: { kg.wrappedValue.map { $0 / unit } }, set: { kg.wrappedValue = $0.map { $0 * unit } })
    }

    /// Centimetres, shown as feet and inches.
    private func inches(feet: Bool) -> Binding<Double?> {
        let all = plan.height.map { ($0 / 2.54).rounded() }, ft = all.map { ($0 / 12).rounded(.down) }
        let rest = all.map { $0.truncatingRemainder(dividingBy: 12) }
        return Binding(get: { feet ? ft : rest }, set: { v in
            plan.height = v == nil && (feet ? rest : ft) ?? 0 == 0 ? nil : ((feet ? v : ft) ?? 0) * 30.48 + ((feet ? rest : v) ?? 0) * 2.54
        })
    }
}
