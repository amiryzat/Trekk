import Foundation

/// User-facing text for errors. Never includes record contents.
func userMessage(for error: Error) -> String {
    if let problem = error as? PeopleProblem { return problem.message }
    guard let e = error as? RepositoryError else { return "Something went wrong saving your data. Please try again." }
    switch e {
    case .notFound: return "That item no longer exists."
    case .invalidName(.empty): return "Enter a name."
    case .invalidName(.tooLong): return "Names can be at most \(NameRules.maxLength) characters."
    case .invalidName(.duplicate): return "That name is already used."
    case .invalid(let problems): return problems.map(message).joined(separator: "\n")
    case .inUse(let n): return "Still used by \(n) transaction\(n == 1 ? "" : "s")."
    case .missingReference: return "A selected account or category no longer exists."
    case .invalidReassignment: return "Choose a different item to move the transactions to."
    case .categoryBudgetNeedsDestination: return "Choose a category to move the budget to."
    case .categoryBudgetConflict: return "Both categories have a budget. Choose another category or resolve the two budgets in Goals."
    case .wouldCreateSelfTransfer: return "That would make a transfer go from an account to itself. Edit or delete those transfers first."
    case .hasLinkedRefunds: return "A refund is linked to this transaction. Delete the refund first."
    case .invalidLink: return "Only refunds can link to another transaction."
    case .balanceOutOfRange: return "Balance change is too large."
    case .noBalanceChange: return "Enter a balance different from the current balance."
    case .adjustmentOnlyViaAccount: return "Change the balance from the account screen."
    case .linkedToPayLater: return "This belongs to a PayLater purchase. Change or delete it in Bills & Debt."
    case .duplicatePayment: return "That payment was just recorded. Check the payment history before adding it again."
    case .invalidPayLater(let problem): return problem.message
    }
}

func message(for problem: TransactionValidationError) -> String {
    switch problem {
    case .missingType: "Choose a type."
    case .missingAmount: "Enter an amount."
    case .amountNotPositive: "Amount must be above RM0.00."
    case .amountTooLarge: "Amount is too large."
    case .missingDate: "Choose a date."
    case .missingAccount: "Choose an account."
    case .missingDestination: "Choose the account the money goes to."
    case .sameAccount: "A transfer needs two different accounts."
    case .destinationNotAllowed: "Only transfers have a second account."
    case .categoryNotAllowedOnTransfer: "Transfers don't have a category."
    }
}

func message(for error: MoneyParseError) -> String {
    switch error {
    case .empty: "Enter an amount."
    case .invalid: "Use digits with an optional decimal point, like 12.50."
    case .tooManyDecimals: "Use at most 2 decimal places."
    case .notPositive: "Amount must be above RM0.00."
    case .tooLarge: "Amount is too large."
    }
}
