import FoundationModels
import SwiftData
import SwiftUI

/// Optional plain-language explanation. On-device only (never Private Cloud Compute), and it only rewords
/// figures Trekk already calculated: it gets no transactions, balances or account names of its own.
enum AIExplainer {
    static let enabledKey = "trekk.aiExplanations"

    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    static func explain(_ facts: [String]) async throws -> String {
        let session = LanguageModelSession(instructions: """
            You explain personal finance figures in plain, friendly English for someone in Malaysia.
            Use only the facts given. Do not add, change, round or estimate any number, date, rate, fee or transaction.
            Do not give investment or credit advice. If the facts say there is not enough data, say so.
            Answer in at most five short sentences.
            """)
        return try await session.respond(to: facts.joined(separator: "\n")).content
    }
}

struct AIExplanationCard: View {
    let facts: [String]
    @AppStorage(AIExplainer.enabledKey) private var enabled = false
    @State private var text: String?
    @State private var loading = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $enabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Explain with on-device AI").font(Theme.font(.subheadline, weight: .semibold))
                    Text("Optional. Runs on this iPhone. It only rewords the figures above; Trekk does every calculation.")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }
            }
            .tint(Theme.controlAccent)
            if enabled {
                if !AIExplainer.isAvailable {
                    Text("Apple Intelligence isn't available on this iPhone right now, so there's no AI explanation.")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                } else if let text {
                    Text(text).font(Theme.font(.subheadline))
                    Text("AI wording. Check it against the figures above.").font(Theme.font(.caption2)).foregroundStyle(Theme.muted)
                } else if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Button("Explain") { explain() }.font(Theme.font(.subheadline, weight: .semibold))
                    if failed {
                        Text("Couldn't create an explanation. The figures above are unaffected.")
                            .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 18)
        .onChange(of: facts) { text = nil }
    }

    private func explain() {
        loading = true
        failed = false
        Task {
            do { text = try await AIExplainer.explain(facts) } catch { failed = true }
            loading = false
        }
    }
}

struct AffordabilityView: View {
    let repository: Repository

    @Query private var accountModels: [AccountModel]
    @Query private var profileModels: [PayLaterAccountModel]
    @Query private var purchaseModels: [PayLaterPurchaseModel]
    @Query private var transactionModels: [TransactionModel]
    @Query private var recurringModels: [RecurringTransactionModel]
    @Query private var subscriptionModels: [SubscriptionModel]
    @Query private var budgetModels: [BudgetModel]
    @AppStorage(CashSettings.bufferKey) private var bufferSen = 0
    @AppStorage(CashSettings.essentialKey) private var essentialMonthlySen = 0
    @State private var priceText = ""
    @State private var provider: PayLaterProvider = .spaylater
    @State private var tenure = 3
    @State private var feesText = ""
    @State private var rateText = ""
    @State private var shopeeZero = false
    @State private var firstDue = Ledger.calendar.date(byAdding: .month, value: 1, to: .now) ?? .now
    @State private var editingSettings = false

    private var proposal: AffordabilityProposal {
        var proposal = AffordabilityProposal()
        if case .success(let sen) = Money.parse(priceText) { proposal.priceSen = sen }
        proposal.provider = provider
        proposal.tenure = tenure
        if !feesText.isEmpty, case .success(let sen) = Money.parseBalance(feesText), sen >= 0 { proposal.checkoutFeesSen = sen }
        if case .success(let bps) = Money.parseBalance(rateText), bps >= 0 { proposal.customMonthlyRateBasisPoints = bps }
        proposal.shopeeMarketplaceZeroProfit = shopeeZero
        proposal.firstDueDate = firstDue
        return proposal
    }

    var body: some View {
        let snapshot = PayLaterSnapshot(accounts: accountModels, profiles: profileModels, purchases: purchaseModels,
                                        transactions: transactionModels)
        let today = Date.now
        let proposal = proposal
        let horizonEnd = Ledger.calendar.date(byAdding: .day, value: 800, to: today) ?? today
        let events = snapshot.events(today: today, through: horizonEnd, recurring: recurringModels.map(\.value),
                                     subscriptions: subscriptionModels.map(\.value))
        let result = AffordabilityResult(proposal: proposal, today: today, cashBalanceSen: snapshot.cashBalanceSen(),
                                         hasCashAccount: snapshot.hasCashAccount, existingEvents: events,
                                         essentialMonthlySen: essentialMonthlySen, bufferSen: bufferSen)
        Form {
            Section("Proposed instalment") {
                LabeledContent("Price") { MoneyField(text: $priceText) }
                Picker("Provider", selection: $provider) {
                    ForEach(PayLaterProvider.allCases, id: \.self) { Text($0.title).tag($0) }
                }.tint(Theme.muted)
                ChoiceChips(items: Array(Set(provider.tenures + [tenure])).sorted(), selection: $tenure,
                            title: { "\($0) mo" },
                            detail: { PayLaterRule.latest(for: provider)?.freeTenures.contains($0) == true ? "0%" : nil })
                Picker("Other length", selection: $tenure) {
                    ForEach(1...60, id: \.self) { Text("\($0) month\($0 == 1 ? "" : "s")").tag($0) }
                }.tint(Theme.muted)
                LabeledContent("Checkout fees") { MoneyField(title: "Optional", text: $feesText) }
                if provider == .custom && feesText.isEmpty {
                    LabeledContent("Rate per month (%)") {
                        ClearableTextField(title: "1.50", text: $rateText).keyboardType(.decimalPad).numbersOnly($rateText)
                    }
                }
                if provider == .spaylater && tenure == 3 && feesText.isEmpty {
                    Toggle("Shopee marketplace checkout (0% profit)", isOn: $shopeeZero).tint(Theme.controlAccent)
                }
                DatePicker("First due date", selection: $firstDue, displayedComponents: .date)
                    .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
            }
            .listRowBackground(Theme.card)

            Section {
                Button { editingSettings = true } label: {
                    LabeledContent("Cash buffer", value: Money.format(bufferSen))
                }
                .foregroundStyle(Theme.text)
                Button { editingSettings = true } label: {
                    LabeledContent("Essential spending / month", value: Money.format(essentialMonthlySen))
                }
                .foregroundStyle(Theme.text)
                LabeledContent("Cash now", value: Money.format(snapshot.cashBalanceSen()))
                LabeledContent("Existing PayLater debt", value: Money.format(snapshot.ledger.outstandingSen))
            } header: { Text("Your numbers").foregroundStyle(Theme.muted) } footer: {
                Text("PayLater available limits are never treated as proof that you can afford a purchase.")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            .listRowBackground(Theme.card)

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(result.verdict.title)
                        .font(Theme.font(.title2, weight: .bold))
                        .foregroundStyle(color(result.verdict))
                    ForEach(result.reasons, id: \.self) { reason in
                        Text(reason).font(Theme.font(.subheadline)).foregroundStyle(Theme.text)
                    }
                }
                .padding(.vertical, 6)
            } header: { Text("Result").foregroundStyle(Theme.muted) }
            .listRowBackground(Theme.card)

            if proposal.priceSen > 0 {
                Section {
                    HStack {
                        Text("Extra cost").font(Theme.font(.subheadline, weight: .semibold))
                        Spacer()
                        AmountKindTag(kind: result.feesAreEstimate ? .estimate : .confirmed)
                        Text(Money.format(result.extraCostSen)).font(Theme.font(.subheadline, weight: .semibold))
                    }
                    ForEach(result.schedule) { line in
                        LabeledContent("\(line.number). \(PayLaterFormat.dayYear(line.dueDate))", value: Money.format(line.amountSen))
                    }
                } header: { Text("Payment schedule").foregroundStyle(Theme.muted) }
                .listRowBackground(Theme.card)

                Section {
                    if let low = result.withProposal.lowest {
                        LabeledContent("Lowest balance", value: "\(Money.format(low.balanceSen)) on \(PayLaterFormat.day(low.date))")
                    }
                    let breaches = breachRanges(result.withProposal.bufferBreaches)
                    if breaches.isEmpty {
                        Text("Never below your buffer in this forecast.").font(Theme.font(.subheadline)).foregroundStyle(Theme.income)
                    } else {
                        ForEach(breaches.prefix(5), id: \.self) { range in
                            Text("Below buffer: \(range)").font(Theme.font(.subheadline)).foregroundStyle(Theme.warning)
                        }
                    }
                } header: { Text("Cash forecast with this purchase").foregroundStyle(Theme.muted) } footer: {
                    Text("Runs to a month after the last instalment. Possible late fees are not included.")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)

                Section {
                    let budget = budgetModels.first { $0.categoryID == nil }.map { BudgetPlan.status(of: $0.value, on: today, transactions: snapshot.transactions) }
                    let total = proposal.priceSen + result.extraCostSen
                    LabeledContent("Total to repay", value: Money.format(total))
                    if let budget, !budget.isRestDay, let first = result.schedule.first {
                        LabeledContent("Overall budget left \(budget.when)",
                                       value: Money.format(budget.remainingSen - (budget.contains(first.dueDate) ? first.amountSen : 0)))
                    }
                    ForEach(monthlyEffect(snapshot: snapshot, result: result, today: today), id: \.month) { month in
                        LabeledContent(PayLaterFormat.month(month.month),
                                       value: "\(Money.format(month.existingSen)) → \(Money.format(month.existingSen + month.addedSen))")
                    }
                } header: { Text("Effect on future months").foregroundStyle(Theme.muted) } footer: {
                    Text("PayLater instalments due each month: now → with this purchase. Each instalment counts as spending in the month you pay it.")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)
            }

            Section {
                AIExplanationCard(facts: [result.verdict.title] + result.reasons)
                    .listRowInsets(EdgeInsets())
            }
            .listRowBackground(Color.clear)
        }
        .themedForm()
        .navigationTitle("Can I afford it?")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editingSettings) { CashSettingsForm() }
    }

    private func color(_ verdict: AffordabilityVerdict) -> Color {
        switch verdict {
        case .affordableWithBuffer: Theme.income
        case .tight: Theme.amber
        case .shortfallProjected: Theme.error
        case .insufficientInformation: Theme.muted
        }
    }

    /// Consecutive breach days as "3 Feb – 9 Feb".
    private func breachRanges(_ dates: [Date]) -> [String] {
        var ranges: [(Date, Date)] = []
        for date in dates {
            if let last = ranges.last, Ledger.calendar.date(byAdding: .day, value: 1, to: last.1) == date {
                ranges[ranges.count - 1].1 = date
            } else {
                ranges.append((date, date))
            }
        }
        return ranges.map { $0.0 == $0.1 ? PayLaterFormat.day($0.0) : "\(PayLaterFormat.day($0.0)) – \(PayLaterFormat.day($0.1))" }
    }

    private func monthlyEffect(snapshot: PayLaterSnapshot, result: AffordabilityResult, today: Date)
        -> [(month: Date, existingSen: Int, addedSen: Int)] {
        let months = max(result.schedule.count, 1)
        let firstMonth = Ledger.startOfMonth(containing: result.schedule.first?.dueDate ?? today)
        let existing = snapshot.ledger.monthlyCommitments(from: firstMonth, months: months)
        return existing.map { month in
            let added = result.schedule.filter { Ledger.startOfMonth(containing: $0.dueDate) == month.month }
                .reduce(0) { $0 + $1.amountSen }
            return (month.month, month.confirmedSen + month.estimatedSen, added)
        }
    }
}

struct SpendingInsightsView: View {
    @Query private var accountModels: [AccountModel]
    @Query private var profileModels: [PayLaterAccountModel]
    @Query private var purchaseModels: [PayLaterPurchaseModel]
    @Query private var transactionModels: [TransactionModel]
    @Query private var recurringModels: [RecurringTransactionModel]
    @Query private var subscriptionModels: [SubscriptionModel]
    @Query private var categoryModels: [CategoryModel]
    @AppStorage(CashSettings.bufferKey) private var bufferSen = 0
    @AppStorage(CashSettings.essentialKey) private var essentialMonthlySen = 0

    var body: some View {
        let snapshot = PayLaterSnapshot(accounts: accountModels, profiles: profileModels, purchases: purchaseModels,
                                        transactions: transactionModels)
        let today = Date.now
        let recurring = recurringModels.map(\.value)
        let subscriptions = subscriptionModels.map(\.value)
        let end = Ledger.calendar.date(byAdding: .day, value: 30, to: today) ?? today
        let forecast = snapshot.hasCashAccount
            ? snapshot.forecast(today: today, days: 90, recurring: recurring, subscriptions: subscriptions,
                                essentialMonthlySen: essentialMonthlySen, bufferSen: bufferSen)
            : nil
        let result = SpendingInsights.build(
            transactions: snapshot.transactions, categories: categoryModels.map(\.value),
            upcoming: snapshot.events(today: today, through: end, recurring: recurring, subscriptions: subscriptions),
            forecast: forecast, today: today)
        List {
            if result.insights.isEmpty {
                Text("No patterns stand out yet.").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted).cardListRow()
            }
            ForEach(result.insights) { insight in
                VStack(alignment: .leading, spacing: 8) {
                    Text(insight.title).font(Theme.font(.headline, weight: .semibold))
                    ForEach(insight.figures, id: \.self) { figure in
                        Text(figure).font(Theme.font(.subheadline)).foregroundStyle(Theme.text)
                    }
                    Text(insight.period).font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.apricot)
                    ForEach(insight.assumptions, id: \.self) { assumption in
                        Text(assumption).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 18)
                .cardListRow()
            }
            if !result.notEnoughData.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(result.notEnoughData, id: \.self) { line in
                            Text(line).font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(radius: 18)
                    .cardListRow()
                } header: {
                    Text("Not enough data yet").foregroundStyle(Theme.muted).font(Theme.font(.headline, weight: .semibold)).textCase(nil).cardAlignedHeader()
                }
            }
            AIExplanationCard(facts: result.insights.flatMap { [$0.title] + $0.figures + ["Period: \($0.period)"] + $0.assumptions }
                              + result.notEnoughData.map { "Not enough data: \($0)" })
                .cardListRow()
        }
        .listStyle(.plain)
        .themedScroll()
        .navigationTitle("Spending insights")
        .navigationBarTitleDisplayMode(.inline)
    }
}
