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
        notice = nil
        let found = (try? await Product.products(for: [Self.trialID, Self.lifetimeID])) ?? []
        products = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
        if products.count < 2 { notice = "Can't reach the App Store. Check your connection and try again." }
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

/// Starts the trial, or unlocks the app for good. Fills the screen while the app is locked, and opens from Settings during the trial.
struct UnlockView: View {
    let unlock: Unlock
    let store: Store
    @State private var busy = false
    @Environment(\.purchase) private var purchase
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let price = unlock.price ?? "one small payment"
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "fork.knife").font(.largeTitle).foregroundStyle(.tint).accessibilityHidden(true)
                Group {
                    if unlock.owned { Text("Forkstead is yours") }
                    else if let left = unlock.daysLeft { Text(left > 0 ? "\(dayCount(left)) left in your free trial" : "Your free trial is over") }
                    else { Text("Try Forkstead free for 7 days") }
                }
                .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                if unlock.owned {
                    Text("Thank you. Everything is unlocked, for life.")
                } else {
                    point("checkmark.circle", "You get everything: offline foods, the barcode scanner, recipes, groceries, trends and Apple Health.")
                    point("infinity", (unlock.daysLeft == 0 ? "Pay \(price) once, and everything is yours for life." : "Then \(price), once, for life.")
                          + " It isn't a subscription, and nothing is charged unless you choose to unlock.")
                    point("lock", unlock.daysLeft == 0
                          ? "The diary, recipes, groceries, trends and settings are locked. Everything you logged is still on this iPhone, and comes back when you unlock."
                          : "After 7 days the diary, recipes, groceries, trends and settings lock until you unlock the app. What you logged stays on this iPhone, and you can still export it.")
                }
            }
            .frame(maxWidth: 500, alignment: .leading).frame(maxWidth: .infinity).padding(24)
            if textSize.isAccessibilitySize && !unlock.owned { buttons }   // too tall to pin
        }
        .safeAreaInset(edge: .bottom) { if !textSize.isAccessibilitySize && !unlock.owned { buttons.background(.bar) } }
        .task { if unlock.products.count < 2 { await unlock.loadProducts() } }
    }

    private func point(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).foregroundStyle(.tint).frame(minWidth: 28).accessibilityHidden(true)
            Text(text)
        }
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            if let n = unlock.notice { Text(n).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            if unlock.products.count < 2 {
                button("Try again") { await unlock.loadProducts() }.buttonStyle(.borderedProminent)
            } else {
                if unlock.trialStart == nil {
                    button("Start 7-day free trial") { await unlock.buy(Unlock.trialID, with: purchase) }.buttonStyle(.borderedProminent)
                    button("Unlock now for \(unlock.price ?? "")") { await unlock.buy(Unlock.lifetimeID, with: purchase) }.buttonStyle(.bordered)
                } else {
                    button("Unlock for \(unlock.price ?? "")") { await unlock.buy(Unlock.lifetimeID, with: purchase) }.buttonStyle(.borderedProminent)
                }
            }
            if unlock.daysLeft == 0 {
                let name = "Forkstead export \(Day.string(.now)).json"
                ShareLink(item: ExportFile(name: name, data: store.data), preview: SharePreview(name)) { Text("Export everything").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
            }
            ViewThatFits {
                HStack(spacing: 20) { links }
                VStack(spacing: 12) { links }
            }
            .font(.footnote)
        }
        .controlSize(.large).disabled(busy)
        .frame(maxWidth: 500).frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.vertical, 12)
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
