import Foundation

// Optional details of the existing records, kept as JSON in one column. The names are the JSON keys on Android and in
// the cloud too, so never rename one. Dates and ids are written the way Swift's JSONEncoder does (seconds since 2001,
// uppercase ids), like the plans' schedules. Every field is optional: older rows don't have it.

/// A record's details. Nothing filled in is stored as nothing.
protocol Extra: Codable, Equatable, Sendable { init() }

extension Extra {
    static func read(_ data: Data?) -> Self { data.flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self() }
    var stored: Data? {
        guard self != Self() else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(self)
    }
}

struct ReceiptLine: Codable, Equatable, Sendable {
    var name: String
    /// For the whole line, not for one piece. Negative for a discount.
    var amountSen: Int
    var quantity: Int?
}

struct TransactionExtra: Extra, Subcategorised {
    /// Leaves the row out of spending, income, budgets and reports. It still moves the account's balance.
    var leftOut: Bool?
    var detail: String?
    var subcategoryID: UUID?
    /// The debt this row lent, borrowed or paid back.
    var debtID: UUID?
    /// The bill split this expense belongs to.
    var splitID: UUID?
    /// A shared purchase or settlement. Only the purchase carries the user's personal expense.
    var groupID: UUID?
    var personalSen: Int?
    /// This row paid that person back, or was paid by them (`PaybackLedger`).
    var personID: UUID?
    /// Their name in Paybacks. `merchant` is the bank's.
    var person: String?
    /// It was in Transactions before it was linked to a person or a loan, so unlinking keeps it.
    var linkedPerson: Bool?
    /// The category the user had chosen before it was linked, which comes back with unlinking.
    var before: CategoryPick?
    /// The user said it isn't somebody paying back, or took it out of Paybacks: Trekk never links it by itself (`PaybackMatch`).
    var notPayback: Bool?
    var items: [ReceiptLine]?
    /// Already in Transactions when the user linked it to a plan, so undoing the payment keeps it. The instalment it
    /// paid, or 0 for the plan as a whole. It isn't in `payLaterInstalment`, because app versions before this delete
    /// a payment with an instalment there when that instalment is undone.
    var matchedPayment: Int?
    /// Several instalments this one payment covered (`PlanPayments`). Empty: the user said it isn't for them, so it is never linked by itself.
    var plans: [PlanPart]?
    /// Unticking a subscription that linked an existing expense keeps the expense.
    var matchedSubscription: Bool?
    /// The merchant or person as the bank, Apple Pay or a file wrote it. `merchant` is what Trekk shows (`SmartName`). Nil on rows typed in.
    var detected: String?
    /// The user named this row, or removed its name: it no longer follows `detected`.
    var renamed: Bool?

    /// It belongs to Paybacks. Nothing that works by itself may turn it into something else.
    var isBetweenPeople: Bool { debtID != nil || groupID != nil || personID != nil }
    /// Only money between people, not something that was bought.
    var isRepayment: Bool { debtID != nil || personID != nil || (groupID != nil && personalSen == nil) }
}

struct CategoryExtra: Extra {
    /// The names of `subs` that can be chosen. All that app versions before build 144 know.
    var details: [String]?
    /// Read `Category.subcategories` instead: this is nil until somebody changes the category.
    var subs: [Subcategory]?
    /// How many of `CategoryRules.newDetails` this list has been offered, so a removed one stays away.
    var starters: Int?
}

struct AccountExtra: Extra {
    /// Money that isn't the user's own, such as a child's savings.
    var leftOutOfNetWorth: Bool?
    var note: String?
    /// The place the user gave it on Home and in lists, from 0. Nil comes after those, by name.
    var order: Int?
    /// How the card looks: ids from CardStyle.swift. Nil follows the provider.
    var logo: String?
    var design: String?
    var icon: String?
    /// What the bank's QR says and its colour (`PaymentQR`). The picture isn't kept.
    var qr: String?
    var qrColor: Int?
    /// Whose account it is and its number, for the card's other side and a shared QR. As the user wrote them.
    var holder: String?
    var number: String?
}

struct BudgetExtra: Extra {
    /// A `RepeatCycle`. Nil is monthly.
    var cycle: String?
    /// The limit is for one spending day, not for the whole period.
    var perDay: Bool?
    /// Days that count for a daily limit, 1 = Monday to 7 = Sunday. Nil is every day.
    var days: [Int]?
}

struct GoalExtra: Extra {
    var deadline: Date?
    /// Money added by itself: how much, how often (a `RepeatCycle`) and when next.
    var autoSen: Int?
    var autoCycle: String?
    var autoNext: Date?
    /// The chosen day of the month, which a short month can't show in `autoNext`.
    var autoDay: Int?
}

struct RecurringExtra: Extra, Subcategorised {
    var detail: String?
    var subcategoryID: UUID?
    /// A `RepeatCycle`. Nil is monthly, on `dayOfMonth`.
    var cycle: String?
    /// Days a daily item doesn't happen on, 1 = Monday to 7 = Sunday.
    var skipDays: [Int]?
    /// Where a transfer goes.
    var destinationAccountID: UUID?
    /// Whether an item that isn't a plain monthly expense or income is running. Its `isActive` is stored as false,
    /// because app versions before these existed would record it as a monthly payment.
    var active: Bool?
}

struct SubscriptionExtra: Extra, Subcategorised {
    var detail: String?
    var subcategoryID: UUID?
    /// Added as a bill, such as electricity, not as a subscription.
    var isBill: Bool?
    /// The amount changes, so it is asked for when the bill is ticked. `amountSen` is the usual amount, or 0.
    var varies: Bool?
    /// The last day it can fall due.
    var endsOn: Date?
    /// It records itself, though its payment is stored as "when I tick it": app versions without end dates would go on
    /// recording after the last one. Only read and written together with the payment.
    var automatic: Bool?
}

struct PayLaterExtra: Extra, Subcategorised {
    var detail: String?
    var subcategoryID: UUID?
    /// Identical orders in this one plan. Nil is one.
    var quantity: Int?
}

/// How often something repeats. Raw values are stored.
enum RepeatCycle: String, CaseIterable, Codable, Sendable {
    case daily, weekly, fortnightly, monthly, quarterly, semiannual, yearly

    var title: String {
        switch self {
        case .daily: "Daily"
        case .weekly: "Weekly"
        case .fortnightly: "Every 2 weeks"
        case .monthly: "Monthly"
        case .quarterly: "Every 3 months"
        case .semiannual: "Every 6 months"
        case .yearly: "Yearly"
        }
    }

    /// `anchorDay`: the chosen day of the month. A short month uses its last day without losing the choice.
    func next(after date: Date, anchorDay: Int, calendar: Calendar = Ledger.calendar) -> Date {
        let days: Int? = switch self { case .daily: 1; case .weekly: 7; case .fortnightly: 14; default: nil }
        if let days { return calendar.date(byAdding: .day, value: days, to: date) ?? date }
        let months = switch self { case .quarterly: 3; case .semiannual: 6; case .yearly: 12; default: 1 }
        guard let month = calendar.dateInterval(of: .month, for: date),
              let next = calendar.date(byAdding: .month, value: months, to: month.start),
              let length = calendar.range(of: .day, in: .month, for: next)?.count else { return date }
        return calendar.date(byAdding: .day, value: min(anchorDay, length) - 1, to: next) ?? date
    }
}

/// When the build on the iPhone stops opening (`RenewReminder`), so that Android reminds on the same days. It reads `expiry`.
struct Renewal: SyncedItem {
    static let kind = "renewal"
    var id = UUID(stable: kind)
    var expiry: Date
}

/// How an account's shared bank QR looks: the same on every phone. The one with the plain id is from when all accounts had one look.
struct QRLook: SyncedItem {
    static let kind = "qrLook"
    var id = UUID(stable: kind)
    static func id(of account: UUID) -> UUID { UUID(stable: "\(kind) \(account.uuidString)") }
    /// A card design, `photo`, or nil for the card's own.
    var design: String?
    var layout: String?
    var hidesNumber: Bool?
    /// Of the photo, from 0 to 1.
    var blur: Double?
    /// Zoom, x and y of the part of the photo each layout shows.
    var poster: [Double]?
    var card: [Double]?
}

/// The user's own picture behind it. A JPEG of at most about half a megabyte: Android can't read a database row over 2 MB.
struct QRBackground: SyncedItem {
    static let kind = "qrPhoto"
    var id = UUID(stable: kind)
    static func id(of account: UUID) -> UUID { UUID(stable: "\(kind) \(account.uuidString)") }
    var photo: Data
}

/// A small record of its own: a template, debt, split, asset and so on. All kinds share one synced table, so a
/// new kind only needs a Codable struct here and its twin on Android. Give every field added later a default or `?`.
protocol SyncedItem: Codable, Identifiable, Equatable, Sendable where ID == UUID {
    /// Stored, and the same on Android.
    static var kind: String { get }
    var id: UUID { get }
}
