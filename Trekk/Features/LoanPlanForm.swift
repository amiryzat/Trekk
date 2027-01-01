import PhotosUI
import SwiftData
import SwiftUI

/// The user's own picture, else the provider's app icon.
struct ProviderBadge: View {
    let provider: PayLaterProvider
    var logo: Data? = nil
    var size: CGFloat = 40
    var selected = false

    /// Kept decoded: a row is built each time its card opens, and decoding its picture again then made the opening stutter.
    private static let pictures = NSCache<NSData, UIImage>()

    private static func picture(_ data: Data) -> UIImage? {
        if let kept = pictures.object(forKey: data as NSData) { return kept }
        guard let read = UIImage(data: data) else { return nil }
        let image = read.preparingForDisplay() ?? read
        pictures.setObject(image, forKey: data as NSData)
        return image
    }

    var body: some View {
        Group {
            if let logo, let image = Self.picture(logo) {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
            } else if let name = provider.imageName {
                Image(name).resizable().scaledToFit()
            } else {
                TrekkGlyph("building.columns.fill", size: size * 0.52)
                    .foregroundStyle(selected ? Theme.onSelected : Theme.accentIcon)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(selected ? Color.black.opacity(0.12) : Theme.badgeFill)
            }
        }
        .frame(width: size, height: size)
        .background(Theme.badgeFill)
        .clipShape(.rect(cornerRadius: size * 0.28))
        .accessibilityHidden(true)
    }
}

/// Choices beside each other that scroll sideways. The chosen one is always in sight.
private struct ChoiceStrip<Choice: Hashable, Content: View>: View {
    let selection: Choice
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { strip in
            ScrollView(.horizontal, showsIndicators: false) { content.padding(.horizontal, 20) }
                .scrollClipDisabled()
                .onAppear { strip.scrollTo(selection, anchor: .center) }
                .onChange(of: selection) { withAnimation(reduceMotion ? nil : .snappy) { strip.scrollTo(selection, anchor: .center) } }
        }
    }
}

/// Rounded tenure tiles: "3 / mo · 0%", "6 / months", plus a Custom tile.
private struct TenureTiles: View {
    let options: [Int]
    let free: Set<Int>
    @Binding var tenure: Int

    var body: some View {
        ChoiceStrip(selection: tenure) {
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { months in
                    let selected = months == tenure
                    Button { tenure = months } label: {
                        tile(top: Text("\(months)").font(Theme.font(.title2, weight: .bold)),
                             bottom: Text(free.contains(months) ? "mo · 0%" : months == 1 ? "month" : "months")
                                .foregroundStyle(selected ? Theme.onSelected : free.contains(months) ? Theme.income : Theme.muted),
                             selected: selected)
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel("\(months) month\(months == 1 ? "" : "s")\(free.contains(months) ? ", no charges" : "")")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                let custom = !options.contains(tenure)
                Menu {
                    Picker("Custom length", selection: $tenure) {
                        ForEach(1...60, id: \.self) { Text("\($0) month\($0 == 1 ? "" : "s")").tag($0) }
                    }
                } label: {
                    tile(top: custom ? Text("\(tenure)").font(Theme.font(.title2, weight: .bold))
                                     : Text(Image(trekkSymbol: "square.and.pencil")).font(Theme.font(.title3, weight: .semibold)),
                         bottom: Text(custom ? "months" : "Custom").foregroundStyle(custom ? Theme.onSelected : Theme.muted),
                         selected: custom)
                }
                .accessibilityLabel("Custom length")
                .id(custom ? tenure : 0)
            }
            .padding(.vertical, 2)
        }
    }

    private func tile(top: Text, bottom: Text, selected: Bool) -> some View {
        VStack(spacing: 2) {
            top.foregroundStyle(selected ? Theme.onSelected : Theme.text)
            bottom.font(Theme.font(.caption, weight: .semibold))
        }
        .frame(width: 72, height: 72)
        .choiceBackground(selected, in: .rect(cornerRadius: 18), idle: Theme.raised)
    }
}

/// Provider chips with their badge.
private struct ProviderChips: View {
    @Binding var provider: PayLaterProvider

    var body: some View {
        ChoiceStrip(selection: provider) {
            HStack(spacing: 8) {
                ForEach(PayLaterProvider.allCases, id: \.self) { item in
                    let selected = item == provider
                    Button { provider = item } label: {
                        HStack(spacing: 8) {
                            ProviderBadge(provider: item, size: 28, selected: selected)
                            Text(item.title).font(Theme.font(.subheadline, weight: .semibold))
                        }
                        .foregroundStyle(selected ? Theme.onSelected : Theme.text)
                        .padding(.leading, 6).padding(.trailing, 14).padding(.vertical, 6)
                        .choiceBackground(selected, in: .capsule, idle: Theme.raised)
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
    var category: CategoryPick?
    var amountText: String
    var discountText: String
    var downText: String
    var downAccountID: UUID?
    var paidFromID: UUID?
    var tenure: Int
    var firstDue: Date
    var chargeMode: PayLaterChargeMode
    var rateText: String
    var ownCharges: Bool?
    var monthlyText: String
    var firstText: String
    var totalText: String
    var eachMonth: Bool
    var rows: [Row]
    var paidBeforeText: String
    var tracksInBills: Bool
    var paymentModeRaw: String
    var logo: Data?
    /// Nil is one.
    var quantity: Int? = nil

    static let prefix = "trekk.loanFormDraft."
    static func key(editing: UUID?) -> String { prefix + (editing?.uuidString ?? "new") }

    static func load(editing: UUID?, defaults: UserDefaults) -> LoanFormDraft? {
        guard let kept = defaults.dictionary(forKey: key(editing: editing)), FormDraft.isFresh(kept), let data = kept["fields"] as? Data else { return nil }
        return try? JSONDecoder().decode(LoanFormDraft.self, from: data)
    }

    func save(editing: UUID?, defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(["at": Date.now, "fields": data], forKey: Self.key(editing: editing)) }
    }

    static func clear(editing: UUID?, defaults: UserDefaults) {
        defaults.removeObject(forKey: key(editing: editing))
    }

    /// The form with what the screenshots showed, and what the user should check. Everything else keeps its value.
    /// `firstDue`: when the first instalment usually falls, for a purchase date and tenure.
    func filled(with plan: TikTokPlan, category suggested: CategoryPick?, today: Date = .now, firstDue: (Date, Int) -> Date) -> (draft: LoanFormDraft, check: [String]) {
        var draft = self, check: [String] = []
        draft.kind = .plan
        draft.provider = .tiktok
        if let name = plan.name { draft.item = plan.shortName ?? ProductName.short(name) }
        if plan.name == nil || plan.nameIsCut { check.append("name") }
        if let bought = plan.purchased { draft.purchaseDate = bought } else { check.append("purchase date") }
        if let suggested { draft.category = suggested }
        draft.tenure = plan.tenure
        // The lender's own figures, so no rate of Trekk's on top.
        draft.chargeMode = .none
        draft.rateText = ""
        draft.ownCharges = true
        draft.amountText = Money.plain(plan.totalSen)
        draft.totalText = draft.amountText
        draft.monthlyText = ""
        draft.firstText = ""
        if plan.amountsAreUnproven { check.append("amounts") }
        if let first = plan.schedule.first { draft.firstDue = first.dueDate } else {
            draft.firstDue = firstDue(draft.purchaseDate, plan.tenure)
            check.append("first payment date")
        }
        draft.eachMonth = !plan.isRegular
        draft.rows = plan.isRegular ? [] : plan.schedule.map { Row(date: $0.dueDate, amountText: Money.plain($0.amountSen)) }
        let dates = plan.schedule.isEmpty ? PayLaterMath.monthlyDates(from: draft.firstDue, count: plan.tenure) : plan.schedule.map(\.dueDate)
        let paid = dates.count { $0 < Ledger.calendar.startOfDay(for: today) }
        draft.paidBeforeText = paid > 0 ? String(paid) : ""
        check.append("instalments already paid")
        return (draft, check)
    }

    /// A saved plan with the lender's own figures, and what that changes. Its name, category, picture and payment settings
    /// stay. So does the amount of each `settled` instalment: a payment covers exactly that, and what is left is the lender's.
    func corrected(with plan: TikTokPlan, saved: PayLaterPurchase, settled: Set<Int>, every step: Int?, today: Date = .now) -> (draft: LoanFormDraft, note: String) {
        let old = saved.schedule
        var lines = plan.schedule
        if lines.isEmpty {
            lines = PayLaterMath.schedule(total: plan.totalSen, count: plan.tenure, firstDue: firstDue, every: step)
            if old.count == lines.count { for i in lines.indices { lines[i].dueDate = old[i].dueDate } }
        }
        var keepsPaid = false
        for paid in old where settled.contains(paid.number) && paid.number <= lines.count && lines[paid.number - 1].amountSen != paid.amountSen {
            lines[paid.number - 1].amountSen = paid.amountSen
            keepsPaid = true
        }
        let total = lines.reduce(0) { $0 + $1.amountSen }

        var draft = self
        if let bought = plan.purchased { draft.purchaseDate = bought }
        draft.tenure = lines.count
        draft.firstDue = lines[0].dueDate
        draft.monthlyText = ""
        draft.firstText = ""
        // Without a fee the amount was the total, and still is.
        if case .success(let financed) = Money.parse(amountText), financed < total, financed != saved.agreedTotalSen {} else {
            draft.amountText = Money.plain(total)
            draft.chargeMode = .none
            draft.rateText = ""
        }
        draft.ownCharges = true
        // The total alone, when the form works out the same from it.
        draft.eachMonth = PayLaterMath.rebuild(existing: old, total: total, count: lines.count, firstDue: lines[0].dueDate,
                                               today: today, every: step, settled: settled) != lines
        draft.totalText = draft.eachMonth ? "" : Money.plain(total)
        draft.rows = lines.map { Row(date: $0.dueDate, amountText: Money.plain($0.amountSen)) }

        let totals = "total from \(Money.format(saved.agreedTotalSen)) to \(Money.format(total))"
        let amounts = zip(old, lines).filter { $0.amountSen != $1.amountSen }
        var changes: [String] = []
        if old.count != lines.count { changes.append("from \(old.count) to \(lines.count) instalments, \(totals)") }
        else if amounts.count > 2 { changes.append("\(amounts.count) instalments, \(totals)") }
        else { changes += amounts.map { "instalment \($0.number) from \(Money.format($0.amountSen)) to \(Money.format($1.amountSen))" } }
        if zip(old, lines).contains(where: { $0.dueDate != $1.dueDate }) { changes.append("due dates") }
        if !Ledger.calendar.isDate(draft.purchaseDate, inSameDayAs: saved.purchaseDate) { changes.append("purchase date") }
        var note = changes.isEmpty ? "This plan already matches the screenshots." : "Changed: \(changes.joined(separator: ", "))."
        if keepsPaid { note += " Paid instalments keep the amount you paid." }
        let check = (plan.amountsAreUnproven ? ["amounts"] : []) + (saved.adjustments.isEmpty ? [] : ["your refunds and corrections"])
        if !check.isEmpty { note += " Check: \(check.joined(separator: ", "))." }
        return (draft, note)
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
    /// The plan as it is typed in: one order of it. `saved` is all of them.
    let editing: PayLaterPurchase?
    private let saved: PayLaterPurchase?
    private let preferredAccount: UUID?
    private let originalProvider: PayLaterProvider?

    @Environment(\.dismiss) private var dismiss
    @Query private var accountModels: [AccountModel]
    @Query private var profileModels: [PayLaterAccountModel]
    @State private var kind: LoanKind
    @State private var provider: PayLaterProvider
    @State private var item: String
    @State private var merchant: String
    @State private var purchaseDate: Date
    /// Identical orders. Everything else on the form is for one of them.
    @State private var quantity: Int
    @State private var category: CategoryPick
    /// The user chose the category, or the plan has one, so what is typed or shown doesn't change it.
    @State private var ownCategory: Bool
    /// What it is while the name says nothing: Shopping, or what the model read in the picture.
    @State private var unnamedCategory: CategoryPick
    @State private var amountText: String
    @State private var discountText: String
    @State private var downText: String
    @State private var downAccountID: UUID?
    @State private var paidFromID: UUID?
    @State private var tenure: Int
    @State private var firstDue: Date
    @State private var chargeMode: PayLaterChargeMode
    @State private var rateText: String
    /// The user chose the charges, so another length doesn't change them.
    @State private var ownCharges: Bool
    @State private var monthlyText = ""
    @State private var firstText = ""
    @State private var totalText = ""
    @State private var eachMonth: Bool
    @State private var rows: [Row]
    @State private var paidBeforeText: String
    /// Instalments of the saved plan that were paid or ticked after tracking began.
    private let settled: Set<Int>
    /// For the moment in which screenshots fill the form in.
    @State private var veiled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tracksInBills: Bool
    @State private var paymentMode: SubscriptionPayment
    @State private var logo: Data?
    @State private var chooser = PictureChooser(.logo)
    @State private var issue: FormIssue?
    @State private var picksScreenshots = false
    /// Being read while there are any.
    @State private var screenshots: [PhotosPickerItem] = []
    @State private var screenshotNote: (text: String, isProblem: Bool)?
    /// More than one plan was found, so the user says which one.
    @State private var foundPlans: [TikTokPlan] = []
    /// What the screenshots filled in. While the form is still that, fields don't change each other.
    @State private var filledIn: LoanFormDraft?
    /// See `FormDraft.turn`: once the form has closed, nothing it still does may write its draft.
    @State private var turn: Int

    init(repository: Repository, snapshot: PayLaterSnapshot, categories: [Category], editing: PayLaterPurchase?,
         accountID preferredAccount: UUID? = nil, kind: LoanKind = .plan) {
        self.repository = repository
        self.snapshot = snapshot
        self.categories = categories
        saved = editing
        let editing = editing?.single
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
        _quantity = State(initialValue: saved?.quantity ?? 1)
        let shopping = CategoryPick(main: categories.first { CategoryRules.categoryKey($0.name) == CategoryRules.categoryKey("Shopping") }?.id)
        _category = State(initialValue: editing?.pick ?? shopping)
        _ownCategory = State(initialValue: editing != nil)
        _unnamedCategory = State(initialValue: shopping)
        _amountText = State(initialValue: editing.map { Money.plain($0.financedSen) } ?? "")
        _discountText = State(initialValue: moneyText(editing?.discountSen))
        _downText = State(initialValue: moneyText(editing?.downPaymentSen))
        _downAccountID = State(initialValue: editing?.downPaymentAccountID)
        _paidFromID = State(initialValue: editing?.paidFromAccountID ?? snapshot.cashAccounts.first { $0.provider != .creditCard }?.id)
        let tenure = editing?.tenure ?? provider.offered(3)
        _tenure = State(initialValue: tenure)
        _firstDue = State(initialValue: editing?.schedule.first?.dueDate
            ?? Self.suggestedFirstDue(provider: provider, purchase: date, tenure: tenure, profiles: snapshot.profiles, preferred: accountID))
        let usual = PayLaterChargeChoice.usual(provider, tenure: tenure)
        let charges = editing.map { PayLaterChargeChoice.saved($0, provider) } ?? usual
        _chargeMode = State(initialValue: charges.mode)
        _rateText = State(initialValue: charges.rateBasisPoints.map { Money.plain($0) } ?? "")
        _ownCharges = State(initialValue: charges != usual)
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
        settled = Set(editing.map { plan in
            snapshot.ledger.lines(for: plan.id).filter { $0.remainingSen == 0 && $0.number > plan.paidBeforeCount }.map(\.number)
        } ?? [])
        _tracksInBills = State(initialValue: editing?.tracksInBills ?? true)
        _paymentMode = State(initialValue: editing?.paymentMode ?? .onCheck)
        _logo = State(initialValue: editing?.logo)
        _turn = State(initialValue: FormDraft.turn(LoanFormDraft.key(editing: editing?.id), repository.defaults))

        // Pick up where the user left off if the sheet was closed by the system or the app restarted.
        if let draft = LoanFormDraft.load(editing: editing?.id, defaults: repository.defaults) {
            _kind = State(initialValue: editing == nil ? draft.kind : .plan)
            _provider = State(initialValue: draft.provider)
            _item = State(initialValue: draft.item)
            _merchant = State(initialValue: draft.merchant)
            _purchaseDate = State(initialValue: draft.purchaseDate)
            _quantity = State(initialValue: draft.quantity ?? 1)
            _category = State(initialValue: draft.category ?? _category.wrappedValue)
            _ownCategory = State(initialValue: editing != nil || draft.category.map { $0 != shopping } ?? false)
            _amountText = State(initialValue: draft.amountText)
            _discountText = State(initialValue: draft.discountText)
            _downText = State(initialValue: draft.downText)
            _downAccountID = State(initialValue: draft.downAccountID)
            _paidFromID = State(initialValue: draft.paidFromID)
            _tenure = State(initialValue: draft.tenure)
            _firstDue = State(initialValue: draft.firstDue)
            _chargeMode = State(initialValue: draft.chargeMode)
            _rateText = State(initialValue: draft.rateText)
            _ownCharges = State(initialValue: draft.ownCharges ?? true)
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
                      category: category, amountText: amountText, discountText: discountText, downText: downText,
                      downAccountID: downAccountID, paidFromID: paidFromID, tenure: tenure, firstDue: firstDue,
                      chargeMode: chargeMode, rateText: rateText, ownCharges: ownCharges, monthlyText: monthlyText, firstText: firstText, totalText: totalText,
                      eachMonth: eachMonth, rows: rows.map { LoanFormDraft.Row(date: $0.date, amountText: $0.amountText) },
                      paidBeforeText: paidBeforeText, tracksInBills: tracksInBills, paymentModeRaw: paymentMode.rawValue,
                      logo: logo, quantity: quantity > 1 ? quantity : nil)
    }

    /// Keeps the draft in step with the form. An untouched new form keeps no draft.
    private func storeDraft(_ value: LoanFormDraft) {
        guard isOpen else { return }
        if editing == nil && value.amountText.isEmpty && value.item.isEmpty {
            LoanFormDraft.clear(editing: nil, defaults: repository.defaults)
        } else {
            value.save(editing: editing?.id, defaults: repository.defaults)
        }
    }

    private var isOpen: Bool { turn == FormDraft.turn(LoanFormDraft.key(editing: editing?.id), repository.defaults) }

    private func endDraft() {
        if isOpen { FormDraft.close(LoanFormDraft.key(editing: editing?.id), repository.defaults) }
    }

    private func close() {
        endDraft()
        dismiss()
    }

    private static func suggestedFirstDue(provider: PayLaterProvider, purchase: Date, tenure: Int, profiles: [PayLaterAccount], preferred: UUID?) -> Date {
        PayLaterMath.firstDue(provider, purchase: purchase, tenure: tenure, account: profiles.first { $0.id == preferred && $0.provider == provider }
                                ?? profiles.first { $0.provider == provider && !$0.isRunningBalance })
    }

    private var cashAccounts: [Account] { accountModels.map(\.value).filter { $0.provider != .paylater }.inOrder }
    private var rule: PayLaterRule? { PayLaterRule.latest(for: provider) }
    /// Down payments, discounts and yearly rates exist at a shop or a bank, never at a PayLater. A figure that was entered always shows.
    private var isLender: Bool { provider == .custom }
    private var chargeModes: [PayLaterChargeMode] {
        isLender || chargeMode == .perYear || chargeMode == .reducing ? PayLaterChargeMode.allCases : [.none, .perMonth]
    }
    private var charges: PayLaterChargeChoice { PayLaterChargeChoice(mode: chargeMode, rateBasisPoints: rateBasisPoints) }
    /// Days between instalments.
    private var step: Int? {
        if let editing, provider == originalProvider { return PayLaterMath.daysApart(editing.schedule, provider) }
        return provider.daysApart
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
        // A saved plan keeps the tax rate it was made with.
        if provider == originalProvider, let tax = editing?.taxBasisPoints { return tax }
        return rule?.taxBasisPoints ?? 0
    }

    private var workedOut: (feeSen: Int, taxSen: Int, schedule: [PayLaterInstalment])? {
        guard let financed = financedSen else { return nil }
        let sum = charges.charges(financedSen: financed, tenure: tenure, taxBasisPoints: taxBasisPoints, provider: provider)
        return (sum.feeSen, sum.taxSen,
                PayLaterMath.schedule(total: financed + sum.feeSen + sum.taxSen, count: tenure, firstDue: firstDue, every: step))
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
            guard let schedule = keepBilled(PayLaterMath.schedule(total: total, count: tenure, firstDue: firstDue, every: step), total: total) else {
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
            let schedule = PayLaterMath.schedule(first: first, monthly: monthly, count: tenure, firstDue: firstDue, every: step)
            let total = schedule.reduce(0) { $0 + $1.amountSen }
            return .success((keepBilled(schedule, total: nil) ?? schedule, .exactSchedule, max(total - financed, 0), 0))
        }
        if chargeMode != .none, rateBasisPoints == nil { return .failure(PlanError(text: "Enter the rate.")) }
        let total = worked.schedule.reduce(0) { $0 + $1.amountSen }
        guard let schedule = keepBilled(worked.schedule, total: total) else {
            return .failure(PlanError(text: "Every instalment is already billed. Turn on Different amount each month to change them."))
        }
        return .success((schedule, .estimate, worked.feeSen, worked.taxSen))
    }

    /// When editing, instalments already due or paid stay as they were. With a `total`, the rest is re-spread to keep it.
    private func keepBilled(_ schedule: [PayLaterInstalment], total: Int?) -> [PayLaterInstalment]? {
        guard let editing else { return schedule }
        if let total {
            return PayLaterMath.rebuild(existing: editing.schedule, total: total, count: tenure, firstDue: firstDue, today: .now, every: step, settled: settled)
        }
        let today = Ledger.calendar.startOfDay(for: .now)
        return schedule.map { line in
            if let old = editing.schedule.first(where: { $0.number == line.number }), old.dueDate < today || settled.contains(old.number) { return old }
            return line
        }
    }

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                if editing == nil {
                    KindSelector("Type", selection: $kind, options: [LoanKind.plan, .runningBalance]) { $0 == .plan ? "Instalment plan" : "Running balance" }
                }
                heroSection.arrives(veiled, 0)
                if kind == .plan, editing == nil || provider == .tiktok { screenshotSection }
                providerSection.arrives(veiled, 1)
                if kind == .plan {
                    purchaseSection.arrives(veiled, 2)
                    tenureSection.arrives(veiled, 3)
                    chargesSection.arrives(veiled, 4)
                    scheduleSection.arrives(veiled, 5)
                    if let editing = saved {
                        Section("Saved cost") {
                            LabeledContent("Price", value: Money.format(editing.originalPriceSen))
                            if editing.discountSen > 0 { LabeledContent("Discount", value: Money.format(-editing.discountSen)) }
                            if editing.downPaymentSen > 0 { LabeledContent("Deposit", value: Money.format(-editing.downPaymentSen)) }
                            if editing.financedSen != editing.originalPriceSen { LabeledContent("Financed", value: Money.format(editing.financedSen)) }
                            if editing.extraCostSen != 0 { LabeledContent(editing.isEstimate ? "Estimated fees" : "Fees", value: Money.format(editing.extraCostSen)) }
                            LabeledContent("Total to repay", value: Money.format(editing.totalRepaymentSen))
                            Text(payLaterMethodNote(editing)).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        }.listRowBackground(Theme.card)
                    }
                } else {
                    nameSection
                    Section {
                        DatePicker("Due date", selection: $firstDue, displayedComponents: .date)
                            .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                    } header: { Text("Bill").foregroundStyle(Theme.muted) } footer: {
                        FormFooterNote(text: "Add a new bill each month. It counts as spending when you pay it.")
                    }
                    .listRowBackground(Theme.card)
                }
                paidFromSection
                optionsSection
            }
            .themedForm()
            .navigationTitle(editing == nil ? "Loans & BNPL" : "Edit plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { close() } }
                ToolbarItem(placement: .confirmationAction) { Button(editing == nil ? "Add" : "Save", action: save) }
            }
            .onChange(of: provider) { _, new in if !isAsFilledIn { providerChanged(new) } }
            .onChange(of: purchaseDate) { if !isAsFilledIn { suggestFirstDue() } }
            .onChange(of: tenure) { old, _ in
                if isAsFilledIn { return }
                useUsualCharges()
                // Grab takes the first of several instalments at once, but not a plan of one.
                if editing == nil, Ledger.calendar.isDate(firstDue, inSameDayAs: suggested(tenure: old)) { suggestFirstDue() }
                syncRows(resetDates: false)
            }
            .onChange(of: firstDue) { if !isAsFilledIn { syncRows(resetDates: true) } }
            .onChange(of: eachMonth) { _, on in if on, !isAsFilledIn { fillRowsFromPlan() } }
            .onChange(of: kind) { _, new in
                if new == .runningBalance, paymentMode == .automatic { paymentMode = .onCheck }
                if new == .runningBalance, item.isEmpty { item = provider.title }
            }
            .onChange(of: item) { if !isAsFilledIn, kind == .plan, !ownCategory { category = knownCategory(item) ?? unnamedCategory } }
            .crops(chooser) { picture in
                logo = picture
                Task { await look(at: picture) }
            }
            .onChange(of: draft) { _, value in
                if value != filledIn { filledIn = nil }
                storeDraft(value)
            }
            .photosPicker(isPresented: $picksScreenshots, selection: $screenshots, maxSelectionCount: 10, matching: .images)
            .confirmationDialog("Which plan?", isPresented: Binding(get: { !foundPlans.isEmpty }, set: { if !$0 { foundPlans = [] } }),
                                titleVisibility: .visible, presenting: foundPlans) { plans in
                ForEach(plans.indices, id: \.self) { index in
                    Button("\(plans[index].name ?? PayLaterProvider.tiktok.title) · \(Money.format(plans[index].totalSen))") { fill(with: plans[index]) }
                }
            }
            // Typed figures aren't lost to an accidental swipe; Cancel still closes it.
            .interactiveDismissDisabled(!amountText.isEmpty || !item.isEmpty)
        }
        // Ends with the form.
        .task(id: screenshots) { await readScreenshots() }
        .onDisappear(perform: endDraft)
    }

    // MARK: Sections

    private var screenshotSection: some View {
        Section {
            Button { picksScreenshots = true } label: { Label(editing == nil ? "Fill in from TikTok screenshots" : "Update from TikTok screenshots", glyph: "photo.on.rectangle") }
                .disabled(!screenshots.isEmpty)
            if !screenshots.isEmpty {
                LoadingLabel("Reading screenshots…")
            } else if let note = screenshotNote {
                Text(note.text).font(Theme.font(.subheadline)).foregroundStyle(note.isProblem ? Theme.warning : Theme.muted)
            }
        }
        .listRowBackground(Theme.card)
    }

    private var heroSection: some View {
        Section {
            HeroAmount(title: kind != .plan ? "BILL AMOUNT" : quantity > 1 ? "AMOUNT PER ORDER" : "AMOUNT FINANCED") {
                MoneyField(text: $amountText, large: true, slides: true)
                    .fixedSize()
                    .accessibilityLabel(kind == .plan ? "Amount financed" : "Bill amount")
                if kind == .plan, case .success(let plan) = plan {
                    let monthly = (plan.schedule.dropFirst().first?.amountSen ?? plan.schedule.first?.amountSen ?? 0) * quantity
                    let charges = (plan.feeSen + plan.taxSen) * quantity
                    HStack(spacing: 8) {
                        Text("\(Money.format(monthly)) a month · \(plan.schedule.count) month\(plan.schedule.count == 1 ? "" : "s")")
                            .font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                            .lineLimit(1).minimumScaleFactor(0.75)
                        // A lender's total may have its fee inside.
                        if charges > 0 || totalText.isEmpty {
                            Text(charges == 0 ? "No charges" : "\(Money.format(charges)) charges")
                                .font(Theme.font(.caption, weight: .semibold))
                                .foregroundStyle(charges == 0 ? Theme.income : Theme.financialHighlight)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Theme.tint(charges == 0 ? Theme.income : Theme.financialHighlight), in: .capsule)
                        }
                    }
                    if plan.method.isEstimate && charges > 0 { AmountKindTag(kind: .estimate) }
                }
            }
            .formField(.amount, $issue, amountText, centered: true)
        }
        .listRowBackground(Color.clear)
    }

    private var providerSection: some View {
        Section("Provider") { ProviderChips(provider: $provider).padding(.horizontal, -20) }.listRowBackground(Theme.card)
    }

    private var nameRow: some View {
        HStack(spacing: 14) {
            LogoButton(chooser: chooser, logo: $logo)
            ClearableTextField(title: kind == .plan ? "e.g. iPhone 15" : "e.g. Grab PayLater", text: $item)
        }
        .padding(.vertical, 4)
        .formField(.name, $issue, item)
    }

    private var nameSection: some View {
        Section("Name") { nameRow }.listRowBackground(Theme.card)
    }

    private var purchaseSection: some View {
        Section("Purchase") {
            nameRow
            Stepper(value: $quantity, in: 1...99) { LabeledContent("Quantity", value: "\(quantity)") }
            if !provider.isOwnShop || !merchant.isEmpty { ClearableTextField(title: "Merchant (optional)", text: $merchant) }
            CategoryPicker(categories: categories, selection: Binding { category } set: { category = $0; ownCategory = true })
            DatePicker("Purchase date", selection: $purchaseDate, displayedComponents: .date)
                .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
            if isLender || !discountText.isEmpty { LabeledContent("Discount") { MoneyField(title: "0.00", text: $discountText) }.formField(.discount, $issue, discountText) }
            if isLender || !downText.isEmpty { LabeledContent("Down payment") { MoneyField(title: "0.00", text: $downText) }.formField(.down, $issue, downText) }
            if optionalSen(downText).map({ $0 > 0 }) == true {
                AccountPicker(title: "Down payment from", accounts: cashAccounts, selection: $downAccountID, none: "Not recorded")
            }
        }
        .listRowBackground(Theme.card)
    }

    private var paidFromSection: some View {
        Section {
            AccountChips(accounts: cashAccounts, selection: $paidFromID, horizontalInset: 20).padding(.horizontal, -20)
                .formField(.account, $issue, paidFromID)
        } header: { Text("Paid from").foregroundStyle(Theme.muted) }
        .listRowBackground(Theme.card)
    }

    private var tenureSection: some View {
        let options = provider.tenures.filter { $0 <= 24 || provider.tenures.count <= 6 }
        let free = rule?.freeTenures ?? []
        return Section {
            TenureTiles(options: options, free: free, tenure: $tenure).padding(.horizontal, -20)
        } header: { Text("Tenure").foregroundStyle(Theme.muted) }
        .listRowBackground(Theme.card)
    }

    /// By the user's own hand: Trekk changing them must not count as that.
    private func chosen<Value>(_ value: Binding<Value>) -> Binding<Value> {
        Binding { value.wrappedValue } set: { value.wrappedValue = $0; ownCharges = true }
    }

    private var chargesSection: some View {
        Section("Charges") {
            SegmentedSelector("Charges", selection: chosen($chargeMode), options: chargeModes) { $0.title }
            if chargeMode != .none {
                LabeledContent(chargeMode == .perMonth ? "Rate per month (%)" : "Rate per year (%)") {
                    ClearableTextField(title: "0.00", text: chosen($rateText)).keyboardType(.decimalPad).numbersOnly($rateText)
                }
                if taxBasisPoints > 0 { LabeledContent("Tax on the fee", value: "\(Money.plain(taxBasisPoints))%") }
                if let worked = workedOut, worked.feeSen + worked.taxSen > 0 {
                    LabeledContent("Charges", value: Money.format((worked.feeSen + worked.taxSen) * quantity))
                }
            }
        }
        .listRowBackground(Theme.card)
    }

    private var scheduleSection: some View {
        // A lender's total decides what is paid each month.
        let worked = totalText.isEmpty ? workedOut?.schedule : (try? plan.get())?.schedule
        let workedMonthly = worked?.dropFirst().first?.amountSen ?? worked?.first?.amountSen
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
                        Text(quantity > 1 ? "Monthly payment per order" : "Monthly payment").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        MoneyField(title: workedMonthly.map(Money.plain) ?? "0.00", text: Binding { monthlyText } set: {
                            // The total would win over a monthly payment.
                            if $0 != monthlyText, !$0.isEmpty { totalText = "" }
                            monthlyText = $0
                        })
                            .padding(10).background(Theme.raised, in: .rect(cornerRadius: 12))
                    }
                    if isLender || !firstText.isEmpty { VStack(alignment: .leading, spacing: 6) {
                        Text("First payment").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        MoneyField(title: (worked?.first?.amountSen).map(Money.plain) ?? "0.00", text: $firstText)
                            .padding(10).background(Theme.raised, in: .rect(cornerRadius: 12))
                    } }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Instalments already paid").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                HStack {
                    ClearableTextField(title: "0", text: $paidBeforeText).keyboardType(.numberPad).numbersOnly($paidBeforeText, whole: true)
                    Text("of \(tenure)").foregroundStyle(Theme.muted)
                }
                .padding(10).background(Theme.raised, in: .rect(cornerRadius: 12))
                if paidBefore > 0 { Text("No past transactions are created.").font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
            }
            DatePicker("First payment date", selection: $firstDue, displayedComponents: .date)
                .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
            Toggle("Different amount each month", isOn: $eachMonth).tint(Theme.controlAccent)
                .formField(.schedule, $issue, draft)
            if !eachMonth, isLender || !totalText.isEmpty {
                LabeledContent(quantity > 1 ? "Lender's total per order" : "Lender's total") { MoneyField(title: "Optional", text: $totalText) }
            }
            if case .success(let plan) = plan {
                let total = plan.schedule.reduce(0) { $0 + $1.amountSen }
                LabeledContent("Total payable", value: Money.format(total * quantity))
                if let last = plan.schedule.last, plan.schedule.count > 1, last.amountSen != plan.schedule[plan.schedule.count - 2].amountSen {
                    LabeledContent("Last one", value: Money.format(last.amountSen * quantity))
                }
                DisclosureGroup("All \(plan.schedule.count) instalments") {
                    ForEach(plan.schedule) { line in
                        let billed = editing != nil && line.dueDate < Ledger.calendar.startOfDay(for: .now)
                        let paid = line.number <= paidBefore || settled.contains(line.number)
                        DebtRow(provider: nil, title: "Instalment \(line.number)",
                                status: PayLaterFormat.dayYear(line.dueDate) + (billed && !paid ? " · billed" : ""), warns: false,
                                paid: paid ? "Paid" : nil, amount: Money.format(line.amountSen * quantity), quiet: paid)
                    }
                }
            } else if case .failure(let error) = plan, financedSen != nil, issue?.at != .schedule {
                Text(error.text).font(Theme.font(.subheadline)).foregroundStyle(Theme.warning)
            }
        } header: { Text("Schedule").foregroundStyle(Theme.muted) }
        .listRowBackground(Theme.card)
    }

    private var optionsSection: some View {
        Section("Payment") {
            Toggle("Track monthly in Bills", isOn: $tracksInBills).tint(Theme.controlAccent)
            if tracksInBills {
                VStack(alignment: .leading, spacing: 10) {
                    SegmentedSelector("How is it paid?", selection: $paymentMode, options: kind == .plan ? SubscriptionPayment.allCases : [.onCheck, .reminder]) { $0.title }
                    FormFooterNote(text: paymentMode.note(hasAccount: paidFromID != nil || paymentMode != .automatic))
                }
            }
        }
        .listRowBackground(Theme.card)
    }

    // MARK: Actions

    private var isAsFilledIn: Bool { filledIn != nil && draft == filledIn }

    private func readScreenshots() async {
        guard !screenshots.isEmpty else { return }
        screenshotNote = nil
        var result: Result<[TikTokPlan], TikTokProblem>?
        do {
            var pages: [String] = []
            for photo in screenshots {
                guard let data = try await photo.loadTransferable(type: Data.self) else { throw ReceiptOCRError.unreadable }
                pages.append(try await Task.detached(priority: .userInitiated) { try ReceiptOCR.text(in: data) }.value)
                try Task.checkCancellation()
            }
            result = TikTokParser.read(pages)
            if case .success(var plans) = result {
                for index in plans.indices {
                    if let name = plans[index].name { plans[index].shortName = await AICategorizer.productName(name) }
                }
                try Task.checkCancellation()
                result = .success(plans)
            }
        } catch { if Task.isCancelled { return } }
        // The user went on to a running balance meanwhile.
        if kind == .plan {
            if let editing, case .success(let plans) = result {
                let its = plans.filter { $0.mayBe(editing) }
                result = its.isEmpty ? .failure(.otherPlan) : .success(its)
            }
            switch result {
            case .success(let plans) where plans.count == 1: fill(with: plans[0])
            case .success(let plans): foundPlans = plans
            case .failure(let problem): say(problem.rawValue, isProblem: true)
            case nil: say("An image couldn't be opened. Try again.", isProblem: true)
            }
        }
        screenshots = []
    }

    /// The category a name points to, from what the user chose before or from its words. Other is no answer.
    private func knownCategory(_ name: String) -> CategoryPick? {
        guard let pick = try? repository.suggestedCategory(for: name, type: .expense),
              categories.first(where: { $0.id == pick.categoryID }).map({ CategoryRules.categoryKey($0.name) != CategoryRules.categoryKey(CategoryRules.other) }) == true
        else { return nil }
        return pick
    }

    /// When the name says nothing, the on-device model looks at the picture and the name.
    private func look(at picture: Data?) async {
        func isOpen() -> Bool { editing == nil && kind == .plan && !ownCategory && knownCategory(item) == nil }
        guard isOpen(), let pick = await AICategorizer.category(forItem: item, picture: picture, from: categories), isOpen() else { return }
        category = pick
        unnamedCategory = pick
    }

    /// All fields at once: one by one, each would change the others.
    private func fill(with plan: TikTokPlan) {
        if let editing {
            let (new, note) = draft.corrected(with: plan, saved: editing, settled: settled, every: step)
            show(new)
            return say(note, isProblem: false)
        }
        let pick = plan.name.flatMap { knownCategory($0) }
        let (new, check) = draft.filled(with: plan, category: pick) {
            Self.suggestedFirstDue(provider: .tiktok, purchase: $0, tenure: $1, profiles: profileModels.map(\.value), preferred: preferredAccount)
        }
        show(new)
        // Words that say nothing: the model on the phone reads the name, and the picture if there is one.
        if pick == nil { Task { await look(at: logo) } }
        say("Filled in. Check: \(check.joined(separator: ", ")).", isProblem: false)
    }

    private func show(_ new: LoanFormDraft) {
        filledIn = new
        if !reduceMotion {
            veiled = true
            // One drawing hidden, then the cards arrive.
            Task {
                try? await Task.sleep(for: .milliseconds(60))
                veiled = false
            }
        }
        kind = new.kind
        provider = new.provider
        item = new.item
        purchaseDate = new.purchaseDate
        if let pick = new.category { category = pick }
        amountText = new.amountText
        tenure = new.tenure
        firstDue = new.firstDue
        chargeMode = new.chargeMode
        rateText = new.rateText
        ownCharges = new.ownCharges ?? true
        monthlyText = new.monthlyText
        firstText = new.firstText
        totalText = new.totalText
        eachMonth = new.eachMonth
        rows = new.rows.map { Row(date: $0.date, amountText: $0.amountText) }
        paidBeforeText = new.paidBeforeText
    }

    private func say(_ text: String, isProblem: Bool) {
        screenshotNote = (text, isProblem)
        AccessibilityNotification.Announcement(text).post()
    }

    private func providerChanged(_ new: PayLaterProvider) {
        if editing == nil { tenure = new.offered(tenure) }
        if let editing, new == originalProvider {
            let saved = PayLaterChargeChoice.saved(editing, new)
            chargeMode = saved.mode
            rateText = saved.rateBasisPoints.map { Money.plain($0) } ?? ""
            ownCharges = saved != .usual(new, tenure: tenure)
        } else {
            ownCharges = false
            useUsualCharges()
        }
        if kind == .runningBalance && (item.isEmpty || PayLaterProvider.allCases.contains { $0.title == item }) { item = new.title }
        suggestFirstDue()
    }

    private func useUsualCharges() {
        guard !ownCharges else { return }
        let usual = PayLaterChargeChoice.usual(provider, tenure: tenure)
        chargeMode = usual.mode
        rateText = usual.rateBasisPoints.map { Money.plain($0) } ?? ""
    }

    private func suggested(tenure: Int) -> Date {
        Self.suggestedFirstDue(provider: provider, purchase: purchaseDate, tenure: tenure, profiles: profileModels.map(\.value), preferred: preferredAccount)
    }

    private func suggestFirstDue() {
        if editing == nil { firstDue = suggested(tenure: tenure) }
    }

    private func syncRows(resetDates: Bool) {
        let dates = PayLaterMath.dueDates(from: firstDue, count: tenure, every: step)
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

    private func save() {
        guard case .success(let amount) = Money.parse(amountText) else {
            issue = FormIssue(.amount, kind == .plan ? "Enter the amount financed." : "Enter this month's bill.")
            return
        }
        if tracksInBills && paymentMode == .automatic && paidFromID == nil {
            issue = FormIssue(.account, PayLaterProblem.needsPayingAccount.message)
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
                issue = FormIssue(optionalSen(discountText) == nil ? .discount : .down, "Enter the discount and down payment as amounts.")
                return
            }
            let name = item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? provider.title : item
            // Check the name before any provider account is created, so a failed save leaves nothing behind.
            if case .failure(let problem) = NameRules.validate(name, existing: []) {
                issue = FormIssue(RepositoryError.invalidName(problem), .name)
                return
            }
            let result: Plan
            switch plan {
            case .success(let value): result = value
            case .failure(let error): issue = FormIssue(.schedule, error.text); return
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
            purchase.item = name
            purchase.merchant = merchant
            purchase.purchaseDate = purchaseDate
            purchase.pick = category
            purchase.originalPriceSen = amount + discount + down
            purchase.discountSen = discount
            purchase.downPaymentSen = down
            purchase.downPaymentAccountID = down > 0 ? downAccountID : nil
            purchase.feesSen = result.feeSen
            purchase.taxSen = result.taxSen
            purchase.method = result.method
            purchase.schedule = result.schedule
            purchase.chargeMode = chargeMode
            // Kept with typed amounts too, so that the form opens again as it was saved.
            purchase.monthlyRateBasisPoints = chargeMode == .none ? nil : rateBasisPoints
            purchase.taxBasisPoints = chargeMode == .none ? nil : taxBasisPoints
            purchase.ruleID = result.method == .estimate && chargeMode != .none && charges == .usual(provider, tenure: tenure) ? rule?.id : nil
            purchase.paidFromAccountID = paidFromID
            purchase.paidBeforeCount = min(paidBefore, result.schedule.count)
            purchase.tracksInBills = tracksInBills
            purchase.paymentMode = paymentMode
            purchase.logo = logo
            try repository.savePayLaterPurchase(purchase.times(quantity))
            if tracksInBills && paymentMode == .automatic { try repository.generateDuePayLaterPayments() }
            close()
        } catch { issue = FormIssue(error, .amount, .name, .account, .schedule, .discount) }
    }
}

// MARK: - Running balance statement

/// Adds this month's bill to a running balance (postpaid) line, or changes one.
struct PayLaterStatementForm: View {
    let repository: Repository
    let accountID: UUID
    let previous: PayLaterPurchase?
    let editing: PayLaterPurchase?

    @State private var draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Query private var accountModels: [AccountModel]
    @Kept private var amountText: String
    @Kept private var dueDate: Date
    @Kept private var paidFromID: UUID?
    @State private var issue: FormIssue?

    init(repository: Repository, accountID: UUID, previous: PayLaterPurchase?, cashAccounts: [Account], editing: PayLaterPurchase? = nil) {
        self.repository = repository
        self.accountID = accountID
        self.previous = previous
        self.editing = editing
        let draft = FormDraft("statement", (editing?.id ?? accountID).uuidString, of: editing, in: repository.defaults)
        _draft = State(initialValue: draft)
        _amountText = Kept(editing.map { Money.plain($0.agreedTotalSen) } ?? "", "amountText", draft)
        if let editing, let due = editing.schedule.first?.dueDate {
            _dueDate = Kept(due, "dueDate", draft)
            _paidFromID = Kept(editing.paidFromAccountID, "paidFromID", draft)
            return
        }
        let lastDue = previous?.schedule.first?.dueDate ?? .now
        let next = Ledger.calendar.date(byAdding: .month, value: 1, to: lastDue) ?? lastDue
        _dueDate = Kept(max(next, Ledger.calendar.startOfDay(for: .now)), "dueDate", draft)
        _paidFromID = Kept(previous?.paidFromAccountID ?? cashAccounts.inOrder.first?.id, "paidFromID", draft)
    }

    private var cashAccounts: [Account] { accountModels.map(\.value).filter { $0.provider != .paylater }.inOrder }

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                Section {
                    HeroAmount(title: "BILL AMOUNT") {
                        MoneyField(text: $amountText, large: true, slides: true).fixedSize()
                    }
                    .formField(.amount, $issue, amountText, centered: true)
                }
                .listRowBackground(Color.clear)
                Section {
                    DatePicker("Due date", selection: $dueDate, displayedComponents: .date)
                        .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                    AccountPicker(title: "Paid from", accounts: cashAccounts, selection: $paidFromID, none: "None")
                } footer: {
                    FormFooterNote(text: "It counts as spending when you pay it.")
                }
                .listRowBackground(Theme.card)
            }
            .themedForm()
            .navigationTitle(editing == nil ? "Add this month's bill" : "Edit bill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss.discarding(draft) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "Add" : "Save") {
                        switch Money.parse(amountText) {
                        case .failure(let error): issue = FormIssue(.amount, message(for: error))
                        case .success(let sen):
                            do {
                                try repository.addStatement(accountID: accountID, balanceSen: sen, dueDate: dueDate,
                                                            paidFromAccountID: paidFromID,
                                                            tracksInBills: (editing ?? previous)?.tracksInBills ?? true,
                                                            paymentMode: (editing ?? previous)?.paymentMode ?? .onCheck,
                                                            editing: editing)
                                dismiss()
                            } catch { issue = FormIssue(error, .amount) }
                        }
                    }
                }
            }
        }
        .ends(draft)
    }
}
