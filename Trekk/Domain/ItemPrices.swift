import Foundation

/// One time something was bought.
struct ItemPurchase: Equatable, Sendable, Identifiable {
    var id: String
    /// For one piece, rounded to the nearest sen.
    var unitSen: Int
    var quantity: Int
    var date: Date
    var shop: String?
}

/// Everything recorded about one thing the user buys, newest first. Never empty.
struct ItemPrice: Equatable, Sendable, Identifiable {
    var id: String
    /// As written the last time.
    var name: String
    var purchases: [ItemPurchase]
    var last: ItemPurchase { purchases[0] }
    /// The latest one, when several had the same price.
    var lowest: ItemPurchase { purchases.reduce(purchases[0]) { $1.unitSen < $0.unitSen ? $1 : $0 } }
    var highest: ItemPurchase { purchases.reduce(purchases[0]) { $1.unitSen > $0.unitSen ? $1 : $0 } }
}

/// Ported to ItemPrices.kt; change both.
enum ItemPrices {
    /// By name. Discounts and refunds aren't prices.
    static func list(_ transactions: [Transaction]) -> [ItemPrice] {
        var items: [String: ItemPrice] = [:]
        let bought = transactions.filter { $0.status == .confirmed && $0.type == .expense && $0.extra.items != nil && $0.occurredAt != nil }
            .sorted { ($0.occurredAt!, $0.createdAt) > ($1.occurredAt!, $1.createdAt) }
        for t in bought {
            for (index, line) in (t.extra.items ?? []).enumerated() where line.amountSen > 0 {
                let name = line.name.trimmingCharacters(in: .whitespacesAndNewlines), key = name.lowercased()
                guard !name.isEmpty else { continue }
                let quantity = max(line.quantity ?? 1, 1)
                let purchase = ItemPurchase(id: "\(t.id)|\(index)", unitSen: (line.amountSen + quantity / 2) / quantity, quantity: quantity,
                                            date: t.occurredAt!, shop: t.merchant)
                items[key, default: ItemPrice(id: key, name: name, purchases: [])].purchases.append(purchase)
            }
        }
        return items.values.sorted { $0.id < $1.id }
    }
}
