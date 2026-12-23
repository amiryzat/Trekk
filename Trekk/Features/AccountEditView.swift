import SwiftData
import SwiftUI

private enum BalanceAction: Hashable, Identifiable {
    case opening, adjustment
    var id: Self { self }
}

struct AccountEditView: View {
    let repository: Repository
    let account: Account

    @Environment(\.dismiss) private var dismiss
    @Query private var accountModels: [AccountModel]
    @Query private var transactionModels: [TransactionModel]
    @State private var name: String
    @State private var provider: Provider
    @State private var extra: AccountExtra
    @State private var balanceAction: BalanceAction?
    @State private var errorMessage: String?

    init(repository: Repository, account: Account) {
        self.repository = repository
        self.account = account
        _name = State(initialValue: account.name)
        _provider = State(initialValue: account.provider)
        _extra = State(initialValue: account.extra)
    }

    private var latestAccount: Account {
        accountModels.first { $0.id == account.id }?.value ?? account
    }

    private var currentBalanceSen: Int {
        Ledger.balanceSen(for: latestAccount, transactions: transactionModels.map(\.value))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(Money.format(currentBalanceSen))
                        .font(.system(.largeTitle, design: .monospaced, weight: .bold))
                        .foregroundStyle(Theme.text)
                } header: {
                    Text("Current balance")
                } footer: {
                    Text("Opening balance plus transactions dated after it was set.")
                }
                .listRowBackground(Theme.card)

                Section("Account details") {
                    ClearableTextField(title: "Name", text: $name)
                    Picker("Provider", selection: $provider) {
                        ForEach(Provider.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                }
                .listRowBackground(Theme.card)

                AccountExtraSection(extra: $extra)

                Section {
                    LabeledContent("Opening balance", value: Money.format(latestAccount.startingBalanceSen))
                    Button("Change Opening Balance") { balanceAction = .opening }
                    Button("Adjust Balance With Record") { balanceAction = .adjustment }
                } header: {
                    Text("Balance")
                } footer: {
                    Text("Changing the opening balance makes it the current balance right now; earlier history is kept but no longer counted. A recorded adjustment adds a dated entry to transaction history.")
                }
                .listRowBackground(Theme.card)

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.error) }
                        .listRowBackground(Theme.card)
                }
            }
            .tint(Theme.amber)
            .themedForm()
            .navigationTitle("Edit account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            // Only these two: the rest, such as its place on Home, may have changed since.
                            var details = latestAccount.extra
                            details.leftOutOfNetWorth = extra.leftOutOfNetWorth
                            details.note = extra.note
                            try repository.updateAccount(id: account.id, name: name, provider: provider, extra: details)
                            dismiss()
                        } catch {
                            errorMessage = userMessage(for: error)
                        }
                    }
                }
            }
            .sheet(item: $balanceAction) { action in
                switch action {
                case .opening:
                    OpeningBalanceFormView(repository: repository, account: latestAccount)
                case .adjustment:
                    BalanceAdjustmentFormView(repository: repository, account: latestAccount,
                                              currentBalanceSen: currentBalanceSen)
                }
            }
        }
    }
}

struct AccountExtraSection: View {
    @Binding var extra: AccountExtra

    var body: some View {
        Section {
            Toggle("Count in Net Worth", isOn: Binding(get: { extra.leftOutOfNetWorth != true }, set: { extra.leftOutOfNetWorth = $0 ? nil : true }))
                .tint(Theme.controlAccent)
            ClearableTextField(title: "Note (optional)", text: Binding(get: { extra.note ?? "" }, set: { extra.note = $0.isEmpty ? nil : $0 }), axis: .vertical)
        } footer: {
            Text("Switch it off for money that isn't yours, such as a child's savings.")
        }
        .listRowBackground(Theme.card)
    }
}

private struct OpeningBalanceFormView: View {
    let repository: Repository
    let account: Account

    @Environment(\.dismiss) private var dismiss
    @State private var amountText: String
    @State private var errorMessage: String?

    init(repository: Repository, account: Account) {
        self.repository = repository
        self.account = account
        _amountText = State(initialValue: Money.format(account.startingBalanceSen))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    MoneyField(title: "Amount", text: $amountText, allowsNegative: true)
                } header: {
                    Text("Opening balance")
                } footer: {
                    Text("This changes the baseline for the account. It does not add a transaction.")
                }
                .listRowBackground(Theme.card)
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.error) }
                        .listRowBackground(Theme.card)
                }
            }
            .tint(Theme.amber)
            .themedForm()
            .navigationTitle("Change opening balance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        switch Money.parseBalance(amountText) {
                        case .failure(let error): errorMessage = message(for: error)
                        case .success(let sen):
                            do {
                                try repository.setOpeningBalance(accountID: account.id, to: sen)
                                dismiss()
                            } catch { errorMessage = userMessage(for: error) }
                        }
                    }
                }
            }
        }
    }
}

private struct BalanceAdjustmentFormView: View {
    let repository: Repository
    let account: Account
    let currentBalanceSen: Int

    @Environment(\.dismiss) private var dismiss
    @State private var targetText: String
    @State private var reason = ""
    @State private var errorMessage: String?

    init(repository: Repository, account: Account, currentBalanceSen: Int) {
        self.repository = repository
        self.account = account
        self.currentBalanceSen = currentBalanceSen
        _targetText = State(initialValue: Money.format(currentBalanceSen))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Balance change") {
                    LabeledContent("Current balance", value: Money.format(currentBalanceSen))
                    MoneyField(title: "New balance", text: $targetText, allowsNegative: true)
                    if case .success(let target) = Money.parseBalance(targetText) {
                        let (difference, overflow) = target.subtractingReportingOverflow(currentBalanceSen)
                        if !overflow, difference.magnitude <= UInt(Money.maxSen) {
                            LabeledContent("Recorded change", value: difference > 0
                                ? "+" + Money.format(difference) : Money.format(difference))
                        }
                    }
                }
                .listRowBackground(Theme.card)
                Section {
                    ClearableTextField(title: "Reason (optional)", text: $reason, axis: .vertical)
                        .lineLimit(2...4)
                } header: {
                    Text("Note")
                } footer: {
                    Text("The change and date appear in transaction history, with your note if you add one. Spending and income totals are unaffected.")
                }
                .listRowBackground(Theme.card)
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.error) }
                        .listRowBackground(Theme.card)
                }
            }
            .tint(Theme.amber)
            .themedForm()
            .navigationTitle("Adjust balance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        switch Money.parseBalance(targetText) {
                        case .failure(let error): errorMessage = message(for: error)
                        case .success(let sen):
                            do {
                                try repository.adjustBalance(accountID: account.id, to: sen, reason: reason)
                                dismiss()
                            } catch { errorMessage = userMessage(for: error) }
                        }
                    }
                }
            }
        }
    }
}

struct BalanceAdjustmentDetailView: View {
    let transaction: Transaction
    let accounts: [Account]

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Balance adjustment") {
                    if let amount = transaction.amountSen {
                        LabeledContent("Change", value: transaction.type == .balanceIncrease
                            ? "+" + Money.format(amount) : "-" + Money.format(amount))
                    }
                    LabeledContent("Account", value: accounts.first { $0.id == transaction.accountID }?.name ?? "Unknown account")
                    if let date = transaction.occurredAt {
                        LabeledContent("Recorded", value: date.formatted(
                            Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: Ledger.timeZone)))
                    }
                    if let note = transaction.note {
                        LabeledContent("Reason", value: note)
                    }
                }
                .listRowBackground(Theme.card)
            }
            .themedForm()
            .navigationTitle("Balance adjustment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
    }
}
