import SwiftData
import SwiftUI

/// A month of days with what was spent on each. Tapping a day shows its transactions.
struct TransactionCalendarView: View {
    let repository: Repository
    /// The filters of Transactions and search. Its dates don't apply: the month does.
    let filter: TransactionFilter
    @Query private var txModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var month = Ledger.startOfMonth(containing: .now)
    @State private var day: Date? = Ledger.calendar.startOfDay(for: .now)
    @State private var form: TxFormTarget?
    @State private var errorMessage: String?

    private static let zone = Date.FormatStyle(timeZone: Ledger.timeZone)

    var body: some View {
        let accounts = accountModels.map(\.value).inOrder
        let categories = categoryModels.map(\.value).sorted { $0.name < $1.name }
        let days = days
        let criteria = filter.removing(.dates).removing(.sort)
        var inMonth = criteria
        let _ = (inMonth.from, inMonth.to) = (days[0], days[days.count - 1])
        let shown = inMonth.apply(to: txModels.map(\.value), accounts: accounts, categories: categories)
        let daily = Ledger.dailySpending(for: shown, inMonthOf: month)
        let spent = Dictionary(uniqueKeysWithValues: daily.map { ($0.day, $0.amountSen) })
        let summary = criteria.summary(accounts: accounts, categories: categories)

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !summary.isEmpty {
                    Label("Only \(summary)", systemImage: "line.3.horizontal.decrease")
                        .font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                }
                VStack(spacing: 10) {
                    HStack {
                        step(-1, "chevron.left", "Previous month")
                        VStack(spacing: 2) {
                            Text(month.formatted(Self.zone.month(.wide).year()))
                                .font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                            Text("Spent \(Money.format(daily.reduce(0) { $0 + $1.amountSen }))")
                                .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        }
                        .frame(maxWidth: .infinity)
                        step(1, "chevron.right", "Next month")
                    }
                    grid(days, spent: spent)
                }
                .padding(12)
                .card(radius: 22)

                if let day {
                    Text(day.formatted(Self.zone.weekday(.wide).day().month(.wide)))
                        .font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                        .padding(.top, 6)
                    if let group = Ledger.groupedByDay(shown).first(where: { $0.day == day }) {
                        TransactionDayCard(transactions: group.transactions, accounts: accounts, categories: categories,
                                           repository: repository, form: $form, errorMessage: $errorMessage)
                    } else {
                        Text("Nothing on this day.").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .themedScroll()
        .navigationTitle("Calendar")
        .toolbarVisibility(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(TransactionForms(repository: repository, accounts: accounts, categories: categories, form: $form, errorMessage: $errorMessage))
    }

    /// Every day of the month.
    private var days: [Date] {
        let count = Ledger.calendar.range(of: .day, in: .month, for: month)?.count ?? 1
        return (0..<count).compactMap { Ledger.calendar.date(byAdding: .day, value: $0, to: month) }
    }

    private func step(_ months: Int, _ symbol: String, _ label: String) -> some View {
        Button {
            month = Ledger.calendar.date(byAdding: .month, value: months, to: month) ?? month
            let today = Ledger.calendar.startOfDay(for: .now)
            day = Ledger.startOfMonth(containing: today) == month ? today : nil
        } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Theme.amber).frame(width: 44, height: 44)
        }
        .buttonStyle(.press)
        .accessibilityLabel(label)
    }

    private func grid(_ days: [Date], spent: [Date: Int]) -> some View {
        // Blank cells before the first, for weeks that start on Monday.
        let blanks = (Ledger.calendar.component(.weekday, from: month) + 5) % 7
        let today = Ledger.calendar.startOfDay(for: .now)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
            ForEach(Array("MTWTFSS".enumerated()), id: \.offset) { _, letter in
                Text(String(letter)).font(Theme.font(.caption2, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            ForEach(0..<blanks, id: \.self) { _ in Color.clear.frame(height: 1).accessibilityHidden(true) }
            ForEach(days, id: \.self) { date in
                let sen = spent[date] ?? 0, isSelected = date == day
                Button { day = date } label: {
                    VStack(spacing: 2) {
                        Text("\(Ledger.calendar.component(.day, from: date))")
                            .font(Theme.font(.subheadline, weight: date == today ? .bold : .regular))
                            .foregroundStyle(isSelected ? Theme.onAction : date == today ? Theme.amber : Theme.text)
                        Text(sen == 0 ? " " : Money.plain(sen))
                            .font(Theme.font(.caption2))
                            .foregroundStyle(isSelected ? Theme.onAction : sen < 0 ? Theme.income : Theme.muted)
                            .minimumScaleFactor(0.6)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(isSelected ? Theme.actionFill : .clear, in: .rect(cornerRadius: 10))
                    .contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityLabel("\(date.formatted(Self.zone.day().month(.wide))), \(sen == 0 ? "nothing spent" : "spent \(Money.format(sen))")")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}
