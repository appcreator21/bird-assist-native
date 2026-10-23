import SwiftUI
import SwiftData
import StoreKit
import UserNotifications

/// Settings (gear on Home): Pro and purchases, location, the offline photo download, the streak reminder, haptics, life list backup, and the
/// credits, privacy and support links App Review asks for. A native grouped list in the app's colours.
struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage(Prefs.hapticsOff) private var hapticsOff = false
    @AppStorage(Prefs.reminderOff) private var reminderOff = false
    @AppStorage(Prefs.walkRemindersOff) private var walkRemindersOff = false
    @State private var pro: Pro.Reason?
    @State private var manage = false
    @State private var redeeming = false
    @State private var importing = false
    @State private var backingUp = false
    @State private var doc: SpeciesSheet.Doc?
    @State private var message: String?
    @State private var notificationsDenied = false
    private var loc: Location { Location.shared }

    static let supportEmail = "birdassist.app@gmail.com"

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if Pro.shared.isPro {
                        HStack(spacing: 12) {
                            BirdLogo().frame(width: 34, height: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Bird Assist Pro").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                                Text(Store.shared.plan.map { "\($0.name) · \($0.detail)" } ?? (Pro.shared.purchased ? "Active" : "Active (test build)"))
                                    .font(.system(size: 13)).foregroundStyle(Color.baMuted)
                            }
                            Spacer()
                            Text("Active").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.goldInk)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(Color.gold, in: Capsule())
                        }
                        if Pro.shared.purchased && Store.shared.plan?.name != "Lifetime" { Button("Manage subscription") { manage = true } }
                    } else {
                        Button { Haptics.tap(); pro = .general } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Get Bird Assist Pro").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.gold)
                                    Text("Sound ID, unlimited photo IDs and life list").font(.system(size: 13)).foregroundStyle(Color.baMuted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted)
                            }
                        }
                        LabeledContent("Free photo IDs left today", value: "\(Pro.shared.scansLeft) of \(Pro.freeScansPerDay)")
                    }
                    Button("Restore purchases") { Haptics.tap(); Task { await Store.shared.restore(); message = Pro.shared.isPro ? "Pro is on for this Apple ID." : "No purchases found for this Apple ID." } }
                    Button("Redeem a code") { Haptics.tap(); redeeming = true }
                } header: { Text("Pro") }

                Section {
                    Toggle(isOn: Binding(get: { loc.setting == .on }, set: { on in
                        Haptics.tap()
                        if on { loc.turnOn { ok in if !ok && loc.denied { message = "Location is off for Bird Assist. Turn it on in Settings, under Privacy & Security." } } }
                        else { loc.turnOff() }
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Use my location")
                            Text(loc.here != nil ? (loc.placeName ?? "Located") : "Lists birds near you and sharpens IDs")
                                .font(.system(size: 13)).foregroundStyle(Color.baMuted)
                        }
                    }
                } header: { Text("Location") } footer: { Text("Used only on this \(Device.name). It is never sent anywhere.") }

                PhotoPackSettings()

                Section {
                    Toggle("Streak reminder", isOn: Binding(get: { !reminderOff }, set: { on in
                        Haptics.tap(); reminderOff = !on
                        StreakReminder.update(ctx)
                        if on { checkNotifications() }
                    }))
                    Toggle("Weekend walk reminder", isOn: Binding(get: { !walkRemindersOff }, set: { on in
                        Haptics.tap(); walkRemindersOff = !on
                        WalkReminders.scheduleWeekend(ctx)
                        if on { checkNotifications() }
                    }))
                    Toggle("Haptics", isOn: Binding(get: { !hapticsOff }, set: { on in hapticsOff = !on; if on { Haptics.tap() } else { HapticHum.shared.stop() } }))
                } header: { Text("Notifications and feel") } footer: {
                    Text(notificationsDenied ? "Notifications are off for Bird Assist. Turn them on in Settings to get reminders."
                         : "A reminder at 7 pm on days your streak would end, and on Saturday mornings once you’ve been on a bird walk.")
                }

                Section {
                    Button { Haptics.tap(); backingUp = true } label: { Label("Back up", systemImage: "square.and.arrow.up") }
                    Button { importing = true } label: { Label("Restore from backup", systemImage: "square.and.arrow.down") }
                } header: { Text("Backup") } footer: { Text("Your life list, your bird walks, or both. Life list backups work with the Bird Assist website too.") }

                Section {
                    Button("Photo credits") { doc = .init(id: "credits.html", title: "Photo credits") }
                    Button("Privacy policy") { doc = .init(id: "privacy.html", title: "Privacy") }
                    Button("Contact support") {
                        if let url = URL(string: "mailto:\(Self.supportEmail)?subject=Bird%20Assist%20\(Self.version)") { openURL(url) }
                    }
                    Button("Welcome Tour") { UserDefaults.standard.set(false, forKey: "onboarded"); dismiss() }
                    LabeledContent("Version", value: Self.version)
                } header: { Text("About") } footer: {
                    Text("Bird Assist runs on this \(Device.name). No account, no ads, no tracking.")
                }

            }
            .scrollContentBackground(.hidden)
            .background(Color.baBg)
            .tint(.gold)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.foregroundStyle(Color.gold) } }
            .manageSubscriptionsSheet(isPresented: $manage)
            .offerCodeRedemption(isPresented: $redeeming) { _ in Task { await Store.shared.refreshEntitlements() } }
            .sheet(item: $pro) { ProView(reason: $0) }
            .sheet(isPresented: $backingUp) { BackupSheet() }
            .sheet(item: $doc) { DocSheet(title: $0.title, url: Catalog.shared.page($0.id)) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                do {
                    let r = try Backup.restore(Data(contentsOf: url), into: ctx)
                    if r.walks > 0 { WalkWidgetData.publish() }
                    Haptics.success()
                    var parts: [String] = []
                    if r.hadLife { parts.append(r.added > 0 ? "\(r.added) new bird\(r.added == 1 ? "" : "s") added." : "Your list already had every bird in the backup.") }
                    if r.heldBack > 0 { parts.append("\(r.heldBack) more need Pro (the free list holds \(Pro.freeLifeList) birds).") }
                    if r.walks > 0 { parts.append("\(r.walks) walk\(r.walks == 1 ? "" : "s") added.") }
                    message = "Restored. " + (parts.isEmpty ? "Everything in the backup was already here." : parts.joined(separator: " "))
                } catch { message = "That file isn’t a Bird Assist backup." }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
            .task { checkNotifications() }
        }
        .presentationDragIndicator(.visible)
    }

    private func checkNotifications() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            DispatchQueue.main.async { notificationsDenied = s.authorizationStatus == .denied && !reminderOff }
        }
    }

    static var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "1.0") (\(i?["CFBundleVersion"] as? String ?? "1"))"
    }
}

/// Settings keys shared across the app.
/// What to back up: the life list, the walks, or both, then the share sheet (Save to Files, AirDrop, Messages).
private struct BackupSheet: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var life: [LifeEntry]
    @Query(filter: #Predicate<Walk> { $0.end != nil }) private var walks: [Walk]
    @State private var withLife = true
    @State private var withWalks = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $withLife.animation()) {
                        Label { VStack(alignment: .leading, spacing: 1) {
                            Text("Life list")
                            Text("\(LifeList.count(life)) birds and your birding days").font(.system(size: 13)).foregroundStyle(Color.baMuted)
                        } } icon: { Image(systemName: "list.bullet").foregroundStyle(Color.gold) }
                    }
                    Toggle(isOn: $withWalks.animation()) {
                        Label { VStack(alignment: .leading, spacing: 1) {
                            Text("Bird walks")
                            Text(walks.isEmpty ? "No walks yet" : "\(walks.count) walk\(walks.count == 1 ? "" : "s"), with routes and photos").font(.system(size: 13)).foregroundStyle(Color.baMuted)
                        } } icon: { Image(systemName: "figure.walk").foregroundStyle(Color.gold) }
                    }
                    .disabled(walks.isEmpty)
                } footer: { Text("The backup is one file. Keep it in Files or iCloud Drive, and restore it from Settings on any iPhone, iPad or Mac.") }
                Section {
                    let file = Backup.make(ctx, life: withLife, walks: withWalks && !walks.isEmpty)
                    ShareLink(item: BackupDocument(file: file), preview: SharePreview(withLife && withWalks && !walks.isEmpty ? "Bird Assist backup" : withLife ? "Bird Assist life list" : "Bird Assist walks")) {
                        Label("Save backup", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .disabled(!withLife && !(withWalks && !walks.isEmpty))
                    .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.baBg)
            .tint(.gold)
            .navigationTitle("Back up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.foregroundStyle(Color.gold) } }
            .onChange(of: withLife) { _, _ in Haptics.select() }
            .onChange(of: withWalks) { _, _ in Haptics.select() }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
    }
}

enum Prefs {
    static let hapticsOff = "hapticsOff"
    static let reminderOff = "streakReminderOff"
    static let walkRemindersOff = "walkRemindersOff"
}
