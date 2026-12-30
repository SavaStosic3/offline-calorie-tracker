import AudioToolbox
import SwiftUI
import UserNotifications

/// A recipe one step at a time, in large type, with the amounts each step needs and timers for its times.
struct CookView: View {
    let recipe: Recipe
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var timers: [Timer] = []     // running, or rung and not put away yet
    @State private var listing = false
    @State private var confirmLeave = false
    @State private var muted = false            // iOS won't tell when the app isn't open

    private struct Timer: Identifiable { let id = UUID().uuidString, step: Int, seconds: Int, ends: Date }

    var body: some View {
        let steps = recipe.steps ?? []
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    ForEach(steps.indices, id: \.self) { Capsule().fill($0 <= step ? Color.accent : .line).frame(height: 5) }
                }
                .padding(.horizontal, 20).padding(.vertical, 8).accessibilityHidden(true)
                TabView(selection: $step) {
                    ForEach(steps.indices, id: \.self) { page($0, steps).tag($0) }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                VStack(spacing: 10) {
                    ForEach(timers) { row($0) }
                    if muted && !timers.isEmpty { Text("Notifications are off, so keep Forkstead open to hear the timer.").font(.footnote).foregroundStyle(.sub) }
                    HStack(spacing: 10) {
                        Button { withAnimation { step -= 1 } } label: { Text("Back").frame(maxWidth: .infinity) }.buttonStyle(.bordered).disabled(step == 0)
                        Button { if step < steps.count - 1 { withAnimation { step += 1 } } else { close() } } label: {
                            Text(step < steps.count - 1 ? "Next" : "Finish").foregroundStyle(.onAccent).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .font(.body.weight(.semibold)).controlSize(.large).buttonBorderShape(.capsule)
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
            }
            .font(.body).foregroundStyle(.ink)
            .background(Color.page.ignoresSafeArea())
            .page(recipe.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(action: close) { Image(systemName: "xmark") }.accessibilityLabel("Close") }
                ToolbarItem(placement: .primaryAction) { Button { listing = true } label: { Image(systemName: "carrot") }.accessibilityLabel("Ingredients") }
            }
        }
        .alert("Stop the timer and leave?", isPresented: $confirmLeave) {
            Button("Stop and leave", role: .destructive, action: leave)
            Button("Keep cooking", role: .cancel) {}
        }
        .sheet(isPresented: $listing) {
            NavigationStack {
                Rows { ForEach(recipe.ingredients.indices, id: \.self) { IngredientLabel(ingredient: recipe.ingredients[$0]) } }
                    .page("Ingredients")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { listing = false } } }
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }      // the screen stays on
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .task(id: timers.isEmpty) {
            // Rings for 20 seconds or until it's put away. With the app closed, the notification rings instead.
            while !timers.isEmpty, !Task.isCancelled {
                if timers.contains(where: { (0..<20).contains(Date.now.timeIntervalSince($0.ends)) }) { AudioServicesPlayAlertSound(1005) }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func page(_ i: Int, _ steps: [String]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Step \(i + 1) of \(steps.count)").font(.subheadline.weight(.semibold)).foregroundStyle(.accent)
                Text(steps[i]).font(.title2).lineSpacing(6)
                ForEach(Cooking.timers(in: steps[i]).filter { s in !timers.contains { $0.step == i && $0.seconds == s } }, id: \.self) { s in
                    Button { start(s, i) } label: { Label("Start timer: \(name(s))", systemImage: "timer") }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
                let needs = Cooking.needs(steps[i], of: recipe.ingredients)
                if !needs.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("For this step").font(.subheadline.weight(.semibold)).foregroundStyle(.sub)
                        ForEach(needs.indices, id: \.self) { IngredientLabel(ingredient: needs[$0]) }
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.card, in: .rect(cornerRadius: 16))
                }
            }
            .padding(20).frame(maxWidth: 600, alignment: .leading).frame(maxWidth: .infinity)
        }
    }

    private func row(_ t: Timer) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { now in
            let left = t.ends.timeIntervalSince(now.date).rounded(.up)
            HStack {
                Button { withAnimation { step = t.step } } label: {
                    Label(left > 0 ? Duration.seconds(left).formatted(.time(pattern: .minuteSecond)) : "Time's up", systemImage: left > 0 ? "timer" : "bell.fill")
                        .font(.headline).monospacedDigit()
                    Text("Step \(t.step + 1)").foregroundStyle(left > 0 ? .sub : .onAccent)
                    Spacer()
                }
                Button { stop([t]) } label: { Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(.rect) }
                    .accessibilityLabel(left > 0 ? "Stop the timer" : "Put the timer away")
            }
            .buttonStyle(.plain).padding(.leading, 16)
            .foregroundStyle(left > 0 ? .ink : .onAccent)
            .background(left > 0 ? Color.card : .accent, in: .rect(cornerRadius: 14))
        }
    }

    private func name(_ seconds: Int) -> String { Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)) }

    private func start(_ seconds: Int, _ i: Int) {
        let t = Timer(step: i, seconds: seconds, ends: .now + Double(seconds))
        withAnimation { timers.append(t) }
        Task {
            let center = UNUserNotificationCenter.current()
            muted = (try? await center.requestAuthorization(options: [.alert, .sound])) != true
            let left = t.ends.timeIntervalSinceNow
            guard !muted, left > 0, timers.contains(where: { $0.id == t.id }) else { return }
            let n = UNMutableNotificationContent()
            n.title = "Time's up: \(recipe.name)"
            n.body = "Step \(i + 1). " + (recipe.steps?[i] ?? "")
            n.sound = .default
            try? await center.add(UNNotificationRequest(identifier: t.id, content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
        }
    }

    private func stop(_ some: [Timer]) {
        let center = UNUserNotificationCenter.current(), ids = some.map(\.id)
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
        withAnimation { timers.removeAll { t in some.contains { $0.id == t.id } } }
    }

    private func close() { if timers.contains(where: { $0.ends > .now }) { confirmLeave = true } else { leave() } }
    private func leave() { stop(timers); dismiss() }
}
