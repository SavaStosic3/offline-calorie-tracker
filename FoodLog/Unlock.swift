import SwiftUI
import StoreKit

/// The App Store version is free for 7 days, then one purchase opens it for good. Apple keeps both records, so they
/// survive deleting the app, and there is still no account.
@Observable
final class Unlock {
    /// Apple's way to do a trial without a subscription: a free purchase whose date starts the clock.
    static let trialID = "forkstead.trial", lifetimeID = "forkstead.lifetime"

    /// Builds made from the source are Debug builds, with nothing to buy. `-paywall YES` turns this on to test it.
    #if DEBUG
    static let applies = UserDefaults.standard.bool(forKey: "paywall")
    #else
    static let applies = true
    #endif

    // The last answer is kept, so the app opens at once and without a connection, and never waits for the App Store.
    private(set) var owned = !applies || UserDefaults.standard.bool(forKey: "owned") {
        didSet { UserDefaults.standard.set(owned, forKey: "owned") }
    }
    private(set) var trialStart = UserDefaults.standard.object(forKey: "trialStart") as? Date {
        didSet { UserDefaults.standard.set(trialStart, forKey: "trialStart") }
    }
    private(set) var now = Date.now
    private(set) var products: [String: Product] = [:]
    private(set) var loading = true     // no answer from the App Store yet
    var notice: String?

    /// Full days or part days left, 0 once it's over, nil before it starts.
    // ponytail: trusts the iPhone's clock, so turning it back stretches the trial. Fine for a $1 app.
    var daysLeft: Int? { trialStart.map { trialDaysLeft(from: $0, now: now) } }
    var open: Bool { owned || (daysLeft ?? 0) > 0 }
    var price: String? { products[Self.lifetimeID]?.displayPrice }

    /// Runs as long as the app does: what's owned now, then purchases approved or refunded later.
    func watch() async {
        guard Self.applies else { return }
        await refresh()
        for await update in Transaction.updates {
            if case .verified(let t) = update { await t.finish() }
            await refresh()
        }
    }

    func refresh() async {
        guard Self.applies else { return }
        now = .now
        // Not Transaction.currentEntitlements: with nothing bought it can wait forever.
        trialStart = await bought(Self.trialID)
        owned = await bought(Self.lifetimeID) != nil
    }

    /// When it was first bought, or nil if it never was or was refunded.
    private func bought(_ id: String) async -> Date? {
        guard case .verified(let t) = await Transaction.latest(for: id), t.revocationDate == nil else { return nil }
        return t.originalPurchaseDate
    }

    func loadProducts() async {
        (loading, notice) = (true, nil)
        let found = (try? await Product.products(for: [Self.trialID, Self.lifetimeID])) ?? []
        if Task.isCancelled { return }      // the page closed: not a connection problem
        loading = false
        products = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
        notice = products.count < 2 ? "Can't reach the App Store. Check your connection and try again." : nil
    }

    func buy(_ id: String, with purchase: PurchaseAction) async {
        guard let product = products[id] else { return }
        notice = nil
        do {
            switch try await purchase(product) {
            case .success(.verified(let t)): await t.finish(); await refresh()
            case .success: notice = "The App Store couldn't confirm that. Try Restore purchase."
            case .pending: notice = "Waiting for approval. Forkstead opens once it's approved."
            default: break   // cancelled
            }
        } catch {
            notice = error.localizedDescription
        }
    }

    func restore() async {
        notice = nil
        do { try await AppStore.sync() } catch StoreKitError.userCancelled { return } catch { notice = error.localizedDescription; return }
        await refresh()
        if !owned { notice = "No purchase was found for this Apple Account." }
    }
}

/// What the locked app shows: the welcome page once, then the trial page.
struct LockedView: View {
    let unlock: Unlock
    let store: Store
    @State private var welcomed = false

    var body: some View {
        if welcomed || unlock.trialStart != nil {
            UnlockView(unlock: unlock, store: store).transition(.opacity)
        } else {
            WelcomeView { withAnimation { welcomed = true } }.transition(.opacity)
                .onAppear { Task { await unlock.loadProducts() } }      // so the price is there on the next page
        }
    }
}

/// Starts the trial, or unlocks the app for good. Fills the screen while the app is locked, and opens from Settings during the trial.
struct UnlockView: View {
    let unlock: Unlock
    let store: Store
    @State private var busy = false
    @Environment(\.purchase) private var purchase
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.isPresented) private var isPresented
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ZStack {
                    TableTop().accessibilityHidden(true)
                    DayPlate(left: unlock.owned ? nil : unlock.daysLeft ?? 7, started: unlock.trialStart != nil).frame(width: 184, height: 184)
                }
                .containerRelativeFrame(.vertical) { height, _ in min(250, height * 0.4) }    // smaller on a short iPhone
                VStack(alignment: .leading, spacing: 20) {
                    Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    if unlock.owned { Text("Thank you. Everything is unlocked, for life.") } else { steps }
                    if textSize.isAccessibilitySize && !unlock.owned { buttons }   // too tall to pin
                }
                .frame(maxWidth: 500, alignment: .leading).frame(maxWidth: .infinity).padding(24)
                .background(Color(.systemBackground), in: .rect(topLeadingRadius: 32, topTrailingRadius: 32))
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background {
            VStack(spacing: 0) { Tablecloth().frame(height: 360); Color(.systemBackground) }.ignoresSafeArea()   // ends behind the card
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !textSize.isAccessibilitySize && !unlock.owned { buttons.padding(.horizontal, 24).padding(.vertical, 12).background(Color(.systemBackground)) }
        }
        .tint(.brand)
        .overlay(alignment: .topTrailing) {
            if isPresented {    // opened from Settings
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(.white).frame(width: 32, height: 32)
                        .background(.black.opacity(0.55), in: .circle).frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).padding(8).accessibilityLabel("Close")
            }
        }
        .task { if unlock.products.count < 2 { await unlock.loadProducts() } }
    }

    private var title: String {
        if unlock.owned { return "Forkstead is yours" }
        guard let left = unlock.daysLeft else { return "Try it free for 7 days" }
        return left > 0 ? "\(dayCount(left)) left in your free trial" : "Your free trial is over"
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let left = unlock.daysLeft, left == 0 {
                step("lock.fill", "Locked for now", "The diary, recipes, groceries, trends and settings. Everything you logged is still on this iPhone, and comes back when you unlock.")
            } else {
                step("lock.open.fill", "Today", "Everything is open, from the barcode scanner to recipes and trends.")
                step("lock.fill", unlock.daysLeft.map { "In \(dayCount($0))" } ?? "After 7 days", "The diary, recipes, groceries, trends and settings lock. Your log stays, and you can still export it.")
            }
            step("infinity", "\(unlock.price ?? "One small payment"), once, for life", "Only if you want it. Not a subscription.", last: true)
        }
    }

    private func step(_ icon: String, _ title: String, _ text: String, last: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).frame(width: 32, height: 32).background(Color.brand, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.top, 5).padding(.bottom, last ? 0 : 14)
        }
        .background(alignment: .topLeading) {
            if !last { Rectangle().fill(Color.brand.opacity(0.3)).frame(width: 2).padding(.leading, 15).padding(.top, 32) }
        }
        .accessibilityElement(children: .combine)
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            if let n = unlock.notice { Text(n).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            if unlock.products.count < 2 && unlock.loading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 50)
            } else if unlock.products.count < 2 {
                button("Try again") { await unlock.loadProducts() }.buttonStyle(.borderedProminent)
            } else if unlock.trialStart == nil {
                button("Start 7-day free trial") { await unlock.buy(Unlock.trialID, with: purchase) }.buttonStyle(.borderedProminent)
                button("Unlock now for \(unlock.price ?? "")") { await unlock.buy(Unlock.lifetimeID, with: purchase) }.buttonStyle(.borderless)
            } else {
                button("Unlock for \(unlock.price ?? "")") { await unlock.buy(Unlock.lifetimeID, with: purchase) }.buttonStyle(.borderedProminent)
            }
            if unlock.daysLeft == 0 {
                let name = "Forkstead export \(Day.string(.now)).json"
                ShareLink(item: ExportFile(name: name, data: store.data), preview: SharePreview(name)) { Text("Export everything").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderless)
            }
            ViewThatFits(in: .horizontal) {     // by width only: judged by height too, iOS 27 stacks them and cuts off the last
                HStack(spacing: 24) { links }
                VStack(spacing: 12) { links }
            }
            .font(.footnote.weight(.regular)).tint(.secondary).padding(.top, 2)
        }
        .controlSize(.large).buttonBorderShape(.capsule).font(.body.weight(.semibold)).disabled(busy)
        .frame(maxWidth: 500).frame(maxWidth: .infinity)
    }

    @ViewBuilder private var links: some View {
        Button("Restore purchase") { run { await unlock.restore() } }
        Link("Terms", destination: Pages.terms)
        Link("Privacy", destination: Pages.privacy)
    }

    private func button(_ title: String, _ action: @escaping () async -> Void) -> some View {
        Button { run(action) } label: { Text(title).frame(maxWidth: .infinity) }
    }

    private func run(_ action: @escaping () async -> Void) {
        busy = true
        Task { await action(); busy = false }
    }
}

/// A plate with one piece of ring for each day of the trial, and a full ring once the app is yours.
struct DayPlate: View {
    let left: Int?      // nil: unlocked
    let started: Bool

    var body: some View {
        ZStack {
            ForEach(0..<7, id: \.self) { day in
                Circle().trim(from: Double(day) / 7 + 0.012, to: Double(day + 1) / 7 - 0.012)
                    .stroke(.white.opacity(day < left ?? 7 ? 1 : 0.3), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(5)
            }
            Dish().padding(22)
            VStack(spacing: -4) {
                if let left {
                    Text("\(left)").font(.system(size: 60, weight: .bold, design: .rounded))
                    Text(started ? (left == 1 ? "day left" : "days left") : "days free").font(.system(size: 15, weight: .semibold))
                } else {
                    Image(systemName: "checkmark").font(.system(size: 50, weight: .bold))
                }
            }
            .foregroundStyle(Color.brand)
        }
        .accessibilityHidden(true)      // the title says it
    }
}
