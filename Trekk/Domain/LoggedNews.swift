import Foundation

/// Payments logged by themselves since the user last looked, for the bar above the tabs. Ported to LoggedNews.kt; change both.
enum LoggedNews {
    /// What the user has been told about: nothing from before `since`, and none of `ids`. Kept on this phone only.
    struct Seen: Equatable {
        var since: Date
        var ids: Set<UUID> = []
    }

    private static let memory: TimeInterval = 7 * 86_400

    /// By id and not only by time, because another phone's payment can arrive long after it was logged.
    static func list(_ transactions: [Transaction], _ seen: Seen) -> [Transaction] {
        transactions.filter {
            $0.status == .confirmed && ($0.source == .notification || $0.source == .wallet) && $0.createdAt > seen.since && !seen.ids.contains($0.id)
        }
    }

    /// `ids` are known now. After a week they are forgotten, together with everything as old as they are.
    static func mark(_ ids: [UUID], in transactions: [Transaction], _ seen: Seen, now: Date) -> Seen {
        let since = max(seen.since, now - memory)
        let known = seen.ids.union(ids)
        return Seen(since: since, ids: Set(transactions.filter { known.contains($0.id) && $0.createdAt > since }.map(\.id)))
    }

    static func title(_ count: Int) -> String {
        count == 1 ? "Logged 1 new transaction" : "Logged \(count) new transactions"
    }
}
