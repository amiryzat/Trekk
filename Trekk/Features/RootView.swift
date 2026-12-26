import SwiftData
import SwiftUI
import UIKit

private enum AppTab: Hashable {
    case home, transactions, add, goals, more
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
                RootView(repository: repository, appearance: $appearance)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Binding var appearance: AppAppearance
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var selection: AppTab = .home
    /// How far up the tab bar reaches, as the pages see it.
    @State private var tabBar: CGFloat = 0
    @State private var historySlide: CGFloat = 0
    @State private var homeTransitionAnchor = UIView()
    @State private var historyBackdrop: UIView?
    @State private var showingAdd = false
    @State private var errorMessage: String?

    private var accounts: [Account] { accountModels.map(\.value).inOrder }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    private var tabs: some View {
        TabView(selection: $selection) {
            Tab(value: AppTab.home) {
                HomeView(
                    repository: repository,
                    onSeeAll: openHistory,
                    onProfile: { selection = .more }
                )
                .tint(Theme.amber)
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { tabBar = $0 }
                .background {
                    HistoryTransitionView(view: homeTransitionAnchor)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            } label: {
                Label("Home", systemImage: "house.fill").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
            Tab(value: AppTab.transactions) {
                TransactionsView(repository: repository)
                    .tint(Theme.amber)
                    .visualEffect { [historySlide] content, geometry in
                        content.offset(x: historySlide * geometry.size.width)
                    }
                    .background {
                        if let historyBackdrop {
                            HistoryTransitionView(view: historyBackdrop)
                                .id(ObjectIdentifier(historyBackdrop))
                                .overlay { Color.black.opacity((1 - historySlide) * 0.14) }
                                .offset(x: (historySlide - 1) * 20)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .task(id: selection) {
                        guard selection == .transactions, historySlide != 0 else { return }
                        await Task.yield()
                        guard !Task.isCancelled, selection == .transactions else { return }
                        let backdrop = historyBackdrop
                        withAnimation(.timingCurve(0.24, 0.12, 0.25, 1, duration: 0.27), completionCriteria: .removed) {
                            historySlide = 0
                        } completion: {
                            if historyBackdrop === backdrop { historyBackdrop = nil }
                        }
                    }
            } label: {
                Label("Transactions", systemImage: "list.bullet.rectangle").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
            // Centre "+" tab: selecting it opens the add form and returns to the previous tab.
            Tab(value: AppTab.add) {
                Color.clear
            } label: {
                Label("Add", systemImage: "plus").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
            Tab(value: AppTab.goals) {
                GoalsView(repository: repository)
                    .tint(Theme.amber)
            } label: {
                Label("Goals", systemImage: "target").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
            Tab(value: AppTab.more) {
                MoreView(repository: repository, appearance: $appearance)
                    .tint(Theme.amber)
            } label: {
                Label("More", systemImage: "ellipsis").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
        }
    }

    var body: some View {
        tabs.modifier(LoggedBar(repository: repository, tabBar: tabBar))
        .onChange(of: selection) { old, new in
            if new != .transactions {
                historySlide = 0
                historyBackdrop = nil
            }
            guard new == .add else { return }
            selection = old
            // Add needs an account; the Home tab already explains this when there are none.
            if !accounts.isEmpty { showingAdd = true }
        }
        .sheet(isPresented: $showingAdd) {
            TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: nil)
        }
        .background { ReminderScheduler() }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in BudgetAlerts.checkSoon(repository) }
        .task {
            do {
                try repository.seedDefaultCategoriesIfNeeded()
                try repository.mergeDuplicateCategories()
                try repository.migratePayLaterToPaidAsSpent()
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
            _ = try? repository.pairOwnTransfers()  // tried again after the next alert or sync
            _ = try? repository.settleFuelHolds()
            try? repository.filterReview()
            _ = try? repository.removeDeclinedPayments()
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
        .alert("Couldn't set up", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func openHistory() {
        if !reduceMotion, let window = homeTransitionAnchor.window {
            let bounds = homeTransitionAnchor.convert(homeTransitionAnchor.bounds, to: window)
            // Keep the visible Home content behind the slide after switching the native tab.
            historyBackdrop = window.resizableSnapshotView(from: bounds, afterScreenUpdates: false, withCapInsets: .zero)
            historySlide = historyBackdrop == nil ? 0 : 1
        }
        selection = .transactions
    }
}

private struct HistoryTransitionView: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
