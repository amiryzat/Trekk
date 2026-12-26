import ImageIO
import PhotosUI
import SwiftData
import SwiftUI

/// Neutral provider mark: initials on the badge surface, or the user's cover image. No brand artwork.
struct ProviderBadge: View {
    let provider: PayLaterProvider
    var logo: Data? = nil
    var size: CGFloat = 40
    var selected = false

    var body: some View {
        Group {
            if let logo, let image = UIImage(data: logo) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(provider.initials)
                    .font(.system(size: size * 0.36, weight: .bold, design: .rounded))
                    .foregroundStyle(selected ? Theme.onAction : Theme.accentIcon)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(selected ? Color.black.opacity(0.12) : Theme.badgeFill)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.28))
        .accessibilityHidden(true)
    }
}

/// Rounded tenure tiles: "3 / mo · 0%", "6 / months", plus a Custom tile.
private struct TenureTiles: View {
    let options: [Int]
    let free: Set<Int>
    @Binding var tenure: Int

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { months in
                    let selected = months == tenure
                    Button { tenure = months } label: {
                        tile(top: Text("\(months)").font(Theme.font(.title2, weight: .bold)),
                             bottom: Text(free.contains(months) ? "mo · 0%" : "months")
                                .foregroundStyle(free.contains(months) ? Theme.income : selected ? Theme.onAction : Theme.muted),
                             selected: selected)
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel("\(months) months\(free.contains(months) ? ", no charges" : "")")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                let custom = !options.contains(tenure)
                Menu {
                    Picker("Custom length", selection: $tenure) {
                        ForEach(1...60, id: \.self) { Text("\($0) month\($0 == 1 ? "" : "s")").tag($0) }
                    }
                } label: {
                    tile(top: custom ? Text("\(tenure)").font(Theme.font(.title2, weight: .bold))
                                     : Text(Image(systemName: "square.and.pencil")).font(Theme.font(.title3, weight: .semibold)),
                         bottom: Text(custom ? "months" : "Custom").foregroundStyle(custom ? Theme.onAction : Theme.muted),
                         selected: custom)
                }
                .accessibilityLabel("Custom length")
            }
            .padding(.vertical, 2)
        }
    }

    private func tile(top: Text, bottom: Text, selected: Bool) -> some View {
        VStack(spacing: 2) {
            top.foregroundStyle(selected ? Theme.onAction : Theme.text)
            bottom.font(Theme.font(.caption, weight: .semibold))
        }
        .frame(width: 72, height: 72)
        .background(selected ? Theme.actionFill : Theme.raised, in: .rect(cornerRadius: 18))
    }
}

/// Provider chips with their badge.
private struct ProviderChips: View {
    @Binding var provider: PayLaterProvider

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(PayLaterProvider.allCases, id: \.self) { item in
                    let selected = item == provider
                    Button { provider = item } label: {
                        HStack(spacing: 8) {
                            ProviderBadge(provider: item, size: 28, selected: selected)
                            Text(item.title).font(Theme.font(.subheadline, weight: .semibold))
                        }
                        .foregroundStyle(selected ? Theme.onAction : Theme.text)
                        .padding(.leading, 6).padding(.trailing, 14).padding(.vertical, 6)
                        .background(selected ? Theme.actionFill : Theme.raised, in: .capsule)
                    }
                    .buttonStyle(.press)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
    }
}

enum LoanKind: String, Codable, Hashable {
    case plan, runningBalance
}

/// What the user has typed into the Loans & BNPL sheet, kept on the device so leaving the app (or iOS
/// re-creating the sheet) never loses it. Cleared on Add, Save or Cancel.
struct LoanFormDraft: Codable, Equatable {
    struct Row: Codable, Equatable {
        var date: Date
        var amountText: String
    }

    var kind: LoanKind
    var provider: PayLaterProvider
    var item: String
    var merchant: String
    var purchaseDate: Date
    var categoryID: UUID?
    var amountText: String
    var discountText: String
    var downText: String
    var downAccountID: UUID?
    var paidFromID: UUID?
    var tenure: Int
    var firstDue: Date
    var chargeMode: PayLaterChargeMode
    var rateText: String
    var usesRuleRate: Bool
    var editingRate: Bool
    var shopeeZero: Bool
    var monthlyText: String
    var firstText: String
    var totalText: String
    var eachMonth: Bool
    var rows: [Row]
    var paidBeforeText: String
    var tracksInBills: Bool
    var paymentModeRaw: String
    var logo: Data?

    static let prefix = "trekk.loanFormDraft."
    static func key(editing: UUID?) -> String { prefix + (editing?.uuidString ?? "new") }

    static func load(editing: UUID?, defaults: UserDefaults) -> LoanFormDraft? {
        defaults.data(forKey: key(editing: editing)).flatMap { try? JSONDecoder().decode(LoanFormDraft.self, from: $0) }
    }

    func save(editing: UUID?, defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key(editing: editing)) }
    }

    static func clear(editing: UUID?, defaults: UserDefaults) {
        defaults.removeObject(forKey: key(editing: editing))
    }
}

/// "Loans & BNPL" add sheet (Instalment plan or Running balance) and the Edit plan form.
struct PayLaterPurchaseForm: View {
    private struct Row: Identifiable {
        let id = UUID()
        var date: Date
        var amountText: String
    }

    let repository: Repository
    let snapshot: PayLaterSnapshot
    let categories: [Category]
    let editing: PayLaterPurchase?
    private let preferredAccount: UUID?
    private let originalProvider: PayLaterProvider?

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query private var profileModels: [PayLaterAccountModel]
    @State private var kind: LoanKind
    @State private var provider: PayLaterProvider
    @State private var item: String
    @State private var merchant: String
    @State private var purchaseDate: Date
    @State private var categoryID: UUID?
    @State private var amountText: String
    @State private var discountText: String
    @State private var downText: String
    @State private var downAccountID: UUID?
    @State private var paidFromID: UUID?
    @State private var tenure: Int
    @State private var firstDue: Date
    @State private var chargeMode: PayLaterChargeMode
    @State private var rateText: String
    @State private var usesRuleRate: Bool
    @State private var shopeeZero = false
    @State private var monthlyText = ""
    @State private var firstText = ""
    @State private var totalText = ""
    @State private var eachMonth: Bool
    @State private var rows: [Row]
    @State private var paidBeforeText: String
    @State private var tracksInBills: Bool
    @State private var paymentMode: SubscriptionPayment
    @State private var logo: Data?
    @State private var photo: PhotosPickerItem?
    @State private var showingDetails: Bool
    @State private var comparing = false
    @State private var editingRate = false
    @State private var errorMessage: String?

    init(repository: Repository, snapshot: PayLaterSnapshot, categories: [Category], editing: PayLaterPurchase?,
         accountID preferredAccount: UUID? = nil, kind: LoanKind = .plan) {
        self.repository = repository
        self.snapshot = snapshot
        self.categories = categories
        self.editing = editing
        self.preferredAccount = preferredAccount
        let accountID = editing?.accountID ?? preferredAccount
        let profile = accountID.flatMap { snapshot.profile($0) }
        let provider = profile?.provider ?? .spaylater
        originalProvider = profile?.provider
        let date = editing?.purchaseDate ?? .now
        _kind = State(initialValue: kind)
        _provider = State(initialValue: provider)
        _item = State(initialValue: editing?.item ?? "")
        _merchant = State(initialValue: editing?.merchant ?? "")
        _purchaseDate = State(initialValue: date)
        _categoryID = State(initialValue: editing?.categoryID ?? categories.first { CategoryRules.categoryKey($0.name) == CategoryRules.categoryKey("Shopping") }?.id)
        _amountText = State(initialValue: editing.map { Money.plain($0.financedSen) } ?? "")
        _discountText = State(initialValue: moneyText(editing?.discountSen))
        _downText = State(initialValue: moneyText(editing?.downPaymentSen))
        _downAccountID = State(initialValue: editing?.downPaymentAccountID)
        _paidFromID = State(initialValue: editing?.paidFromAccountID ?? snapshot.cashAccounts.first { $0.provider != .creditCard }?.id)
        let tenure = editing?.tenure ?? 3
        _tenure = State(initialValue: tenure)
        _firstDue = State(initialValue: editing?.schedule.first?.dueDate
            ?? Self.suggestedFirstDue(provider: provider, purchase: date, profiles: snapshot.profiles, preferred: accountID))
        let rule = PayLaterRule.latest(for: provider)
        _chargeMode = State(initialValue: editing?.chargeMode ?? (rule == nil ? .none : .perMonth))
        _rateText = State(initialValue: (editing?.monthlyRateBasisPoints ?? rule?.monthlyRateBasisPoints).map { Money.plain($0) } ?? "")
        _usesRuleRate = State(initialValue: editing.map { $0.ruleID != nil || $0.method != .estimate } ?? (rule != nil))
        let schedule = editing?.schedule ?? []
        let exact = editing?.method == .exactSchedule && Set(schedule.dropFirst().map(\.amountSen)).count > 1
        _eachMonth = State(initialValue: exact)
        _rows = State(initialValue: schedule.map { Row(date: $0.dueDate, amountText: Money.plain($0.amountSen)) })
        if let editing, editing.method == .exactSchedule, !exact, let firstLine = schedule.first {
            _firstText = State(initialValue: Money.plain(firstLine.amountSen))
            _monthlyText = State(initialValue: Money.plain(schedule.dropFirst().first?.amountSen ?? firstLine.amountSen))
        }
        if let editing, editing.method == .confirmedTotal { _totalText = State(initialValue: Money.plain(editing.agreedTotalSen)) }
        _paidBeforeText = State(initialValue: (editing?.paidBeforeCount ?? 0) > 0 ? String(editing?.paidBeforeCount ?? 0) : "")
        _tracksInBills = State(initialValue: editing?.tracksInBills ?? true)
        _paymentMode = State(initialValue: editing?.paymentMode ?? .onCheck)
        _logo = State(initialValue: editing?.logo)
        _showingDetails = State(initialValue: (editing?.discountSen ?? 0) > 0 || (editing?.downPaymentSen ?? 0) > 0)

        // Pick up where the user left off if the sheet was closed by the system or the app restarted.
        if let draft = LoanFormDraft.load(editing: editing?.id, defaults: repository.defaults) {
            _kind = State(initialValue: editing == nil ? draft.kind : .plan)
            _provider = State(initialValue: draft.provider)
            _item = State(initialValue: draft.item)
            _merchant = State(initialValue: draft.merchant)
            _purchaseDate = State(initialValue: draft.purchaseDate)
            _categoryID = State(initialValue: draft.categoryID)
            _amountText = State(initialValue: draft.amountText)
            _discountText = State(initialValue: draft.discountText)
            _downText = State(initialValue: draft.downText)
            _downAccountID = State(initialValue: draft.downAccountID)
            _paidFromID = State(initialValue: draft.paidFromID)
            _tenure = State(initialValue: draft.tenure)
            _firstDue = State(initialValue: draft.firstDue)
            _chargeMode = State(initialValue: draft.chargeMode)
            _rateText = State(initialValue: draft.rateText)
            _usesRuleRate = State(initialValue: draft.usesRuleRate)
            _editingRate = State(initialValue: draft.editingRate)
            _shopeeZero = State(initialValue: draft.shopeeZero)
            _monthlyText = State(initialValue: draft.monthlyText)
            _firstText = State(initialValue: draft.firstText)
            _totalText = State(initialValue: draft.totalText)
            _eachMonth = State(initialValue: draft.eachMonth)
            _rows = State(initialValue: draft.rows.map { Row(date: $0.date, amountText: $0.amountText) })
            _paidBeforeText = State(initialValue: draft.paidBeforeText)
            _tracksInBills = State(initialValue: draft.tracksInBills)
            _paymentMode = State(initialValue: SubscriptionPayment(rawValue: draft.paymentModeRaw) ?? .onCheck)
            _logo = State(initialValue: draft.logo)
        }
    }

    private var draft: LoanFormDraft {
        LoanFormDraft(kind: kind, provider: provider, item: item, merchant: merchant, purchaseDate: purchaseDate,
                      categoryID: categoryID, amountText: amountText, discountText: discountText, downText: downText,
                      downAccountID: downAccountID, paidFromID: paidFromID, tenure: tenure, firstDue: firstDue,
                      chargeMode: chargeMode, rateText: rateText, usesRuleRate: usesRuleRate, editingRate: editingRate,
                      shopeeZero: shopeeZero, monthlyText: monthlyText, firstText: firstText, totalText: totalText,
                      eachMonth: eachMonth, rows: rows.map { LoanFormDraft.Row(date: $0.date, amountText: $0.amountText) },
                      paidBeforeText: paidBeforeText, tracksInBills: tracksInBills, paymentModeRaw: paymentMode.rawValue,
                      logo: logo)
    }

    /// Keeps the draft in step with the form. An untouched new form keeps no draft.
    private func storeDraft(_ value: LoanFormDraft) {
        if editing == nil && value.amountText.isEmpty && value.item.isEmpty {
            LoanFormDraft.clear(editing: nil, defaults: repository.defaults)
        } else {
            value.save(editing: editing?.id, defaults: repository.defaults)
        }
    }

    private func close() {
        LoanFormDraft.clear(editing: editing?.id, defaults: repository.defaults)
        dismiss()
    }

    /// The provider's own cycle when its account exists, else TikTok's first published cycle, else a month later.
    private static func suggestedFirstDue(provider: PayLaterProvider, purchase: Date, profiles: [PayLaterAccount], preferred: UUID?) -> Date {
        let profile = profiles.first { $0.id == preferred } ?? profiles.first { $0.provider == provider && !$0.isRunningBalance }
        if let profile { return PayLaterMath.firstDueDate(purchase: purchase, billingDay: profile.billingDay, dueDay: profile.dueDay) }
        if provider == .tiktok { return PayLaterMath.firstDueDate(purchase: purchase, billingDay: 1, dueDay: 10) }
        return Ledger.calendar.date(byAdding: .month, value: 1, to: Ledger.calendar.startOfDay(for: purchase)) ?? purchase
    }

    private var cashAccounts: [Account] { accountModels.map(\.value).filter { $0.provider != .paylater } }
    private var rule: PayLaterRule? { PayLaterRule.latest(for: provider) }
    private var isFreeTenure: Bool {
        rule?.freeTenures.contains(tenure) == true || (provider == .spaylater && tenure == 3 && shopeeZero)
    }
    private var paidBefore: Int { min(max(Int(paidBeforeText.filter(\.isNumber)) ?? 0, 0), tenure) }

    /// What PayLater pays for you. The price is this plus any discount and down payment.
    private var financedSen: Int? {
        guard case .success(let amount) = Money.parse(amountText) else { return nil }
        return amount
    }

    private var rateBasisPoints: Int? {
        guard case .success(let bps) = Money.parseBalance(rateText), bps >= 0 else { return nil }
        return bps
    }

    private var taxBasisPoints: Int {
        // An existing estimate keeps the tax rate it was made with.
        if let editing, editing.method == .estimate, let tax = editing.taxBasisPoints { return tax }
        return rule?.taxBasisPoints ?? 0
    }

    private var workedOut: (feeSen: Int, taxSen: Int, schedule: [PayLaterInstalment])? {
        guard let financed = financedSen else { return nil }
        let mode = isFreeTenure ? .none : chargeMode
        let charges = mode == .none ? (feeSen: 0, taxSen: 0)
            : PayLaterMath.charges(financedSen: financed, tenure: tenure, mode: mode,
                                   rateBasisPoints: rateBasisPoints ?? 0, taxBasisPoints: taxBasisPoints)
        return (charges.feeSen, charges.taxSen,
                PayLaterMath.schedule(total: financed + charges.feeSen + charges.taxSen, count: tenure, firstDue: firstDue))
    }

    private struct PlanError: Error { let text: String }
    private typealias Plan = (schedule: [PayLaterInstalment], method: PayLaterAmountMethod, feeSen: Int, taxSen: Int)

    /// Lender figures beat Trekk's estimate: each-month amounts, then the lender's total, then monthly/first payment.
    private var plan: Result<Plan, PlanError> {
        guard let financed = financedSen else { return .failure(PlanError(text: "Type the amount to see the monthly payment.")) }
        if eachMonth {
            var schedule: [PayLaterInstalment] = []
            for (index, row) in rows.enumerated() {
                guard let sen = optionalSen(row.amountText) else { return .failure(PlanError(text: "Instalment \(index + 1) isn't a valid amount.")) }
                schedule.append(PayLaterInstalment(number: index + 1, dueDate: row.date, amountSen: sen))
            }
            let total = schedule.reduce(0) { $0 + $1.amountSen }
            return .success((schedule, .exactSchedule, max(total - financed, 0), 0))
        }
        if !totalText.isEmpty {
            guard case .success(let total) = Money.parse(totalText) else { return .failure(PlanError(text: "Enter the lender's total as an amount.")) }
            guard let schedule = keepBilled(PayLaterMath.schedule(total: total, count: tenure, firstDue: firstDue), total: total) else {
                return .failure(PlanError(text: "Every instalment is already billed. Turn on Different amount each month to change them."))
            }
            return .success((schedule, .confirmedTotal, max(total - financed, 0), 0))
        }
        guard let worked = workedOut else { return .failure(PlanError(text: "Type the amount to see the monthly payment.")) }
        if !monthlyText.isEmpty || !firstText.isEmpty {
            let typedMonthly = monthlyText.isEmpty ? nil : optionalSen(monthlyText)
            let typedFirst = firstText.isEmpty ? nil : optionalSen(firstText)
            if (!monthlyText.isEmpty && typedMonthly == nil) || (!firstText.isEmpty && typedFirst == nil) {
                return .failure(PlanError(text: "Enter the monthly and first payment as amounts."))
            }
            let monthly = typedMonthly ?? worked.schedule.dropFirst().first?.amountSen ?? worked.schedule.first?.amountSen ?? 0
            let first = typedFirst ?? typedMonthly ?? worked.schedule.first?.amountSen ?? 0
            let schedule = PayLaterMath.schedule(first: first, monthly: monthly, count: tenure, firstDue: firstDue)
            let total = schedule.reduce(0) { $0 + $1.amountSen }
            return .success((keepBilled(schedule, total: nil) ?? schedule, .exactSchedule, max(total - financed, 0), 0))
        }
        if chargeMode != .none, !isFreeTenure, rateBasisPoints == nil { return .failure(PlanError(text: "Enter the rate.")) }
        let total = worked.schedule.reduce(0) { $0 + $1.amountSen }
        guard let schedule = keepBilled(worked.schedule, total: total) else {
            return .failure(PlanError(text: "Every instalment is already billed. Turn on Different amount each month to change them."))
        }
        return .success((schedule, .estimate, worked.feeSen, worked.taxSen))
    }

    /// When editing, instalments already due stay as they were. With a `total`, the rest is re-spread to keep it.
    private func keepBilled(_ schedule: [PayLaterInstalment], total: Int?) -> [PayLaterInstalment]? {
        guard let editing else { return schedule }
        if let total {
            return PayLaterMath.rebuild(existing: editing.schedule, total: total, count: tenure, firstDue: firstDue, today: .now)
        }
        let today = Ledger.calendar.startOfDay(for: .now)
        return schedule.map { line in
            if let old = editing.schedule.first(where: { $0.number == line.number }), old.dueDate < today { return old }
            return line
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if editing == nil {
                    Section {
                        Picker("Type", selection: $kind) {
                            Text("Instalment plan").tag(LoanKind.plan)
                            Text("Running balance").tag(LoanKind.runningBalance)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                }
                heroSection
                providerSection
                Section {
                    ClearableTextField(title: kind == .plan ? "e.g. Atome, iPhone 15" : "e.g. Grab PayLater", text: $item)
                } header: { Text("Name").foregroundStyle(Theme.muted) } footer: { FormFooterNote(text: "As it appears on your bill or statement.") }
                .listRowBackground(Theme.card)
                paidFromSection
                if kind == .plan {
                    tenureSection
                    chargesSection
                    scheduleSection
                    detailsSection
                } else {
                    Section {
                        DatePicker("Due date", selection: $firstDue, displayedComponents: .date)
                            .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                    } header: { Text("Bill").foregroundStyle(Theme.muted) } footer: {
                        FormFooterNote(text: "Each month, add the new bill from the provider's screen. It counts as spending when you pay it.")
                    }
                    .listRowBackground(Theme.card)
                }
                optionsSection
            }
            .themedForm()
            .navigationTitle(editing == nil ? "Loans & BNPL" : "Edit plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { close() } }
                ToolbarItem(placement: .confirmationAction) { Button(editing == nil ? "Add" : "Save", action: save) }
            }
            .navigationDestination(isPresented: $comparing) {
                CompareRatesView(amountText: $amountText, tenure: $tenure, provider: $provider, onPick: { comparing = false })
            }
            .onChange(of: provider) { _, new in providerChanged(new) }
            .onChange(of: purchaseDate) { suggestFirstDue() }
            .onChange(of: tenure) { syncRows(resetDates: false) }
            .onChange(of: firstDue) { syncRows(resetDates: true) }
            .onChange(of: eachMonth) { _, on in if on { fillRowsFromPlan() } }
            .onChange(of: kind) { _, new in
                if new == .runningBalance, paymentMode == .automatic { paymentMode = .onCheck }
                if new == .runningBalance, item.isEmpty { item = provider.title }
            }
            .task(id: photo) { await loadLogo() }
            .onChange(of: draft) { _, value in storeDraft(value) }
            // Typed figures aren't lost to an accidental swipe; Cancel still closes it.
            .interactiveDismissDisabled(!amountText.isEmpty || !item.isEmpty)
            .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
    }

    // MARK: Sections

    private var heroSection: some View {
        Section {
            VStack(spacing: 10) {
                Text(kind == .plan ? "AMOUNT FINANCED" : "BILL AMOUNT")
                    .font(Theme.font(.caption, weight: .semibold)).tracking(1).foregroundStyle(Theme.muted)
                MoneyField(text: $amountText, large: true)
                    .fixedSize()
                    .accessibilityLabel(kind == .plan ? "Amount financed" : "Bill amount")
                if kind == .runningBalance {
                    Text("This month's bill. It changes every month.").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                } else if case .success(let plan) = plan {
                    let monthly = plan.schedule.dropFirst().first?.amountSen ?? plan.schedule.first?.amountSen ?? 0
                    let charges = plan.feeSen + plan.taxSen
                    HStack(spacing: 8) {
                        Text("\(Money.format(monthly)) a month · \(plan.schedule.count) month\(plan.schedule.count == 1 ? "" : "s")")
                            .font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                            .lineLimit(1).minimumScaleFactor(0.75)
                        Text(charges == 0 ? "No charges" : "\(Money.format(charges)) charges")
                            .font(Theme.font(.caption, weight: .semibold))
                            .foregroundStyle(charges == 0 ? Theme.income : Theme.apricot)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Theme.tint(charges == 0 ? Theme.income : Theme.apricot), in: .capsule)
                    }
                    if plan.method.isEstimate && charges > 0 { AmountKindTag(kind: .estimate) }
                } else {
                    Text("Type the amount to see the monthly payment").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .listRowBackground(Color.clear)
    }

    private var providerSection: some View {
        Section {
            ProviderChips(provider: $provider)
        } header: {
            HStack {
                Text("Provider").foregroundStyle(Theme.muted)
                Spacer()
                if kind == .plan {
                    Button { comparing = true } label: {
                        Label("Compare rates", systemImage: "arrow.left.arrow.right")
                            .font(Theme.font(.caption, weight: .semibold))
                    }
                    .textCase(nil)
                }
            }
        } footer: {
            if kind == .plan { FormFooterNote(text: provider.summary) }
        }
        .listRowBackground(Theme.card)
    }

    private var paidFromSection: some View {
        Section {
            ChoiceChips(items: cashAccounts.map { Optional($0.id) } + [UUID?.none], selection: $paidFromID,
                        title: { id in id.flatMap { id in cashAccounts.first { $0.id == id }?.name } ?? "Not set" },
                        symbol: { id in id == nil ? "minus.circle" : "creditcard" })
        } header: { Text("Paid from").foregroundStyle(Theme.muted) } footer: {
            FormFooterNote(text: "The account each \(kind == .plan ? "instalment" : "bill") leaves from. Prefilled when you record a payment or tick it in Bills.")
        }
        .listRowBackground(Theme.card)
    }

    private var tenureSection: some View {
        let options = provider.tenures.filter { $0 <= 24 || provider.tenures.count <= 6 }
        let free = rule?.freeTenures ?? []
        return Section {
            TenureTiles(options: options, free: free, tenure: $tenure)
            if provider == .spaylater && tenure == 3 {
                Toggle("Shopee marketplace checkout (0% profit)", isOn: $shopeeZero).tint(Theme.controlAccent)
            }
        } header: {
            HStack {
                Text("Tenure").foregroundStyle(Theme.muted)
                Spacer()
                if !free.isEmpty || provider == .spaylater {
                    Text("0% available").font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.income)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.tint(Theme.income), in: .capsule)
                        .textCase(nil)
                }
            }
        }
        .listRowBackground(Theme.card)
    }

    private var chargesSection: some View {
        Section {
            if isFreeTenure && !editingRate {
                Label { Text("No charges at this tenure") } icon: {
                    Image(systemName: "checkmark").foregroundStyle(Theme.income)
                }
            } else if usesRuleRate && !editingRate, let rule {
                // The provider's default, as a one-line summary until the user asks to change it.
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Money.plain(rule.monthlyRateBasisPoints))% a month\(rule.taxBasisPoints > 0 ? " + \(Money.plain(rule.taxBasisPoints))% SST on the fee" : "")")
                        if let worked = workedOut {
                            Text("\(Money.format(worked.feeSen + worked.taxSen)) charges on this plan").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        }
                    }
                } icon: { Image(systemName: "percent").foregroundStyle(Theme.accentIcon) }
            } else if chargeMode == .none && !editingRate && rule == nil {
                Label { Text("No charges entered") } icon: { Image(systemName: "checkmark").foregroundStyle(Theme.income) }
                Text("Tap Change rate if your checkout shows a fee or profit rate.")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            } else {
                Picker("Charges", selection: $chargeMode) {
                    ForEach(PayLaterChargeMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if chargeMode != .none {
                    LabeledContent(chargeMode == .perMonth ? "Rate per month (%)" : "Rate per year (%)") {
                        ClearableTextField(title: "0.00", text: $rateText).keyboardType(.decimalPad).numbersOnly($rateText)
                    }
                    if taxBasisPoints > 0 { LabeledContent("Tax on the fee", value: "\(Money.plain(taxBasisPoints))%") }
                }
                if let worked = workedOut, worked.feeSen + worked.taxSen > 0 {
                    LabeledContent("Worked-out charges", value: Money.format(worked.feeSen + worked.taxSen))
                }
            }
        } header: {
            HStack {
                Text("Charges").foregroundStyle(Theme.muted)
                Spacer()
                Button(rule != nil && (editingRate || !usesRuleRate) ? "Use default" : "Change rate") {
                    if let rule, editingRate || !usesRuleRate {
                        usesRuleRate = true
                        chargeMode = .perMonth
                        rateText = Money.plain(rule.monthlyRateBasisPoints)
                        editingRate = false
                    } else {
                        editingRate = true
                    }
                }
                .font(Theme.font(.caption, weight: .semibold))
                .textCase(nil)
            }
        } footer: {
            FormFooterNote(text: rule.map { usesRuleRate ? "Default from \($0.id), \($0.sourceDate). An estimate until you enter your lender's figures." : "Your own rate. Still an estimate until you enter your lender's figures." }
                           ?? "Trekk has no sourced rate for this provider. Enter the charges from your checkout or statement.")
        }
        .listRowBackground(Theme.card)
        .onChange(of: rateText) { _, value in
            if let rule, value != Money.plain(rule.monthlyRateBasisPoints) { usesRuleRate = false }
        }
        .onChange(of: chargeMode) { _, mode in if rule != nil, mode != .perMonth { usesRuleRate = false } }
    }

    private var scheduleSection: some View {
        let worked = workedOut
        let workedMonthly = worked?.schedule.dropFirst().first?.amountSen ?? worked?.schedule.first?.amountSen
        return Section {
            if eachMonth {
                ForEach($rows) { $row in
                    HStack {
                        DatePicker("Due", selection: $row.date, displayedComponents: .date)
                            .labelsHidden()
                            .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                        MoneyField(text: $row.amountText)
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Monthly payment").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        MoneyField(title: workedMonthly.map(Money.plain) ?? "0.00", text: $monthlyText)
                            .padding(10).background(Theme.raised, in: .rect(cornerRadius: 12))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("First payment").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        MoneyField(title: (worked?.schedule.first?.amountSen).map(Money.plain) ?? "0.00", text: $firstText)
                            .padding(10).background(Theme.raised, in: .rect(cornerRadius: 12))
                    }
                }
                Text("Worked out for you. Type your lender's figures if they differ.")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Instalments already paid").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                HStack {
                    ClearableTextField(title: "0", text: $paidBeforeText).keyboardType(.numberPad).numbersOnly($paidBeforeText, whole: true)
                    Text("of \(tenure)").foregroundStyle(Theme.muted)
                }
                .padding(10).background(Theme.raised, in: .rect(cornerRadius: 12))
                Text("Paid before you started tracking. Won't create past transactions.")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            DatePicker("First payment date", selection: $firstDue, displayedComponents: .date)
                .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
            Toggle("Different amount each month", isOn: $eachMonth).tint(Theme.controlAccent)
            if !eachMonth {
                LabeledContent("Lender's total") { MoneyField(title: "Optional", text: $totalText) }
            }
            if case .success(let plan) = plan {
                let total = plan.schedule.reduce(0) { $0 + $1.amountSen }
                LabeledContent("Total payable", value: Money.format(total))
                if let last = plan.schedule.last, plan.schedule.count > 1, last.amountSen != plan.schedule[plan.schedule.count - 2].amountSen {
                    LabeledContent("Last one", value: Money.format(last.amountSen))
                }
                DisclosureGroup("All \(plan.schedule.count) instalments") {
                    ForEach(plan.schedule) { line in
                        let billed = editing != nil && line.dueDate < Ledger.calendar.startOfDay(for: .now)
                        LabeledContent("\(line.number). \(PayLaterFormat.dayYear(line.dueDate))\(line.number <= paidBefore ? " · paid" : billed ? " · billed" : "")",
                                       value: Money.format(line.amountSen))
                    }
                }
            } else if case .failure(let error) = plan, financedSen != nil {
                Text(error.text).font(Theme.font(.subheadline)).foregroundStyle(Theme.warning)
            }
        } header: { Text("Schedule").foregroundStyle(Theme.muted) }
        .listRowBackground(Theme.card)
    }

    private var detailsSection: some View {
        Section {
            DisclosureGroup("Purchase details", isExpanded: $showingDetails) {
                ClearableTextField(title: "Merchant (optional)", text: $merchant)
                DatePicker("Purchase date", selection: $purchaseDate, displayedComponents: .date)
                    .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                Picker("Category", selection: $categoryID) {
                    Text("None").tag(UUID?.none)
                    ForEach(categories) { Text($0.name).tag(Optional($0.id)) }
                }
                LabeledContent("Discount") { MoneyField(title: "0.00", text: $discountText) }
                LabeledContent("Down payment") { MoneyField(title: "0.00", text: $downText) }
                if optionalSen(downText).map({ $0 > 0 }) == true {
                    Picker("Down payment from", selection: $downAccountID) {
                        Text("Not recorded").tag(UUID?.none)
                        ForEach(cashAccounts) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
            }
        } footer: {
            FormFooterNote(text: "Adding a plan doesn't count as spending. Each instalment becomes an expense when you pay it; a down payment counts on the purchase date.")
        }
        .listRowBackground(Theme.card)
    }

    private var optionsSection: some View {
        Section {
            Toggle(isOn: $tracksInBills) {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Track monthly in Bills")
                        Text("One tap marks the \(kind == .plan ? "instalment" : "bill") paid.").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                } icon: { Image(systemName: "calendar").foregroundStyle(Theme.accentIcon) }
            }
            .tint(Theme.controlAccent)
            if tracksInBills {
                VStack(alignment: .leading, spacing: 8) {
                    Text("HOW IS IT PAID?").font(Theme.font(.caption, weight: .semibold)).tracking(0.8).foregroundStyle(Theme.muted)
                    Picker("How is it paid?", selection: $paymentMode) {
                        ForEach(kind == .plan ? SubscriptionPayment.allCases : [.onCheck, .reminder], id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text(modeExplanation).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    if kind == .runningBalance {
                        Text("The amount changes every month, so it is ticked by hand.")
                            .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                }
            }
            PhotosPicker(selection: $photo, matching: .images) { [logo] in
                HStack(spacing: 12) {
                    if logo != nil {
                        SubscriptionLogo(data: logo).frame(width: 36, height: 36).clipShape(.rect(cornerRadius: 10))
                    } else {
                        Image(systemName: "photo").foregroundStyle(Theme.accentIcon).frame(width: 36, height: 36)
                            .background(Theme.badgeFill, in: .rect(cornerRadius: 10))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Cover image")
                        Text(logo == nil ? "Optional" : "Tap to change").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            if logo != nil {
                Button("Remove cover image", role: .destructive) { photo = nil; logo = nil }
            }
        } header: { Text("Options").foregroundStyle(Theme.muted) }
        .listRowBackground(Theme.card)
    }

    private var modeExplanation: String {
        let from = paidFromID.flatMap { id in cashAccounts.first { $0.id == id }?.name }
        switch paymentMode {
        case .automatic: return from.map { "Recorded from \($0) on each due day, with nothing to tick." } ?? "Choose Paid from so Trekk can record each instalment on its due day."
        case .onCheck: return "Tick it in Bills when you pay. That records the payment\(from.map { " from \($0)" } ?? "")."
        case .reminder: return "Tick it in Bills to mark it paid. No transaction is recorded (use this if your bank alert already logs the payment)."
        }
    }

    // MARK: Actions

    private func providerChanged(_ new: PayLaterProvider) {
        if editing == nil || new != originalProvider {
            if let rule = PayLaterRule.latest(for: new) {
                chargeMode = .perMonth
                rateText = Money.plain(rule.monthlyRateBasisPoints)
                usesRuleRate = true
            } else {
                chargeMode = .none
                rateText = ""
                usesRuleRate = false
            }
            editingRate = false
            shopeeZero = false
        }
        if kind == .runningBalance && (item.isEmpty || PayLaterProvider.allCases.contains { $0.title == item }) { item = new.title }
        suggestFirstDue()
    }

    private func suggestFirstDue() {
        guard editing == nil else { return }
        firstDue = Self.suggestedFirstDue(provider: provider, purchase: purchaseDate, profiles: profileModels.map(\.value),
                                          preferred: preferredAccount.flatMap { id in
                                              profileModels.first { $0.id == id && $0.providerRaw == provider.rawValue }?.id
                                          })
    }

    private func syncRows(resetDates: Bool) {
        let dates = PayLaterMath.monthlyDates(from: firstDue, count: tenure)
        var next = Array(rows.prefix(tenure))
        while next.count < tenure { next.append(Row(date: dates[next.count], amountText: next.last?.amountText ?? "")) }
        if resetDates { for index in next.indices { next[index].date = dates[index] } }
        rows = next
    }

    private func fillRowsFromPlan() {
        guard let worked = workedOut, rows.allSatisfy({ $0.amountText.isEmpty }) || rows.count != tenure else {
            syncRows(resetDates: false)
            return
        }
        rows = worked.schedule.map { Row(date: $0.dueDate, amountText: Money.plain($0.amountSen)) }
    }

    private func loadLogo() async {
        guard let photo else { return }
        guard let data = try? await photo.loadTransferable(type: Data.self),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 256,
              ] as CFDictionary),
              let png = UIImage(cgImage: thumbnail).pngData() else {
            if !Task.isCancelled { errorMessage = "Couldn't load that image. Try another photo." }
            return
        }
        logo = png
    }

    private func save() {
        guard case .success(let amount) = Money.parse(amountText) else {
            errorMessage = kind == .plan ? "Enter the amount financed." : "Enter this month's bill."
            return
        }
        if tracksInBills && paymentMode == .automatic && paidFromID == nil {
            errorMessage = PayLaterProblem.needsPayingAccount.message
            return
        }
        do {
            if kind == .runningBalance {
                let name = item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? provider.title : item
                try repository.createRunningBalance(name: name, provider: provider, balanceSen: amount, dueDate: firstDue,
                                                    paidFromAccountID: paidFromID, tracksInBills: tracksInBills,
                                                    paymentMode: paymentMode, logo: logo)
                close()
                return
            }
            guard let discount = optionalSen(discountText), let down = optionalSen(downText) else {
                errorMessage = "Enter the discount and down payment as amounts."
                return
            }
            // Check the name before any provider account is created, so a failed save leaves nothing behind.
            if case .failure(let problem) = NameRules.validate(item, existing: []) {
                errorMessage = userMessage(for: RepositoryError.invalidName(problem))
                return
            }
            let result: Plan
            switch plan {
            case .success(let value): result = value
            case .failure(let error): errorMessage = error.text; return
            }
            // Same provider keeps its account; a new provider uses (or creates) that provider's account.
            let accountID: UUID
            if let editing, provider == originalProvider {
                accountID = editing.accountID
            } else if let preferredAccount, profileModels.contains(where: { $0.id == preferredAccount && $0.providerRaw == provider.rawValue }) {
                accountID = preferredAccount
            } else {
                accountID = try repository.payLaterAccountID(for: provider, firstDue: firstDue)
            }
            var purchase = editing ?? PayLaterPurchase(accountID: accountID)
            purchase.accountID = accountID
            purchase.item = item
            purchase.merchant = merchant
            purchase.purchaseDate = purchaseDate
            purchase.categoryID = categoryID
            purchase.originalPriceSen = amount + discount + down
            purchase.discountSen = discount
            purchase.downPaymentSen = down
            purchase.downPaymentAccountID = down > 0 ? downAccountID : nil
            purchase.feesSen = result.feeSen
            purchase.taxSen = result.taxSen
            purchase.method = result.method
            purchase.schedule = result.schedule
            purchase.chargeMode = isFreeTenure ? .none : chargeMode
            let estimated = result.method == .estimate && !isFreeTenure && chargeMode != .none
            purchase.ruleID = estimated && usesRuleRate ? rule?.id : nil
            purchase.monthlyRateBasisPoints = estimated ? rateBasisPoints : nil
            purchase.taxBasisPoints = estimated ? taxBasisPoints : nil
            purchase.paidFromAccountID = paidFromID
            purchase.paidBeforeCount = min(paidBefore, result.schedule.count)
            purchase.tracksInBills = tracksInBills
            purchase.paymentMode = paymentMode
            purchase.logo = logo
            try repository.savePayLaterPurchase(purchase)
            if tracksInBills && paymentMode == .automatic { try repository.generateDuePayLaterPayments() }
            close()
        } catch { errorMessage = userMessage(for: error) }
    }
}

// MARK: - Compare rates

/// Ranks providers with a sourced rule by total cost for an amount and tenure. Providers without a source are
/// listed but never given invented numbers.
struct CompareRatesView: View {
    @Binding var amountText: String
    @Binding var tenure: Int
    @Binding var provider: PayLaterProvider
    let onPick: () -> Void

    private static let tenures = [3, 6, 12, 24, 36]

    var body: some View {
        let financed: Int? = { if case .success(let sen) = Money.parse(amountText) { return sen } else { return nil } }()
        Form {
            Section {
                VStack(spacing: 10) {
                    Text("AMOUNT FINANCED").font(Theme.font(.caption, weight: .semibold)).tracking(1).foregroundStyle(Theme.muted)
                    MoneyField(text: $amountText, large: true).fixedSize()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .listRowBackground(Color.clear)

            Section("Tenure (months)") {
                ChoiceChips(items: Self.tenures.contains(tenure) ? Self.tenures : Self.tenures + [tenure], selection: $tenure,
                            title: { "\($0)" })
            }
            .listRowBackground(Theme.card)

            if let financed {
                let ranked = ranking(financed)
                Section {
                    ForEach(Array(ranked.enumerated()), id: \.element.provider) { index, row in
                        Button {
                            provider = row.provider
                            onPick()
                        } label: {
                            HStack(spacing: 12) {
                                ProviderBadge(provider: row.provider, size: 36)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(row.provider.title).font(Theme.font(.subheadline, weight: .semibold))
                                        if index == 0 { Text("Cheapest").font(Theme.font(.caption2, weight: .semibold)).foregroundStyle(Theme.income) }
                                    }
                                    Text("\(Money.format(row.monthlySen))/mo · \(row.chargesSen == 0 ? "no charges" : "\(Money.format(row.chargesSen)) charges")")
                                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(Money.format(row.totalSen)).font(Theme.font(.subheadline, weight: .semibold))
                                    AmountKindTag(kind: .estimate)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                    }
                    let notOffered = PayLaterRule.all.filter { !$0.tenures.contains(tenure) }.map(\.provider)
                    ForEach(notOffered, id: \.self) { item in
                        HStack(spacing: 12) {
                            ProviderBadge(provider: item, size: 36)
                            Text(item.title).font(Theme.font(.subheadline, weight: .semibold))
                            Spacer()
                            Text("No \(tenure)-month plan").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        }
                    }
                } header: { Text("Ranked by total cost").foregroundStyle(Theme.muted) } footer: {
                    Text("Estimates from each provider's published rate (\(PayLaterRule.all.map(\.sourceDate).joined(separator: "; "))). Your checkout may differ.")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)

                Section {
                    ForEach(PayLaterProvider.allCases.filter { PayLaterRule.latest(for: $0) == nil }, id: \.self) { item in
                        Button { provider = item; onPick() } label: {
                            HStack(spacing: 12) {
                                ProviderBadge(provider: item, size: 36)
                                Text(item.title).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                                Spacer()
                                Text("Rate not sourced").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                    }
                } header: { Text("Check at checkout").foregroundStyle(Theme.muted) } footer: {
                    Text("Trekk has no published rate for these, so it doesn't rank them. Pick one and enter the charges your checkout shows.")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)
            } else {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "function").font(Theme.font(.title)).foregroundStyle(Theme.muted)
                        Text("Enter an amount above").font(Theme.font(.headline)).foregroundStyle(Theme.muted)
                        Text("Trekk ranks providers by total cost so you can pick the cheapest plan.")
                            .font(Theme.font(.caption)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                }
                .listRowBackground(Color.clear)
            }
        }
        .themedForm()
        .navigationTitle("Compare rates")
        .navigationBarTitleDisplayMode(.inline)
    }

    private struct RankRow {
        let provider: PayLaterProvider
        let chargesSen: Int
        let totalSen: Int
        let monthlySen: Int
    }

    private func ranking(_ financed: Int) -> [RankRow] {
        PayLaterRule.all.filter { $0.tenures.contains(tenure) }.map { rule in
            let free = rule.freeTenures.contains(tenure)
            let charges = free ? (feeSen: 0, taxSen: 0)
                : PayLaterMath.charges(financedSen: financed, tenure: tenure, mode: .perMonth,
                                       rateBasisPoints: rule.monthlyRateBasisPoints, taxBasisPoints: rule.taxBasisPoints)
            let total = financed + charges.feeSen + charges.taxSen
            return RankRow(provider: rule.provider, chargesSen: charges.feeSen + charges.taxSen, totalSen: total,
                           monthlySen: PayLaterMath.split(total, into: tenure).first ?? total)
        }
        .sorted { $0.totalSen == $1.totalSen ? $0.provider.title < $1.provider.title : $0.totalSen < $1.totalSen }
    }
}

// MARK: - Running balance statement

/// Adds this month's bill to a running balance (postpaid) line, or changes one.
struct PayLaterStatementForm: View {
    let repository: Repository
    let accountID: UUID
    let previous: PayLaterPurchase?
    let editing: PayLaterPurchase?

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @State private var amountText: String
    @State private var dueDate: Date
    @State private var paidFromID: UUID?
    @State private var errorMessage: String?

    init(repository: Repository, accountID: UUID, previous: PayLaterPurchase?, cashAccounts: [Account], editing: PayLaterPurchase? = nil) {
        self.repository = repository
        self.accountID = accountID
        self.previous = previous
        self.editing = editing
        _amountText = State(initialValue: editing.map { Money.plain($0.agreedTotalSen) } ?? "")
        if let editing, let due = editing.schedule.first?.dueDate {
            _dueDate = State(initialValue: due)
            _paidFromID = State(initialValue: editing.paidFromAccountID)
            return
        }
        let lastDue = previous?.schedule.first?.dueDate ?? .now
        let next = Ledger.calendar.date(byAdding: .month, value: 1, to: lastDue) ?? lastDue
        _dueDate = State(initialValue: max(next, Ledger.calendar.startOfDay(for: .now)))
        _paidFromID = State(initialValue: previous?.paidFromAccountID ?? cashAccounts.first?.id)
    }

    private var cashAccounts: [Account] { accountModels.map(\.value).filter { $0.provider != .paylater } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Text("BILL AMOUNT").font(Theme.font(.caption, weight: .semibold)).tracking(1).foregroundStyle(Theme.muted)
                        MoneyField(text: $amountText, large: true).fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .listRowBackground(Color.clear)
                Section {
                    DatePicker("Due date", selection: $dueDate, displayedComponents: .date)
                        .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                    ChoiceChips(items: cashAccounts.map { Optional($0.id) } + [UUID?.none], selection: $paidFromID,
                                title: { id in id.flatMap { id in cashAccounts.first { $0.id == id }?.name } ?? "Not set" },
                                symbol: { id in id == nil ? "minus.circle" : "creditcard" })
                } footer: {
                    FormFooterNote(text: "Copy this month's bill from the provider's app. It shows in Bills and counts as spending when you pay it.")
                }
                .listRowBackground(Theme.card)
            }
            .themedForm()
            .navigationTitle(editing == nil ? "Add this month's bill" : "Edit bill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "Add" : "Save") {
                        switch Money.parse(amountText) {
                        case .failure(let error): errorMessage = message(for: error)
                        case .success(let sen):
                            do {
                                try repository.addStatement(accountID: accountID, balanceSen: sen, dueDate: dueDate,
                                                            paidFromAccountID: paidFromID,
                                                            tracksInBills: (editing ?? previous)?.tracksInBills ?? true,
                                                            paymentMode: (editing ?? previous)?.paymentMode ?? .onCheck,
                                                            editing: editing)
                                dismiss()
                            } catch { errorMessage = userMessage(for: error) }
                        }
                    }
                }
            }
            .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
    }
}
