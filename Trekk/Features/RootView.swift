import SwiftData
import SwiftUI

private enum AppTab: Hashable {
    case home, statistics, add, goals, more
}

/// Lets the period panel slide away and come back when the user changes tabs. iOS swaps the tabs at once, so the tab they
/// go to draws the old panel once more. An object of its own, so that nothing but the panels is built again.
@MainActor @Observable private final class PanelSwap {
    /// The tab whose panel is in its place. It follows a moment after the tab, once that has been built. Until then there
    /// is none: iOS doesn't update a pushed page whose tab is hidden, so its panel has to go down before that.
    private(set) var arrived: AppTab? = .home
    private(set) var leaving: PanelLook?
    @ObservationIgnored var looks: [AppTab: PanelLook] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?

    func go(from old: AppTab, to new: AppTab) {
        guard new != old, new != .add else { return }
        leaving = looks[old]
        arrived = nil
        task?.cancel()
        task = Task {
            guard (try? await Task.sleep(for: .milliseconds(30))) != nil else { return }
            arrived = new
            guard (try? await Task.sleep(for: .seconds(DeckSettle.duration))) != nil else { return }
            leaving = nil
        }
    }
}

private struct PanelSwapping: ViewModifier {
    let swap: PanelSwap
    let tab: AppTab
    let isSelected: Bool

    func body(content: Content) -> some View {
        content
            .environment(\.panelIsDown, swap.arrived != tab)
            .onPreferenceChange(PanelLook.Key.self) { swap.looks[tab] = $0 }
            .overlay { if isSelected, let look = swap.leaving { LeavingPanel(look: look, isDown: swap.arrived == tab) } }
    }
}

/// The page over the tabs. Transactions slides over the tab bar too, so the bar never has to leave or come back.
/// A page inside a tab that hides the bar only gets it back once the swipe has ended, and then it jumps in.
@MainActor @Observable final class PageOverTabs {
    /// What Transactions opens with.
    var transactions: TransactionFilter?
    /// A sheet of Home's is open. Its figures move when it is gone.
    var homeHasSheet = false
    /// How much room it needs at the bottom, for the bar that says what was logged.
    fileprivate var room: CGFloat = 0
}

/// A navigation of its own over the tabs, see-through while nothing is open. The tabs can't stand inside it:
/// their own navigation bars would be gone.
private struct OverTabs<Tabs: View>: View {
    let repository: Repository
    @Bindable var page: PageOverTabs
    let tabs: Tabs

    private var isOpen: Bool { page.transactions != nil }

    var body: some View {
        tabs
            .onChange(of: isOpen) { Self.hideTabs(isOpen) }
            .overlay {
                NavigationStack {
                    Color.clear
                        .containerBackground(.clear, for: .navigation)
                        .toolbarVisibility(.hidden, for: .navigationBar)
                        .navigationDestination(isPresented: Binding { isOpen } set: { if !$0 { page.transactions = nil } }) {
                            TransactionsView(repository: repository, filter: page.transactions ?? .dates(.thisMonth))
                        }
                }
                .tint(Theme.amber)
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { page.room = $0 + PeriodPanel.height }
                .allowsHitTesting(isOpen)
                .accessibilityHidden(!isOpen)
            }
            .environment(page)
    }

    /// Screen readers would still read the tabs behind the page: `.accessibilityHidden` doesn't reach into a `TabView`.
    private static func hideTabs(_ hidden: Bool) {
        func tabs(in controller: UIViewController?) -> UITabBarController? {
            (controller as? UITabBarController) ?? controller?.children.lazy.compactMap { tabs(in: $0) }.first
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                tabs(in: window.rootViewController)?.view.subviews.forEach { $0.accessibilityElementsHidden = hidden }  // on the view itself it does nothing
            }
        }
    }
}

/// `LoggedBar` in its place: above the tab bar and its panel, or above the panel of the page over them.
private struct LoggedBarPlace: ViewModifier {
    let repository: Repository
    let page: PageOverTabs
    let tabBar: CGFloat

    func body(content: Content) -> some View {
        content.modifier(LoggedBar(repository: repository, tabBar: page.transactions == nil ? tabBar : page.room))
    }
}

/// Decides between the sign-in pages and Trekk itself, from who is using it (`SyncEngine.person`).
struct AppView: View {
    @State private var engine = SyncEngine.shared
    @AppStorage("trekk.appearance") private var appearance: AppAppearance = .dark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Also stays open while the first data is fetched and questions are answered. Only `finish` closes it.
    @State private var isSigningIn = false
    /// Counts the times signed out: whoever signs in next starts at Home, not where someone left.
    @State private var visit = 0
    /// Home is built behind the sign-in page's logo, and shows when the logo flies past.
    @State private var home = WelcomeView.Home.closed

    private var mustSignIn: Bool { [.nobody, .withoutUsername].contains(engine.person) || engine.wantsLogin || engine.resetLink != nil }

    var body: some View {
        ZStack {
            if !(isSigningIn || mustSignIn) || home != .closed {
                let repository = engine.repository
                RootView(repository: repository, appearance: $appearance, canShowUpdate: !isSigningIn && !mustSignIn && home != .built)
                    .modelContainer(repository.context.container)
                    .defaultAppStorage(repository.defaults)
                    .id([visit, ObjectIdentifier(repository).hashValue])  // nothing of the previous person's screens stays
                    .scaleEffect(home == .built && !reduceMotion ? 1.06 : 1)
                    .transition(.opacity)
            }
            if isSigningIn || mustSignIn {
                WelcomeView(engine: engine, home: $home, onDone: finish).transition(.opacity).zIndex(1)
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: isSigningIn || mustSignIn)
        .onChange(of: mustSignIn, initial: true) { _, must in
            guard must else { return }
            isSigningIn = true
            home = .closed  // only now: while the page leaves, its background would come back over Home
        }
        .onChange(of: engine.person) { _, person in if person == .nobody { visit += 1 } }
        .onOpenURL { if $0.scheme == CloudConfig.scheme { engine.resetLink = $0 } }
        .font(Theme.font(.body))
        .tint(Theme.controlAccent)
        .preferredColorScheme(appearance.colorScheme)
    }

    private func finish() {
        engine.wantsLogin = false
        guard !mustSignIn else { return home = .closed }
        isSigningIn = false
        TrekkNotification.requestPermission()
    }
}

struct RootView: View {
    let repository: Repository
    @Environment(\.scenePhase) private var scenePhase
    @Binding var appearance: AppAppearance
    var canShowUpdate = true
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @Query private var planModels: [PayLaterPurchaseModel]
    @Query private var payLaterModels: [PayLaterAccountModel]
    @State private var selection: AppTab = .home
    /// How far up the tab bar reaches, as the pages see it.
    @State private var tabBar: CGFloat = 0
    /// The period panel above it, on the Statistics tab.
    @State private var panel: CGFloat = 0
    @State private var swap = PanelSwap()
    @State private var page = PageOverTabs()
    @State private var showingAdd = false
    @State private var initialized = false
    @State private var update: ReleaseNotes.Presentation?
    @State private var notice: String?
    @State private var showingNotice = false
    /// Grows once a change has been saved and its movement is over.
    @State private var rests = 0
    @State private var saves = 0
    @State private var homeIsCovered = false
    @State private var errorMessage: String?
    /// Payments whose instalments were ticked by Trekk and not yet said.
    @State private var ticked: [Transaction]?
    /// Payments Trekk linked to people by itself and not yet said, and one it isn't sure about.
    @State private var paidBack: [Transaction]?
    @State private var asked: PaybackMatch.Match?
    /// Answered later: asked again the next time Trekk starts.
    @State private var notNow: Set<UUID> = []
    /// Grows with every answer, so that the next message follows.
    @State private var answers = 0

    private func answer(_ change: () throws -> Void) {
        do { try change() } catch { errorMessage = userMessage(for: error) }
        answers += 1
    }

    private var accounts: [Account] { accountModels.map(\.value).inOrder }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    /// For the rows of PayLater payments, wherever they are listed.
    private var planLooks: [UUID: PlanLook] {
        let profiles = Dictionary(payLaterModels.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let names = Dictionary(accountModels.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return Dictionary(planModels.map { plan in
            let profile = profiles[plan.accountID]
            return (plan.id, PlanLook(provider: profile.flatMap { PayLaterProvider(rawValue: $0.providerRaw) } ?? .custom,
                                      logo: plan.logo ?? profile?.logo, defaultNote: "\(names[plan.accountID] ?? "") instalment"))
        }, uniquingKeysWith: { a, _ in a })
    }

    private var readyForUpdate: Bool {
        initialized && canShowUpdate && scenePhase == .active && !AppLock.shared.isLocked &&
        selection == .home && !showingAdd && !showingNotice && NoticeRoute.shared.pending == nil &&
        page.transactions == nil && !page.homeHasSheet && errorMessage == nil
    }

    private func go(to tab: AppTab) {
        swap.go(from: selection, to: tab)
        selection = tab
    }

    private var tabs: some View {
        TabView(selection: Binding { selection } set: { go(to: $0) }) {
            Tab(value: AppTab.home) {
                HomeView(
                    repository: repository,
                    onProfile: { go(to: .more) }
                )
                .tint(Theme.amber)
                .modifier(PanelSwapping(swap: swap, tab: .home, isSelected: selection == .home))
                .environment(\.tabRest, selection != .home ? rests : homeIsCovered ? -1 : nil)
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { tabBar = $0 }
            } label: {
                Label("Home", image: "trekk_filled_home").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
            Tab(value: AppTab.statistics) {
                StatisticsView(repository: repository)
                    .tint(Theme.amber)
                    .onPreferenceChange(PanelRoom.self) { panel = $0 }
                    .modifier(PanelSwapping(swap: swap, tab: .statistics, isSelected: selection == .statistics))
                    .environment(\.tabRest, selection == .statistics ? nil : rests)
            } label: {
                Label("Statistics", image: "trekk_outline_chart_bar").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
            // Centre "+" tab: selecting it opens the add form and returns to the previous tab.
            Tab(value: AppTab.add) {
                Color.clear
            } label: {
                Label("Add", image: "trekk_outline_plus").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
            Tab(value: AppTab.goals) {
                GoalsView(repository: repository)
                    .tint(Theme.amber)
                    .modifier(PanelSwapping(swap: swap, tab: .goals, isSelected: selection == .goals))
                    .environment(\.tabRest, selection == .goals ? nil : rests)
            } label: {
                Label("Goals", image: "trekk_outline_target").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
            Tab(value: AppTab.more) {
                MoreView(repository: repository, appearance: $appearance)
                    .tint(Theme.amber)
                    .modifier(PanelSwapping(swap: swap, tab: .more, isSelected: selection == .more))
                    .environment(\.tabRest, selection == .more ? nil : rests)
            } label: {
                Label("More", image: "trekk_outline_dots").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
        }
    }

    var body: some View {
        OverTabs(repository: repository, page: page, tabs: tabs)
            .modifier(LoggedBarPlace(repository: repository, page: page, tabBar: tabBar + (selection == .statistics ? panel : 0)))
        .onChange(of: selection) { old, new in
            guard new == .add else { return }
            selection = old
            // Add needs an account; the Home tab already explains this when there are none.
            if !accounts.isEmpty { showingAdd = true }
        }
        .onChange(of: NoticeRoute.shared.pending, initial: true) { _, target in
            guard let target else { return }
            NoticeRoute.shared.pending = nil
            notice = target
            showingNotice = true
        }
        .sheet(isPresented: $showingNotice) {
            NavigationStack {
                Group {
                    if notice?.hasPrefix(PayLaterReminders.prefix) == true {
                        BillsAndDebtView(repository: repository, showsDebt: true)
                    } else if let notice, let id = UUID(uuidString: String(notice.dropFirst(BudgetAlertPresenter.prefix.count))) {
                        BudgetPage(repository: repository, id: id)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { showingNotice = false }
                    }
                }
            }
        }
        .task(id: readyForUpdate) {
            guard readyForUpdate, (try? await Task.sleep(for: .milliseconds(400))) != nil,
                  readyForUpdate, update == nil else { return }
            update = ReleaseNotes.presentation(on: repository.device)
        }
        .sheet(item: $update) { update in
            ReleaseNotesView(presentation: update) {
                ReleaseNotes.acknowledge(update.id, on: repository.device)
                self.update = nil
            }
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showingAdd) {
            TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: nil)
        }
        .task(id: page.transactions != nil || page.homeHasSheet) {
            // What changed while Home was covered moves once the page or sheet is gone, as after a form.
            if page.transactions != nil || page.homeHasSheet { return homeIsCovered = true }
            guard homeIsCovered, (try? await Task.sleep(for: .seconds(0.4))) != nil else { return }
            PaymentChange.show { homeIsCovered = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            BudgetAlerts.checkSoon(repository)
            PayLaterReminders.planOwed(repository)
            saves += 1
        }
        .task(id: saves) {
            guard saves > 0, (try? await Task.sleep(for: .seconds(1.2))) != nil else { return }
            rests += 1
        }
        .task {
            do {
                try repository.seedDefaultCategoriesIfNeeded()
                try repository.mergeDuplicateCategories()
                try repository.migratePayLaterToPaidAsSpent()
                QRPhoto.bringOver(repository)
                initialized = true
            } catch { errorMessage = userMessage(for: error) }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                do { try repository.generateDueRecurringTransactions() } catch { errorMessage = userMessage(for: error) }
                do {
                    try repository.generateDueSubscriptionPayments()
                    try repository.generateDuePayLaterPayments()
                    if !SyncEngine.shared.isLoggedIn { try repository.saveDueGoals() }  // otherwise each sync does it
                }
                catch { errorMessage = userMessage(for: error) }
                guard let day = Ledger.calendar.dateInterval(of: .day, for: .now),
                      (try? await Task.sleep(for: .seconds(max(1, day.end.timeIntervalSinceNow)))) != nil else { return }
            }
        }
        .task(id: scenePhase) {
            // Separate from the payment loop above so a slow model never delays due payments.
            guard scenePhase == .active else { return }
            BudgetAlerts.checkSoon(repository)
            PayLaterReminders.planOwed(repository)
            _ = try? repository.pairOwnTransfers()  // tried again after the next alert or sync
            _ = try? repository.settleFuelHolds()
            _ = try? repository.readReview()
            _ = try? repository.combinePlanPayments()
            _ = try? repository.matchPaybacks()
            try? repository.filterReview()
            _ = try? repository.removeDeclinedPayments()
            try? repository.tidyNames()
            await AICategorizer.run(repository)
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await SyncEngine.shared.sync()
                // Picks up what another phone logged while Trekk stays open here.
                guard (try? await Task.sleep(for: .seconds(60))) != nil else { return }
            }
        }
        .task(id: [saves, answers, scenePhase == .active ? 1 : 0]) {
            guard scenePhase == .active else { return }
            // Not over a form or the lock: it waits until that is gone.
            repeat {
                guard (try? await Task.sleep(for: .seconds(1.2))) != nil else { return }
            } while LoggedBar.isCovered
            let found = repository.untoldPlanPayments()
            if !found.isEmpty { return ticked = found }
            let linked = repository.untoldPaybacks()
            if !linked.isEmpty { return paidBack = linked }
            asked = (try? repository.paybackMatches())?.first { !$0.sure && !notNow.contains($0.payment.id) }
        }
        .alert("Marked as paid", isPresented: Binding(get: { ticked != nil }, set: { if !$0 { ticked = nil } }), presenting: ticked) { payments in
            Button("Undo") {
                answer { try repository.undoPlanTicks(payments.map(\.id)) }
            }
            Button("OK", role: .cancel) { answer { repository.toldPlanPayments(payments.map(\.id)) } }
        } message: { payments in
            Text(PlanPayments.report(payments, (try? repository.payLaterPurchases()) ?? []))
        }
        .alert("Added to Paybacks", isPresented: Binding(get: { paidBack != nil }, set: { if !$0 { paidBack = nil } }), presenting: paidBack) { payments in
            Button("Undo") { answer { try repository.undoPaybacks(payments.map(\.id)) } }
            Button("OK", role: .cancel) { answer { repository.toldPaybacks(payments.map(\.id)) } }
        } message: { Text(PaybackMatch.report($0)) }
        .alert(asked?.question ?? "", isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }), presenting: asked) { match in
            Button("Yes") { answer { try repository.answerPayback(match, yes: true) } }
            Button("No") { answer { try repository.answerPayback(match, yes: false) } }
            Button("Not now", role: .cancel) { answer { notNow.insert(match.payment.id) } }
        } message: { match in
            Text(match.text(account: accounts.first { $0.id == match.payment.accountID }?.name ?? ""))
        }
        .alert("Couldn't set up", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        // Outside the sheets, so that rows in them get the plans too.
        .environment(\.planLooks, planLooks)
    }
}
