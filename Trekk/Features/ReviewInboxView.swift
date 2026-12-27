import SwiftData
import SwiftUI

struct ReviewInboxView: View {
    let repository: Repository
    @Query(filter: #Predicate<TransactionModel> { $0.statusRaw == "needsReview" },
           sort: \TransactionModel.createdAt, order: .reverse)
    private var reviewModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @Query(FilteredAlertsView.recent) private var putAway: [TransactionModel]
    @State private var selected: Transaction?
    @State private var resolving: Transaction?
    @State private var errorMessage: String?
    @State private var showExportDone = false
    @State private var showsFiltered = false

    private var accounts: [Account] { accountModels.map(\.value).inOrder }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    var body: some View {
        List {
            ForEach(reviewModels, id: \.id) { model in
                let tx = model.value
                Button {
                    selected = tx
                    LoggedSeen.of(repository).mark([tx.id], repository)  // saved by the user, so it isn't news afterwards
                } label: {
                    reviewRow(tx)
                }
                .buttonStyle(.press)
                .cardListRow()
            }

            if putAway.contains(where: FilteredAlertsView.isFiltered) {
                Button { showsFiltered = true } label: {
                    CardRow(symbol: "bell.slash", title: "Filtered alerts", subtitle: "Promotions Trekk put away in the last 30 days")
                }
                .buttonStyle(.press)
                .cardListRow()
            }
        }
        .listStyle(.plain)
        .themedForm()
        .emptyPage(reviewModels.isEmpty, "No items to review", systemImage: "checkmark.circle")
        .navigationTitle("Review Inbox")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { exportForAI() } label: {
                        Label("Export for Claude", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .tint(Theme.amber)
            }
        }
        .navigationDestination(isPresented: $showsFiltered) { FilteredAlertsView(repository: repository, models: putAway, accounts: accounts) }
        .sheet(item: $selected) { tx in
            ReviewDetailView(transaction: tx, accounts: accounts, onResolve: { resolving = tx; selected = nil }, onDiscard: {
                discard(tx)
                selected = nil
            })
        }
        .sheet(item: $resolving) { tx in
            TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: tx)
        }
        .alert("Couldn't update", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("Exported", isPresented: $showExportDone) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Review log saved to Documents/trekk-review-log.jsonl")
        }
    }

    private func reviewRow(_ tx: Transaction) -> some View {
        let account = accounts.first { $0.id == tx.accountID }
        return CardRow(
            symbol: "exclamationmark.triangle",
            highlighted: true,
            title: tx.reviewReason ?? "Needs review",
            subtitle: [account?.name, tx.createdAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: Ledger.timeZone))].compactMap { $0 }.joined(separator: " · "))
    }

    private func discard(_ tx: Transaction) {
        do { try repository.discardReviewItem(id: tx.id) } catch { errorMessage = userMessage(for: error) }
    }

    // ponytail: JSONL export to Documents. Claude Code reads it for parser development.
    private func exportForAI() {
        let all: [Transaction]
        do {
            all = try repository.transactions().filter {
                $0.rawNotificationText != nil && ($0.status == .needsReview || $0.status == .confirmed || $0.status == .discarded)
            }
        } catch {
            errorMessage = userMessage(for: error)
            return
        }

        var lines: [String] = []
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys

        for tx in all {
            let entry: [String: String?] = [
                "raw_text": tx.rawNotificationText,
                "status": tx.status.rawValue,
                "account_id": tx.accountID?.uuidString,
                "type": tx.type?.rawValue,
                "amount_sen": tx.amountSen.map(String.init),
                "merchant": tx.detectedName,
                "payment_method": tx.paymentMethod?.rawValue,
                "review_reason": tx.reviewReason,
                "created_at": ISO8601DateFormatter().string(from: tx.createdAt)
            ]
            let clean = entry.compactMapValues { $0 }
            if let data = try? JSONSerialization.data(withJSONObject: clean, options: [.sortedKeys]),
               let line = String(data: data, encoding: .utf8) {
                lines.append(line)
            }
        }

        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let file = docs.appendingPathComponent("trekk-review-log.jsonl")
        try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        showExportDone = true
    }
}

/// What Trekk put away by itself, so a mistake can be seen and undone.
private struct FilteredAlertsView: View {
    let repository: Repository
    /// From the inbox. With a `@Query` of its own this page and the inbox drew each other without end, and Trekk froze.
    let models: [TransactionModel]
    let accounts: [Account]
    @State private var selected: Transaction?
    @State private var errorMessage: String?

    static var recent: FetchDescriptor<TransactionModel> {
        let start = Date.now - 30 * 86_400
        return FetchDescriptor(predicate: #Predicate { $0.statusRaw == "discarded" && $0.createdAt > start }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
    }
    static func isFiltered(_ model: TransactionModel) -> Bool { model.reviewReason?.hasPrefix(AlertNoise.prefix) == true }

    var body: some View {
        List {
            Text("Trekk put these away because they aren't payments. Open one to bring it back if that is wrong.")
                .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                .cardListRow()
            ForEach(models.filter(Self.isFiltered), id: \.id) { model in
                let why = (model.reviewReason ?? "").dropFirst(AlertNoise.prefix.count)
                Button { selected = model.value } label: {
                    CardRow(symbol: "bell.slash", title: (model.rawNotificationText ?? "").replacingOccurrences(of: "\n", with: " "),
                            subtitle: why.prefix(1).uppercased() + why.dropFirst() + " · "
                                + model.createdAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: Ledger.timeZone)))
                }
                .buttonStyle(.press)
                .cardListRow()
            }
        }
        .listStyle(.plain)
        .themedForm()
        .navigationTitle("Filtered Alerts")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected) { tx in
            ReviewDetailView(transaction: tx, accounts: accounts, onKeep: {
                do { try repository.keepAlert(id: tx.id) } catch { errorMessage = userMessage(for: error) }
                selected = nil
            })
        }
        .alert("Couldn't update", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }
}

private struct ReviewDetailView: View {
    let transaction: Transaction
    let accounts: [Account]
    var onResolve: () -> Void = {}
    var onDiscard: () -> Void = {}
    /// Set for an alert that was put away by itself.
    var onKeep: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    let account = accounts.first { $0.id == transaction.accountID }

                    // Header
                    HStack {
                        IconBadge(symbol: "exclamationmark.triangle", highlighted: true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(transaction.reviewReason ?? "Needs review")
                                .font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                            Text([account?.name, transaction.createdAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: Ledger.timeZone))].compactMap { $0 }.joined(separator: " · "))
                                .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(.horizontal, 20)

                    // Raw notification text
                    if let raw = transaction.rawNotificationText {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Raw Notification")
                                .font(Theme.font(.caption, weight: .semibold))
                                .foregroundStyle(Theme.muted)
                            Text(raw)
                                .font(Theme.font(.body))
                                .foregroundStyle(Theme.text)
                                .textSelection(.enabled)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.raised, in: .rect(cornerRadius: 12))
                        }
                        .padding(.horizontal, 20)
                    } else {
                        Text("No raw text stored for this item.")
                            .font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                            .padding(.horizontal, 20)
                    }

                    // Actions
                    VStack(spacing: 12) {
                        Button {
                            if let onKeep { onKeep() } else { onResolve() }
                        } label: {
                            Label(onKeep == nil ? "Convert to Transaction" : "Bring Back to Review", systemImage: onKeep == nil ? "checkmark.circle" : "arrow.uturn.backward")
                                .font(Theme.font(.headline, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Theme.actionFill, in: .rect(cornerRadius: 14))
                                .foregroundStyle(Theme.onAction)
                        }
                        if onKeep == nil {
                            Button {
                                onDiscard()
                            } label: {
                                Label("Dismiss as Noise", systemImage: "xmark.circle")
                                    .font(Theme.font(.headline, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding()
                                    .background(Theme.card, in: .rect(cornerRadius: 14))
                                    .foregroundStyle(Theme.text)
                            }
                            Text("Trekk learns from this: alerts like one you dismiss stay out of Review.")
                                .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.top, 20)
            }
            .background(Theme.background)
            .navigationTitle("Review Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
    }
}
