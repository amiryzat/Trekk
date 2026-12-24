import AppIntents
import SwiftUI

struct MoreView: View {
    let repository: Repository
    @Binding var appearance: AppAppearance

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { ProfileView(repository: repository) } label: { ProfileRow() }
                        .buttonStyle(.press)
                        .cardListRow()

                    Button {
                        var transaction = SwiftUI.Transaction(animation: nil)
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            appearance = appearance == .dark ? .light : .dark
                        }
                    } label: {
                        CardRow(symbol: "circle.lefthalf.filled", title: "Appearance", subtitle: appearance.title)
                            .contentTransition(.identity)
                    }
                    .buttonStyle(.press)
                    .cardListRow()
                    .accessibilityIdentifier("appearance-setting")
                    .accessibilityLabel("Appearance")
                    .accessibilityValue(appearance.title)
                    .accessibilityHint(appearance == .dark ? "Switch to Light" : "Switch to Dark")

                    NavigationLink { CloudSyncView() } label: {
                        CardRow(symbol: "arrow.triangle.2.circlepath.icloud", title: "Backup & Sync",
                                subtitle: SyncEngine.shared.email ?? "Optional Google login")
                    }
                    .buttonStyle(.press)
                    .cardListRow()

                    NavigationLink { CSVTransferView(repository: repository) } label: {
                        CardRow(symbol: "arrow.up.arrow.down.document", title: "CSV Import & Export", subtitle: "Wallet-compatible transactions")
                    }
                    .buttonStyle(.press)
                    .cardListRow()

                    NavigationLink { ReceiptScanView(repository: repository) } label: {
                        CardRow(symbol: "doc.viewfinder", title: "Scan Receipt", subtitle: "Camera or receipt image")
                    }
                    .buttonStyle(.press)
                    .cardListRow()

                    NavigationLink {
                        ReviewInboxView(repository: repository)
                    } label: {
                        CardRow(symbol: "exclamationmark.triangle", highlighted: true,
                                title: "Review Inbox",
                                subtitle: "Unrecognised notifications")
                    }
                    .buttonStyle(.press)
                    .cardListRow()

                    NavigationLink {
                        AccountsView(repository: repository)
                    } label: {
                        CardRow(symbol: "building.columns", highlighted: false,
                                title: "Accounts",
                                subtitle: "Manage your accounts")
                    }
                    .buttonStyle(.press)
                    .cardListRow()

                    NavigationLink {
                        CategoriesView(repository: repository)
                    } label: {
                        CardRow(symbol: "tag", title: "Categories", subtitle: "Manage icons and colours")
                    }
                    .buttonStyle(.press)
                    .cardListRow()

                    NavigationLink {
                        BillsAndDebtView(repository: repository)
                    } label: {
                        CardRow(symbol: "calendar.badge.clock", title: "Bills & Debt",
                                subtitle: "Monthly checklist, PayLater and instalments")
                    }
                    .buttonStyle(.press)
                    .cardListRow()

                    NavigationLink {
                        RecurringTransactionsView(repository: repository)
                    } label: {
                        CardRow(symbol: "calendar.badge.clock", title: "Recurring", subtitle: "Salary, subscriptions and bills")
                    }
                    .buttonStyle(.press)
                    .cardListRow()

                    NavigationLink {
                        SmartAutomationView()
                    } label: {
                        CardRow(symbol: "bolt.fill", highlighted: true,
                                title: "Smart Automation",
                                subtitle: "Apple Pay and bank notifications")
                    }
                    .buttonStyle(.press)
                    .cardListRow()
                }
                .navigationLinkIndicatorVisibility(.hidden)

                group("Everyday") {
                    row("Templates", "Save time on repeat entries", "square.on.square") { TemplatesView(repository: repository) }
                    row("Statement Import", "A bank's PDF or screenshot", "doc.text.magnifyingglass") { StatementImportView(repository: repository) }
                    row("Item Prices", "What you paid for things before", "barcode") { ItemPricesView(repository: repository) }
                }
                group("Planning") {
                    row("Money Plan", "Needs, wants and savings", "chart.pie") { MoneyPlanView(repository: repository) }
                    row("Trips", "One trip's spending in one place", "airplane") { TripsView(repository: repository) }
                    row("Reminders", "Dates you don't want to miss", "bell") { RemindersView(repository: repository) }
                }
                group("People") {
                    row("Who Owes Who", "Money lent and borrowed", "person.2") { PeopleView(repository: repository) }
                    row("Bill Split", "Share a bill with friends", "divide.circle") { BillSplitView(repository: repository) }
                }
                group("Insights") {
                    row("Reports", "Any week, month or year", "chart.bar.xaxis") { ReportsView(repository: repository) }
                    row("Monthly Report", "How last month went, and your health score", "sparkles") { MonthlyReportView(repository: repository) }
                    row("Net Worth", "What you own minus what you owe", "scalemass") { NetWorthView(repository: repository) }
                }
                group("Security") {
                    row("App Lock", "Face ID when Trekk opens", "lock") { AppLockView(repository: repository) }
                }
            }
            .listStyle(.plain)
            .navigationTitle("More")
            .mainTabBackground()
        }
    }

    private func group(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        Section { rows() } header: { Text(title).cardAlignedHeader() }
            .navigationLinkIndicatorVisibility(.hidden)
    }

    private func row(_ title: String, _ subtitle: String, _ symbol: String, @ViewBuilder page: @escaping () -> some View) -> some View {
        NavigationLink(destination: page) { CardRow(symbol: symbol, title: title, subtitle: subtitle) }
            .buttonStyle(.press)
            .cardListRow()
    }
}

private struct SmartAutomationView: View {
    @State private var applePaySelected = true

    var body: some View {
        VStack(spacing: 0) {
            Picker("Automation setup", selection: $applePaySelected) {
                Text("Apple Pay").tag(true)
                Text("Bank Login").tag(false)
            }
            .pickerStyle(.segmented)
            .font(Theme.font(.subheadline, weight: .semibold))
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
