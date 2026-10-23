import SwiftData
import UserNotifications

/// One local notification at 7 pm on a day the streak would end: nothing logged yet that day. Rescheduled whenever the
/// app opens or a bird is logged. Permission is asked once the streak reaches 2 days, when the reminder is worth having.
enum StreakReminder {
    static let id = "streak"
    static let hour = 19

    static func update(_ ctx: ModelContext) {
        let days = (try? ctx.fetch(FetchDescriptor<SightingDay>())) ?? []
        let streak = LifeList.streak(days)
        let loggedToday = days.contains { $0.day == DayKey.today }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard streak > 0, !UserDefaults.standard.bool(forKey: Prefs.reminderOff) else { return }
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                guard streak >= 2 else { return }
                center.requestAuthorization(options: [.alert, .sound]) { ok, _ in if ok { schedule(streak: streak, loggedToday: loggedToday) } }
            case .authorized, .provisional, .ephemeral:
                schedule(streak: streak, loggedToday: loggedToday)
            default: break
            }
        }
    }

    /// Logged today: remind tomorrow evening, when the streak (now including today) is next at risk.
    /// Not yet: remind this evening, if 7 pm hasn't passed.
    private static func schedule(streak: Int, loggedToday: Bool) {
        let cal = Calendar.current
        var day = Date.now
        if loggedToday { day = cal.date(byAdding: .day, value: 1, to: day)! }
        guard let at = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day), at > .now else { return }
        let content = UNMutableNotificationContent()
        content.title = "Your \(streak)-day streak ends tonight"
        content.body = "Log a bird today to keep it going."
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: at), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
