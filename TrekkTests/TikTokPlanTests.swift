import Foundation
import Testing
@testable import Trekk

/// Made-up plans in the layout of TikTok's own pages, as text recognition returns it. Android has the same cases.
@Suite("TikTok screenshots")
struct TikTokPlanTests {
    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date { Ledger.calendar.date(from: DateComponents(year: year, month: month, day: day))! }
    private let months = ["Dec", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov"]

    /// RM1,234.00 over 12 months, from Dec 1.
    private func rows(_ range: ClosedRange<Int>, _ sen: [Int: String] = [:], due: [Int: String] = [:]) -> String {
        range.map { "\($0)/12 installment RM\(sen[$0] ?? ($0 == 12 ? "102.87" : "102.83"))\nDue date \(due[$0] ?? "\(months[$0 - 1]) 1")" }.joined(separator: "\n")
    }
    private func top(_ rows: String, total: String = "1,234.00", time: String = "Oct 30, 2026, 5:06 AM", name: String = "[Promo] Sample Phone 17 ›") -> String {
        "1:05 58\nInstallment details\nTotal amount\nRM\(total)\nInstallment time \(time)\nOrder details \(name)\n\(rows)"
    }
    /// RM45.50 over 9 months, from Nov 1.
    private var nine: String {
        zip(1...9, ["Nov", "Dec", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul"]).map { "\($0)/9 installment RM\($0 == 9 ? "5.10" : "5.05")\nDue date \($1) 1" }.joined(separator: "\n")
    }
    private let order = "1:05 58\nOrder details\nTikTok PayLater\nRM45.50\nProduct name Sample Centella\nAmpoule Foam 125ml\nInstallment tenor 9\nTransaction time Oct 3, 2026, 12:38 AM\nOrder number 000000000000000000"
    private let cutName = "Sample Centella Foam Centell... >"
    private let statement = "1:05 58\nJanuary statement\nAmount due Unbilled\nRM107.88 Hide details\nDue date Feb 1, 2027\nTotal statement RM107.88\nPrincipal RM107.00\nInstallment fee RM0.88\nAll transactions\nStatement period: Dec 21, 2026 - Jan 20, 2027\n[3/12][Promo] Sample Phone 17 RM102.83 >\nOct 30"

    private func plan(_ pages: String...) throws -> TikTokPlan {
        let plans = try TikTokParser.read(pages).get()
        #expect(plans.count == 1)
        return try #require(plans.first)
    }
    private func problem(_ pages: String...) -> TikTokProblem? {
        if case .failure(let problem) = TikTokParser.read(pages) { problem } else { nil }
    }

    @Test func topOfThePageIsEnough() throws {
        let plan = try plan(top(rows(1...7)))
        #expect(plan.name == "Sample Phone 17" && !plan.nameIsCut)
        #expect(plan.purchased == day(2026, 10, 30))
        #expect(plan.tenure == 12 && plan.totalSen == 123_400 && plan.isRegular && !plan.amountsAreUnproven)
        #expect(plan.schedule.map(\.amountSen) == Array(repeating: 10_283, count: 11) + [10_287])
        #expect(plan.schedule.first?.dueDate == day(2026, 12, 1))
        #expect(plan.schedule[1].dueDate == day(2027, 1, 1)) // the year rolls over
        #expect(plan.schedule.last?.dueDate == day(2027, 11, 1))
    }

    /// Labels may be read with a slip. Figures may not.
    @Test func misreadLabels() throws {
        let a = top(rows(1...7))
        let slips = a.replacing("Total amount", with: "Total amnount").replacing("Installment time", with: "Instaliment tine")
            .replacing("2/12 installment", with: "2/12 instalIment").replacing("Due date Dec", with: "Due dale Dec")
        #expect(try plan(slips) == plan(a))
        #expect(try plan(order.replacing("PayLater", with: "PayLaler").replacing("tenor", with: "tenar").replacing("Product", with: "Produot")) == plan(order))
        #expect(problem(a.replacing("1,234.00", with: "1,Z34.00")) == .amounts)
    }

    /// A listing's title is cut down, and the model may only leave words out.
    @Test func shortNames() {
        let full = "SKIN1004 Madagascar Centella Ampoule Foam 125ml"
        #expect(ProductName.short(full) == "SKIN1004 Madagascar Centella Ampoule Foam")
        #expect(ProductName.short("[Promo] Sample Serum 30 ml x2") == "Sample Serum")
        #expect(ProductName.short("Samsung Galaxy A55 5G 8GB 256GB") == "Samsung Galaxy A55 5G")
        #expect(ProductName.accepted("SKIN1004 Centella Foam", from: full) == "SKIN1004 Centella Foam")
        #expect(ProductName.accepted("SKIN1004 Face Cleanser", from: full) == nil)
        #expect(ProductName.accepted("Foam Centella", from: full) == nil)
        #expect(ProductName.short("SAMPLE CHEWY cookie") == "Sample Chewy Cookie")
        #expect(ProductName.short("sample ROSE edp SPF T-SHIRT for iphone") == "Sample Rose EDP SPF T-Shirt")
    }

    @Test func scrolledPageJoinsInAnyOrder() throws {
        let a = top(rows(1...7)), b = "Installment details\n" + rows(3...12)
        let alone = try plan(a)
        #expect(try plan(a, b) == alone)
        #expect(try plan(b, a) == alone)
        #expect(try plan(b, a, a, "A photo of a cat") == alone)
        #expect(problem(b) == .noTop)
        // A row cut off at the bottom has no due date, or no amount.
        #expect(try plan(top(rows(1...6) + "\n7/12 installment RM102.83")) == alone)
        #expect(try plan(top(rows(1...6) + "\n7/12 installment")) == alone)
    }

    @Test func orderDetails() throws {
        let alone = try plan(order)
        #expect(alone == TikTokPlan(name: "Sample Centella Ampoule Foam 125ml", purchased: day(2026, 10, 3), tenure: 9, totalSen: 4_550))
        #expect(try plan(order.replacing("RM45", with: "RIM45")) == alone)
        let a = top(nine, total: "45.50", time: "Oct 3, 2026, 12:38 AM", name: cutName)
        #expect(try plan(a).name == "Sample Centella Foam Centell")
        #expect(try plan(a).nameIsCut)
        for both in [try plan(a, order), try plan(order, a)] {
            #expect(both.name == "Sample Centella Ampoule Foam 125ml" && !both.nameIsCut)
            #expect(both.schedule.map(\.amountSen) == Array(repeating: 505, count: 8) + [510])
            #expect(both.schedule.first?.dueDate == day(2026, 11, 1) && both.schedule.last?.dueDate == day(2027, 7, 1))
        }
    }

    @Test func allRowsWithoutATotal() throws {
        let plan = try plan("Installment time Oct 3, 2026, 12:38 AM\nOrder details \(cutName)\n" + nine)
        #expect(plan.totalSen == 4_550 && plan.tenure == 9 && plan.isRegular && !plan.amountsAreUnproven)
        #expect(problem("Installment time Oct 30, 2026, 5:06 AM\n" + rows(1...7)) == .amounts)
    }

    @Test func twoPlans() throws {
        let phone = top(rows(1...7)), other = top(nine, total: "45.50", time: "Oct 3, 2026, 12:38 AM", name: cutName)
        for pages in [[phone, other], [other, rows(3...12), phone]] {
            #expect(try TikTokParser.read(pages).get().map(\.totalSen) == [4_550, 123_400])
        }
        // Two of the same: nothing says whose the scrolled page is.
        let twin = top(rows(1...7), time: "Oct 30, 2026, 9:15 PM", name: "Sample Tablet ›")
        #expect(problem(phone, twin, rows(8...12)) == .twoPlans)
        // The sums do here.
        let cheaper = top((1...3).map { "\($0)/12 installment RM50.00\nDue date \(months[$0 - 1]) 1" }.joined(separator: "\n"), total: "600.00", time: "Oct 30, 2026, 9:15 PM")
        #expect(try TikTokParser.read([phone, cheaper, rows(8...12)]).get().map(\.totalSen).sorted() == [60_000, 123_400])
    }

    @Test func statementsCodesAndOtherImages() throws {
        #expect(problem(statement) == .statement)
        #expect(problem("[3/12][Promo] Sample Phone 17 RM102.83 >\nOct 30") == .statement)
        #expect(try plan(statement, top(rows(1...7))).totalSen == 123_400)
        #expect(problem("SYNTHETIC CAFE\nTea 3.50\nTotal 3.50") == .nothing)
        #expect(problem() == .nothing)
        #expect(problem("") == .nothing)
        #expect(problem("Your verification code is 000000") == .code)
        #expect(problem(top(rows(1...7)), "Your OTP is 000000") == .code)
    }

    @Test func wrongAmounts() {
        #expect(problem(top(rows(1...7, [4: "102.88"]))) == .amounts)
        #expect(problem(top(rows(1...7), total: "1,284.00")) == .amounts)
        #expect(problem(top(rows(1...12, [12: "102.83"]))) == .amounts)
        #expect(problem(top(rows(1...7)), rows(5...12, [6: "107.83"])) == .amounts) // the same row, read twice
        #expect(problem(top(rows(1...7)), "Installment time Oct 30, 2026, 5:06 AM\n" + rows(1...12, [2: "202.83"])) == .amounts)
        #expect(problem(top(rows(1...6) + "\n7/9 installment RM102.83")) == .amounts)
    }

    @Test func unevenAmountsAndDates() throws {
        let uneven = rows(1...12, [1: "110.00", 12: "95.70"])
        let plan = try plan(top(uneven))
        #expect(!plan.isRegular && !plan.amountsAreUnproven && plan.totalSen == 123_400)
        #expect(plan.schedule.map(\.amountSen) == [11_000] + Array(repeating: 10_283, count: 10) + [9_570])
        #expect(try self.plan("Installment time Oct 30, 2026, 5:06 AM\n" + uneven).amountsAreUnproven)
        let moved = try self.plan(top(rows(1...12, due: [2: "Jan 4"])))
        #expect(!moved.isRegular && moved.schedule[1].dueDate == day(2027, 1, 4) && moved.schedule[2].dueDate == day(2027, 2, 1))
        #expect(problem(top(rows(1...7, due: [2: "Jan 4"]))) == .dates)
        #expect(problem(top(rows(1...12, due: [5: "Jan 1"]))) == .dates) // backwards
    }

    @Test func longNamesFitTheForm() throws {
        let plan = try plan(top(rows(1...7), name: String(repeating: "Sample ", count: 12) + "›"))
        #expect(plan.name!.count <= NameRules.maxLength && plan.name!.hasSuffix("Sample") && plan.nameIsCut)
    }

    // MARK: The form

    private var empty: LoanFormDraft {
        LoanFormDraft(kind: .plan, provider: .spaylater, item: "", merchant: "", purchaseDate: day(2027, 1, 1), category: CategoryPick(main: shopping), amountText: "", discountText: "",
                      downText: "", downAccountID: nil, paidFromID: payer, tenure: 3, firstDue: day(2027, 2, 1), chargeMode: .perMonth, rateText: "1.50", ownCharges: false, monthlyText: "50",
                      firstText: "", totalText: "", eachMonth: false, rows: [], paidBeforeText: "", tracksInBills: false, paymentModeRaw: "reminder", logo: Data([1]))
    }
    private let shopping = UUID(), payer = UUID()
    private func filled(_ plan: TikTokPlan, today: Date) -> (draft: LoanFormDraft, check: [String]) {
        empty.filled(with: plan, category: nil, today: today) { bought, _ in Ledger.calendar.date(byAdding: .day, value: 10, to: bought)! }
    }

    @Test func fillsTheWholeForm() throws {
        let (draft, check) = filled(try plan(top(rows(1...7))), today: day(2027, 1, 1))
        #expect(draft.provider == .tiktok && draft.item == "Sample Phone 17" && draft.tenure == 12)
        #expect(draft.purchaseDate == day(2026, 10, 30) && draft.firstDue == day(2026, 12, 1))
        #expect(draft.amountText == "1234.00" && draft.totalText == "1234.00" && draft.monthlyText.isEmpty)
        #expect(draft.chargeMode == .none && draft.rateText.isEmpty && draft.ownCharges == true && !draft.eachMonth && draft.rows.isEmpty)
        #expect(draft.paidBeforeText == "1") // the one due today isn't paid yet
        #expect(draft.category == empty.category && draft.paidFromID == payer && draft.logo == empty.logo && !draft.tracksInBills && draft.paymentModeRaw == "reminder")
        #expect(check == ["instalments already paid"])
        #expect(filled(try plan(top(rows(1...7))), today: day(2026, 11, 30)).draft.paidBeforeText.isEmpty)
    }

    @Test func fillsWhatItCouldRead() throws {
        let (draft, check) = filled(try plan(order), today: day(2026, 12, 20))
        #expect(draft.firstDue == day(2026, 10, 13) && draft.paidBeforeText == "3" && draft.amountText == "45.50" && draft.tenure == 9)
        #expect(check == ["first payment date", "instalments already paid"])
        let uneven = filled(try plan(top(rows(1...12, [1: "110.00", 12: "95.70"]), name: cutName)), today: day(2027, 1, 2))
        #expect(uneven.draft.eachMonth && uneven.draft.rows.count == 12 && uneven.draft.rows[0] == .init(date: day(2026, 12, 1), amountText: "110.00"))
        #expect(uneven.check == ["name", "instalments already paid"])
    }

    @Test func productWords() {
        for name in ["Sample Centella Ampoule Foam 125ml", "Sample Sunscreen SPF50", "Sample EDP 100ml"] { #expect(CategoryRules.categoryName(forMerchant: name) == "Personal Care") }
        #expect(CategoryRules.categoryName(forMerchant: "Sample Phone 17") == nil)
    }
}
