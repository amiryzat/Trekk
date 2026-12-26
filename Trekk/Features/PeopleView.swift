import SwiftData
import SwiftUI

/// Who Owes Who: money lent and borrowed, by person.
struct PeopleView: View {
    let repository: Repository

    @Query private var items: [ItemModel]
    @Query private var transactionModels: [TransactionModel]
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @State private var adding = false

    var body: some View {
        let ledger = DebtLedger(items.values(Debt.self), transactions: transactionModels.map(\.value))
        let shared = NetWorth.sharedBalances(transactionModels.map(\.value))
        let lent = shared.values.filter { $0 > 0 }.reduce(0, +)
        let owed = -shared.values.filter { $0 < 0 }.reduce(0, +)
        let people = ledger.people
        let open = people.filter { !$0.isSettled }.sorted { abs($0.netSen) > abs($1.netSen) }
        let settled = people.filter(\.isSettled)
        List {
            if lent + owed > 0 {
                NavigationLink { BillSplitView(repository: repository) } label: {
                    CardRow(symbol: "divide.circle", highlighted: true, title: "Bill Splits", subtitle: "You owe " + Money.format(owed),
                            amount: Money.format(lent), amountColor: Theme.income, caption: "owed to you")
                }.buttonStyle(.press).cardListRow()
            }
            if !people.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    PeopleFigure(title: "You are owed", sen: ledger.lentSen, color: ledger.lentSen > 0 ? Theme.income : Theme.text)
                    PeopleFigure(title: "You owe", sen: ledger.borrowedSen, color: ledger.borrowedSen > 0 ? Theme.burntOrange : Theme.text)
                }
                .padding(18)
                .card(radius: 22)
                .cardListRow()
            }
            ForEach(open) { row($0, ledger) }
            if !settled.isEmpty {
                Section { ForEach(settled) { row($0, ledger) } } header: { Text("Settled").foregroundStyle(Theme.muted).cardAlignedHeader() }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Who Owes Who")
        .navigationLinkIndicatorVisibility(.hidden)
        .themedScroll()
        .emptyPage(people.isEmpty && lent + owed == 0, "No debts yet", systemImage: "person.2")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Add debt", systemImage: "plus") { adding = true } } }
        .sheet(isPresented: $adding) { DebtForm(repository: repository, accounts: moneyAccounts(accountModels), debt: nil) }
    }

    private func row(_ person: DebtLedger.Person, _ ledger: DebtLedger) -> some View {
        let due = person.debts.filter { ledger.leftSen($0) > 0 }.compactMap(\.dueDate).min()
        let subtitle = person.isSettled ? "All paid back"
            : person.lentSen > 0 && person.borrowedSen > 0 ? "They owe \(Money.format(person.lentSen)), you owe \(Money.format(person.borrowedSen))"
            : due.map { "Due \(PayLaterFormat.dayYear($0))" } ?? "\(person.debts.count) debt\(person.debts.count == 1 ? "" : "s")"
        return NavigationLink { PersonView(repository: repository, personID: person.id) } label: {
            CardRow(symbol: person.isSettled ? "checkmark" : "person", highlighted: person.netSen > 0, title: person.name, subtitle: subtitle,
                    amount: Money.format(abs(person.netSen)), amountColor: person.isSettled ? Theme.muted : person.netSen > 0 ? Theme.income : Theme.text,
                    caption: person.netSen > 0 ? "owes you" : person.netSen < 0 ? "you owe" : person.isSettled ? "settled" : "even")
        }
        .buttonStyle(.press)
        .cardListRow()
    }
}

/// The accounts money can really move in. PayLater accounts only change through plans.
func moneyAccounts(_ models: [AccountModel]) -> [Account] { models.map(\.value).filter { $0.provider != .paylater } }

struct PeopleFigure: View {
    let title: String
    let sen: Int
    var color = Theme.text

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            Text(Money.format(sen)).font(Theme.font(.title3, weight: .semibold)).foregroundStyle(color)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct PersonView: View {
    let repository: Repository
    let personID: String

    private enum Sheet: Identifiable {
        case add(String), edit(Debt), pay(Debt), row(Transaction)
        var id: String {
            switch self {
            case .add: "add"
            case .edit(let debt): "edit\(debt.id)"
            case .pay(let debt): "pay\(debt.id)"
            case .row(let row): "row\(row.id)"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Query private var items: [ItemModel]
    @Query private var transactionModels: [TransactionModel]
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @State private var sheet: Sheet?
    @State private var deleting: Debt?
    @State private var errorMessage: String?

    var body: some View {
        let ledger = DebtLedger(items.values(Debt.self), transactions: transactionModels.map(\.value))
        let person = ledger.people.first { $0.id == personID }
        let history = ledger.history(person?.debts ?? [])
        List {
            if let person {
                if person.lentSen > 0 && person.borrowedSen > 0 {
                    HStack(alignment: .top, spacing: 12) {
                        PeopleFigure(title: "They owe you", sen: person.lentSen, color: Theme.income)
                        PeopleFigure(title: "You owe them", sen: person.borrowedSen, color: Theme.burntOrange)
                    }
                    .padding(18)
                    .card(radius: 22)
                    .cardListRow()
                }
                ForEach(person.debts.filter { ledger.leftSen($0) > 0 }) { card($0, ledger, history) }
                let settled = person.debts.filter { ledger.leftSen($0) == 0 }
                if !settled.isEmpty {
                    Section { ForEach(settled) { card($0, ledger, history) } } header: { Text("Settled").foregroundStyle(Theme.muted).cardAlignedHeader() }
                }
                Section {
                    historyCard(history)
                    if history.contains(where: \.isPayment) {
                        Text("Hold a payment to delete it.").font(Theme.font(.caption)).foregroundStyle(Theme.muted).cardListRow()
                    }
                } header: { Text("History").foregroundStyle(Theme.muted).cardAlignedHeader() }
            }
        }
        .listStyle(.plain)
        .navigationTitle(person?.name ?? "")
        .themedScroll()
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Add debt", systemImage: "plus") { sheet = .add(person?.name ?? "") } }
        }
        // Deleted, or given another name.
        .onChange(of: person == nil) { _, gone in if gone { dismiss() } }
        .sheet(item: $sheet) { sheet in
            let accounts = moneyAccounts(accountModels)
            switch sheet {
            case .add(let name): DebtForm(repository: repository, accounts: accounts, debt: nil, person: name)
            case .edit(let debt):
                let start = ledger.history([debt]).last { !$0.isPayment }
                DebtForm(repository: repository, accounts: accounts, debt: debt, start: start)
            case .pay(let debt): DebtPaymentForm(repository: repository, accounts: accounts, debt: debt, leftSen: ledger.leftSen(debt))
            case .row(let row):
                TransactionFormView(repository: repository, accounts: accountModels.map(\.value), categories: categoryModels.map(\.value), editing: row)
            }
        }
        .confirmationDialog("Delete this debt?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { debt in
            let rows = ledger.history([debt]).filter { $0.transaction != nil }.count
            if rows > 0 {
                Button("Delete debt, keep transactions") { delete(debt, false) }
                Button("Delete both", role: .destructive) { delete(debt, true) }
            } else {
                Button("Delete debt", role: .destructive) { delete(debt, false) }
            }
        } message: { debt in
            let rows = ledger.history([debt]).filter { $0.transaction != nil }.count
            Text(rows == 0 ? "It has no transactions, so no balance changes."
                 : "It has \(rows) transaction\(rows == 1 ? "" : "s"). Kept, they stay in the account's balance and still don't count as spending or income. Deleted, the balance goes back.")
        }
        .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func card(_ debt: Debt, _ ledger: DebtLedger, _ history: [DebtLedger.Entry]) -> some View {
        let left = ledger.leftSen(debt), total = ledger.totalSen(debt), extra = ledger.extraSen(debt)
        let start = history.last { $0.debt.id == debt.id && !$0.isPayment }?.date ?? debt.date
        let late = left > 0 && (debt.dueDate.map { $0 < Ledger.calendar.startOfDay(for: .now) } ?? false)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(debt.direction.title) \(Money.format(total))").font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(PayLaterFormat.dayYear(start)).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    if let due = debt.dueDate, left > 0 {
                        Text("\(late ? "Was due" : "Due") \(PayLaterFormat.dayYear(due))").font(Theme.font(.caption)).foregroundStyle(late ? Theme.warning : Theme.muted)
                    }
                    if let note = debt.note { Text(note).font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
                }
                Spacer(minLength: 8)
                Menu {
                    Button("Edit", systemImage: "pencil") { sheet = .edit(debt) }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = debt }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(Theme.muted).frame(width: 44, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Debt options")
            }
            ProgressView(value: Double(min(total - left, total)), total: Double(max(total, 1)))
                .tint(debt.direction == .lent ? Theme.income : Theme.controlAccent)
                .accessibilityHidden(true)
            HStack {
                Text(left > 0 ? "\(Money.format(left)) left" : extra > 0 ? "Paid back, and \(Money.format(extra)) extra" : "Paid back")
                    .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(left > 0 ? Theme.text : Theme.income)
                Spacer()
                if left > 0 {
                    Button { sheet = .pay(debt) } label: {
                        Text("Record payment").font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.apricot)
                            .padding(.horizontal, 12).padding(.vertical, 7).background(Theme.raised, in: .capsule)
                    }
                    .buttonStyle(.press)
                }
            }
        }
        .padding(16)
        .card(radius: 18)
        .cardListRow()
    }

    private func historyCard(_ history: [DebtLedger.Entry]) -> some View {
        VStack(spacing: 0) {
            ForEach(history) { entry in
                if entry.id != history.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 52) }
                let incoming = (entry.debt.direction == .borrowed) != entry.isPayment
                let account = entry.transaction.map { row in accountModels.first { $0.id == row.accountID }?.name ?? "Unknown account" }
                let open = { if let row = entry.transaction { sheet = .row(row) } else if !entry.isPayment { sheet = .edit(entry.debt) } }
                let row = CardRow(symbol: incoming ? "arrow.down.left" : "arrow.up.right", highlighted: incoming,
                            title: !entry.isPayment ? entry.debt.direction.title : entry.debt.direction == .lent ? "They paid back" : "You paid back",
                            subtitle: PayLaterFormat.dayYear(entry.date), amount: Money.format(entry.amountSen),
                            amountColor: incoming ? Theme.income : Theme.text, caption: account ?? "No account",
                            drawsCard: false, compact: true, smallText: true)
                if entry.isPayment {
                    HoldRow(action: open) { row } menu: { Button("Delete payment", systemImage: "trash", role: .destructive) { remove(entry) } }
                } else {
                    Button(action: open) { row }.buttonStyle(.press)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        .card(radius: 24)
        .cardListRow()
    }

    private func remove(_ entry: DebtLedger.Entry) {
        run {
            if let row = entry.transaction { try repository.deleteTransaction(id: row.id) }
            else { try repository.removeDebtPayment(debtID: entry.debt.id, paymentID: entry.id) }
        }
    }
    private func delete(_ debt: Debt, _ rows: Bool) { run { try repository.deleteDebt(id: debt.id, withTransactions: rows) } }
    private func run(_ action: () throws -> Void) { do { try action() } catch { errorMessage = userMessage(for: error) } }
}

private struct DebtForm: View {
    let repository: Repository
    let accounts: [Account]
    let debt: Debt?

    private let draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var person: String
    @Kept private var direction: Debt.Direction
    @Kept private var amountText: String
    @Kept private var date: Date
    @Kept private var hasDue: Bool
    @Kept private var due: Date
    @Kept private var note: String
    @Kept private var accountID: UUID?
    @State private var errorMessage: String?

    init(repository: Repository, accounts: [Account], debt: Debt?, person: String = "", start: DebtLedger.Entry? = nil) {
        self.repository = repository
        self.accounts = accounts
        self.debt = debt
        let draft = FormDraft("debt", debt?.id.uuidString ?? "new" + person, of: debt, in: repository.defaults)
        self.draft = draft
        _person = Kept(debt?.person ?? person, "person", draft)
        _direction = Kept(debt?.direction ?? .lent, "direction", draft)
        _amountText = Kept(moneyText(start?.amountSen ?? debt?.amountSen), "amountText", draft)
        _date = Kept(start?.date ?? debt?.date ?? .now, "date", draft)
        _hasDue = Kept(debt?.dueDate != nil, "hasDue", draft)
        _due = Kept(debt?.dueDate ?? Ledger.calendar.date(byAdding: .month, value: 1, to: .now) ?? .now, "due", draft)
        _note = Kept(debt?.note ?? "", "note", draft)
        _accountID = Kept(start?.transaction?.accountID, "accountID", draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Direction", selection: $direction) {
                        Text("I lent").tag(Debt.Direction.lent)
                        Text("I borrowed").tag(Debt.Direction.borrowed)
                    }
                    .pickerStyle(.segmented)
                    MoneyField(text: $amountText, large: true)
                    ClearableTextField(title: direction == .lent ? "Who owes you" : "Who you owe", text: $person)
                }
                .listRowBackground(Theme.card)
                Section {
                    DatePicker("Date", selection: $date)
                    Toggle("Due date", isOn: $hasDue)
                    if hasDue { DatePicker("Due", selection: $due, displayedComponents: .date) }
                    ClearableTextField(title: "Note (optional)", text: $note)
                }
                .environment(\.calendar, Ledger.calendar)
                .environment(\.timeZone, Ledger.timeZone)
                .listRowBackground(Theme.card)
                Section {
                    DebtAccountPicker(title: direction == .lent ? "Paid from" : "Received in", accounts: accounts, selection: $accountID)
                } footer: {
                    FormFooterNote(text: "With an account, its balance moves. It never counts as spending or income. If a bank alert already logged this payment, delete that entry, or it moves the balance twice.")
                }
                .listRowBackground(Theme.card)
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(Theme.error) }.listRowBackground(Theme.card) }
            }
            .themedForm()
            .tint(Theme.amber)
            .navigationTitle(debt == nil ? "New debt" : "Edit debt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .ends(draft)
    }

    private func save() {
        switch Money.parse(amountText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let sen):
            var saved = debt ?? Debt(person: "", direction: direction, amountSen: sen, date: date)
            saved.person = person; saved.direction = direction; saved.amountSen = sen; saved.date = date; saved.note = note
            saved.dueDate = hasDue ? Ledger.calendar.startOfDay(for: due) : nil
            do { try repository.saveDebt(saved, accountID: accountID); dismiss() } catch { errorMessage = userMessage(for: error) }
        }
    }
}

private struct DebtAccountPicker: View {
    let title: String
    let accounts: [Account]
    @Binding var selection: UUID?

    var body: some View {
        Picker(title, selection: $selection) {
            Text("No account").tag(UUID?.none)
            ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
        }
    }
}

private struct DebtPaymentForm: View {
    let repository: Repository
    let accounts: [Account]
    let debt: Debt
    let leftSen: Int

    private let draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var amountText: String
    @Kept private var date: Date
    @Kept private var accountID: UUID?
    @State private var errorMessage: String?

    init(repository: Repository, accounts: [Account], debt: Debt, leftSen: Int) {
        self.repository = repository
        self.accounts = accounts
        self.debt = debt
        self.leftSen = leftSen
        let draft = FormDraft("debtPayment", debt.id.uuidString, of: [leftSen], in: repository.defaults)
        self.draft = draft
        _date = Kept(.now, "date", draft)
        _accountID = Kept(nil, "accountID", draft)
        _amountText = Kept(moneyText(leftSen), "amountText", draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    MoneyField(text: $amountText, large: true)
                    if case .success(let sen) = Money.parse(amountText), sen != leftSen {
                        Text(sen < leftSen ? "\(Money.format(leftSen - sen)) will be left." : "This is \(Money.format(sen - leftSen)) more than what's left.")
                            .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                } header: { Text(debt.direction == .lent ? "\(debt.person) paid you back" : "You paid \(debt.person) back").foregroundStyle(Theme.muted).textCase(nil) }
                .listRowBackground(Theme.card)
                Section {
                    DatePicker("Date", selection: $date)
                        .environment(\.calendar, Ledger.calendar)
                        .environment(\.timeZone, Ledger.timeZone)
                    DebtAccountPicker(title: debt.direction == .lent ? "Received in" : "Paid from", accounts: accounts, selection: $accountID)
                } footer: {
                    FormFooterNote(text: "With an account, its balance moves. It never counts as spending or income. If a bank alert already logged this payment, delete that entry, or it moves the balance twice.")
                }
                .listRowBackground(Theme.card)
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(Theme.error) }.listRowBackground(Theme.card) }
            }
            .themedForm()
            .tint(Theme.amber)
            .navigationTitle("Record payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .ends(draft)
    }

    private func save() {
        switch Money.parse(amountText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let sen):
            do { try repository.payBack(debtID: debt.id, amountSen: sen, date: date, accountID: accountID); dismiss() }
            catch { errorMessage = userMessage(for: error) }
        }
    }
}
