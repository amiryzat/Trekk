import SwiftData
import SwiftUI

struct ItemPricesView: View {
    let repository: Repository
    @Query private var txModels: [TransactionModel]
    @State private var search = ""

    var body: some View {
        let items = ItemPrices.list(txModels.map(\.value))
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let shown = query.isEmpty ? items : items.filter { $0.id.contains(query) }

        List {
            if items.isEmpty {
                ContentUnavailableView("No item prices yet", systemImage: "barcode",
                    description: Text("Scan a receipt in More → Scan Receipt and save the expense with its items. Each item then shows here with what you paid for it."))
                    .cardListRow()
            } else {
                SearchField(text: $search).cardListRow()
                ForEach(shown) { item in
                    NavigationLink { ItemPriceHistoryView(item: item) } label: {
                        CardRow(symbol: "barcode", title: item.name, subtitle: ItemPriceHistoryView.place(item.last),
                                amount: Money.format(item.last.unitSen), caption: item.purchases.count == 1 ? nil : "\(item.purchases.count) times")
                    }
                    .buttonStyle(.plain)
                    .navigationLinkIndicatorVisibility(.hidden)
                    .cardListRow()
                }
                if shown.isEmpty { Text("No items found.").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted).cardListRow() }
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Item Prices")
        .themedScroll()
    }
}

private struct ItemPriceHistoryView: View {
    let item: ItemPrice

    var body: some View {
        List {
            Section {
                row("Last", item.last)
                row("Lowest", item.lowest)
                row("Highest", item.highest)
            }
            .listRowBackground(Theme.card)
            Section("Every time") {
                ForEach(item.purchases) { row($0.quantity > 1 ? "Bought \($0.quantity)" : "Bought 1", $0) }
            }
            .listRowBackground(Theme.card)
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .themedScroll()
    }

    private func row(_ title: String, _ purchase: ItemPurchase) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.font(.body)).foregroundStyle(Theme.text)
                Text(Self.place(purchase)).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            Spacer()
            Text("\(Money.format(purchase.unitSen)) each").font(Theme.font(.body, weight: .semibold)).foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
    }

    static func place(_ purchase: ItemPurchase) -> String {
        [purchase.shop, purchase.date.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).day().month(.abbreviated).year())]
            .compactMap(\.self).joined(separator: " · ")
    }
}
