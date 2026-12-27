import Foundation
import CryptoKit

struct CSVImportError: LocalizedError {
    let row: Int
    let reason: String
    var errorDescription: String? { "CSV row \(row): \(reason)" }
}

struct WalletCSVRow: Sendable {
    var fields: [String: String]
    var type: TransactionType
    var amountSen: Int
    var date: Date
    var paymentMethod: PaymentMethod?
    var account: String { fields["account"] ?? "" }
    var category: String { fields["category"] ?? "" }
    var destination: String { fields["destination_account"] ?? "" }
    var subcategory: String { (fields["subcategory"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The category and subcategory of the row, or nil when it names none that exist. Another app's category can be a subcategory
    /// here, such as Fuel; when more than one has that name it isn't guessed.
    func pick(in categories: [Category]) -> CategoryPick? {
        guard type != .transfer, !category.isEmpty else { return nil }
        let key = CategoryRules.categoryKey(category)
        if let main = categories.filter({ CategoryRules.categoryKey($0.name) == key }).min(by: { CategoryRules.prefers($0, over: $1) }) {
            var pick = CategoryPick(main: main.id)
            pick.detail = subcategory.isEmpty ? nil : subcategory
            return CategoryPick(main, main.subcategory(of: pick))
        }
        guard subcategory.isEmpty else { return nil }
        let name = CategoryRules.normalizedName(category)
        let found = categories.filter { CategoryRules.isIncome($0) == (type == .income) }.flatMap { category in
            category.choices.filter { CategoryRules.normalizedName($0.name) == name }.map { CategoryPick(category, $0) }
        }
        return found.count == 1 ? found[0] : nil
    }
    var key: String {
        WalletCSV.key(account: account, date: date, amount: amountSen, type: type,
                      note: fields["note"], payee: fields["payee"])
    }
}

enum WalletCSV {
    static let columns = ["account", "category", "currency", "amount", "ref_currency_amount", "type",
                          "payment_type", "payment_type_local", "note", "date", "transfer", "payee",
                          "labels", "envelope_id", "custom_category", "trekk_type", "destination_account", "subcategory"]

    static func formatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Ledger.calendar
        f.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.isLenient = false
        return f
    }

    static func key(account: String, date: Date, amount: Int, type: TransactionType,
                    note: String?, payee: String?) -> String {
        let values = [account.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil),
                      formatter().string(from: date), String(amount), type.rawValue,
                      (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                      (payee ?? "").trimmingCharacters(in: .whitespacesAndNewlines)]
        let data = (try? JSONEncoder().encode(values)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func parse(_ text: String) throws -> [WalletCSVRow] {
        let table = try cells(text)
        guard let header = table.first else { throw CSVImportError(row: 1, reason: "The file is empty.") }
        let names = header.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        guard Set(names).count == names.count,
              ["account", "currency", "amount", "type", "date"].allSatisfy(names.contains) else {
            throw CSVImportError(row: 1, reason: "Expected unique Wallet CSV column names and a semicolon delimiter.")
        }
        let f = formatter()
        return try table.dropFirst().enumerated().map { offset, values in
            let number = offset + 2
            func fail(_ reason: String) -> CSVImportError { CSVImportError(row: number, reason: reason) }
            guard values.count == names.count else { throw fail("Column count does not match the header.") }
            let fields = Dictionary(uniqueKeysWithValues: zip(names, values))
            func value(_ name: String) -> String { (fields[name] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            guard value("currency").uppercased() == "MYR" else { throw fail("Only MYR can be imported; no currency conversion is performed.") }
            guard case .success = NameRules.validate(value("account"), existing: []) else { throw fail("Account name is missing or too long.") }
            if !value("category").isEmpty,
               case .failure = NameRules.validate(value("category"), existing: []) { throw fail("Category name is too long.") }
            guard let date = f.date(from: value("date")), f.string(from: date) == value("date") else {
                throw fail("Expected a valid YYYY-MM-DD HH:mm:ss date in Kuala Lumpur time.")
            }
            let signed = value("amount")
            let magnitude = signed.hasPrefix("-") || signed.hasPrefix("+") ? String(signed.dropFirst()) : signed
            guard case .success(let amount) = Money.parse(magnitude) else { throw fail("Invalid amount; use a nonzero amount with at most two decimals.") }
            let type: TransactionType
            switch value("type").lowercased() {
            case "expenses": type = .expense
            case "income": type = .income
            case "transfer": type = .transfer
            default: throw fail("Unsupported transaction type.")
            }
            let finalType: TransactionType
            if !value("trekk_type").isEmpty {
                guard let t = TransactionType(rawValue: value("trekk_type")) else { throw fail("Unsupported Trekk type.") }
                let expected: TransactionType = t == .transfer ? .transfer : ([.expense, .balanceDecrease].contains(t) ? .expense : .income)
                guard type == expected else { throw fail("Wallet and Trekk transaction types disagree.") }
                finalType = t
            } else { finalType = type }
            let outgoing = [.expense, .balanceDecrease, .transfer].contains(finalType)
            guard signed.hasPrefix("-") == outgoing else { throw fail("Amount sign and transaction type disagree.") }
            let flag = value("transfer").lowercased()
            guard ["", "false", "true", "0", "1"].contains(flag) else { throw fail("Invalid transfer flag.") }
            guard !["true", "1"].contains(flag) || finalType == .transfer else {
                throw fail("Wallet transfer legs require a destination account; resolve them before importing.")
            }
            if finalType == .transfer {
                guard case .success = NameRules.validate(value("destination_account"), existing: [value("account")]) else {
                    throw fail("A transfer needs a different destination account.")
                }
            }
            guard ["", "true", "false", "0", "1"].contains(value("custom_category").lowercased()) else { throw fail("Invalid custom category flag.") }
            let method: PaymentMethod?
            let payment = value("payment_type").isEmpty ? value("payment_type_local") : value("payment_type")
            switch payment.uppercased() {
            case "DEBIT_CARD", "DEBIT CARD": method = .debitCard
            case "CREDIT_CARD": method = .card
            case "MOBILE_PAYMENT", "MOBILE PAYMENT": method = .mobilePayment
            case "TRANSFER", "BANK TRANSFER": method = .bankTransfer
            case "WEB_PAYMENT", "WEB PAYMENT": method = .webPayment
            case "VOUCHER": method = .voucher
            case "QR": method = .qr
            default: method = nil // Original payment fields remain in metadata, including unknown methods.
            }
            return WalletCSVRow(fields: fields, type: finalType, amountSen: amount, date: date, paymentMethod: method)
        }
    }

    static func export(_ transactions: [Transaction], accounts: [Account], categories: [Category]) throws -> String {
        let accounts = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.name) })
        let categories = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        var lines = [columns.map(escape).joined(separator: ";")]
        for t in transactions.filter({ $0.status == .confirmed }).sorted(by: { ($0.occurredAt ?? .distantPast) < ($1.occurredAt ?? .distantPast) }) {
            guard let type = t.type, let amount = t.amountSen, let date = t.occurredAt,
                  let id = t.accountID, let account = accounts[id] else {
                throw CSVImportError(row: 0, reason: "A confirmed transaction is incomplete; export was cancelled.")
            }
            var fields = t.csvMetadata.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
            let originalCategory = fields["category"]
            fields["account"] = account
            let category = t.categoryID.flatMap { categories[$0] }
            fields["category"] = category?.name ?? ""
            fields["subcategory"] = category?.subcategory(of: t.extra)?.name ?? ""
            if originalCategory != fields["category"] { fields["custom_category"] = "true" }
            fields["currency"] = "MYR"
            fields["amount"] = Money.plain([.expense, .balanceDecrease, .transfer].contains(type) ? -amount : amount)
            fields["ref_currency_amount"] = fields["amount"]
            fields["type"] = type == .transfer ? "Transfer" : ([.expense, .balanceDecrease].contains(type) ? "Expenses" : "Income")
            fields["trekk_type"] = type.rawValue
            fields["date"] = formatter().string(from: date)
            fields["note"] = t.note ?? ""
            fields["payee"] = t.merchant ?? ""
            fields["transfer"] = type == .transfer ? "true" : "false"
            fields["destination_account"] = t.destinationAccountID.flatMap { accounts[$0] } ?? ""
            if let method = t.paymentMethod {
                let codes: [PaymentMethod: String] = [.card: "CREDIT_CARD", .debitCard: "DEBIT_CARD", .qr: "QR", .bankTransfer: "TRANSFER", .mobilePayment: "MOBILE_PAYMENT", .webPayment: "WEB_PAYMENT", .voucher: "VOUCHER"]
                if fields["payment_type"] != codes[method] || fields["payment_type_local", default: ""].isEmpty {
                    fields["payment_type_local"] = method.displayName
                }
                fields["payment_type"] = codes[method]
            }
            lines.append(columns.map { escape(fields[$0] ?? "") }.joined(separator: ";"))
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    static func escape(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Strict quoted-field parser; line breaks inside quotes belong to the field.
    private static func cells(_ input: String) throws -> [[String]] {
        var text = input
        if text.first == "\u{FEFF}" { text.removeFirst() }
        let chars = Array(text)
        var rows: [[String]] = [], row: [String] = [], field = ""
        var quoted = false, closed = false, i = 0
        func finishField() { row.append(field); field = ""; closed = false }
        func finishRow() {
            finishField()
            if row != [""] { rows.append(row) }
            row = []
        }
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 }
                    else { quoted = false; closed = true }
                } else { field.append(c) }
            } else if c == ";" { finishField() }
            else if c == "\n" || c == "\r" || c == "\r\n" {
                finishRow()
                if c == "\r", i + 1 < chars.count, chars[i + 1] == "\n" { i += 1 }
            } else if c == "\"", field.isEmpty, !closed { quoted = true }
            else {
                guard !closed, c != "\"" else { throw CSVImportError(row: rows.count + 1, reason: "Malformed quoted field.") }
                field.append(c)
            }
            i += 1
        }
        guard !quoted else { throw CSVImportError(row: rows.count + 1, reason: "Unclosed quoted field.") }
        if !field.isEmpty || !row.isEmpty || closed { finishRow() }
        return rows
    }
}
