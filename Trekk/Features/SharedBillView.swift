import SwiftData
import SwiftUI

extension SharedBill {
    static func start(row: Transaction? = nil, scan: SplitReceipt? = nil) -> SharedBill {
        let total = row?.amountSen ?? scan?.totalSen ?? 0
        var bill = SharedBill(title: row?.note ?? "", merchant: row?.merchant ?? scan?.merchant ?? "", date: row?.occurredAt ?? scan?.date ?? .now,
                              totalSen: total, people: [BillPerson(name: "Me", isMe: true, paidSen: total)],
                              accountID: row?.accountID, categoryID: row?.categoryID, detail: row?.extra.detail, subcategoryID: row?.extra.subcategoryID, expenseID: row?.id,
                              linked: row != nil, receipt: scan?.receipt ?? "")
        if let scan {
            bill.lines = scan.items.map { BillLine(name: $0.name, quantity: $0.quantity, unitSen: $0.unitSen, discountSen: $0.discountSen) }
            bill.charges = scan.changes.map { BillCharge(name: $0.name, amountSen: $0.amountSen, included: $0.included) }
        } else {
            for item in row?.extra.items ?? [] {
                if item.amountSen < 0 {
                    bill.charges.append(BillCharge(name: item.name, amountSen: item.amountSen))
                } else {
                    let count = max(item.quantity ?? 1, 1)
                    let quantity = item.amountSen.isMultiple(of: count) ? count : 1
                    bill.lines.append(BillLine(name: item.name, quantity: quantity, unitSen: item.amountSen / quantity))
                }
            }
        }
        if scan != nil { bill.method = .items }
        return bill
    }

    var paidBy: String { people.filter { $0.paidSen > 0 }.map { name($0.id) }.joined(separator: ", ") }
    func direction(_ from: UUID, _ to: UUID) -> String { "\(name(from)) → \(name(to))" }
    var duesText: String { duesText(nil) }
    /// `dues`: what Paybacks says is still to pay.
    func duesText(_ dues: [BillDue]?) -> String {
        guard let result = try? calculate() else { return "Check the split" }
        let dues = dues ?? result.dues
        return dues.isEmpty ? "Everyone settled" : dues.map {
            "\(direction($0.from, $0.to))  \(Money.format($0.amountSen))"
        }.joined(separator: "\n")
    }
}

struct BillSplitSheet: View {
    let repository: Repository
    var focus: UUID?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BillSplitView(repository: repository, focus: focus)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct SharedBillCard: View {
    let repository: Repository
    let bill: SharedBill
    let rows: [UUID: Transaction]
    /// Who still owes whom. Money paid back without naming the bill counts too.
    let dues: [BillDue]
    @State var expanded = false
    @State private var editing = false
    @State private var sharing = false
    @State private var paying: BillDue?
    @State private var undo: BillPayment?
    @State private var deleting = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let result = try? bill.calculate()
            let outstanding = dues.reduce(0) { $0 + $1.amountSen }
            Button { withAnimation(.snappy) { expanded.toggle() } } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(bill.heading).font(Theme.font(.headline, weight: .semibold))
                        Spacer()
                        Text(Money.format(bill.totalSen)).font(Theme.font(.headline, weight: .semibold)).monospacedDigit()
                        TrekkGlyph(expanded ? "chevron.up" : "chevron.down").foregroundStyle(Theme.apricot)
                    }
                    Text("\(PayLaterFormat.dayYear(bill.date)) · Paid by \(bill.paidBy) · \(bill.method.title)")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    if result != nil, let me = bill.me {
                        let net = net(me.id)
                        Text(outstanding == 0 ? "Everyone settled" :
                             net == 0 ? "Your share settled · \(Money.format(outstanding)) outstanding" :
                             net > 0 ? "You’re owed \(Money.format(net))" : "You owe \(Money.format(-net))")
                            .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(net >= 0 ? Theme.income : Theme.financialHighlight)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .accessibilityHint(expanded ? "Collapse split" : "Show shares and repayments")
            if !bill.hasLinks(rows) {
                Label("A linked transaction is missing or changed. Sync before managing this split.", glyph: "exclamationmark.triangle")
                    .font(Theme.font(.subheadline)).foregroundStyle(Theme.warning)
            } else if expanded, let result {
                if !bill.merchant.isEmpty && bill.merchant != bill.heading { Text(bill.merchant) }
                if !bill.receipt.isEmpty { Text(bill.receipt).font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
                Divider()
                ForEach(bill.people) { person in
                    participant(person, result)
                }
                if !bill.lines.isEmpty {
                    DisclosureGroup("Receipt · \(bill.lines.count) items") {
                        ForEach(bill.lines) { line in LabeledContent("\(line.name) ×\(line.quantity)", value: Money.format(line.amountSen)) }
                        ForEach(bill.charges) { charge in
                            let value = charge.basisPoints == 0 ? Money.format(charge.amountSen) : Money.plain(charge.basisPoints) + "%"
                            LabeledContent(charge.name, value: value + (charge.included ? " included" : ""))
                        }
                    }
                }
                Divider()
                if !dues.isEmpty {
                    LabeledContent("Outstanding", value: Money.format(outstanding)).font(Theme.font(.headline, weight: .semibold))
                    ForEach(dues) { due in
                        Button { paying = due } label: {
                            HStack {
                                Text(bill.direction(due.from, due.to))
                                Spacer()
                                Text(Money.format(due.amountSen))
                                TrekkGlyph("plus.circle.fill")
                            }.frame(minHeight: 44).contentShape(.rect)
                        }.buttonStyle(.press).foregroundStyle(Theme.apricot).accessibilityHint("Record repayment")
                    }
                }
                ForEach(bill.payments) { payment in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(bill.direction(payment.from, payment.to))
                            Text("\(Money.format(payment.amountSen)) paid · \(PayLaterFormat.dayYear(payment.date))").foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Button("Undo") { undo = payment }.buttonStyle(.press).foregroundStyle(Theme.apricot).frame(minHeight: 44)
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack { actions }
                    VStack(alignment: .leading) { actions }
                }
            }
        }
        .foregroundStyle(Theme.text).tint(Theme.amber)
        .font(Theme.font(.subheadline))
        .padding(16).card(radius: 22).cardListRow()
        .sheet(isPresented: $editing) { SharedBillEditor(repository: repository, initial: bill, original: bill) }
        .sheet(isPresented: $sharing) { BillShareView(bill: bill, dues: dues) }
        .sheet(item: $paying) { BillSettlementView(repository: repository, bill: bill, due: $0) }
        .alert("Undo this repayment?", isPresented: Binding(get: { undo != nil }, set: { if !$0 { undo = nil } }),
               presenting: undo) { payment in
            Button("Cancel", role: .cancel) {}
            Button("Undo repayment", role: .destructive) { run { try repository.undoSettlement(payment) } }
        } message: { payment in
            Text(payment.linked ? "The linked transaction will count normally again." : "This reverses the recorded repayment in Trekk. No real money moves.")
        }
        .alert("Delete this split?", isPresented: $deleting) {
            Button("Cancel", role: .cancel) {}
            Button("Delete split", role: .destructive) { run { try repository.deleteSharedBill(bill) } }
        } message: { Text(bill.linked ? "The original transaction stays and its full cost counts again." : "This also removes the expense created for the split.") }
        .alert("Couldn’t save", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: { Text(problem ?? "") }
    }

    private func net(_ id: UUID) -> Int { dues.reduce(0) { $0 + ($1.to == id ? $1.amountSen : $1.from == id ? -$1.amountSen : 0) } }

    private func participant(_ person: BillPerson, _ result: BillResult) -> some View {
        let net = net(person.id)
        let lines = result.breakdown[person.id] ?? []
        let label = VStack(alignment: .leading, spacing: 3) {
            LabeledContent(bill.name(person.id), value: Money.format(result.shares[person.id] ?? 0)).fontWeight(.semibold)
            let status = net == 0 ? "Settled" : net > 0 ? "Gets \(Money.format(net))" : "Owes \(Money.format(-net))"
            Text((person.paidSen > 0 ? "Paid \(Money.format(person.paidSen)) · " : "") + status)
                .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
        }
        return Group {
            if lines.isEmpty { label } else {
                DisclosureGroup {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        LabeledContent(line.name, value: Money.format(line.amountSen))
                    }
                } label: { label }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        Group {
            Button("Share", glyph: "square.and.arrow.up") { sharing = true }.fixedSize()
            Spacer(minLength: 8)
            Button("Edit", glyph: "pencil") { editing = true }.fixedSize()
            Spacer(minLength: 8)
            Menu("More", glyph: "ellipsis.circle") {
                if let a = bill.people.first, let b = bill.people.dropFirst().first {
                    Button("Other repayment") { paying = BillDue(from: a.id, to: b.id, amountSen: 0) }
                }
                Button("Delete split", glyph: "trash", role: .destructive) { deleting = true }
            }
            .fixedSize()
        }
        .lineLimit(1).buttonStyle(.press).foregroundStyle(Theme.apricot).frame(minHeight: 44)
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { problem = userMessage(for: error) }
    }
}

private struct BillShareView: View {
    let bill: SharedBill
    let dues: [BillDue]
    @Environment(\.dismiss) private var dismiss
    @State private var choice = "full"
    @State private var copied = false

    var body: some View {
        let message = bill.shareText(summary: choice == "summary", person: UUID(uuidString: choice), dues: dues)
        NavigationStack {
            Form {
                Section {
                    Picker("Breakdown", selection: $choice) {
                        Text("Itemised").tag("full")
                        Text("Payment summary").tag("summary")
                        ForEach(bill.people) { Text(bill.name($0.id)).tag($0.id.uuidString) }
                    }.tint(Theme.muted)
                    Text(message).textSelection(.enabled).monospacedDigit()
                }.listRowBackground(Theme.card)
                Section {
                    ShareLink(item: message) { Label("Share", glyph: "square.and.arrow.up") }
                    Button(copied ? "Copied" : "Copy", glyph: "doc.on.doc") {
                        UIPasteboard.general.string = message
                        copied = true
                    }
                    Button("WhatsApp", glyph: "message") {
                        var link = URLComponents()
                        link.scheme = "whatsapp"
                        link.host = "send"
                        link.queryItems = [URLQueryItem(name: "text", value: message)]
                        if let url = link.url { UIApplication.shared.open(url) { success in if !success { unavailable = true } } }
                    }
                }.listRowBackground(Theme.card)
            }
            .themedForm().tint(Theme.amber)
            .navigationTitle("Share preview").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .onChange(of: choice) { copied = false }
            .alert("WhatsApp couldn’t open", isPresented: $unavailable) {
                Button("OK") {}
            } message: { Text("Use Share or Copy instead.") }
        }
    }
    @State private var unavailable = false
}

private struct BillSettlementView: View {
    let repository: Repository
    let bill: SharedBill
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \AccountModel.name) private var accounts: [AccountModel]
    @Query private var rows: [TransactionModel]
    let due: BillDue
    @State private var payment: BillPayment
    @State private var account: UUID?
    @State private var issue: FormIssue?
    @State private var problem: String?
    @State private var confirm = false

    init(repository: Repository, bill: SharedBill, due: BillDue) {
        self.repository = repository
        self.bill = bill
        self.due = due
        _payment = State(initialValue: BillPayment(billID: bill.id, from: due.from, to: due.to, amountSen: due.amountSen))
    }

    var body: some View {
        let mine = payment.from == bill.me?.id || payment.to == bill.me?.id
        let type: TransactionType = payment.from == bill.me?.id ? .expense : .income
        let matches = mine ? Transaction.billMatches(rows.map(\.value), type: type, sen: payment.amountSen,
                                                    date: payment.date, account: account, merchant: "") : []
        var updated = bill
        let _ = updated.payments.append(payment)
        let preview = updated.duesText
        return NavigationStack {
            Form(issue: $issue) {
                Section {
                    Picker("From", selection: $payment.from) { ForEach(bill.people) { Text(bill.name($0.id)).tag($0.id) } }.tint(Theme.muted)
                    Picker("To", selection: $payment.to) { ForEach(bill.people) { Text(bill.name($0.id)).tag($0.id) } }.tint(Theme.muted)
                        .formField(.person, $issue, [payment.from, payment.to])
                    SplitAmount("Amount", $payment.amountSen)
                        .formField(.amount, $issue, payment.amountSen)
                    DatePicker("Paid", selection: $payment.date)
                    if mine {
                        AccountPicker(accounts: moneyAccounts(accounts), selection: $account)
                            .formField(.account, $issue, account)
                    }
                }.listRowBackground(Theme.card)
                if !matches.isEmpty {
                    Section("Already recorded?") {
                        BillMatchPicker(rows: matches, accounts: moneyAccounts(accounts), selection: $payment.transactionID)
                    }.listRowBackground(Theme.card)
                }
                Section("After this payment") {
                    Text(preview)
                }.listRowBackground(Theme.card)
            }
            .onChange(of: matches.map(\.id)) { payment.transactionID = nil }
            .themedForm().tint(Theme.amber)
            .navigationTitle("Record repayment").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if payment.from == payment.to { issue = FormIssue(.person, "Choose two different people.") }
                        else if payment.amountSen <= 0 { issue = FormIssue(.amount, "Enter an amount.") }
                        else if mine && account == nil && payment.transactionID == nil { issue = FormIssue(.account, "Choose an account.") }
                        else if (!matches.isEmpty && payment.transactionID == nil) || payment.amountSen > due.amountSen || payment.from != due.from || payment.to != due.to {
                            confirm = true
                        } else { save() }
                    }
                }
            }
            .confirmationDialog("Confirm repayment?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Record repayment") { save() }
            } message: {
                Text((!matches.isEmpty && payment.transactionID == nil ? "There’s a possible match. This records a separate payment. " : "") + "After payment\n" + preview)
            }
            .alert("Couldn’t save", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") {}
            } message: { Text(problem ?? "") }
        }
    }

    private func save() {
        do {
            payment.linked = payment.transactionID != nil
            try repository.settle(payment, on: bill, accountID: account)
            dismiss()
        } catch { problem = userMessage(for: error) }
    }
}

struct BillMatchPicker: View {
    let rows: [Transaction]
    let accounts: [Account]
    @Binding var selection: UUID?
    var body: some View {
        ForEach(rows) { row in
            Button { selection = selection == row.id ? nil : row.id } label: {
                HStack {
                    TrekkGlyph(selection == row.id ? "checkmark.circle.fill" : "circle")
                    VStack(alignment: .leading) {
                        Text(row.rowTitle(categoryName: nil)).foregroundStyle(Theme.text)
                        let account = accounts.first { $0.id == row.accountID }?.name ?? ""
                        Text("\(account) · \(ReportPeriod.text(row.occurredAt ?? .now, "d MMM HH:mm"))").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Text(Money.format(row.amountSen ?? 0))
                }.contentShape(.rect)
            }.accessibilityAddTraits(selection == row.id ? .isSelected : [])
        }
    }
}
