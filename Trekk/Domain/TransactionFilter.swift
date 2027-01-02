import Foundation

/// A stretch of days that moves along with today. Raw values are stored.
enum DatePeriod: String, CaseIterable, Codable, Sendable {
    case thisWeek, thisMonth, lastMonth, last90Days, thisYear
    /// Since build 112. Older versions skip them.
    case today, last7Days, last30Days, last12Weeks, last6Months, last12Months

    /// The first page of the period bar. They end today.
    static let rolling: [DatePeriod] = [.last7Days, .last30Days, .last12Weeks, .last6Months, .last12Months]

    var title: String {
        switch self {
        case .today: "Today"
        case .last7Days: "Last 7 days"
        case .last30Days: "Last 30 days"
        case .last12Weeks: "Last 12 weeks"
        case .last6Months: "Last 6 months"
        case .last12Months: "Last 12 months"
        case .thisWeek: "This week"
        case .thisMonth: "This month"
        case .lastMonth: "Last month"
        case .last90Days: "Last 90 days"
        case .thisYear: "This year"
        }
    }

    /// The first and the last day, in Kuala Lumpur.
    func days(at now: Date) -> ClosedRange<Date> {
        let calendar = Ledger.calendar, today = calendar.startOfDay(for: now)
        func whole(_ unit: Calendar.Component, _ date: Date) -> ClosedRange<Date> {
            guard let interval = calendar.dateInterval(of: unit, for: date),
                  let last = calendar.date(byAdding: .day, value: -1, to: interval.end) else { return today...today }
            return interval.start...last
        }
        func since(_ unit: Calendar.Component, _ count: Int) -> ClosedRange<Date> {
            let before = calendar.date(byAdding: unit, value: -count, to: today) ?? today
            return (calendar.date(byAdding: .day, value: 1, to: before) ?? today)...today
        }
        return switch self {
        case .today: today...today
        case .last7Days: since(.day, 7)
        case .last30Days: since(.day, 30)
        case .last12Weeks: since(.day, 84)
        case .last6Months: since(.month, 6)
        case .last12Months: since(.year, 1)
        case .thisWeek: whole(.weekOfYear, today)
        case .thisMonth: whole(.month, today)
        case .lastMonth: whole(.month, calendar.date(byAdding: .month, value: -1, to: Ledger.startOfMonth(containing: today)) ?? today)
        case .last90Days: (calendar.date(byAdding: .day, value: -89, to: today) ?? today)...today
        case .thisYear: whole(.year, today)
        }
    }
}

/// Raw values are stored.
enum TransactionSort: String, CaseIterable, Codable, Sendable {
    case newest, oldest, highest, lowest

    var title: String {
        switch self {
        case .newest: "Newest first"
        case .oldest: "Oldest first"
        case .highest: "Highest amount"
        case .lowest: "Lowest amount"
        }
    }

    /// Sorted by amount, days no longer keep rows together.
    var isByAmount: Bool { self == .highest || self == .lowest }
}

/// What Transactions and Statistics show. Several choices of one kind add up ("Food or Transport"); different kinds narrow it
/// down ("and paid with this account"). Saved ones have a name.
struct TransactionFilter: SyncedItem {
    static let kind = "filter"
    var id = UUID()
    var name = ""
    var query: String?
    var types: Set<TransactionType> = []
    var categoryIDs: Set<UUID> = []
    /// Subcategories, together with `categoryIDs`. Not needed for one whose category is chosen.
    var subcategoryIDs: Set<UUID> = []
    /// Payments without a category, together with `categoryIDs`.
    var noCategory = false
    var accountIDs: Set<UUID> = []
    /// Both included.
    var minSen: Int?
    var maxSen: Int?
    /// Wins over `from` and `to`, which are the first and last day the user chose, both included.
    var period: DatePeriod?
    var from: Date?
    var to: Date?
    var sort = TransactionSort.newest

    /// The types to choose from. Balance adjustments aren't payments.
    static let types: [TransactionType] = [.expense, .income, .transfer, .refund]

    /// One thing that is on, and can be switched off by itself.
    enum Part: Hashable, Sendable {
        case type(TransactionType), category(UUID), subcategory(UUID), noCategory, account(UUID), amount, query, dates, sort
    }

    /// What the card above the list breaks down by category.
    enum Breakdown: Sendable { case spending, income }

    var search: String { (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Whether anything is left out. Sorting leaves nothing out.
    var isOn: Bool {
        !types.isEmpty || !categoryIDs.isEmpty || !subcategoryIDs.isEmpty || noCategory || !accountIDs.isEmpty || minSen != nil || maxSen != nil
            || !search.isEmpty || period != nil || from != nil
    }

    func days(at now: Date = .now) -> ClosedRange<Date>? {
        if let period { return period.days(at: now) }
        return from.map { min($0, to ?? $0)...max($0, to ?? $0) }
    }

    /// Nothing to break down when only transfers are shown: they are neither spending nor income.
    var breakdown: Breakdown? {
        if types.isEmpty || types.contains(.expense) || types.contains(.refund) { return .spending }
        return types.contains(.income) ? .income : nil
    }

    /// Every list and total of Transactions, its calendar and Statistics comes from here, so they always agree.
    /// A transfer is one row, also when both of its accounts are chosen.
    func apply(to transactions: [Transaction], accounts: [Account], categories: [Category], now: Date = .now) -> [Transaction] {
        let on = without(missingFrom: accounts, categories)
        let known = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        var found: [CategoryPick: Bool] = [:]
        func isChosen(_ t: Transaction, in category: Category) -> Bool {
            guard !on.subcategoryIDs.isEmpty else { return false }
            let pick = CategoryPick(category.id, t.extra)
            if let known = found[pick] { return known }
            let result = category.subcategory(of: pick).map { on.subcategoryIDs.contains($0.id) } ?? false
            found[pick] = result
            return result
        }
        let limits = [on.minSen, on.maxSen].compactMap(\.self)
        let least = on.minSen == nil ? 0 : limits.min()!, most = on.maxSen == nil ? Int.max : limits.max()!
        return Ledger.filter(transactions, query: on.search, dateRange: on.days(at: now), accounts: accounts, categories: categories).filter { t in
            if !on.types.isEmpty, !(t.type.map(on.types.contains) ?? false) { return false }
            if !on.accountIDs.isEmpty, ![t.accountID, t.destinationAccountID].contains(where: { $0.map(on.accountIDs.contains) ?? false }) { return false }
            if !limits.isEmpty, !(least...most).contains(t.amountSen ?? -1) { return false }
            guard on.noCategory || !on.categoryIDs.isEmpty || !on.subcategoryIDs.isEmpty else { return true }
            if let id = t.categoryID, let category = known[id] { return on.categoryIDs.contains(id) || isChosen(t, in: category) }
            return on.noCategory && t.type != .transfer && t.type?.isBalanceAdjustment != true  // those never have one
        }
    }

    /// Everything that is on, in words.
    func parts(accounts: [Account], categories: [Category]) -> [(part: Part, label: String)] {
        var parts: [(part: Part, label: String)] = Self.types.filter(types.contains).map { (.type($0), $0.rawValue.capitalized) }
        parts += categories.filter { categoryIDs.contains($0.id) }.map { (.category($0.id), $0.name) }
        if !subcategoryIDs.isEmpty {
            parts += categories.flatMap { category in
                category.subcategories.filter { subcategoryIDs.contains($0.id) }.map { (.subcategory($0.id), "\(category.name): \($0.name)") }
            }
        }
        if noCategory { parts.append((.noCategory, "No category")) }
        parts += accounts.filter { accountIDs.contains($0.id) }.map { (.account($0.id), $0.name) }
        switch (minSen, maxSen) {
        case (let low?, let high?): parts.append((.amount, "\(Money.format(min(low, high))) – \(Money.format(max(low, high)))"))
        case (let low?, nil): parts.append((.amount, "\(Money.format(low)) or more"))
        case (nil, let high?): parts.append((.amount, "\(Money.format(high)) or less"))
        case (nil, nil): break
        }
        if !search.isEmpty { parts.append((.query, "“\(search)”")) }
        if let period { parts.append((.dates, period.title)) } else if let days = days() { parts.append((.dates, Self.words(days))) }
        if sort != .newest { parts.append((.sort, sort.title)) }
        return parts
    }

    /// "1 Dec 2026 – 25 Dec 2026", or one day.
    static func words(_ days: ClosedRange<Date>) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "en_MY"), timeZone: Ledger.timeZone).day().month(.abbreviated).year()
        let first = days.lowerBound.formatted(style), last = days.upperBound.formatted(style)
        return first == last ? first : "\(first) – \(last)"
    }

    func removing(_ part: Part) -> TransactionFilter {
        var filter = self
        switch part {
        case .type(let type): filter.types.remove(type)
        case .category(let id): filter.categoryIDs.remove(id)
        case .subcategory(let id): filter.subcategoryIDs.remove(id)
        case .noCategory: filter.noCategory = false
        case .account(let id): filter.accountIDs.remove(id)
        case .amount: (filter.minSen, filter.maxSen) = (nil, nil)
        case .query: filter.query = nil
        case .dates: (filter.period, filter.from, filter.to) = (nil, nil, nil)
        case .sort: filter.sort = .newest
        }
        return filter
    }

    /// "Expense · Food · Synthetic Bank · This month".
    func summary(accounts: [Account], categories: [Category]) -> String {
        parts(accounts: accounts, categories: categories).map(\.label).joined(separator: " · ")
    }

    /// "24 transactions · Income RM2,000.00 · Transfers RM300.00": how much was found, and the money the card doesn't show.
    func result(_ rows: [Transaction]) -> String {
        let income = breakdown == .income ? 0 : rows.reduce(0) { $0 + $1.incomeSen }
        let moved = rows.reduce(0) { $0 + ($1.type == .transfer ? $1.amountSen ?? 0 : 0) }
        return [rows.count == 1 ? "1 transaction" : "\(rows.count) transactions", income == 0 ? nil : "Income \(Money.format(income))",
                moved == 0 ? nil : "Transfers \(Money.format(moved))"].compactMap(\.self).joined(separator: " · ")
    }

    /// A deleted account or category leaves nothing to filter by.
    func without(missingFrom accounts: [Account], _ categories: [Category]) -> TransactionFilter {
        var filter = self
        filter.accountIDs.formIntersection(accounts.map(\.id))
        filter.categoryIDs.formIntersection(categories.map(\.id))
        if !subcategoryIDs.isEmpty { filter.subcategoryIDs.formIntersection(categories.flatMap(\.subcategories).map(\.id)) }
        return filter
    }
}

/// Stored like the other items: nothing empty is written, and the names are the same on Android.
extension TransactionFilter {
    private enum Key: String, CodingKey {
        case id, name, query, types, categoryIDs, subcategoryIDs, noCategory, accountIDs, minSen, maxSen, period, from, to, sort
        /// One of each, up to build 90.
        case type, categoryID, accountID
    }

    init(from decoder: any Decoder) throws {
        let row = try decoder.container(keyedBy: Key.self)
        id = try row.decode(UUID.self, forKey: .id)
        name = try row.decodeIfPresent(String.self, forKey: .name) ?? ""
        query = try row.decodeIfPresent(String.self, forKey: .query)
        // Read as text: a newer app may know more of them.
        let names = try row.decodeIfPresent([String].self, forKey: .types) ?? [row.decodeIfPresent(String.self, forKey: .type)].compactMap(\.self)
        types = Set(names.compactMap(TransactionType.init))
        categoryIDs = try Set(row.decodeIfPresent([UUID].self, forKey: .categoryIDs) ?? [row.decodeIfPresent(UUID.self, forKey: .categoryID)].compactMap(\.self))
        subcategoryIDs = try Set(row.decodeIfPresent([UUID].self, forKey: .subcategoryIDs) ?? [])
        noCategory = try row.decodeIfPresent(Bool.self, forKey: .noCategory) ?? false
        accountIDs = try Set(row.decodeIfPresent([UUID].self, forKey: .accountIDs) ?? [row.decodeIfPresent(UUID.self, forKey: .accountID)].compactMap(\.self))
        minSen = try row.decodeIfPresent(Int.self, forKey: .minSen)
        maxSen = try row.decodeIfPresent(Int.self, forKey: .maxSen)
        period = try row.decodeIfPresent(String.self, forKey: .period).flatMap(DatePeriod.init)
        from = try row.decodeIfPresent(Date.self, forKey: .from)
        to = try row.decodeIfPresent(Date.self, forKey: .to)
        sort = try row.decodeIfPresent(String.self, forKey: .sort).flatMap(TransactionSort.init) ?? .newest
    }

    func encode(to encoder: any Encoder) throws {
        var row = encoder.container(keyedBy: Key.self)
        try row.encode(id, forKey: .id)
        try row.encode(name, forKey: .name)
        try row.encodeIfPresent(search.isEmpty ? nil : search, forKey: .query)
        if !types.isEmpty { try row.encode(types.map(\.rawValue).sorted(), forKey: .types) }
        if !categoryIDs.isEmpty { try row.encode(categoryIDs.sorted { $0.uuidString < $1.uuidString }, forKey: .categoryIDs) }
        if !subcategoryIDs.isEmpty { try row.encode(subcategoryIDs.sorted { $0.uuidString < $1.uuidString }, forKey: .subcategoryIDs) }
        if noCategory { try row.encode(true, forKey: .noCategory) }
        if !accountIDs.isEmpty { try row.encode(accountIDs.sorted { $0.uuidString < $1.uuidString }, forKey: .accountIDs) }
        try row.encodeIfPresent(minSen, forKey: .minSen)
        try row.encodeIfPresent(maxSen, forKey: .maxSen)
        try row.encodeIfPresent(period, forKey: .period)
        try row.encodeIfPresent(period == nil ? from : nil, forKey: .from)
        try row.encodeIfPresent(period == nil ? to : nil, forKey: .to)
        if sort != .newest { try row.encode(sort, forKey: .sort) }
    }
}

extension Transaction {
    /// The same payment again, as typed in now: nothing of where it came from or what it was linked to.
    func duplicate(at date: Date) -> TransactionDraft {
        var extra = extra
        // Left out because it was a debt; the copy isn't one.
        if extra.isBetweenPeople { extra.leftOut = nil }
        extra.groupID = nil
        extra.personalSen = nil
        extra.debtID = nil
        extra.personID = nil
        extra.person = nil
        extra.linkedPerson = nil
        extra.before = nil
        extra.notPayback = nil
        extra.splitID = nil
        extra.matchedPayment = nil
        extra.plans = nil
        extra.detected = nil
        extra.renamed = nil
        return TransactionDraft(type: type, amountSen: amountSen, occurredAt: date, accountID: accountID,
                                destinationAccountID: destinationAccountID, categoryID: categoryID, merchant: merchant, note: note,
                                paymentMethod: paymentMethod, extra: extra)
    }
}
