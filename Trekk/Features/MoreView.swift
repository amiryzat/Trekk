import AppIntents
import SwiftUI

struct MoreView: View {
    let repository: Repository
    @Binding var appearance: AppAppearance
    @Environment(PageOverTabs.self) private var page: PageOverTabs?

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
                            HStack(spacing: 0) {
                                CardRow(symbol: "circle.lefthalf.filled", title: "Appearance", subtitle: appearance.title, drawsCard: false)
                                    .contentTransition(.identity)
                                AppearanceSwitch(isLight: appearance == .light).padding(.trailing, 14)
                            }
                        }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("appearance-setting")
                        .accessibilityLabel("Appearance")
                        .accessibilityValue(appearance.title)
                        .accessibilityHint(appearance == .dark ? "Switch to Light" : "Switch to Dark")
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
                    SettingsGroup("Planning") {
                        row("Money Plan", "Needs, wants and savings", "chart.pie") { MoneyPlanView(repository: repository) }
                        row("Trips", "One trip's spending in one place", "airplane") { TripsView(repository: repository) }
                        row("Reminders", "Dates you don't want to miss", "bell") { RemindersView(repository: repository) }
                    }
                    SettingsGroup("People") {
                        row("Who Owes Who", "Money lent and borrowed", "person.2") { PeopleView(repository: repository) }
                        row("Bill Split", "Share a bill with friends", "divide.circle") { BillSplitView(repository: repository) }
                    }
                    SettingsGroup("Insights") {
                        row("Monthly Report", "How last month went, and your health score", "sparkles") { MonthlyReportView(repository: repository) }
                        row("Net Worth", "What you own minus what you owe", "scalemass") { NetWorthView(repository: repository) }
                        row("Item Prices", "What you paid for things before", "barcode") { ItemPricesView(repository: repository) }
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
                            Theme.divider.frame(height: 1).padding(.leading, 66)  // where the titles start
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

            if applePaySelected {
                ApplePaySetupView()
            } else {
                AutomationSetupView()
            }
        }
        .navigationTitle("Smart Automation")
        .navigationBarTitleDisplayMode(.inline)
        .themedScroll()
    }
}

private struct AutomationSetupView: View {
    @State private var showShare = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: "bell.badge")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.controlAccent)
                    .padding(.top, 24)

                Text("Notification Logging")
                    .font(Theme.font(.title2, weight: .bold))
                    .foregroundStyle(Theme.text)

                Text("Automatically log expenses when you get payment notifications from your bank apps.")
                    .font(Theme.font(.subheadline))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                // Install shortcut button
                Button {
                    showShare = true
                } label: {
                    Label("Install Shortcut", systemImage: "square.and.arrow.down")
                        .font(Theme.font(.headline, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Theme.actionFill, in: .rect(cornerRadius: 14))
                        .foregroundStyle(Theme.onAction)
                }
                .padding(.horizontal, 20)
                .sheet(isPresented: $showShare) {
                    if let url = Bundle.main.url(forResource: "LogBankAlert", withExtension: "shortcut") {
                        ShareSheet(items: [url])
                            .presentationDetents([.medium])
                    }
                }

                VStack(spacing: 16) {
                    stepCard(1, title: "Install the automation",
                             text: "Tap the button above → \"Add Automation\". The notification trigger and action are pre-configured.")
                    stepCard(2, title: "Select your bank apps",
                             text: "Tap the notification trigger → pick Ryt Bank, GXBank, Touch 'n Go eWallet, or any bank app you use. Add Wallet, so declined Apple Pay payments aren't counted, and Setel, so fuel shows the final price instead of the amount on hold.")
                    stepCard(3, title: "Done",
                             text: "Payments are logged automatically when you get a notification.")
                }

                Button {
                    if let url = URL(string: "shortcuts://") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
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
            Spacer(minLength: 0)
        }
        .padding(16)
        .card()
        .padding(.horizontal, 20)
    }
}

private struct ApplePaySetupView: View {
    @State private var showShare = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: "creditcard.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.controlAccent)
                    .padding(.top, 24)

                Text("Apple Pay Logging")
                    .font(Theme.font(.title2, weight: .bold))
                    .foregroundStyle(Theme.text)

                Text("Automatically log expenses when you pay with Apple Pay using your cards.")
                    .font(Theme.font(.subheadline))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                Button {
                    showShare = true
                } label: {
                    Label("Install Shortcut", systemImage: "square.and.arrow.down")
                        .font(Theme.font(.headline, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Theme.actionFill, in: .rect(cornerRadius: 14))
                        .foregroundStyle(Theme.onAction)
                }
                .padding(.horizontal, 20)
                .sheet(isPresented: $showShare) {
                    if let url = Bundle.main.url(forResource: "LogApplePay", withExtension: "shortcut") {
                        ShareSheet(items: [url])
                            .presentationDetents([.medium])
                    }
                }

                VStack(spacing: 16) {
                    stepCard(1, title: "Install the automation",
                             text: "Tap the button above → \"Add Automation\". The Wallet trigger and action are pre-configured.")
                    stepCard(2, title: "Select your cards",
                             text: "Tap the Wallet trigger → pick the payment cards you use with Apple Pay.")
                    stepCard(3, title: "Done",
                             text: "Payments are logged automatically when you tap to pay.")
                }

                Button {
                    if let url = URL(string: "shortcuts://") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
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
            Spacer(minLength: 0)
        }
        .padding(16)
        .card()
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
        Image(systemName: name).font(.system(size: 13, weight: .semibold)).foregroundStyle(color).frame(width: 26, height: 26)
            // The picture changes at once and moves as one piece; otherwise the old one fades where it stood.
            .contentTransition(.identity)
            .animation(nil, value: isLight)
            .geometryGroup()
    }

    private func pill(_ look: ColorScheme) -> some View {
        Capsule().fill(Theme.background).overlay { Capsule().strokeBorder(Theme.hairline, lineWidth: 1) }.environment(\.colorScheme, look)
    }
}
