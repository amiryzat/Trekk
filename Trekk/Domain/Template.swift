import Foundation

/// An entry kept for reuse. It only fills in the form; nothing is recorded until the user saves that.
struct Template: SyncedItem, Subcategorised {
    static let kind = "template"
    var id = UUID()
    var name: String
    var type: TransactionType
    var amountSen: Int?
    var accountID: UUID?
    var destinationAccountID: UUID?
    var categoryID: UUID?
    var detail: String?
    var subcategoryID: UUID?
    var merchant: String?
    var note: String?
    var paymentMethod: PaymentMethod?
}
