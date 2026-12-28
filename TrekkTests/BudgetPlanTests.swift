import Foundation
import Testing
@testable import Trekk

/// Budget periods, budget alerts and savings goals that save by themselves. All data is synthetic.
@MainActor @Suite("Budget plan") struct BudgetPlanTests {
    static func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        Ledger.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func budget(_ sen: Int, _ period: RepeatCycle, days: [Int]? = nil) -> Budget {
        Budget(id: UUID(), limitSen: sen, createdAt: .distantPast, updatedAt: .distantPast, extra: BudgetExtra(period: period, days: days))
    }

    func spent(_ sen: Int, on date: Date, _ type: TransactionType = .expense) -> Trekk.Transaction {
        Trekk.Transaction(id: UUID(), type: type, amountSen: sen, occurredAt: date, accountID: UUID(), source: .manual, status: .confirmed,
                          createdAt: date, updatedAt: date)
    }

    @Test func periods() {
        // 23 December 2026 is a Wednesday. The same dates are in Android's BudgetPlanTest.
        let date = Self.day(2026, 12, 23, hour: 15)
        func window(_ period: RepeatCycle) -> [Date] { let w = BudgetPlan.window(period, containing: date); return [w.start, w.end] }
        #expect(window(.weekly) == [Self.day(2026, 12, 21), Self.day(2026, 12, 28)])
        #expect(window(.fortnightly) == [Self.day(2026, 12, 14), Self.day(2026, 12, 28)])
        #expect(window(.monthly) == [Self.day(2026, 12, 1), Self.day(2027, 1, 1)])
        #expect(window(.yearly) == [Self.day(2026, 1, 1), Self.day(2027, 1, 1)])
        #expect(BudgetPlan.window(.fortnightly, containing: Self.day(2026, 12, 28)).start == Self.day(2026, 12, 28))
        #expect(BudgetExtra(period: .monthly).stored == nil)  // an ordinary budget is stored as before
        #expect(BudgetExtra(cycle: "somethingNew").period == .monthly)
    }

    @Test func countsOnlyItsOwnPeriod() {
        let now = Self.day(2026, 12, 23, hour: 15)
        let rows = [spent(4_000, on: Self.day(2026, 12, 21)), spent(500, on: Self.day(2026, 12, 22), .refund),
                    spent(9_000, on: Self.day(2026, 12, 20, hour: 23)), spent(9_000, on: Self.day(2026, 12, 28))]
        let week = BudgetPlan.status(of: budget(10_000, .weekly), on: now, transactions: rows)
        #expect(week.spentSen == 3_500 && week.remainingSen == 6_500 && week.daysLeft == 5 && week.perDaySen == 1_300)
        #expect(week.note == "This week · RM13.00 a day for 5 days")
        #expect(week.line == "RM65.00 left" && week.longLine == "RM65.00 left this week" && week.health == .fine)
        var month = week; month.period = .monthly
        #expect(month.longLine == "RM65.00 left of RM100")
        month.limitSen = 10_050; #expect(month.longLine == "RM65.50 left of RM100.50")
        month.spentSen = month.limitSen + 250; #expect(month.line == "RM2.50 over" && month.longLine == "RM2.50 over RM100.50" && month.health == .over)
        month.spentSen = month.limitSen; #expect(month.health == .near && month.line == "RM0.00 left")
        month.isRestDay = true; #expect(month.longLine == "No limit today" && month.health == .fine)
        #expect(BudgetPlan.status(of: budget(10_000, .monthly), on: now, transactions: rows).spentSen == 21_500)
    }

    @Test func rowsOfCards() {
        #expect((0...7).map { BudgetPlan.rows($0) } == [[], [1], [2], [3], [2, 2], [2, 2, 1], [2, 2, 2], [2, 2, 2, 1]])
        #expect(BudgetPlan.rows(3, atMost: 2) == [2, 1] && BudgetPlan.rows(2, atMost: 1) == [1, 1])
    }

    @Test func budgetOrderSyncsSeparatelyFromBudgetEdits() async throws {
        let server = FakeServer(), clock = Clock()
        let first = try Phone(server, clock: clock), second = try Phone(server, clock: clock)
        try await first.logIn()
        try await second.logIn()
        let categories = try first.repo.categories()
        let food = try #require(categories.first { $0.name == "Food" })
        let travel = try #require(categories.first { $0.name == "Transport" })
        let overall = try first.repo.setBudget(categoryID: nil, limitSen: 10_000)
        let a = try first.repo.setBudget(categoryID: food.id, limitSen: 1_000)
        let b = try first.repo.setBudget(categoryID: travel.id, limitSen: 2_000)
        await first.engine.sync()
        await second.engine.sync()
        try first.repo.moveBudget(b.id, to: overall.id)
        try second.repo.setBudget(categoryID: food.id, limitSen: 3_000)
        await first.engine.sync()
        await second.engine.sync()
        await first.engine.sync()
        let order = try #require(second.repo.items(BudgetOrder.self).first)
        #expect(order.id.uuidString == "2F5E8FE3-9D49-8BFC-B55B-CC5D467774AC")
        #expect(order.ids == [b.id, overall.id, a.id])
        #expect(try first.repo.budgets().first { $0.id == a.id }?.limitSen == 3_000)
        #expect(server.live(.items).count == 1)
        try second.repo.deleteBudget(id: b.id)
        let new = try second.repo.setBudget(categoryID: travel.id, limitSen: 5_000)
        #expect(try order.ordered(second.repo.budgets(), categories: categories).map(\.id) == [overall.id, a.id, new.id])
    }

    @Test func dailyLimitSkipsOtherDays() {
        let wednesday = Self.day(2026, 12, 23, hour: 15), saturday = Self.day(2026, 12, 26, hour: 15)
        let rows = [spent(1_200, on: wednesday), spent(9_900, on: saturday)]
        let workdays = budget(3_000, .daily, days: [1, 2, 3, 4, 5])
        #expect(BudgetPlan.status(of: workdays, on: wednesday, transactions: rows).remainingSen == 1_800)
        let rest = BudgetPlan.status(of: workdays, on: saturday, transactions: rows)
        #expect(rest.isRestDay && rest.spentSen == 0)
        #expect(BudgetPlan.status(of: budget(3_000, .daily), on: saturday, transactions: rows).spentSen == 9_900)
    }

    @Test func alertsOnceForEachLevel() throws {
        let clock = Clock(), container = try Store.container(inMemory: true)
        defer { withExtendedLifetime(container) {} }
        let repo = Repository(context: container.mainContext, now: { clock.tick() }, defaults: UserDefaults(suiteName: "trekk.tests.\(UUID())")!)
        let account = try repo.createAccount(name: "Synthetic Bank", provider: .ryt)
        var sent: [String] = []
        func check() -> [String] { sent = []; BudgetAlerts.check(repo) { sent.append("\($1) | \($2)") }; return sent }
        @discardableResult func pay(_ sen: Int, _ type: TransactionType = .expense, at date: Date? = nil) throws -> Trekk.Transaction {
            try repo.addTransaction(TransactionDraft(type: type, amountSen: sen, occurredAt: date ?? clock.time, accountID: account.id))
        }

        // Already at 85% at the first look: remembered, not announced.
        try pay(8_500)
        try repo.setBudget(categoryID: nil, limitSen: 10_000)
        #expect(check().isEmpty)
        // Past two levels at once: only the highest.
        try pay(1_600)
        #expect(check() == ["Budget exceeded | Overall · RM1.00 over"])
        try pay(100)
        #expect(check().isEmpty)
        // A refund doesn't bring it back.
        try pay(3_000, .refund)
        #expect(check().isEmpty)
        try pay(3_000)
        #expect(check().isEmpty)

        // A new month starts again. Last month's payments never count, and neither do rows a sync brought in late.
        clock.time += 31 * 86_400
        #expect(check().isEmpty)
        try pay(50_000, at: clock.time - 31 * 86_400)
        #expect(check().isEmpty)
        let half = try pay(9_000)
        clock.time += 3_600
        #expect(check().isEmpty)
        // A payment that was removed did not use up its level.
        try repo.deleteTransaction(id: half.id)
        #expect(check().isEmpty)
        try pay(8_000)
        #expect(check() == ["Approaching budget limit | Overall · 80% used, RM20.00 left"])

        repo.defaults.set(false, forKey: BudgetAlerts.enabledKey)
        try pay(1_600)
        #expect(check().isEmpty)
        repo.defaults.set(true, forKey: BudgetAlerts.enabledKey)
        #expect(check().isEmpty)
    }

    @Test func limitAndOverageAreSeparateThresholds() {
        #expect(BudgetPlan.level(7_999, of: 10_000) == 0)
        #expect(BudgetPlan.level(8_000, of: 10_000) == 80)
        #expect(BudgetPlan.level(9_500, of: 10_000) == 80)
        #expect(BudgetPlan.level(10_000, of: 10_000) == 100)
        #expect(BudgetPlan.level(10_001, of: 10_000) == 101)
    }

    @Test func goalDeadline() {
        let today = Self.day(2026, 12, 23)
        func months(_ y: Int, _ m: Int, _ d: Int) -> Int { GoalPlan.monthsLeft(until: Self.day(y, m, d), from: today) }
        #expect(months(2026, 12, 30) == 1 && months(2027, 1, 23) == 1 && months(2027, 1, 24) == 2 && months(2027, 12, 23) == 12 && months(2026, 1, 1) == 1)
        #expect(GoalPlan.monthlySen(targetSen: 100_000, savedSen: 0, deadline: Self.day(2027, 3, 23), from: today) == 33_334)
        #expect(GoalPlan.monthlySen(targetSen: 100, savedSen: 200, deadline: Self.day(2027, 3, 23), from: today) == 0)
    }

    @Test func automaticSavingCatchesUpAndStopsAtTheTarget() throws {
        var goal = SavingsGoal(id: UUID(), name: "Synthetic Trip", targetSen: 10_000, savedSen: 0, createdAt: .distantPast, updatedAt: .distantPast,
                               extra: GoalExtra(autoSen: 3_000, autoCycle: "monthly", autoNext: Self.day(2027, 1, 31), autoDay: 31))
        #expect(GoalPlan.saved(goal, through: Self.day(2027, 1, 30)) == nil)
        goal = try #require(GoalPlan.saved(goal, through: Self.day(2027, 2, 28, hour: 9)))
        #expect(goal.savedSen == 6_000 && goal.extra.autoNext == Self.day(2027, 3, 31))
        goal = try #require(GoalPlan.saved(goal, through: Self.day(2027, 12, 1)))
        #expect(goal.savedSen == 10_000 && goal.extra.autoNext == Self.day(2027, 12, 31))
        goal.savedSen = 12_000  // more than the target was typed in
        #expect(GoalPlan.saved(goal, through: Self.day(2028, 1, 1))?.savedSen == 12_000)
    }

    /// Both phones find the saving due; the one that comes second also has an amount added by hand on the first.
    @Test func twoPhonesSaveOnce() async throws {
        let server = FakeServer(), clock = Clock()
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        defer { withExtendedLifetime((a, b)) {} }
        try await a.logIn(); try await b.logIn()
        let due = Ledger.calendar.startOfDay(for: clock.time + 86_400)
        let goal = try a.repo.saveGoal(name: "Synthetic Trip", targetSen: 100_000, savedSen: 1_000,
                                       extra: GoalExtra(autoSen: 500, autoCycle: "weekly", autoNext: due))
        await a.engine.sync(); await b.engine.sync()
        try a.repo.addToGoal(id: goal.id, amountSen: 20)
        clock.time += 2 * 86_400
        await a.engine.sync(); await b.engine.sync(); await a.engine.sync()
        for phone in [a, b] { #expect(try phone.repo.goals().first?.savedSen == 1_520) }

        // Neither has seen the other's: the same change twice is still one.
        clock.time += 7 * 86_400
        try a.repo.saveDueGoals(); try b.repo.saveDueGoals()
        await a.engine.sync(); await b.engine.sync(); await a.engine.sync()
        for phone in [a, b] {
            #expect(try phone.repo.goals().first?.savedSen == 2_020)
            #expect(try phone.repo.goals().first?.extra.autoNext == due + 14 * 86_400)
        }
    }
}
