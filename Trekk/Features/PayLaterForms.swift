import ImageIO
import PhotosUI
import SwiftData
import SwiftUI

/// Optional money text: empty is 0, anything else must parse. Never negative.
func optionalSen(_ text: String) -> Int? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return 0 }
    switch Money.parseBalance(trimmed) {
    case .success(let sen) where sen >= 0: return sen
    default: return nil
    }
}

func moneyText(_ sen: Int?) -> String { sen.map { $0 == 0 ? "" : Money.plain($0) } ?? "" }

// MARK: - Account

struct PayLaterAccountForm: View {
    let repository: Repository
    let account: Account?

    @State private var draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var name: String
    @Kept private var provider: PayLaterProvider
    @Kept private var billingDay: Int
    @Kept private var dueDay: Int
    @Kept private var nextDue: Date
    @Kept private var limitText: String
    @Kept private var availableText: String
    @Kept private var remindersOn: Bool
    @Kept private var reminderDays: Int
    @State private var confirmingDelete = false
    @State private var issue: FormIssue?
    private let updatedAt: Date?
    private let original: PayLaterAccount?

    init(repository: Repository, account: Account?, profile: PayLaterAccount?) {
        self.repository = repository
        self.account = account
        original = profile
        let provider = profile?.provider ?? .spaylater
        let draft = FormDraft("provider", account?.id.uuidString, of: profile, in: repository.defaults)
        _draft = State(initialValue: draft)
        _name = Kept(account?.name ?? "", "name", draft)
        _provider = Kept(provider, "provider", draft)
        _billingDay = Kept(profile?.billingDay ?? 1, "billingDay", draft)
        _dueDay = Kept(profile?.dueDay ?? 10, "dueDay", draft)
        _nextDue = Kept(PayLaterMath.nextDueDate(onOrAfter: .now, dueDay: profile?.dueDay ?? 10), "nextDue", draft)
        _limitText = Kept(moneyText(profile?.creditLimitSen), "limitText", draft)
        _availableText = Kept(moneyText(profile?.availableLimitSen), "availableText", draft)
        _remindersOn = Kept(profile?.remindersOn ?? true, "remindersOn", draft)
        _reminderDays = Kept(profile?.reminderDaysBefore ?? 3, "reminderDays", draft)
        updatedAt = profile?.limitsUpdatedAt
    }

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                Section {
                    ChoiceChips(items: PayLaterProvider.allCases, selection: $provider, title: \.title)
                    ClearableTextField(title: "Account name", text: $name).formField(.name, $issue, name)
                } header: { Text("Provider").foregroundStyle(Theme.muted) } footer: { FormFooterNote(text: provider.summary) }
                .listRowBackground(Theme.card)

                Section {
                    if provider == .tiktok {
                        ChoiceChips(items: [1, 21], selection: Binding(
                            get: { billingDay == 21 ? 21 : 1 },
                            set: { billingDay = $0; dueDay = $0 == 21 ? 1 : 10 }),
                            title: { $0 == 21 ? "Bill 21st · due 1st" : "Bill 1st · due 10th" })
                    } else {
                        DatePicker("Next payment due", selection: $nextDue, displayedComponents: .date)
                            .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                    }
                } header: { Text("Due date").foregroundStyle(Theme.muted) } footer: {
                    FormFooterNote(text: provider == .tiktok
                        ? "TikTok PayLater publishes these two cycles. You pick one when you activate it."
                        : "Pick the next due date shown in your PayLater app. Trekk repeats it every month; short months use their last day.")
                }
                .listRowBackground(Theme.card)

                Section {
                    LabeledContent("Credit limit") { MoneyField(title: "Optional", text: $limitText) }
                        .formField(.limit, $issue, limitText)
                    LabeledContent("Available limit") { MoneyField(title: "Optional", text: $availableText) }
                        .formField(.available, $issue, availableText)
                } header: { Text("Limits").foregroundStyle(Theme.muted) } footer: {
                    FormFooterNote(text: "Entered by you, not read from \(provider == .custom ? "the provider" : provider.title)."
                        + (updatedAt.map { " Last updated \(PayLaterFormat.stamp($0))." } ?? "")
                        + " An available limit is not money you can afford to spend.")
                }
                .listRowBackground(Theme.card)

                Section("Reminders") {
                    Toggle("Remind me before bills are due", isOn: $remindersOn).tint(Theme.controlAccent)
                    if remindersOn {
                        Picker("Remind me", selection: $reminderDays) {
                            ForEach([0, 1, 2, 3, 5, 7], id: \.self) { days in
                                Text(days == 0 ? "On the due date" : "\(days) day\(days == 1 ? "" : "s") before").tag(days)
                            }
                        }.tint(Theme.muted)
                    }
                }
                .listRowBackground(Theme.card)

                if account != nil {
                    Section {
                        Button("Delete", role: .destructive) { confirmingDelete = true }
                            .frame(maxWidth: .infinity)
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedForm()
            .navigationTitle(account == nil ? "New provider" : "Provider settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss.discarding(draft) } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .onChange(of: provider) { old, new in
                if name.isEmpty || name == old.title { name = new.title }
                if new == .tiktok, !(billingDay == 1 && dueDay == 10) && !(billingDay == 21 && dueDay == 1) {
                    billingDay = 1; dueDay = 10
                }
            }
            .onAppear { if name.isEmpty { name = provider.title } }
            .alert("Delete \(name)?", isPresented: $confirmingDelete) {
                Button("Delete", role: .destructive) {
                    guard let account else { return }
                    do { try repository.deleteAccount(id: account.id); dismiss() }
                    catch { issue = FormIssue(error) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Purchases and payments must be deleted first.") }
        }
        .ends(draft)
    }

    private func save() {
        guard let limit = optionalSen(limitText), let available = optionalSen(availableText) else {
            issue = FormIssue(optionalSen(limitText) == nil ? .limit : .available, "Limits must be amounts like 1500.00.")
            return
        }
        let settings = PayLaterAccount(
            id: account?.id ?? UUID(), provider: provider,
            creditLimitSen: limitText.isEmpty ? nil : limit, availableLimitSen: availableText.isEmpty ? nil : available,
            limitsUpdatedAt: nil,
            // Outside TikTok's published cycles the due date is all Trekk needs; bill day = due day means "not set".
            billingDay: provider == .tiktok ? billingDay : Ledger.calendar.component(.day, from: nextDue),
            dueDay: provider == .tiktok ? dueDay : Ledger.calendar.component(.day, from: nextDue),
            remindersOn: remindersOn, reminderDaysBefore: reminderDays,
            isRunningBalance: original?.isRunningBalance ?? false, logo: original?.logo)
        do {
            if let account {
                try repository.updatePayLaterAccount(id: account.id, name: name, settings: settings)
            } else {
                try repository.createPayLaterAccount(name: name, settings: settings)
            }
            dismiss()
        } catch { issue = FormIssue(error, .name) }
    }
}

// MARK: - Plan (purchase)

/// Horizontal choice chips in the app's own style.
struct ChoiceChips<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    var detail: (Item) -> String? = { _ in nil }
    /// An account's, for its logo.
    var style: (Item) -> CardStyle? = { _ in nil }
    var horizontalInset: CGFloat = 0

    var body: some View {
        ScrollViewReader { scroll in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    let selected = item == selection
                    Button { selection = item } label: {
                        HStack(spacing: 6) {
                            if let style = style(item) { AccountLogo(style: style, ink: selected ? Theme.onSelected : Theme.text, size: 24) }
                            VStack(spacing: 1) {
                                Text(title(item)).font(Theme.font(.subheadline, weight: .semibold))
                                if let detail = detail(item) {
                                    Text(detail).font(Theme.font(.caption2, weight: .semibold))
                                        .foregroundStyle(selected ? Theme.onSelected : Theme.income)
                                }
                            }
                        }
                        .foregroundStyle(selected ? Theme.onSelected : Theme.text)
                        .padding(.leading, style(item) == nil ? 14 : 8)
                        .padding(.trailing, 14)
                        .frame(minHeight: 40)
                        .choiceBackground(selected, in: .capsule, idle: Theme.raised)
                    }
                    .buttonStyle(.press)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
            .padding(.horizontal, horizontalInset)
        }
        // What was chosen elsewhere may lie past the edge.
        .onAppear { scroll.scrollTo(selection) }
        .onChange(of: selection) { withAnimation { scroll.scrollTo(selection) } }
        }
    }
}

/// The accounts, each with its bank's logo. `none`: what no account is called, or nil where one is needed.
struct AccountChips: View {
    let accounts: [Account]
    @Binding var selection: UUID?
    var none: String? = "None"
    var horizontalInset: CGFloat = 0

    var body: some View {
        ChoiceChips(items: (none == nil ? [] : [nil]) + accounts.inOrder.map { Optional($0.id) }, selection: $selection,
                    title: { id in accounts.first { $0.id == id }?.name ?? none ?? "" },
                    style: { id in accounts.first { $0.id == id }?.style }, horizontalInset: horizontalInset)
            .scrollClipDisabled()
    }
}

/// The only way a form asks for an account.
struct AccountPicker: View {
    var title = "Account"
    let accounts: [Account]
    @Binding var selection: UUID?
    var none: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).foregroundStyle(Theme.text)
            AccountChips(accounts: accounts, selection: $selection, none: none, horizontalInset: 12)
                .padding(.vertical, 12)
                .background(Theme.canvas, in: .rect(cornerRadius: 16))
                .clipShape(.rect(cornerRadius: 16))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// Where a transfer comes from and where it goes. They can't be the same: choosing the other one's account swaps them.
struct TransferAccounts: View {
    let accounts: [Account]
    @Binding var from: UUID?
    @Binding var to: UUID?
    var none: String?
    var issue: Binding<FormIssue?> = .constant(nil)

    var body: some View {
        AccountPicker(title: "From account", accounts: accounts, selection: Binding(get: { from }, set: { new in
            if new != nil, new == to { to = from }
            from = new
        }), none: none)
        .formField(.account, issue, from)
        AccountPicker(title: "To account", accounts: accounts.filter { $0.id != from }, selection: $to, none: none)
            .formField(.destination, issue, to)
    }
}

// MARK: - Payment

struct PayLaterPaymentForm: View {
    let repository: Repository
    let snapshot: PayLaterSnapshot
    /// Only this plan is paid. Without it the provider's oldest instalments are.
    let plan: PayLaterPurchase?

    @State private var draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var accountID: UUID
    @Kept private var fromAccountID: UUID?
    @Kept private var amountText: String
    @Kept private var date: Date
    @Kept private var note: String
    @State private var saving = false
    @State private var issue: FormIssue?
    @State private var question: LoggedPaymentQuestion?

    init(repository: Repository, snapshot: PayLaterSnapshot, accountID: UUID, suggestedSen: Int?, plan: PayLaterPurchase? = nil) {
        self.repository = repository
        self.snapshot = snapshot
        self.plan = plan
        let draft = FormDraft("loanPayment", (plan?.id ?? accountID).uuidString, of: [suggestedSen], in: repository.defaults)
        _draft = State(initialValue: draft)
        _date = Kept(.now, "date", draft)
        _note = Kept("", "note", draft)
        _accountID = Kept(accountID, "accountID", draft)
        _fromAccountID = Kept(snapshot.payer(for: accountID, plan: plan?.id), "fromAccountID", draft)
        _amountText = Kept(suggestedSen.map { $0 > 0 ? Money.plain($0) : "" } ?? "", "amountText", draft)
    }

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                let owed = plan.map { snapshot.ledger.remainingSen(for: $0.id) } ?? snapshot.ledger.outstandingSen(for: accountID)
                Section {
                    MoneyField(text: $amountText, large: true).formField(.amount, $issue, amountText)
                    if let plan {
                        LabeledContent("Plan", value: plan.title)
                    } else {
                        AccountPicker(title: "PayLater account", accounts: snapshot.payLaterAccounts, selection: Binding(get: { accountID }, set: { if let id = $0 { accountID = id } }))
                    }
                    LabeledContent("Remaining", value: Money.format(owed))
                    if case .success(let sen) = Money.parse(amountText), sen > owed {
                        Text("\(Money.format(sen - owed)) more than is left").font(Theme.font(.caption)).foregroundStyle(Theme.financialHighlight)
                    }
                }
                .listRowBackground(Theme.card)
                Section {
                    AccountPicker(title: "Paid from", accounts: snapshot.cashAccounts, selection: $fromAccountID)
                        .formField(.account, $issue, fromAccountID)
                    DatePicker("Paid on", selection: $date, displayedComponents: [.date, .hourAndMinute])
                        .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                    ClearableTextField(title: "Note (optional)", text: $note)
                } footer: { FormFooterNote(text: "Records an expense in Trekk. No money is moved.") }
                .listRowBackground(Theme.card)
            }
            .themedForm()
            .navigationTitle("Record payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss.discarding(draft) } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(saving) }
            }
            .loggedPaymentQuestion($question)
        }
        .ends(draft)
    }

    private func save(_ logged: LoggedPaymentFound.Answer = .ask) {
        guard let fromAccountID else { issue = FormIssue(.account, "Choose the account the payment came from."); return }
        switch Money.parse(amountText) {
        case .failure(let error): issue = FormIssue(.amount, message(for: error))
        case .success(let sen):
            saving = true
            defer { saving = false }
            do {
                try repository.recordPayLaterPayment(accountID: accountID, fromAccountID: fromAccountID, amountSen: sen,
                                                     date: date, note: note, purchaseID: plan?.id, logged: logged)
                dismiss()
            } catch let found as LoggedPaymentFound {
                question = LoggedPaymentQuestion(found, record: save)
            } catch { issue = FormIssue(error, .amount, .account) }
        }
    }
}

// MARK: - Payment already logged

/// Asked when a payment may already be in Transactions, such as from a bank alert.
struct LoggedPaymentQuestion {
    let payments: [Transaction]
    /// One payment to the lender covered more than this.
    let isPart: Bool
    let record: (LoggedPaymentFound.Answer) -> Void

    init(_ found: LoggedPaymentFound, record: @escaping (LoggedPaymentFound.Answer) -> Void) {
        payments = found.payments
        isPart = found.amountSen.map { sen in found.payments.contains { $0.amountSen != sen } } ?? false
        self.record = record
    }
}

extension View {
    func loggedPaymentQuestion(_ question: Binding<LoggedPaymentQuestion?>) -> some View {
        alert("Already in Transactions?", isPresented: Binding(get: { question.wrappedValue != nil }, set: { if !$0 { question.wrappedValue = nil } }),
              presenting: question.wrappedValue) { asked in
            ForEach(asked.payments) { payment in
                Button(asked.payments.count > 1 ? (asked.isPart ? "\(Money.format(payment.amountSen ?? 0)) · " : "") + loggedPaymentTitle(payment)
                       : asked.isPart ? "It's part of this payment" : "This is that payment") { asked.record(.this(payment.id)) }
            }
            Button("Record another") { asked.record(.another) }
            Button("Cancel", role: .cancel) {}
        } message: { asked in
            let amount = Money.format(asked.payments.first?.amountSen ?? 0)
            Text(asked.payments.count == 1 ? "\(amount) · \(loggedPaymentTitle(asked.payments[0]))"
                 : asked.isPart ? "Choose the one that includes this payment." : "Choose the one that is this payment. Each is \(amount).")
        }
    }
}

private func loggedPaymentTitle(_ payment: Transaction) -> String {
    [payment.merchant ?? payment.note ?? "Expense", payment.occurredAt.map(PayLaterFormat.day)].compactMap { $0 }.joined(separator: " · ")
}

// MARK: - Adjustment

struct PayLaterAdjustmentForm: View {
    let repository: Repository
    let purchase: PayLaterPurchase
    let kind: PayLaterAdjustmentKind
    let provider: PayLaterProvider
    let remainingSen: Int

    @Environment(\.dismiss) private var dismiss
    @State private var principalText: String
    @State private var feeText: String
    @State private var increase = true
    @State private var date = Date.now
    @State private var note = ""
    @State private var issue: FormIssue?

    init(repository: Repository, purchase: PayLaterPurchase, kind: PayLaterAdjustmentKind, provider: PayLaterProvider, remainingSen: Int) {
        self.repository = repository
        self.purchase = purchase
        self.kind = kind
        self.provider = provider
        self.remainingSen = remainingSen
        let principalLeft = purchase.financedSen + purchase.adjustments.reduce(0) { $0 + $1.principalDeltaSen }
        _principalText = State(initialValue: kind == .cancellation ? moneyText(max(principalLeft, 0)) : "")
        _feeText = State(initialValue: kind == .cancellation ? moneyText(max(purchase.extraCostSen, 0)) : "")
    }

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                Section {
                    if kind == .feeCorrection {
                        SegmentedSelector("Change", selection: $increase, options: [true, false]) { $0 ? "Fees went up" : "Fees went down" }
                        LabeledContent("Amount") { MoneyField(text: $feeText) }
                            .formField(.amount, $issue, feeText)
                    } else {
                        LabeledContent("Principal refunded") { MoneyField(title: "0.00", text: $principalText) }
                            .formField(.amount, $issue, principalText)
                        LabeledContent("Fees refunded") { MoneyField(title: "0.00", text: $feeText) }
                            .formField(.fee, $issue, feeText)
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                        .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                    ClearableTextField(title: "Note (optional)", text: $note)
                } footer: { FormFooterNote(text: footer) }
                .listRowBackground(Theme.card)
            }
            .themedForm()
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
    }

    private var footer: String {
        var text = "Future instalments shrink first; any rest comes off the latest ones. Payments you already made stay, and anything beyond what is owed shows as credit. \(Money.format(remainingSen)) is unpaid on this purchase."
        if kind == .feeCorrection { text = "Use the figure from your statement. Future instalments change; recorded payments stay as they are." }
        if provider == .tiktok && kind != .feeCorrection {
            text += " TikTok's guide: cancelled before the bill date, principal and fees are refunded; after it, principal only."
        }
        return text
    }

    private func save() {
        guard let principal = optionalSen(principalText), let fee = optionalSen(feeText) else {
            issue = FormIssue(kind != .feeCorrection && optionalSen(principalText) != nil ? .fee : .amount, "Enter amounts like 12.50.")
            return
        }
        let adjustment = kind == .feeCorrection
            ? PayLaterAdjustment(kind: kind, date: date, principalDeltaSen: 0, feeDeltaSen: increase ? fee : -fee, note: note)
            : PayLaterAdjustment(kind: kind, date: date, principalDeltaSen: -principal, feeDeltaSen: -fee, note: note)
        do {
            try repository.addPayLaterAdjustment(purchaseID: purchase.id, adjustment)
            dismiss()
        } catch { issue = FormIssue(error, .amount) }
    }
}

// MARK: - Cash settings

struct CashSettingsForm: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(CashSettings.bufferKey) private var bufferSen = 0
    @AppStorage(CashSettings.essentialKey) private var essentialMonthlySen = 0
    @State private var bufferText = ""
    @State private var essentialText = ""
    @State private var issue: FormIssue?

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                Section {
                    LabeledContent("Minimum cash buffer") { MoneyField(title: "0.00", text: $bufferText) }
                        .formField(.buffer, $issue, bufferText)
                } footer: { FormFooterNote(text: "The least you want to keep across bank, cash and e-wallet accounts. Forecasts warn when they would dip below it.") }
                .listRowBackground(Theme.card)
                Section {
                    LabeledContent("Essential spending a month") { MoneyField(title: "0.00", text: $essentialText) }
                        .formField(.essential, $issue, essentialText)
                } footer: { FormFooterNote(text: "Food, transport and other everyday costs not already in More → Recurring or Subscriptions. Spread evenly over each day of the month.") }
                .listRowBackground(Theme.card)
            }
            .themedForm()
            .navigationTitle("Cash forecast")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let buffer = optionalSen(bufferText), let essential = optionalSen(essentialText) else {
                            issue = FormIssue(optionalSen(bufferText) == nil ? .buffer : .essential, "Enter amounts like 500.00.")
                            return
                        }
                        bufferSen = buffer
                        essentialMonthlySen = essential
                        dismiss()
                    }
                }
            }
            .onAppear {
                bufferText = moneyText(bufferSen)
                essentialText = moneyText(essentialMonthlySen)
            }
        }
    }
}
