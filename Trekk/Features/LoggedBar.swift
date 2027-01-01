import SwiftData
import SwiftUI
import UIKit

/// Which automatic payments the user has been told about in Trekk. Nothing logged before the first time counts as new.
@MainActor @Observable final class LoggedSeen {
    private static var open: LoggedSeen?
    /// Each person's own.
    static func of(_ repository: Repository) -> LoggedSeen {
        if let open, open.defaults === repository.defaults { return open }
        let new = LoggedSeen(repository.defaults)
        open = new
        return new
    }
    private static let sinceKey = "trekk.logged.since", idsKey = "trekk.logged.seen"

    private(set) var seen: LoggedNews.Seen { didSet { save() } }
    /// As it was when Trekk started. Not observed, so the tabs aren't rebuilt when `seen` changes.
    @ObservationIgnored let since: Date
    @ObservationIgnored private let defaults: UserDefaults

    private init(_ defaults: UserDefaults) {
        self.defaults = defaults
        let stored = defaults.object(forKey: Self.sinceKey) as? Date
        since = stored ?? .now
        seen = LoggedNews.Seen(since: since, ids: Set((defaults.stringArray(forKey: Self.idsKey) ?? []).compactMap(UUID.init)))
        if stored == nil { save() }
    }

    func mark(_ ids: [UUID], _ repository: Repository) {
        guard let transactions = try? repository.transactions() else { return }
        seen = LoggedNews.mark(ids, in: transactions, seen, now: .now)
    }

    private func save() {
        defaults.set(seen.since, forKey: Self.sinceKey)
        defaults.set(seen.ids.map(\.uuidString), forKey: Self.idsKey)
    }
}

/// Says above the tab bar what was logged while the user was away. It leaves by itself, or with a swipe down.
/// Not `tabViewBottomAccessory`: when that leaves, a page scrolled to its end jumps, and it can't follow a finger.
struct LoggedBar: ViewModifier {
    let repository: Repository
    /// How far up the tab bar reaches.
    let tabBar: CGFloat
    @Query private var models: [TransactionModel]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opened: Opened?
    /// Follows the payments with an animation. The number stays while the bar leaves.
    @State private var isShown = false
    @State private var count = 0
    @State private var pull: CGFloat = 0
    @GestureState private var isHeld = false
    @State private var isTyping = false

    private struct Opened: Identifiable {
        let ids: [UUID]
        let id = UUID()
    }

    init(repository: Repository, tabBar: CGFloat) {
        self.repository = repository
        self.tabBar = tabBar
        let since = LoggedSeen.of(repository).since
        _models = Query(filter: #Predicate {
            $0.statusRaw == "confirmed" && $0.createdAt > since && ($0.sourceRaw == "notification" || $0.sourceRaw == "wallet")
        })
    }

    func body(content: Content) -> some View {
        let ids = LoggedNews.list(models.map(\.value), LoggedSeen.of(repository).seen).map(\.id)
        content
            .overlay {
                ZStack(alignment: .bottom) {
                    Color.clear.allowsHitTesting(false)
                    if isShown {
                        bar(ids)
                            .padding(.horizontal, 20)
                            .padding(.bottom, tabBar + 8)
                            .animation(reduceMotion ? nil : .spring(DeckSettle.spring), value: tabBar)  // with the period panel
                            .transition(reduceMotion ? .opacity : .offset(y: 24).combined(with: .opacity))
                    }
                }
                .ignoresSafeArea()
            }
            .onChange(of: ids.count, initial: true) {
                if !ids.isEmpty { count = ids.count; pull = 0 }
                withAnimation(.smooth(duration: 0.35)) { isShown = !ids.isEmpty }
                if !ids.isEmpty { AccessibilityNotification.Announcement(LoggedNews.title(count)).post() }
            }
            .onChange(of: isHeld) {
                // Let go too early, or the system took the finger away.
                if !isHeld, !ids.isEmpty { withAnimation(.spring(duration: 0.3, bounce: 0)) { pull = 0 } }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isTyping = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in isTyping = false }
            .task(id: Set(ids)) {
                guard !ids.isEmpty else { return }
                var left = 8
                while left > 0 {
                    guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                    if Self.isSeen, !isTyping, pull == 0 { left -= 1 }
                }
                LoggedSeen.of(repository).mark(ids, repository)
            }
            .sheet(item: $opened) { LoggedPage(repository: repository, ids: $0.ids) }
    }

    private func bar(_ ids: [UUID]) -> some View {
        HStack(spacing: 12) {
            Text(LoggedNews.title(count))
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            Button {
                guard !ids.isEmpty else { return }  // already leaving
                opened = Opened(ids: ids)
                LoggedSeen.of(repository).mark(ids, repository)
            } label: {
                Text("Review").fontWeight(.semibold).foregroundStyle(Theme.amber)
                    .fixedSize()
                    .padding(.horizontal, 20)
                    .frame(minHeight: 52)
                    .contentShape(.rect)
            }
            .buttonStyle(.press)
        }
        .font(Theme.font(.subheadline))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // larger, it would cover half the page
        .padding(.leading, 20)
        .frame(maxWidth: 440)  // on its side a phone is wide
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .contentShape(.rect)
        .offset(y: pull)
        .opacity(1 - pull / 56)  // gone before it covers the tabs
        .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($isHeld) { _, held, _ in held = true }
            .onChanged { pull = max(0, $0.translation.height) }
            .onEnded { if pull > 24 || $0.velocity.height > 600 { LoggedSeen.of(repository).mark(ids, repository) } })
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { LoggedSeen.of(repository).mark(ids, repository) }
    }

    /// Only the time it can really be seen counts. With VoiceOver it stays until it is closed.
    private static var isSeen: Bool { !UIAccessibility.isVoiceOverRunning && !isCovered }

    /// Locked, in the background, or a sheet or question is up.
    static var isCovered: Bool {
        guard !AppLock.shared.isLocked,
              let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return true }
        return scene.windows.contains { $0.rootViewController?.presentedViewController != nil }
    }
}

/// The payments the bar spoke of.
private struct LoggedPage: View {
    let repository: Repository
    let ids: [UUID]
    @Environment(\.dismiss) private var dismiss
    @Payments private var payments: [Transaction]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var form: TxFormTarget?
    @State private var errorMessage: String?

    init(repository: Repository, ids: [UUID]) {
        self.repository = repository
        self.ids = ids
        _payments = Payments(Query(filter: #Predicate { ids.contains($0.id) && $0.statusRaw == "confirmed" }, sort: \.occurredAt, order: .reverse))
    }

    var body: some View {
        let accounts = accountModels.map(\.value).inOrder
        let categories = categoryModels.map(\.value).sorted { $0.name < $1.name }
        NavigationStack {
            ScrollView {
                if !payments.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        TransactionDayCard(transactions: payments, accounts: accounts, categories: categories, repository: repository,
                                           showDate: true, form: $form, errorMessage: $errorMessage)
                        Text("Logged by itself from your bank alerts and Apple Pay. Tap one to change it, or swipe left to delete it.")
                            .font(Theme.font(.caption)).foregroundStyle(Theme.muted).padding(.horizontal, 4)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                }
            }
            .themedScroll()
            .emptyPage(payments.isEmpty, "Nothing here any more", glyph: "checkmark.circle")
            .navigationTitle("New Transactions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .modifier(TransactionForms(repository: repository, accounts: accounts, categories: categories, form: $form, errorMessage: $errorMessage))
        }
    }
}
