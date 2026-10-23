import SwiftUI
import StoreKit

/// Free vs Pro. Free: 4 photo IDs a day, 3 Sound IDs a month, the first 10 birds on the life list, 3 bird walks. Pro: everything.
/// `purchased` comes from StoreKit (Store.swift). Debug builds can also switch Pro on by long-pressing the logo on Home.
@Observable final class Pro {
    static let shared = Pro()
    static let freeLifeList = 10
    static let freeScansPerDay = 4
    static let freeWalks = 3
    static let freeSoundsPerMonth = 3

    var purchased = false
    private var debugPro = false
    var isPro: Bool { purchased || debugPro }

    private init() {
        #if DEBUG
        debugPro = ProcessInfo.processInfo.environment["BA_PRO"] != nil   // Simulator testing only, set at launch
        UserDefaults.standard.removeObject(forKey: "debugPro")
        #endif
        scansToday = UserDefaults.standard.integer(forKey: "scans-" + DayKey.today)
    }

    #if DEBUG
    func debugResetScans() { scansToday = 0; UserDefaults.standard.set(0, forKey: "scans-" + DayKey.today) }
    #endif

    /// Can this bird go on the list? Birds already on it can always be logged again.
    func canAdd(_ slug: String, lifeCount: Int, alreadyOnList: Bool) -> Bool {
        isPro || alreadyOnList || lifeCount < Self.freeLifeList
    }

    // MARK: free photo IDs: 4 a day, only scans that return a bird count, back at local midnight

    private(set) var scansToday = 0
    private var countedDay = DayKey.today

    private func rollDay() {
        if countedDay != DayKey.today { countedDay = DayKey.today; scansToday = UserDefaults.standard.integer(forKey: "scans-" + countedDay) }
    }
    var scansLeft: Int { rollDay(); return max(0, Self.freeScansPerDay - scansToday) }
    var canScan: Bool { isPro || scansLeft > 0 }

    /// A scan that found a bird (top guess above the "No bird detected" floor).
    func countScan() {
        rollDay()
        scansToday += 1
        UserDefaults.standard.set(scansToday, forKey: "scans-" + countedDay)
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: "scansEver") + 1, forKey: "scansEver")
    }
    var scansEver: Int { UserDefaults.standard.integer(forKey: "scansEver") }

    // MARK: free Sound IDs: 3 a month, only recordings that find a bird count, back on the 1st

    private static var monthKey: String { "sounds-" + String(DayKey.today.prefix(7)) }   // "sounds-2026-10"
    var soundsLeft: Int { max(0, Self.freeSoundsPerMonth - UserDefaults.standard.integer(forKey: Self.monthKey)) }
    var canSound: Bool { isPro || soundsLeft > 0 }
    func countSound() {
        guard !isPro else { return }
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: Self.monthKey) + 1, forKey: Self.monthKey)
    }

    // MARK: free bird walks: 3, counted when started (a discarded walk gives its one back), so deleting doesn't refill

    /// Walks used: the higher of walks started here and walks kept (a restored backup counts too).
    func walksUsed(kept: Int) -> Int { max(UserDefaults.standard.integer(forKey: "walksStarted"), kept) }
    func walksLeft(kept: Int) -> Int { max(0, Self.freeWalks - walksUsed(kept: kept)) }
    func canStartWalk(kept: Int) -> Bool { isPro || walksLeft(kept: kept) > 0 }
    func countWalk(_ delta: Int = 1) {
        UserDefaults.standard.set(max(0, UserDefaults.standard.integer(forKey: "walksStarted") + delta), forKey: "walksStarted")
    }

    enum Reason: Identifiable {
        case general, lifeList, sound, scans, looks, walks
        var id: Self { self }
        var title: String {
            switch self {
            case .general: "Everything, no limits"
            case .lifeList: "Keep your whole life list"
            case .sound: "Identify birds by sound"
            case .scans: "Keep scanning today"
            case .looks: "See every look"
            case .walks: "Go on every walk"
            }
        }
        var detail: String {
            switch self {
            case .general: "Sound ID, unlimited photo IDs, bird walks and the whole life list. It all runs on this \(Device.name), offline."
            case .lifeList: "The free life list holds your first \(Pro.freeLifeList) birds. Pro keeps every bird you find, all 829."
            case .sound: Pro.shared.soundsLeft == 0 ? "Free includes \(Pro.freeSoundsPerMonth) Sound IDs a month, and this month’s are used. Pro identifies every song and call, offline, from 488 species."
                : "Sound ID is on this \(Device.name) and works offline. Record a song or a call and see which of 488 species it is."
            case .scans: "Free includes \(Pro.freeScansPerDay) photo IDs a day, and today’s are used. They come back at midnight."
            case .looks: "Pro shows every photo of each bird, 4,637 in all, so you can compare more than one look."
            case .walks: "Free includes \(Pro.freeWalks) bird walks, and they’re used. Pro keeps every walk you go on, with its route, birds and trip card."
            }
        }
        var symbol: String {
            switch self { case .general: ""; case .lifeList: "list.bullet.rectangle"; case .sound: "waveform"; case .scans: "camera.viewfinder"; case .looks: "photo.stack"; case .walks: "figure.walk" }
        }
    }
}

/// The paywall (ProView kept as its name so every caller stays the same): why you're here, what Pro adds, the yearly
/// plan as the main choice with the billed price largest, monthly and lifetime as plain links, restore, terms, privacy.
struct ProView: View {
    let reason: Pro.Reason
    var asSheet = true
    var onUnlocked: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var showPrivacy = false
    @State private var failed = false
    @State private var redeeming = false
    private var store: Store { Store.shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Group {
                    if reason == .general { BirdLogo().frame(width: 48, height: 48) }
                    else { Image(systemName: reason.symbol).font(.system(size: 38, weight: .semibold)).foregroundStyle(Color.gold) }
                }
                .padding(.top, asSheet ? 30 : 40)
                Eyebrow("Bird Assist Pro")
                Text(reason.title).font(.serif(32))
                Text(reason.detail).font(.system(size: 16)).foregroundStyle(Color.baMuted)
                VStack(alignment: .leading, spacing: 14) {
                    feature("waveform", "Unlimited Sound ID, 488 species (free: \(Pro.freeSoundsPerMonth) a month)")
                    feature("camera.viewfinder", "Unlimited photo IDs (free: \(Pro.freeScansPerDay) a day)")
                    feature("list.bullet", "Life list with no limit (free: \(Pro.freeLifeList) birds)")
                    feature("figure.walk", "Unlimited bird walks (free: \(Pro.freeWalks))")
                    feature("photo.stack", "Every look of every bird")
                }
                .padding(18)
                .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                if Self.screenshotMode {
                    demoPlans
                } else if Pro.shared.isPro {
                    Label("Pro is on for this Apple ID", systemImage: "checkmark.seal.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.gold)
                } else if let yearly = store.yearly {
                    plans(yearly)
                } else {
                    VStack(spacing: 8) {
                        if store.loading { ProgressView().tint(.gold) }
                        Text(store.loading ? "Loading prices…" : "Prices aren’t available right now. Check your connection and try again.")
                            .font(.system(size: 14)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
                        if !store.loading { Button("Try again") { Task { await store.load() } }.foregroundStyle(Color.gold) }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                }

                HStack(spacing: 18) {
                    Button("Restore purchases") { Haptics.tap(); Task { await store.restore(); if Pro.shared.isPro { unlocked() } } }
                    Link("Terms", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                    Button("Privacy") { showPrivacy = true }
                }
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted)
                .frame(maxWidth: .infinity)

                // Apple's offer-code and promo-code redemption (codes made in App Store Connect)
                Button("Redeem a code") { Haptics.tap(); redeeming = true }
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted)
                .frame(maxWidth: .infinity)

                if asSheet && (!Pro.shared.isPro || Self.screenshotMode) { Button("Not now") { Haptics.tap(); dismiss() }.buttonStyle(.glassCapsule) }
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .background(Color.baBg)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
        .sheet(isPresented: $showPrivacy) { DocSheet(title: "Privacy", url: Catalog.shared.page("privacy.html")) }
        .offerCodeRedemption(isPresented: $redeeming) { _ in Task { await store.refreshEntitlements(); if Pro.shared.isPro { unlocked() } } }
        .alert("The purchase didn’t go through", isPresented: $failed) { Button("OK") {} } message: { Text("Nothing was charged. You can try again.") }
    }

    /// Debug-only (BA_PAYWALLSHOT=1): the plans drawn with the App Store prices, for the purchase review screenshot
    /// App Store Connect asks for (the Simulator has no products unless started from Xcode).
    static var screenshotMode: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["BA_PAYWALLSHOT"] != nil
        #else
        false
        #endif
    }

    private var demoPlans: some View {
        VStack(spacing: 12) {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Text("Yearly").font(.system(size: 17, weight: .semibold))
                    Text("Save 44%").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.goldInk)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Color.gold, in: Capsule())
                }
                Text("$19.99 a year").font(.serif(34))
                Text("$1.67 a month, billed yearly").font(.system(size: 14)).foregroundStyle(Color.baMuted)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.gold.opacity(0.7), lineWidth: 1.5))
            Button {} label: { Text("Start 7-day free trial") }.buttonStyle(.gold)
            Text("Free for 7 days, then $19.99 a year. Cancel anytime in Settings at least a day before the trial ends.")
                .font(.system(size: 12)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
            Button("Or $2.99 a month") {}.font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.gold)
            Button("Or $39.99 once, for good") {}.font(.system(size: 14)).foregroundStyle(Color.baInk.opacity(0.8))
        }
    }

    private func plans(_ yearly: Product) -> some View {
        VStack(spacing: 12) {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Text("Yearly").font(.system(size: 17, weight: .semibold))
                    if let save = store.yearlySaving {
                        Text("Save \(save)%").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.goldInk)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(Color.gold, in: Capsule())
                    }
                }
                Text("\(yearly.displayPrice) a year").font(.serif(34))   // the amount billed: the most prominent price
                if let pm = store.yearlyPerMonth { Text("\(pm) a month, billed yearly").font(.system(size: 14)).foregroundStyle(Color.baMuted) }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.gold.opacity(0.7), lineWidth: 1.5))

            Button { purchase(yearly) } label: {
                if store.buying == yearly.id { ProgressView().tint(Color.goldInk) } else { Text(store.trialEligible ? "Start 7-day free trial" : "Subscribe yearly") }
            }
            .buttonStyle(.gold).disabled(store.busy)
            Text(store.trialEligible ? "Free for 7 days, then \(yearly.displayPrice) a year. Cancel anytime in Settings at least a day before the trial ends."
                 : "\(yearly.displayPrice) a year, renews automatically. Cancel anytime in Settings.")
                .font(.system(size: 12)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)

            if let monthly = store.monthly {
                Button(store.buying == monthly.id ? "Opening…" : "Or \(monthly.displayPrice) a month") { purchase(monthly) }.font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.gold).disabled(store.busy)
            }
            if let lifetime = store.lifetime {
                Button(store.buying == lifetime.id ? "Opening…" : "Or \(lifetime.displayPrice) once, for good") { purchase(lifetime) }.font(.system(size: 14)).foregroundStyle(Color.baInk.opacity(0.8)).disabled(store.busy)
            }
        }
    }

    private func purchase(_ p: Product) {
        Haptics.tap()
        Task {
            if await store.buy(p) { unlocked() }   // cancelled or pending: nothing to say
        }
    }

    private func unlocked() {
        Haptics.lifer()
        onUnlocked?()
        if asSheet { dismiss() }
    }

    private func feature(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.gold).frame(width: 26)
            Text(text).font(.system(size: 16)).foregroundStyle(Color.baInk)
        }
    }
}
