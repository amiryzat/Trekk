import AppIntents
import SwiftUI

struct MoreView: View {
    let repository: Repository
    @Binding var appearance: AppAppearance
    @Environment(PageOverTabs.self) private var page: PageOverTabs?
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        NavigationStack {
            // Not a List: several links in one List row can open the wrong page.
            ScrollView {
                VStack(spacing: 24) {
                    NavigationLink { ProfileView(repository: repository) } label: { ProfileRow() }
                        .buttonStyle(.press)

                    SettingsGroup("Preferences") {
                        Button {
                            var transaction = SwiftUI.Transaction(animation: nil)
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                appearance = appearance == .dark ? .light : .dark
                            }
                        } label: {
                            let large = textSize.isAccessibilitySize
                            let layout = large ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                            layout {
                                CardRow(symbol: "circle.lefthalf.filled", title: "Appearance", subtitle: appearance.title, drawsCard: false)
                                    .contentTransition(.identity)
                                AppearanceSwitch(isLight: appearance == .light)
                                    .padding(.trailing, 14)
                                    .padding(.bottom, large ? 14 : 0)
                            }
                        }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("appearance-setting")
                        .accessibilityLabel("Appearance")
                        .accessibilityValue(appearance.title)
                        .accessibilityHint(appearance == .dark ? "Switch to Light" : "Switch to Dark")
                        NavigationLink { AccentPage() } label: {
                            HStack(spacing: 8) {
                                let accent = AccentPreference.shared.current
                                CardRow(symbol: "paintpalette", title: "Accent colour", subtitle: accent.hueName, titleLines: nil, drawsCard: false)
                                Circle().fill(accent.mark).frame(width: 22, height: 22)
                                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.muted)
                            }.padding(.trailing, 14)
                        }.buttonStyle(.press)
                        row("App Lock", "Face ID when Trekk opens", "lock") { AppLockView(repository: repository) }
                    }
                    SettingsGroup("Money") {
                        Button { page?.transactions = .dates(.thisMonth) } label: {
                            CardRow(symbol: "list.bullet.rectangle", title: "Transactions", subtitle: "Everything you've logged", drawsCard: false)
                        }
                        .buttonStyle(.press)
                        row("Accounts", "Manage your accounts", "building.columns") { AccountsView(repository: repository) }
                        row("Categories", "Manage icons and colours", "tag") { CategoriesView(repository: repository) }
                        row("Bills & Debt", "Monthly checklist, PayLater and instalments", "calendar.badge.clock") { BillsAndDebtView(repository: repository) }
                        row("Recurring", "Salary, subscriptions and bills", "calendar.badge.clock") { RecurringTransactionsView(repository: repository) }
                    }
                    SettingsGroup("Logging") {
                        row("Smart Automation", "Apple Pay and bank notifications", "bolt.fill", highlighted: true) { SmartAutomationView() }
                        row("Review Inbox", "Unrecognised notifications", "exclamationmark.triangle", highlighted: true) { ReviewInboxView(repository: repository) }
                        row("Learned Names", "Shops and people you renamed", "character.cursor.ibeam") { LearnedNamesView(repository: repository) }
                        row("Scan Receipt", "Camera or receipt image", "doc.viewfinder") { ReceiptScanView(repository: repository) }
                        row("Templates", "Save time on repeat entries", "square.on.square") { TemplatesView(repository: repository) }
                    }
                    SettingsGroup("People") {
                        row("Who Owes Who", "Money lent and borrowed", "person.2") { PeopleView(repository: repository) }
                        row("Bill Split", "Share a bill with friends", "divide.circle") { BillSplitView(repository: repository) }
                    }
                    SettingsGroup("Insights") {
                        row("Monthly Report", "How last month went, and your health score", "sparkles") { MonthlyReportView(repository: repository) }
                        row("Net Worth", "What you own minus what you owe", "scalemass") { NetWorthView(repository: repository) }
                    }
                    SettingsGroup("About") {
                        row("What's New", "Release notes", "sparkles") { ReleaseNotesView() }
                    }
                    SettingsGroup("Backup & Import") {
                        row("Backup & Sync", SyncEngine.shared.isLoggedIn ? "On" : "Off", "arrow.triangle.2.circlepath.icloud") { CloudSyncView(repository: repository) }
                        row("Statement Import", "A bank's PDF or screenshot", "doc.text.magnifyingglass") { StatementImportView(repository: repository) }
                        row("CSV Import & Export", "Wallet-compatible transactions", "arrow.up.arrow.down") { CSVTransferView(repository: repository) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .navigationTitle("More")
            .themedScroll()
        }
    }

    private func row(_ title: String, _ subtitle: String, _ symbol: String, highlighted: Bool = false, @ViewBuilder page: @escaping () -> some View) -> some View {
        NavigationLink(destination: page) { CardRow(symbol: symbol, highlighted: highlighted, title: title, subtitle: subtitle, drawsCard: false) }
            .buttonStyle(.press)
    }
}

/// Related settings in one card, with a line between them that starts at the text.
struct SettingsGroup<Rows: View>: View {
    let title: String
    @ViewBuilder let rows: Rows

    init(_ title: String, @ViewBuilder rows: () -> Rows) {
        self.title = title
        self.rows = rows()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty {
                Text(title)
                    .font(Theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .padding(.leading, 14)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) {
                Group(subviews: rows) { rows in
                    ForEach(rows) { row in
                        row
                        if row.id != rows.last?.id {
                            Theme.divider.frame(height: 1).padding(.leading, 66).padding(.trailing, 14)  // row text to card content edge
                        }
                    }
                }
            }
            .card(radius: 22)
        }
    }
}

private struct SmartAutomationView: View {
    @State private var applePaySelected = true

    var body: some View {
        VStack(spacing: 0) {
            SegmentedSelector("Automation setup", selection: $applePaySelected, options: [true, false], onPage: true) { $0 ? "Apple Pay" : "Bank Login" }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)

            AutomationSetupView(setup: applePaySelected ? .applePay : .bankAlerts)
        }
        .navigationTitle("Smart Automation")
        .navigationBarTitleDisplayMode(.inline)
        .themedScroll()
    }
}

private struct AutomationSetup {
    let symbol: String, title: String, text: String, shortcut: String
    let steps: [(title: String, text: String)]

    static let applePay = AutomationSetup(
        symbol: "creditcard.fill", title: "Apple Pay Logging", text: "Automatically log expenses when you pay with Apple Pay using your cards.", shortcut: "LogApplePay",
        steps: [("Install the automation", "Tap the button above → \"Add Automation\". The Wallet trigger and action are pre-configured."),
                ("Select your cards", "Tap the Wallet trigger → pick the payment cards you use with Apple Pay."),
                ("Done", "Payments are logged automatically when you tap to pay.")])
    static let bankAlerts = AutomationSetup(
        symbol: "bell.badge", title: "Notification Logging", text: "Automatically log expenses when you get payment notifications from your bank apps.", shortcut: "LogBankAlert",
        steps: [("Install the automation", "Tap the button above → \"Add Automation\". The notification trigger and action are pre-configured."),
                ("Select your bank apps", "Tap the notification trigger → pick Ryt Bank, GXBank, Touch 'n Go eWallet, or any bank app you use. Add Wallet, so declined Apple Pay payments aren't counted, and Setel, so fuel shows the final price instead of the amount on hold."),
                ("Done", "Payments are logged automatically when you get a notification.")])
}

/// One page for both, so that only the words change and the rest stays where it is.
private struct AutomationSetupView: View {
    let setup: AutomationSetup
    @State private var showShare = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                TrekkGlyph(setup.symbol, size: 46)
                    .foregroundStyle(Theme.controlAccent)
                    .frame(height: 58)  // the pictures aren't equally tall
                    .id(setup.symbol).transition(.swap)
                    .padding(.top, 24)

                Text(setup.title)
                    .font(Theme.font(.title2, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .id(setup.title).transition(.swap)

                Text(setup.text)
                    .font(Theme.font(.subheadline))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                    .id(setup.text).transition(.swap)

                // Install shortcut button
                Button {
                    showShare = true
                } label: {
                    Label("Install Shortcut", glyph: "square.and.arrow.down")
                        .font(Theme.font(.headline, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Theme.actionFill, in: .rect(cornerRadius: 14))
                        .foregroundStyle(Theme.onAction)
                }
                .padding(.horizontal, 20)
                .sheet(isPresented: $showShare) {
                    if let url = Bundle.main.url(forResource: setup.shortcut, withExtension: "shortcut") {
                        ShareSheet(items: [url])
                            .presentationDetents([.medium])
                    }
                }

                VStack(spacing: 16) {
                    ForEach(setup.steps.indices, id: \.self) { i in stepCard(i + 1, title: setup.steps[i].title, text: setup.steps[i].text) }
                }

                Button {
                    if let url = URL(string: "shortcuts://") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("Open Shortcuts", glyph: "arrow.up.forward.app")
                        .font(Theme.font(.headline, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Theme.card, in: .rect(cornerRadius: 14))
                        .foregroundStyle(Theme.text)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
        }
    }

    private func stepCard(_ n: Int, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(n)")
                .font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.amber)
                .frame(width: 32, height: 32)
                .background(Theme.amberWash, in: .circle)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                Text(text).font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
            }
            .id(text).transition(.swap)
            Spacer(minLength: 0)
        }
        .padding(16)
        .clipped()  // longer words wait for the card
        .card()
        .geometryGroup()
        .padding(.horizontal, 20)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// A moon and a sun that change places. The knob takes the new look at once, then slides over while the pill fades. The row around it is the button.
private struct AppearanceSwitch: View {
    let isLight: Bool
    /// Where the knob is. It follows by itself, because the rest of the app changes without an animation.
    @State private var isRight: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(isLight: Bool) {
        self.isLight = isLight
        _isRight = State(initialValue: isLight)
    }

    var body: some View {
        ZStack {
            pill(.dark)
            pill(.light).opacity(isRight ? 1 : 0)
            icon(isLight ? "moon" : "sun.max", Theme.muted).offset(x: isRight ? -15 : 15)
            icon(isLight ? "sun.max" : "moon", Theme.text)
                .background(Theme.raised, in: .circle)
                .offset(x: isRight ? 15 : -15)
        }
        .frame(width: 64, height: 34)
        .onChange(of: isLight) { withAnimation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.1)) { isRight = isLight } }
        .accessibilityHidden(true)
    }

    private func icon(_ name: String, _ color: Color) -> some View {
        TrekkGlyph(name, size: 13).font(.system(size: 13, weight: .semibold)).foregroundStyle(color).frame(width: 26, height: 26)
            // The picture changes at once and moves as one piece; otherwise the old one fades where it stood.
            .contentTransition(.identity)
            .animation(nil, value: isLight)
            .geometryGroup()
    }

    private func pill(_ look: ColorScheme) -> some View {
        Capsule().fill(Theme.background).overlay { Capsule().strokeBorder(Theme.hairline, lineWidth: 1) }.environment(\.colorScheme, look)
    }
}
