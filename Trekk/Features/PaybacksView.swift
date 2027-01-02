import SwiftData
import SwiftUI

/// Paybacks: who owes the user and whom the user owes, one card for each person.
struct PaybacksView: View {
    let repository: Repository

    @Query private var items: [ItemModel]
    @Payments private var payments
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var adding = false

    var body: some View {
        let ledger = PaybackLedger(items, payments)
        let settled = ledger.people.filter(\.isSettled)
        CardPage {
            if !ledger.people.isEmpty {
                let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                layout {
                    PeopleFigure(title: "To collect", sen: ledger.collectSen, color: ledger.collectSen > 0 ? Theme.income : Theme.text)
                    PeopleFigure(title: "To pay", sen: ledger.oweSen, color: ledger.oweSen > 0 ? Theme.burntOrange : Theme.text)
                }
                .padding(18)
                .card(radius: 22)
                .cardListRow()
            }
            ForEach(ledger.open) { person in row(person).cardListRow() }
            if ledger.people.isEmpty {
                ContentUnavailableView("No paybacks yet", glyph: "person.2").belowCards()
            }
            NavigationLink { BillSplitView(repository: repository) } label: {
                CardRow(symbol: "divide.circle", title: "Bill Splits", subtitle: "By item, percentage or receipt")
            }
            .buttonStyle(.press)
            .cardListRow()
            if !settled.isEmpty {
                FoldCard(title: "Settled", note: "\(settled.count)") {
                    ForEach(settled) { row($0, inCard: true) }
                }
                .cardListRow()
            }
        }
        .navigationTitle("Paybacks")
        .navigationLinkIndicatorVisibility(.hidden)
        .themedScroll()
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Add", glyph: "plus") { adding = true } } }
        .sheet(isPresented: $adding) { PaybackForm(repository: repository, ledger: ledger) }
    }

    private func row(_ person: PaybackLedger.Person, inCard: Bool = false) -> some View {
        NavigationLink { PersonView(repository: repository, personID: person.id) } label: {
            CardRow(symbol: person.isSettled ? "checkmark" : "person.fill", title: person.name,
                    subtitle: person.dueDate.map { "Due \(PayLaterFormat.dayYear($0))" } ?? PayLaterFormat.dayYear(person.entries[0].date),
                    amount: person.isSettled ? "Settled" : Money.format(abs(person.netSen)),
                    amountColor: person.isSettled ? Theme.muted : person.netSen > 0 ? Theme.income : Theme.text,
                    caption: person.isSettled ? nil : person.netSen > 0 ? "owes you" : "you owe",
                    drawsCard: !inCard, compact: inCard)
        }
        .buttonStyle(.press)
    }
}

/// The same page opened on top of another one.
struct PaybacksSheet: View {
    let repository: Repository
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PaybacksView(repository: repository)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
    }
}

extension PaybackLedger {
    init(_ items: [ItemModel], _ transactions: [Transaction]) {
        let payments = items.values(BillPayment.self)
        self.init(debts: items.values(Debt.self), bills: items.values(SharedBill.self).map { $0.including(payments) },
                  payments: items.values(PersonPayment.self), transactions: transactions)
    }
}

/// The accounts money can really move in. PayLater accounts only change through plans.
func moneyAccounts(_ models: [AccountModel]) -> [Account] { models.map(\.value).filter { $0.provider != .paylater }.inOrder }

struct PeopleFigure: View {
    let title: String
    let sen: Int
    var color = Theme.text

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            RollingText(Money.format(sen), font: Theme.font(.title3, weight: .semibold), color: color)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct PersonView: View {
    let repository: Repository
    let personID: UUID

    private enum Sheet: Identifiable {
        case add, pay, loan(Debt), payLoan(Debt), bill(UUID), row(Transaction)
        var id: String {
            switch self {
            case .add: "add"
            case .pay: "pay"
            case .loan(let debt): "loan\(debt.id)"
            case .payLoan(let debt): "pay\(debt.id)"
            case .bill(let id): "bill\(id)"
            case .row(let row): "row\(row.id)"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @Query private var items: [ItemModel]
    @Payments private var payments
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @State private var sheet: Sheet?
    @State private var deleting: PaybackLedger.Entry?
    @State private var renaming = false
    @State private var newName = ""
    @State private var errorMessage: String?

    var body: some View {
        let ledger = PaybackLedger(items, payments)
        let person = ledger.people.first { $0.id == personID }
        CardPage {
            if let person {
                VStack(alignment: .leading, spacing: 6) {
                    Text(person.isSettled ? "All settled" : person.netSen > 0 ? "Owes you" : "You owe").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                    RollingText(Money.format(abs(person.netSen)), font: Theme.font(.largeTitle, weight: .bold), color: person.netSen > 0 ? Theme.income : Theme.text)
                        .lineLimit(1).minimumScaleFactor(0.5)
                    if let due = person.dueDate {
                        let late = due < Ledger.calendar.startOfDay(for: .now)
                        Text("\(late ? "Was due" : "Due") \(PayLaterFormat.dayYear(due))").font(Theme.font(.caption)).foregroundStyle(late ? Theme.warning : Theme.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .card(radius: 22)
                .cardListRow()
                buttons.cardListRow()
                if person.netSen > 0 {
                    NavigationLink { PaybackAskView(person: person) } label: { Text("Ask for payment").besideButton(Theme.text) }
                        .buttonStyle(.press)
                        .navigationLinkIndicatorVisibility(.hidden)
                        .cardListRow()
                }
                Section { historyCard(person) } header: { Text("History").foregroundStyle(Theme.muted).cardAlignedHeader() }
            }
        }
        .navigationTitle(person?.name ?? "")
        .themedScroll()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Options", glyph: "ellipsis") {
                    Button("Rename", glyph: "pencil") { newName = person?.name ?? ""; renaming = true }
                }
            }
        }
        // The last record is gone, or they were joined with somebody else.
        .onChange(of: person == nil) { _, gone in if gone { dismiss() } }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .add: PaybackForm(repository: repository, ledger: ledger, person: person?.name)
            case .pay: RepayForm(repository: repository, ledger: ledger, person: person)
            case .loan(let debt): PaybackForm(repository: repository, ledger: ledger, debt: debt, start: person?.entries.first { $0.id == debt.id.uuidString })
            case .payLoan(let debt): RepayForm(repository: repository, ledger: ledger, person: person, debt: debt)
            case .bill(let id): BillSplitSheet(repository: repository, focus: id)
            case .row(let row):
                TransactionFormView(repository: repository, accounts: accountModels.map(\.value), categories: categoryModels.map(\.value), editing: row)
            }
        }
        .alert("Rename", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { if let person { run { try repository.renamePerson(person.payee, to: newName) } } }
        } message: { Text("A name you already use makes them one person.") }
        .alert(deleting?.isBill == true ? "Delete this split?" : "Delete this loan?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { entry in
            if case .debt(let debt) = entry.source, payments.contains(where: { $0.extra.debtID == debt.id && $0.extra.linkedPerson != true }) {
                Button("Delete loan, keep transactions") { run { try repository.deleteDebt(id: debt.id, withTransactions: false) } }
                Button("Delete both", role: .destructive) { run { try repository.remove(entry) } }
            } else {
                Button("Delete", role: .destructive) { run { try repository.remove(entry) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            switch entry.source {
            case .bill(let bill):
                Text(bill.linked ? "It is deleted for everyone in it. The original transaction stays and its full cost counts again."
                     : "It is deleted for everyone in it, and so is the expense created for it.")
            case .debt(let debt):
                let rows = payments.filter { $0.extra.debtID == debt.id }
                if rows.contains(where: { $0.extra.linkedPerson == true }) { Text("Transactions that were there before stay and count again.") }
                else if !rows.isEmpty { Text("The transactions made for it can be deleted too.") }
            default: EmptyView()
            }
        }
        .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private var buttons: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Button { sheet = .add } label: { Text("Add").besideButton(Theme.text) }
            Button { sheet = .pay } label: { Text("Paid back").besideButton(Theme.onAction, fill: Theme.actionFill) }
        }
        .buttonStyle(.press)
    }

    private func historyCard(_ person: PaybackLedger.Person) -> some View {
        VStack(spacing: 0) {
            ForEach(person.entries) { entry in
                if entry.id != person.entries.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 52) }
                HoldRow { open(entry) } label: { row(entry) } menu: {
                    if case .debt(let debt) = entry.source, entry.leftSen > 0 { Button("Paid back", glyph: "checkmark") { sheet = .payLoan(debt) } }
                    Button("Delete", glyph: "trash", role: .destructive) { delete(entry) }
                }
                .swipeToDelete(inCard: true) { delete(entry) }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        .rowsCard()
        .cardListRow()
    }

    private func row(_ entry: PaybackLedger.Entry) -> some View {
        let account = entry.transaction.flatMap { row in accountModels.first { $0.id == row.accountID }?.name }
        let title = switch entry.source {
        case .debt(let debt): debt.note ?? debt.direction.title
        case .bill(let bill): bill.heading
        default: entry.raises ? "You paid them back" : "They paid you back"
        }
        let symbol = switch entry.source {
        case .debt: entry.raises ? "arrow.up.right" : "arrow.down.left"
        case .bill: "divide.circle"
        default: "checkmark"
        }
        return CardRow(symbol: symbol, title: title, subtitle: PayLaterFormat.dayYear(entry.date), amount: Money.format(entry.amountSen),
                       amountColor: entry.isPayment ? Theme.muted : entry.raises ? Theme.income : Theme.text,
                       caption: entry.isPayment ? account ?? "No account"
                           : entry.leftSen == 0 ? "Settled" : entry.leftSen < entry.amountSen ? "\(Money.format(entry.leftSen)) left" : entry.raises ? "they owe" : "you owe",
                       drawsCard: false, compact: true, smallText: true)
    }

    private func open(_ entry: PaybackLedger.Entry) {
        switch entry.source {
        case .debt(let debt): sheet = .loan(debt)
        case .bill(let bill): sheet = .bill(bill.id)
        case .billPayment(let payment): sheet = .bill(payment.billID)
        default: if let row = entry.transaction { sheet = .row(row) }
        }
    }

    /// A repayment goes at once, like every payment. What was lent or split asks first, because more hangs on it.
    private func delete(_ entry: PaybackLedger.Entry) {
        if entry.isPayment { run { try repository.remove(entry) } } else { deleting = entry }
    }

    private func run(_ action: () throws -> Void) { do { try action() } catch { errorMessage = userMessage(for: error) } }
}

private extension PaybackLedger.Entry {
    var isBill: Bool { if case .bill = source { true } else { false } }
}
