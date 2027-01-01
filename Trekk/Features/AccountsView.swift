import SwiftData
import SwiftUI

private struct PendingDelete: Identifiable {
    let account: Account
    let count: Int
    var id: UUID { account.id }
}

private enum AccountsSheet: Identifiable {
    case add
    case edit(Account)
    case transfer(from: UUID?)
    case transaction(Transaction)

    var id: String {
        switch self {
        case .add: "add"
        case .edit(let account): account.id.uuidString
        case .transfer: "transfer"
        case .transaction(let transaction): transaction.id.uuidString
        }
    }
}

private enum AccountsAction {
    case add, transfer(from: UUID?), edit(UUID), transactions(UUID), delete(UUID), show(Transaction), remove(Transaction), arrange([UUID])
}

/// The accounts as cards in a wallet or as a list. Opened inside the navigation of Home or More.
struct AccountsView: View {
    let repository: Repository
    /// The card to start with.
    var opened: UUID?

    @Query private var models: [AccountModel]
    @Payments private var payments
    @Query private var categoryModels: [CategoryModel]
    @Query private var profiles: [PayLaterAccountModel]
    @Query private var purchases: [PayLaterPurchaseModel]
    @State private var sheet: AccountsSheet?
    @Environment(PageOverTabs.self) private var page: PageOverTabs?
    @State private var pending: PendingDelete?
    @State private var errorMessage: String?
    @State private var sides = CardSides(isStack: true)

    var body: some View {
        let data = PayLaterSnapshot(accounts: models, profiles: profiles, purchases: purchases, transactions: payments)
        AccountsPage(accounts: data.accounts, figures: AccountFigures.all(data, monthOf: .now), transactions: data.transactions,
                     categories: categoryModels.map(\.value), opened: opened, act: act)
            .environment(sides)
            .background { Theme.canvas.ignoresSafeArea() }
            .sheet(item: $sides.editing) { AccountQRSheet(repository: repository, accountID: $0.id) }
            .navigationTitle("Accounts")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .add: AccountEditView(repository: repository, account: nil)
                case .edit(let account): AccountEditView(repository: repository, account: account)
                case .transfer(let source):
                    TransactionFormView(repository: repository, accounts: data.accounts, categories: categories, editing: nil,
                                        type: .transfer, accountID: source)
                case .transaction(let transaction):
                    if transaction.type?.isBalanceAdjustment == true {
                        BalanceAdjustmentDetailView(transaction: transaction, accounts: data.accounts)
                    } else {
                        TransactionFormView(repository: repository, accounts: data.accounts, categories: categories, editing: transaction)
                    }
                }
            }
            .alert(
                pending.map { "\($0.account.name) is used by \($0.count) transaction\($0.count == 1 ? "" : "s")" } ?? "",
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                presenting: pending
            ) { p in
                ForEach(data.accounts.filter { $0.id != p.account.id }) { target in
                    Button("Move them to \(target.name) and delete") { delete(p.account, reassignTo: target.id) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { p in
                if data.accounts.count < 2 { Text("Add another account first, then move the transactions to it.") }
            }
            .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    private func act(_ action: AccountsAction) {
        func account(_ id: UUID) -> Account? { models.first { $0.id == id }?.value }
        switch action {
        case .add: sheet = .add
        case .transfer(let source): sheet = .transfer(from: source)
        case .edit(let id): sheet = account(id).map(AccountsSheet.edit)
        case .transactions(let id): page?.transactions = TransactionFilter(accountIDs: [id])
        case .show(let transaction): sheet = .transaction(transaction)
        case .remove(let transaction):
            do { try repository.deleteTransaction(id: transaction.id) } catch { errorMessage = userMessage(for: error) }
        case .delete(let id): if let account = account(id) { delete(account, reassignTo: nil) }
        case .arrange(let ids):
            do { try repository.arrangeAccounts(ids) } catch { errorMessage = userMessage(for: error) }
        }
    }

    private func delete(_ account: Account, reassignTo: UUID?) {
        do {
            try repository.deleteAccount(id: account.id, reassignTo: reassignTo)
        } catch RepositoryError.inUse(let n) {
            pending = PendingDelete(account: account, count: n)
        } catch {
            errorMessage = userMessage(for: error)
        }
    }
}

private enum AccountSort: String, CaseIterable {
    case own = "My order", name = "Name", highest = "Highest balance", lowest = "Lowest balance"
}

/// Gets every amount ready, so nothing here adds up transactions while cards move.
private struct AccountsPage: View {
    let accounts: [Account]
    let figures: [UUID: AccountFigures]
    let transactions: [Transaction]
    let categories: [Category]
    let act: (AccountsAction) -> Void

    @AppStorage(HideBalancesButton.key, store: .standard) private var hidden = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    /// Kept under `asList`, but not `@AppStorage`: a change of that isn't animated.
    @State private var showsList: Bool
    @State private var motion: WalletMotion
    @State private var sort = AccountSort.own
    /// The user's order from before a sort, for as long as this screen is open.
    @State private var ownOrder: [UUID]?

    init(accounts: [Account], figures: [UUID: AccountFigures], transactions: [Transaction], categories: [Category], opened: UUID?,
         act: @escaping (AccountsAction) -> Void) {
        self.accounts = accounts
        self.figures = figures
        self.transactions = transactions
        self.categories = categories
        self.act = act
        // Opened from its card on Home, cards are shown whatever was chosen before.
        _showsList = State(initialValue: opened == nil && UserDefaults.standard.bool(forKey: Self.asList))
        _motion = State(initialValue: WalletMotion(ids: accounts.map(\.id), opened: opened))
    }

    private static let asList = "trekk.accountsAsList"

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    if !accounts.isEmpty {
                        VStack(spacing: 14) {
                            controls
                            total
                        }
                        .padding(.top, 8)
                        .padding(.bottom, 10)
                        .modifier(fades)
                    }

                    if accounts.isEmpty {
                        ContentUnavailableView("No accounts", glyph: "building.columns")
                            .fixedSize(horizontal: false, vertical: true)
                    } else if showsList {
                        list.transition(.swap)
                    } else {
                        AccountWallet(cards: accounts.map { AccountCard($0, figures[$0.id]) }, viewport: geometry.size.height, motion: $motion,
                                      onArrange: { arrange($0, as: .own) }) { id in
                            AccountDetails(id: id, transactions: transactions, accounts: accounts, categories: categories, act: act).equatable()
                        }
                        .zIndex(1)
                        .compositingGroup()  // they fade as one, or each card shows through the one on top of it
                        .transition(.swap)
                    }

                    VStack(spacing: 12) {
                        wideButton("Add account", "plus") { act(.add) }
                        if accounts.count > 1 { wideButton("New transfer", "arrow.left.arrow.right") { act(.transfer(from: nil)) } }
                    }
                    .padding(.vertical, 24)
                    .modifier(fades)
                }
                .padding(.horizontal, 20)
                .frame(minHeight: geometry.size.height, alignment: accounts.isEmpty ? .center : .top)
            }
            .coordinateSpace(.named("accounts"))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // a card's details have to fit beside it
            .scrollDisabled(motion.isOpen || motion.isPulled || motion.lifted != nil)
        }
    }

    /// Everything around the cards makes way for an opened one.
    private var fades: some ViewModifier { WalletSurroundings(isOpen: motion.isOpen && !showsList) }

    private var controls: some View {
        HStack(spacing: 12) {
            SegmentedSelector("View", selection: $showsList, options: [false, true], onPage: true) { $0 ? "List" : "Cards" }
                .frame(maxWidth: 170)
                .onChange(of: showsList) { UserDefaults.standard.set(showsList, forKey: Self.asList) }
            Spacer(minLength: 0)
            if accounts.count > 1 {
                if !showsList, !textSize.isAccessibilitySize {
                    Text("Drag to reorder").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityHidden(true)  // cards have Move up and Move down instead
                }
                Menu {
                    Picker("Sort", selection: Binding(get: { sort }, set: sort(by:))) {
                        ForEach(AccountSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        TrekkGlyph("arrow.up.arrow.down")
                        if !textSize.isAccessibilitySize { Text("Sort") }
                    }
                        .font(Theme.font(.subheadline, weight: .medium)).foregroundStyle(Theme.amber)
                        .lineLimit(1)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Sort accounts")
            }
        }
    }

    private var total: some View {
        VStack(alignment: .leading, spacing: 4) {
            if showsList {
                Text("In and out: \(Date.now.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).month(.wide).year()))")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 0) {
                Text("ACCOUNTS").tracking(0.8)
                Spacer(minLength: 8)
                Text(hidden ? "RM ••••" : Money.format(AccountFigures.availableSen(accounts, figures)))
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.2), value: hidden)
                    .accessibilityLabel("Available funds \(hidden ? "hidden" : Money.format(AccountFigures.availableSen(accounts, figures)))")
                HideBalancesButton().padding(.vertical, -10).padding(.trailing, -12)
            }
            .font(Theme.font(.footnote, weight: .semibold))
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(accounts) { account in
                if account.id != accounts.first?.id {
                    Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 44)
                }
                Button { act(.edit(account.id)) } label: { AccountRow(account: account, figures: figures[account.id] ?? AccountFigures(), hidden: hidden) }
                    .buttonStyle(.press)
                    .contextMenu {
                        Button("Edit account", glyph: "pencil") { act(.edit(account.id)) }
                        Button("Transactions", glyph: "list.bullet") { act(.transactions(account.id)) }
                        Button("Delete account", glyph: "trash", role: .destructive) { act(.delete(account.id)) }
                    }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .card(radius: 24)
    }

    private func wideButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, glyph: symbol)
                .font(Theme.font(.subheadline, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, minHeight: 48)
                .card(radius: 16)
                .contentShape(.rect)
        }
        .buttonStyle(.press)
    }

    private func sort(by order: AccountSort) {
        let mine = ownOrder ?? accounts.map(\.id)
        func balance(_ account: Account) -> Int { figures[account.id]?.balanceSen ?? 0 }
        switch order {
        case .own: arrange(mine, as: .own); return
        case .name: arrange(accounts.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map(\.id), as: order)
        case .highest: arrange(accounts.sorted { balance($0) > balance($1) }.map(\.id), as: order)
        case .lowest: arrange(accounts.sorted { balance($0) < balance($1) }.map(\.id), as: order)
        }
        ownOrder = mine
    }

    private func arrange(_ ids: [UUID], as order: AccountSort) {
        sort = order
        ownOrder = nil
        withAnimation(reduceMotion ? nil : .snappy) { act(.arrange(ids)) }
    }
}

private struct WalletSurroundings: ViewModifier {
    let isOpen: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isOpen ? 0 : 1)
            .animation(.easeOut(duration: 0.2), value: isOpen)
            .allowsHitTesting(!isOpen)
            .accessibilityHidden(isOpen)
    }
}

private struct AccountRow: View {
    let account: Account
    let figures: AccountFigures
    let hidden: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // Large text has no room for both beside each other, and an amount must never be cut off.
        let layout = textSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        HStack(spacing: 12) {
            AccountLogo(style: account.style, size: 32)
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    Text(account.name).font(Theme.font(.footnote, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(account.style.kind).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: textSize >= .xxLarge ? .leading : .trailing, spacing: 3) {
                    Text(hidden ? "RM ••••" : Money.format(figures.balanceSen))
                        .font(Theme.font(.subheadline, weight: .medium))
                        .foregroundStyle(figures.balanceSen < 0 && !hidden ? Theme.error : Theme.text)
                    if !hidden, figures.incomeSen != 0 || figures.spendingSen != 0 {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) { inAndOut }
                            VStack(alignment: .leading, spacing: 3) { inAndOut }
                        }
                        .font(Theme.font(.caption))
                    }
                }
                // The name gives way. Don't add minimumScaleFactor: with this priority iOS shrinks the balance even when there is room.
                .layoutPriority(1)
            }
            .lineLimit(1)
        }
        .contentTransition(.opacity)
        .animation(.easeOut(duration: 0.2), value: hidden)
        .padding(.vertical, 8)
        .frame(minHeight: 48)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var inAndOut: some View {
        if figures.incomeSen != 0 { Text("+" + Money.format(figures.incomeSen)).foregroundStyle(Theme.income) }
        // More refunded than spent.
        if figures.spendingSen != 0 {
            Text((figures.spendingSen > 0 ? "-" : "+") + Money.format(abs(figures.spendingSen)))
                .foregroundStyle(figures.spendingSen > 0 ? Theme.error : Theme.income)
        }
    }
}

/// Under an opened card.
private struct AccountDetails: View, Equatable {
    let id: UUID
    let transactions: [Transaction]
    let accounts: [Account]
    let categories: [Category]
    let act: (AccountsAction) -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.transactions == b.transactions && a.accounts == b.accounts && a.categories == b.categories
    }

    var body: some View {
        let recent = transactions.filter { $0.status == .confirmed && ($0.accountID == id || $0.destinationAccountID == id) }
            .sorted { ($0.occurredAt ?? .distantPast) > ($1.occurredAt ?? .distantPast) }.prefix(5)
        ScrollView {
            VStack(spacing: 14) {
                HStack(alignment: .top, spacing: 8) {
                    button("Edit card", "pencil") { act(.edit(id)) }
                    if accounts.count > 1 { button("Transfer", "arrow.left.arrow.right") { act(.transfer(from: id)) } }
                    button("Transactions", "list.bullet") { act(.transactions(id)) }
                    Menu {
                        Button("Delete account", glyph: "trash", role: .destructive) { act(.delete(id)) }
                    } label: { label("More", "ellipsis") }
                }
                VStack(alignment: .leading, spacing: 0) {
                    if recent.isEmpty {
                        Text("No transactions yet").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, minHeight: 60)
                    }
                    ForEach(recent) { transaction in
                        Button { act(.show(transaction)) } label: {
                            TransactionRow(transaction: transaction, accounts: accounts, categories: categories,
                                           showDate: true, grouped: true, compact: true, smallText: true)
                        }
                        .buttonStyle(.press)
                        .swipeToDelete(inCard: true) { act(.remove(transaction)) }
                        .contextMenu { Button("Delete", glyph: "trash", role: .destructive) { act(.remove(transaction)) } }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 6)
                .rowsCard()
            }
            .padding(.vertical, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { label(title, symbol) }.buttonStyle(.press)
    }

    private func label(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 6) {
            TrekkGlyph(symbol, size: 17).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.accentIcon).frame(height: 20)
            Text(title).font(Theme.font(.caption, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: 60)
        .card(radius: 16)
        .contentShape(.rect)
    }
}
