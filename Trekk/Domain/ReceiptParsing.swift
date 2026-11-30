import Foundation

enum ReceiptParser {
    /// Suggestions only: ambiguous totals stay empty for the user to enter.
    static func draft(from text: String, source: TransactionSource) -> TransactionDraft? {
        guard !NotificationFilter.isOTP(text) else { return nil }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var totals: [Int] = []
        for line in lines {
            let lower = line.lowercased()
            guard (lower.contains("total") || lower.contains("jumlah")),
                  !lower.contains("subtotal"), !lower.contains("sub total"), !lower.contains("tax"), !lower.contains("cukai") else { continue }
            if let match = line.firstMatch(of: /(?i)(?:RM\s*)?(\d[\d,]*\.\d{2})\s*$/),
               case .success(let sen) = Money.parse(String(match.1)) { totals.append(sen) }
        }
        let unique = Set(totals)
        let merchant = lines.prefix(5).first { line in
            line.rangeOfCharacter(from: .letters) != nil &&
            !["receipt", "resit", "invoice", "tax", "tel", "www", "http"].contains(where: { line.lowercased().contains($0) })
        }
        var date: Date?
        for line in lines {
            guard let match = line.firstMatch(of: /\b(\d{1,2}[\/\-]\d{1,2}[\/\-]\d{4}|\d{4}-\d{2}-\d{2})\b/) else { continue }
            for format in ["dd/MM/yyyy", "dd-MM-yyyy", "yyyy-MM-dd"] {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.calendar = Ledger.calendar
                formatter.timeZone = Ledger.timeZone
                formatter.isLenient = false
                formatter.dateFormat = format
                if let parsed = formatter.date(from: String(match.1)) { date = parsed; break }
            }
            if date != nil { break }
        }
        return TransactionDraft(type: .expense, amountSen: unique.count == 1 ? unique.first : nil,
                                occurredAt: date, merchant: merchant, source: source)
    }
}
