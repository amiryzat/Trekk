import Foundation

/// Which payments a bank reported belong to somebody in Paybacks. Ported to Android in `domain/PaybackMatch.kt`; change both.
///
/// Trekk links one by itself only when the bank wrote a name that the user has linked to that person before and the amount
/// is exactly what is open. Everything less is a question: a payment given to the wrong person is worse than one more tap.
enum PaybackMatch {
    /// On the bank's row, when what the user had recorded themselves took its place.
    static let sameReason = "Already in Paybacks"
    static let day: TimeInterval = 86_400

    struct Match {
        var payment: Transaction
        var person: Payee
        /// What the user had already recorded for it, a transaction or a `PersonPayment`, called `what`.
        var recorded: UUID?
        var what: String?
        var sure = false

        var incoming: Bool { payment.type == .income }
        var question: String {
            recorded != nil ? "Already recorded?" : incoming ? "Did \(person.name) pay you back?" : "Did you pay \(person.name) back?"
        }

        func text(account: String) -> String {
            let sen = Money.format(payment.amountSen ?? 0)
            let place = [account, payment.occurredAt.map(PaybackMatch.dayText) ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
            let paid = "\(sen) \(incoming ? "from" : "to") \(payment.detectedName ?? "somebody") · \(place)"
            return recorded == nil ? paid : "\(paid)\n\nIs it the \(sen) you recorded for \(what ?? person.name)?"
        }
    }

    fileprivate static func dayText(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: Locale(identifier: "en_MY"), timeZone: Ledger.timeZone).day().month(.abbreviated).year())
    }

    /// What Trekk says about the payments it linked by itself.
    static func report(_ payments: [Transaction]) -> String {
        payments.map {
            let who = $0.extra.person ?? "", sen = Money.format($0.amountSen ?? 0)
            return $0.type == .income ? "\(who) paid you back \(sen)." : "You paid \(who) back \(sen)."
        }.joined(separator: "\n")
    }

    /// `fresh`: the bank's payments that aren't linked to anything. At most one for each person, because it changes what is open.
    static func find(_ fresh: [Transaction], ledger: PaybackLedger, outside: [PersonPayment], all: [Transaction]) -> [Match] {
        guard !fresh.isEmpty, !ledger.people.isEmpty else { return [] }
        let own = OwnTransfers.ownNames(all)
        // How a bank writes each of them, learned from the repayments that are theirs already. A loan may name the shop.
        var known: [String: Set<UUID>] = [:], whose: [UUID: PaybackLedger.Person] = [:]
        for person in ledger.people {
            for entry in person.entries {
                guard let row = entry.transaction else { continue }
                if whose[row.id] == nil { whose[row.id] = person }
                if entry.isPayment, let name = row.extra.detected { known[SmartName.key(name), default: []].insert(person.id) }
            }
        }
        let typed = all.filter { $0.status == .confirmed && $0.source == .manual && $0.extra.detected == nil && whose[$0.id] != nil }
        func order(_ t: Transaction) -> (Date, String) { (t.occurredAt ?? t.createdAt, t.id.uuidString) }
        let matches = fresh.sorted { order($0) < order($1) }.compactMap { match($0, ledger, typed, outside, whose, known, own) }
        var seen = Set<UUID>()
        return (matches.filter(\.sure) + matches.filter { !$0.sure }).filter { seen.insert($0.person.id).inserted }
    }

    private static func match(_ t: Transaction, _ ledger: PaybackLedger, _ typed: [Transaction], _ outside: [PersonPayment], _ whose: [UUID: PaybackLedger.Person],
                              _ known: [String: Set<UUID>], _ own: OwnTransfers.Names) -> Match? {
        guard let sen = t.amountSen, let paidAt = t.occurredAt else { return nil }
        let incoming = t.type == .income, name = t.detectedName
        func gap(_ date: Date?) -> TimeInterval { abs((date ?? .distantPast).timeIntervalSince(paidAt)) }
        if OwnTransfers.isOwn(name, own) { return nil }
        let isTransfer = t.paymentMethod == .bankTransfer || t.paymentMethod == .qr

        if let row = typed.filter({ $0.type == t.type && $0.amountSen == sen && $0.accountID == t.accountID && gap($0.occurredAt) <= day })
            .min(by: { gap($0.occurredAt) < gap($1.occurredAt) }), let person = whose[row.id] {
            return Match(payment: t, person: person.payee, recorded: row.id, what: row.extra.isRepayment ? nil : row.note ?? row.merchant)
        }
        if isTransfer, let paid = outside.filter({ $0.incoming == incoming && $0.amountSen == sen && gap($0.date) <= day }).min(by: { gap($0.date) < gap($1.date) }) {
            return Match(payment: t, person: Payee(id: paid.personID, name: paid.person), recorded: paid.id)
        }

        guard isTransfer, let name else { return nil }
        let today = Ledger.calendar.startOfDay(for: paidAt)
        // Nobody pays something back before it was there.
        let open = ledger.open.filter { person in
            (person.netSen > 0) == incoming && person.entries.contains { $0.leftSen > 0 && Ledger.calendar.startOfDay(for: $0.date) <= today }
        }
        func fits(_ person: PaybackLedger.Person) -> Bool { abs(person.netSen) == sen || person.entries.contains { $0.leftSen == sen } }
        let ids = known[SmartName.key(name)], bank = " \(CategoryRules.normalizedName(name)) "
        var theirs: [PaybackLedger.Person]
        if let ids { theirs = open.filter { ids.contains($0.id) } } else {
            theirs = open.filter { bank.contains(" \(CategoryRules.normalizedName($0.name)) ") }
            if theirs.isEmpty, incoming || t.paymentMethod == .bankTransfer { theirs = open.filter(fits) }
        }
        if theirs.count > 1 { theirs = theirs.filter(fits) }
        guard theirs.count == 1 else { return nil }
        return Match(payment: t, person: theirs[0].payee, sure: ids?.count == 1 && fits(theirs[0]))
    }
}

extension PaybackLedger.Person {
    /// What the user sends to ask for `sen` back. `pay`: where to, such as "Maybank 1234".
    func request(_ sen: Int, pay: String?) -> String {
        var lines = ["Hi \(name), could you pay me back \(Money.format(sen))?"]
        // Another amount than all of it isn't the sum of these.
        if sen == netSen {
            for entry in entries.filter({ $0.leftSen > 0 }).reversed().suffix(8) {
                let title: String
                switch entry.source {
                case .debt(let debt): title = debt.note ?? "Loan"
                case .bill(let bill):
                    let given = bill.title.isEmpty ? bill.merchant : bill.title
                    title = given.isEmpty || given.hasPrefix("Paid for ") ? "Shared cost" : given
                default: continue
                }
                lines.append("• \(title), \(PaybackMatch.dayText(entry.date)): \(Money.format(entry.leftSen))")
            }
        }
        if let pay { lines.append(pay) }
        return lines.joined(separator: "\n")
    }
}
