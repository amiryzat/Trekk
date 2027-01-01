import SwiftUI

/// The fields a form can ask for.
enum FormSpot: Hashable {
    /// No field in particular: said in an alert.
    case form
    case amount, name, account, destination, items, date, person, target, saved, step, limit, available
    case buffer, essential, principal, fee, discount, down, schedule, people, shares, summary, email, code, password
}

/// Why Save did nothing, and where the form goes to say so.
struct FormIssue: Equatable {
    let at: FormSpot
    let text: String
    /// So that the next tap on Save goes there again.
    private let tap = UUID()

    init(_ at: FormSpot, _ text: String) {
        (self.at, self.text) = (at, text)
    }

    /// An error of a save, on its field when the form has one of `spots`.
    init(_ error: Error, _ spots: FormSpot...) {
        let spot = FormSpot(error)
        self.init(spots.contains(spot) ? spot : .form, userMessage(for: error))
    }
}

private extension FormSpot {
    init(_ error: Error) {
        switch error as? RepositoryError {
        case .invalidName: self = .name
        case .balanceOutOfRange, .noBalanceChange: self = .amount
        case .invalid(let problems):
            switch problems.first {
            case .missingAmount, .amountNotPositive, .amountTooLarge: self = .amount
            case .missingAccount: self = .account
            case .missingDestination, .sameAccount: self = .destination
            case .missingDate: self = .date
            default: self = .form
            }
        case .invalidPayLater(let problem):
            switch problem {
            case .needsPayingAccount, .downPaymentAccount: self = .account
            case .priceNotPositive, .amountTooLarge, .noChange, .reductionTooLarge: self = .amount
            case .invalidSchedule, .invalidTenure, .paidBeforeTooMany: self = .schedule
            case .deductionsExceedPrice: self = .discount
            default: self = .form
            }
        default: self = .form
        }
    }
}

extension View {
    /// A field Save may ask for: what is wrong stands right under it until `value` changes. `Form(issue:)` scrolls to it.
    /// `centered` is for the big amount in the middle of a form.
    @ViewBuilder func formField<Value: Equatable>(_ spot: FormSpot, _ issue: Binding<FormIssue?>, _ value: Value, centered: Bool = false) -> some View {
        onChange(of: value) { if issue.wrappedValue?.at == spot { issue.wrappedValue = nil } }
            .id(spot)
        if let found = issue.wrappedValue, found.at == spot {
            Text(found.text).font(Theme.font(.caption)).foregroundStyle(Theme.error)
                .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        }
    }
}
