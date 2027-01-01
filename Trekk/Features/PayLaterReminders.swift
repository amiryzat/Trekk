import Foundation
import UserNotifications

/// Every notification Trekk has planned. iOS keeps 64 for one app, so the nearest ones of all kinds go in.
@MainActor enum PlannedAlerts {
    struct Alert: Equatable, Sendable {
        let id: String
        let title: String
        var body = ""
        var sounds = false
        let fire: Date
    }

    nonisolated static let limit = 64
    private static var wanted: [String: [Alert]] = [:]

    /// Replaces the planned notifications whose ids start with `prefix`.
    static func set(_ alerts: [Alert], for prefix: String) {
        wanted[prefix] = alerts
        UNUserNotificationCenter.current().getPendingNotificationRequests { pending in
            let ids = pending.map(\.identifier)
            Task { @MainActor in plan(replacing: ids) }
        }
    }

    /// After signing out: nothing about the money shows, also what already arrived. The pages plan again after the next login.
    static func clear() {
        wanted = wanted.filter { $0.key == RenewReminder.prefix }
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.getPendingNotificationRequests { pending in
            let ids = pending.map(\.identifier).filter { !$0.hasPrefix(RenewReminder.prefix) }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    private static func plan(replacing pending: [String]) {
        let center = UNUserNotificationCenter.current()
        let mine = pending.filter { id in wanted.keys.contains { id.hasPrefix($0) } }
        center.removePendingNotificationRequests(withIdentifiers: mine)
        for alert in wanted.values.joined().sorted(by: { $0.fire < $1.fire }).prefix(max(0, limit - pending.count + mine.count)) {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            if alert.sounds { content.sound = .default }
            var time = Ledger.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: alert.fire)
            time.timeZone = Ledger.timeZone
            let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: false)
            center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: trigger), withCompletionHandler: nil)
        }
    }
}

/// Local due-date reminders for unpaid PayLater bills and for money the user borrowed, rebuilt whenever they change.
/// Android reminds on the same days (`Reminders.kt`).
enum PayLaterReminders {
    static let prefix = "trekk.paylater."
    static let owedPrefix = "trekk.owed."

    /// 9:00 on `first` days before the due date, on the day before and on the day itself.
    private static func alerts(id: String, due: Date, first: Int, body: String, now: Date) -> [PlannedAlerts.Alert] {
        Set([first, min(first, 1), 0]).compactMap { days in
            guard let day = Ledger.calendar.date(byAdding: .day, value: -days, to: due),
                  let fire = Ledger.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), fire > now else { return nil }
            let when = days == 0 ? "today" : days == 1 ? "tomorrow" : "in \(days) days"
            return PlannedAlerts.Alert(id: id + "." + String(days), title: "Payment due \(when)", body: body, fire: fire)
        }
    }

    /// Money borrowed in Who Owes Who, with a date to pay it back by.
    @MainActor static func planOwed(_ repository: Repository, now: Date = .now) {
        let debts = ((try? repository.items(Debt.self)) ?? []).filter { $0.direction == .borrowed && $0.dueDate != nil }
        let ledger = DebtLedger(debts, transactions: debts.isEmpty ? [] : (try? repository.transactions()) ?? [])
        PlannedAlerts.set(debts.flatMap { debt -> [PlannedAlerts.Alert] in
            guard let due = debt.dueDate, ledger.leftSen(debt) > 0 else { return [] }
            return alerts(id: owedPrefix + debt.id.uuidString, due: due, first: 3,
                          body: "\(debt.person) · \(PayLaterFormat.day(due)) · \(Money.format(ledger.leftSen(debt))) left to pay.", now: now)
        }, for: owedPrefix)
    }

    static func key(bills: [PayLaterBill], profiles: [PayLaterAccount], names: [UUID: String]) -> String {
        let billKey = bills.map { "\($0.accountID)|\($0.dueDate.timeIntervalSince1970)|\($0.remainingSen)" }
        let settingsKey = profiles.map { "\($0.id)|\($0.remindersOn)|\($0.reminderDaysBefore)|\(names[$0.id] ?? "")" }
        return (billKey + settingsKey).sorted().joined(separator: ";")
    }

    @MainActor static func schedule(bills: [PayLaterBill], profiles: [PayLaterAccount], names: [UUID: String], now: Date) {
        let settings = Dictionary(profiles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        PlannedAlerts.set(bills.filter { $0.remainingSen > 0 }.flatMap { bill -> [PlannedAlerts.Alert] in
            guard let profile = settings[bill.accountID], profile.remindersOn else { return [] }
            return alerts(
                id: prefix + bill.accountID.uuidString + "." + String(Int(bill.dueDate.timeIntervalSince1970)),
                due: bill.dueDate, first: profile.reminderDaysBefore,
                body: "\(names[bill.accountID] ?? "PayLater") · \(PayLaterFormat.day(bill.dueDate)) · \(Money.format(bill.remainingSen)) left to pay\(bill.hasEstimate ? ", including an estimate" : "").", now: now)
        }, for: prefix)
    }
}
