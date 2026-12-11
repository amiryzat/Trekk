import Foundation
import UserNotifications

/// Local due-date reminders for unpaid PayLater bills, rebuilt whenever bills or settings change.
enum PayLaterReminders {
    static let prefix = "trekk.paylater."
    /// iOS keeps at most 64 pending local notifications per app.
    static let limit = 40

    static func key(bills: [PayLaterBill], profiles: [PayLaterAccount], names: [UUID: String]) -> String {
        let billKey = bills.map { "\($0.accountID)|\($0.dueDate.timeIntervalSince1970)|\($0.remainingSen)" }
        let settingsKey = profiles.map { "\($0.id)|\($0.remindersOn)|\($0.reminderDaysBefore)|\(names[$0.id] ?? "")" }
        return (billKey + settingsKey).sorted().joined(separator: ";")
    }

    static func schedule(bills: [PayLaterBill], profiles: [PayLaterAccount], names: [UUID: String], now: Date) {
        let settings = Dictionary(profiles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var requests: [(id: String, title: String, body: String, fire: DateComponents)] = []
        for bill in bills where bill.remainingSen > 0 && requests.count < limit {
            guard let profile = settings[bill.accountID], profile.remindersOn,
                  let day = Ledger.calendar.date(byAdding: .day, value: -profile.reminderDaysBefore, to: bill.dueDate),
                  let fire = Ledger.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), fire > now else { continue }
            var components = Ledger.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            components.timeZone = Ledger.timeZone
            let name = names[bill.accountID] ?? "PayLater"
            requests.append((
                id: prefix + bill.accountID.uuidString + "." + String(Int(bill.dueDate.timeIntervalSince1970)),
                title: "\(name) bill due \(PayLaterFormat.day(bill.dueDate))",
                body: "\(Money.format(bill.remainingSen)) left to pay\(bill.hasEstimate ? ", including an estimate" : "").",
                fire: components))
        }
        let scheduled = requests
        UNUserNotificationCenter.current().getPendingNotificationRequests { pending in
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
            for request in scheduled {
                let content = UNMutableNotificationContent()
                content.title = request.title
                content.body = request.body
                let trigger = UNCalendarNotificationTrigger(dateMatching: request.fire, repeats: false)
                center.add(UNNotificationRequest(identifier: request.id, content: content, trigger: trigger))
            }
        }
    }
}
