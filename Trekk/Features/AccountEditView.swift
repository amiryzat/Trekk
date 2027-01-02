import SwiftData
import SwiftUI

private enum BalanceAction: Hashable, Identifiable {
    case opening, adjustment
    var id: Self { self }
}

/// Adds an account, or changes one. The card on top shows every choice at once.
struct AccountEditView: View {
    let repository: Repository
    /// Nil adds one.
    let account: Account?

    private enum Unfolded { case logo, design, icon }

    @State private var draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var accountModels: [AccountModel]
    @Query private var transactionModels: [TransactionModel]
    @Query private var profiles: [PayLaterAccountModel]
    @Query private var purchases: [PayLaterPurchaseModel]
    @Kept private var name: String
    @Kept private var provider: Provider
    @Kept private var extra: AccountExtra
    @State private var unfolded: Unfolded?
    @State private var logoSearch = ""
    /// The user chose the type, so only a logo with alerts of its own changes it.
    @Kept private var pickedProvider: Bool
    /// The name the last logo filled in.
    @Kept private var filledName: String
    @Kept private var balanceText: String
    @Kept private var splits: Bool
    @Kept private var sourceID: UUID?
    @State private var balanceAction: BalanceAction?
    @State private var issue: FormIssue?

    init(repository: Repository, account: Account?) {
        self.repository = repository
        self.account = account
        let draft = FormDraft("account", account?.id.uuidString, of: account, in: repository.defaults)
        _draft = State(initialValue: draft)
        _pickedProvider = Kept(false, "pickedProvider", draft)
        _filledName = Kept("", "filledName", draft)
        _balanceText = Kept("", "balanceText", draft)
        _splits = Kept(false, "splits", draft)
        _sourceID = Kept(nil, "sourceID", draft)
        _name = Kept(account?.name ?? "", "name", draft)
        _provider = Kept(account?.provider ?? .cash, "provider", draft)
        _extra = Kept(account?.extra ?? AccountExtra(), "extra", draft)
    }

    /// Where a split can come from.
    private var sources: [Account] { accountModels.map(\.value).filter { $0.provider != .paylater }.inOrder }
    private var latestAccount: Account? { account.map { account in accountModels.first { $0.id == account.id }?.value ?? account } }
    private func automaticLogo(_ style: CardStyle) -> PayLaterProvider? {
        guard let id = style.payLaterAccountID, let raw = profiles.first(where: { $0.id == id })?.providerRaw,
              let provider = PayLaterProvider(rawValue: raw), let image = provider.imageName, UIImage(named: image) != nil else { return nil }
        return provider
    }

    private var currentBalanceSen: Int {
        latestAccount.map { Ledger.balanceSen(for: $0, transactions: transactionModels.map(\.value)) } ?? 0
    }

    /// The opening balance typed so far.
    private var openingSen: Int { (try? Money.parseBalance(balanceText).get()) ?? 0 }

    var body: some View {
        let style = CardStyle(provider: provider, extra: extra, accountID: account?.id)
        NavigationStack {
            Form(issue: $issue) {
                Section {
                    AccountCard(id: account?.id ?? UUID(), name: name.isEmpty ? Self.example : name, style: style, figures: figures)
                        .modifier(CardChanges(style: style))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                details(style)
                if let latestAccount, latestAccount.provider != .paylater {
                    Section {
                        NavigationLink { AccountQRView(repository: repository, accountID: latestAccount.id) } label: {
                            LabeledContent("Bank QR", value: latestAccount.extra.qr == nil ? "None" : "Added")
                        }
                    }
                    .listRowBackground(Theme.card)
                }
                if let latestAccount { balance(of: latestAccount) } else { openingBalance }
                Section {
                    Toggle("Count in Net Worth", isOn: Binding(get: { extra.leftOutOfNetWorth != true }, set: { extra.leftOutOfNetWorth = $0 ? nil : true }))
                        .tint(Theme.controlAccent)
                    ClearableTextField(title: "Note (optional)", text: Binding(get: { extra.note ?? "" }, set: { extra.note = $0.isEmpty ? nil : $0 }), axis: .vertical)
                }
                .listRowBackground(Theme.card)
            }
            .tint(Theme.amber)
            .themedForm()
            .contentMargins(.top, 12, for: .scrollContent)
            .navigationTitle(account == nil ? "New account" : "Edit account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss.discarding(draft) } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .sheet(item: $balanceAction) { action in
                if let latestAccount {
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
        .ends(draft)
    }

    private static let example = "e.g. Maybank, TnG eWallet"

    private var figures: AccountFigures {
        guard let account else { return AccountFigures(balanceSen: openingSen) }
        let data = PayLaterSnapshot(accounts: accountModels.filter { $0.id == account.id }, profiles: profiles, purchases: purchases,
                                    transactions: transactionModels.map(\.value))
        return AccountFigures.all(data, monthOf: .now)[account.id] ?? AccountFigures()
    }

    // MARK: Name, type and looks

    private func details(_ style: CardStyle) -> some View {
        Section {
            HStack(spacing: 16) {
                Text("Name").accessibilityHidden(true)
                ClearableTextField(title: "Name", text: $name, prompt: Self.example)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("Name")
            }
            .formField(.name, $issue, name)
            Picker("Provider", selection: Binding(get: { provider }, set: { provider = $0; pickedProvider = true })) {
                ForEach(Provider.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }.tint(Theme.muted)

            unfolding("Logo", .logo) { Text(style.logo?.name ?? automaticLogo(style)?.title ?? "None") }
            if unfolded == .logo { logos(style) }

            unfolding("Card design", .design) { Text(CardDesign.find(extra.design)?.name ?? "Automatic") }
            if unfolded == .design { designs(style) }

            unfolding("Icon", .icon) { TrekkGlyph(style.icon.symbolName).accessibilityLabel(style.icon.name) }
            if unfolded == .icon { icons(style) }
        }
        .listRowBackground(Theme.card)
    }

    private func unfolding(_ title: String, _ row: Unfolded, @ViewBuilder value: () -> some View) -> some View {
        Button {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            withAnimation(reduceMotion ? nil : .snappy) { unfolded = unfolded == row ? nil : row }
        } label: {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                value().foregroundStyle(Theme.muted).lineLimit(1)
                TrekkGlyph("chevron.down")
                    .font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.muted)
                    .rotationEffect(.degrees(unfolded == row ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityValue(unfolded == row ? "Open" : "Closed")
    }

    private func logos(_ style: CardStyle) -> some View {
        let typed = SearchText(logoSearch), found = BankLogo.all.filter { typed.finds($0.name) }
        return VStack(alignment: .leading, spacing: 10) {
            SearchField(text: $logoSearch).padding(.horizontal, 6)
            choices(style.logo?.id) {
                choice("None", isOn: style.logo == nil && automaticLogo(style) == nil) { extra.logo = AccountExtra.noLogo } label: {
                    RoundedRectangle(cornerRadius: 12).fill(Theme.raised).frame(width: 52, height: 52)
                        .overlay { TrekkGlyph(style.icon.symbolName).foregroundStyle(Theme.text) }
                }
                .id("none")
                ForEach(found) { logo in
                    choice(logo.name, isOn: style.logo == logo) { pick(logo) } label: {
                        Image(logo.imageName).resizable().scaledToFill().frame(width: 52, height: 52).clipShape(.rect(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.hairline, lineWidth: 0.5))
                    }
                    .id(logo.id)
                }
            }
        }
        .padding(.vertical, 12)
        .listRowInsets(EdgeInsets())
    }

    private func pick(_ logo: BankLogo) {
        extra.logo = logo.id
        // The type decides which bank alerts belong here, so an account that exists keeps its own.
        guard account == nil else { return }
        if name.trimmingCharacters(in: .whitespaces).isEmpty || name == filledName { name = logo.name; filledName = logo.name }
        if let own = logo.provider { provider = own } else if !pickedProvider { provider = .other }
    }

    private func designs(_ style: CardStyle) -> some View {
        designChoices(extra.design ?? "", automatic: CardStyle(provider: provider, extra: AccountExtra(logo: extra.logo)).design) { extra.design = $0.isEmpty ? nil : $0 }
    }

    private func icons(_ style: CardStyle) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            choices(style.icon.id) {
                ForEach(CardIcon.all) { icon in
                    choice(icon.name, isOn: style.icon == icon) { extra.icon = icon.id } label: {
                        TrekkGlyph(icon.symbolName, size: 19).font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.accentIcon)
                            .frame(width: 52, height: 52).background(Theme.badgeFill, in: .rect(cornerRadius: 12))
                    }
                    .id(icon.id)
                }
            }
            if style.logo != nil {
                Text("The card shows its icon when Logo is None.")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted).padding(.horizontal, 20)
            }
        }
        .padding(.vertical, 12)
        .listRowInsets(EdgeInsets())
    }

    // MARK: Balance

    private func balance(of account: Account) -> some View {
        Section {
            LabeledContent("Opening balance", value: Money.format(account.startingBalanceSen))
            Button("Change Opening Balance") { balanceAction = .opening }
            Button("Adjust Balance With Record") { balanceAction = .adjustment }
        } header: {
            Text("Balance").foregroundStyle(Theme.muted)
        } footer: {
            FormFooterNote(text: "Changing the opening balance makes it the current balance right now; earlier history is kept but no longer counted. A recorded adjustment adds a dated entry to transaction history.")
        }
        .listRowBackground(Theme.card)
    }

    private var canSplit: Bool { openingSen > 0 && !sources.isEmpty }

    private var openingBalance: some View {
        Section {
            MoneyField(text: $balanceText, allowsNegative: true)
                .formField(.amount, $issue, balanceText)
            if canSplit {
                ChoiceChips(items: [false, true], selection: $splits, title: { $0 ? "Split from another account" : "New money" })
                if splits {
                    AccountPicker(title: "Take from", accounts: sources, selection: Binding(get: { sourceID ?? sources.first?.id }, set: { sourceID = $0 }))
                }
            }
        } header: {
            Text("Opening balance").foregroundStyle(Theme.muted)
        } footer: {
            if canSplit, splits { FormFooterNote(text: "Move money from an existing account into this one. Your total balance stays the same.") }
        }
        .listRowBackground(Theme.card)
        .animation(reduceMotion ? nil : .snappy, value: canSplit)
        .animation(reduceMotion ? nil : .snappy, value: splits)
    }

    private func save() {
        do {
            if let latestAccount {
                // Only what this form shows: the rest, such as its place on Home, may have changed since.
                var details = latestAccount.extra
                details.leftOutOfNetWorth = extra.leftOutOfNetWorth
                details.note = extra.note
                details.logo = extra.logo
                details.design = extra.design
                details.icon = extra.icon
                try repository.updateAccount(id: latestAccount.id, name: name, provider: provider, extra: details)
            } else {
                var opening = 0
                if !balanceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    guard case .success(let sen) = Money.parseBalance(balanceText) else { issue = FormIssue(.amount, "Invalid balance amount."); return }
                    opening = sen
                }
                try repository.createAccount(name: name, provider: provider, startingBalanceSen: opening, extra: extra,
                                             movedFrom: canSplit && splits ? sourceID ?? sources.first?.id : nil)
            }
            dismiss()
        } catch {
            issue = FormIssue(error, .name, .amount)
        }
    }
}

extension View {
    /// The card designs, each as a small card. Empty is the automatic one.
    func designChoices(_ chosen: String, automatic: CardDesign, leading: some View = EmptyView(), pick: @escaping (String) -> Void) -> some View {
        choices(chosen) {
            leading
            ForEach([CardDesign(id: "", name: "Automatic", glow: automatic.glow, isLight: automatic.isLight)] + CardDesign.all) { design in
                choice(design.name, isOn: chosen == design.id) { pick(design.id) } label: {
                    CardSurface(design: design, radius: 10, reach: 52).frame(width: 78, height: 50)
                }
                .id(design.id)
            }
        }
        .padding(.vertical, 12)
        .listRowInsets(EdgeInsets())
    }

    /// A row to swipe through, starting at the chosen one.
    func choices(_ chosen: String?, @ViewBuilder items: () -> some View) -> some View {
        let items = items()
        return ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) { items }
            }
            .contentMargins(.horizontal, 17, for: .scrollContent)
            .onAppear { reader.scrollTo(chosen ?? "none", anchor: .center) }
        }
        .sensoryFeedback(.selection, trigger: chosen)
    }

    func choice(_ title: String, isOn: Bool, pick: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: pick) {
            VStack(spacing: 6) {
                label()
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.controlAccent, lineWidth: 2).opacity(isOn ? 1 : 0))
                Text(title).font(Theme.font(.caption2, weight: isOn ? .semibold : .regular))
                    .foregroundStyle(isOn ? Theme.text : Theme.muted)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(minWidth: 62, maxWidth: 84)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Makes the card answer a choice: the glow fades over, and one light sweep crosses a new design.
private struct CardChanges: ViewModifier {
    let style: CardStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .animation(.smooth(duration: 0.35), value: style)
            .overlay {
                if !reduceMotion {
                    GeometryReader { card in
                        LinearGradient(colors: [.white.opacity(0), .white.opacity(style.design.isLight ? 0.7 : 0.22), .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 120, height: card.size.height * 1.6)
                            .rotationEffect(.degrees(20))
                            .keyframeAnimator(initialValue: 0.0, trigger: style.design) { band, progress in
                                band.offset(x: -200 + progress * (card.size.width + 280), y: -card.size.height * 0.3)
                            } keyframes: { _ in
                                CubicKeyframe(1, duration: 0.7)
                                MoveKeyframe(0)
                            }
                    }
                    .clipShape(.rect(cornerRadius: 24))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }
}

private struct OpeningBalanceFormView: View {
    let repository: Repository
    let account: Account

    @Environment(\.dismiss) private var dismiss
    @State private var amountText: String
    @State private var issue: FormIssue?

    init(repository: Repository, account: Account) {
        self.repository = repository
        self.account = account
        _amountText = State(initialValue: Money.format(account.startingBalanceSen))
    }

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                Section {
                    MoneyField(title: "Amount", text: $amountText, allowsNegative: true)
                        .formField(.amount, $issue, amountText)
                } header: {
                    Text("Opening balance").foregroundStyle(Theme.muted)
                } footer: {
                    FormFooterNote(text: "This changes the baseline for the account. It does not add a transaction.")
                }
                .listRowBackground(Theme.card)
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
                        case .failure(let error): issue = FormIssue(.amount, message(for: error))
                        case .success(let sen):
                            do {
                                try repository.setOpeningBalance(accountID: account.id, to: sen)
                                dismiss()
                            } catch { issue = FormIssue(error, .amount) }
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
    @State private var issue: FormIssue?

    init(repository: Repository, account: Account, currentBalanceSen: Int) {
        self.repository = repository
        self.account = account
        self.currentBalanceSen = currentBalanceSen
        _targetText = State(initialValue: Money.format(currentBalanceSen))
    }

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                Section("Balance change") {
                    LabeledContent("Current balance", value: Money.format(currentBalanceSen))
                    MoneyField(title: "New balance", text: $targetText, allowsNegative: true)
                        .formField(.amount, $issue, targetText)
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
                    Text("Note").foregroundStyle(Theme.muted)
                } footer: {
                    FormFooterNote(text: "The change and date appear in transaction history, with your note if you add one. Spending and income totals are unaffected.")
                }
                .listRowBackground(Theme.card)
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
                        case .failure(let error): issue = FormIssue(.amount, message(for: error))
                        case .success(let sen):
                            do {
                                try repository.adjustBalance(accountID: account.id, to: sen, reason: reason)
                                dismiss()
                            } catch { issue = FormIssue(error, .amount) }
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
