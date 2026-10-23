import StoreKit

/// StoreKit 2: Bird Assist Pro as a monthly or yearly subscription (yearly has a 7-day free trial) or a one-time
/// lifetime purchase. Products are defined in App Store Connect; Products.storekit mirrors them for testing from Xcode.
@Observable final class Store {
    static let shared = Store()
    static let yearlyID = "com.matthuber.birdassist.pro.yearly"
    static let monthlyID = "com.matthuber.birdassist.pro.monthly2"
    static let lifetimeID = "com.matthuber.birdassist.pro.lifetime"

    private(set) var products: [String: Product] = [:]
    private(set) var trialEligible = true
    private(set) var loading = true
    private(set) var busy = false
    private(set) var buying: String?        // the product being bought: its button shows the spinner
    var yearly: Product? { products[Self.yearlyID] }
    var monthly: Product? { products[Self.monthlyID] }
    var lifetime: Product? { products[Self.lifetimeID] }

    private var updates: Task<Void, Never>?

    /// The active plan, for Settings: "Yearly", "Free trial", renewal or end date.
    struct Plan { let name: String; let detail: String }
    private(set) var plan: Plan?

    /// Called once at launch: listen for purchases made elsewhere (renewals, Ask to Buy, other devices), load prices,
    /// and set Pro from what this Apple ID already owns.
    func start() {
        guard updates == nil else { return }
        updates = Task.detached { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refreshEntitlements()
            }
        }
        Task { await load(); await refreshEntitlements() }
    }

    func load() async {
        loading = true
        defer { loading = false }
        guard let list = try? await Product.products(for: [Self.yearlyID, Self.monthlyID, Self.lifetimeID]) else { return }
        products = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        if let sub = yearly?.subscription { trialEligible = await sub.isEligibleForIntroOffer }
    }

    /// Pro while any subscription is active or the lifetime purchase is owned (and not refunded).
    func refreshEntitlements() async {
        var owned = false
        var found: Plan?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, t.revocationDate == nil, [Self.yearlyID, Self.monthlyID, Self.lifetimeID].contains(t.productID) else { continue }
            owned = true
            if t.productID == Self.lifetimeID { found = Plan(name: "Lifetime", detail: "Purchased \(t.purchaseDate.formatted(date: .abbreviated, time: .omitted))"); continue }
            let name = t.productID == Self.yearlyID ? "Yearly" : "Monthly"
            let trial = t.offer?.type == .introductory
            var renews = true
            if let status = try? await products[t.productID]?.subscription?.status.first,
               case .verified(let info) = status.renewalInfo { renews = info.willAutoRenew }
            let date = t.expirationDate?.formatted(date: .abbreviated, time: .omitted) ?? ""
            found = Plan(name: trial ? "\(name) · free trial" : name,
                         detail: renews ? (trial ? "Trial ends \(date), then renews" : "Renews \(date)") : "Ends \(date)")
        }
        let p = found
        let value = owned
        await MainActor.run { Pro.shared.purchased = value; plan = p }
    }

    /// Returns true when the purchase went through (false: cancelled, pending approval, or failed).
    func buy(_ product: Product) async -> Bool {
        busy = true; buying = product.id
        defer { busy = false; buying = nil }
        guard let result = try? await product.purchase() else { return false }
        switch result {
        case .success(.verified(let t)):
            // Pro at once; the plan details (renewal date) are filled in afterwards, as the status lookup can be slow
            await MainActor.run { Pro.shared.purchased = true }
            Task { await t.finish(); await refreshEntitlements() }
            return true
        default:
            return false
        }
    }

    func restore() async {
        busy = true
        defer { busy = false }
        try? await AppStore.sync()
        await refreshEntitlements()
    }

    /// The yearly plan's saving against twelve months, rounded down so it is never overstated (44 for $19.99 vs $2.99).
    var yearlySaving: Int? {
        guard let y = yearly, let m = monthly else { return nil }
        let year = NSDecimalNumber(decimal: y.price).doubleValue, twelve = NSDecimalNumber(decimal: m.price).doubleValue * 12
        guard twelve > 0 else { return nil }
        return Int(((1 - year / twelve) * 100).rounded(.down))
    }

    /// "$1.67", the yearly price spread over twelve months (rounded to the nearest cent).
    var yearlyPerMonth: String? {
        guard let y = yearly else { return nil }
        return (y.price / 12).formatted(y.priceFormatStyle)
    }
}
