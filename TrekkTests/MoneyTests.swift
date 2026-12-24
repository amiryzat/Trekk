import Testing
@testable import Trekk

@Suite("Money")
struct MoneyTests {
    @Test(arguments: [
        ("12.50", 1250), ("12.5", 1250), ("12", 1200), ("0.01", 1), (".5", 50), ("0.50", 50),
        ("RM12.50", 1250), ("rm 12.50", 1250), ("  RM1,250.00 ", 125_000), ("1,234,567.89", 123_456_789),
        ("007", 700), ("10000000", 1_000_000_000), ("10,000,000.00", 1_000_000_000),
    ])
    func parsesValid(input: String, sen: Int) {
        #expect(Money.parse(input) == .success(sen))
    }

    @Test(arguments: [
        ("", MoneyParseError.empty), ("   ", .empty), ("RM", .empty),
        ("12.505", .tooManyDecimals), ("0.001", .tooManyDecimals),
        ("0", .notPositive), ("0.00", .notPositive), ("00.0", .notPositive),
        ("10000000.01", .tooLarge), ("99999999999999999999", .tooLarge), ("100000000000", .tooLarge),
        ("-5", .invalid), ("+5", .invalid), ("abc", .invalid), ("1e3", .invalid), ("1.2.3", .invalid),
        ("12.", .invalid), ("1,2", .invalid), ("1,2345", .invalid), (",100", .invalid), ("12,", .invalid),
        ("١٢", .invalid), ("12 50", .invalid), ("RM RM5", .invalid), ("1.5,0", .invalid),
    ])
    func rejectsInvalid(input: String, error: MoneyParseError) {
        #expect(Money.parse(input) == .failure(error))
    }

    @Test(arguments: [("12.345", "12.34"), ("12.3", "12.3"), ("12.34", "12.34"), ("12", "12"), ("1,250.999", "1,250.99"), ("-12.345", "-12.34"), ("12.", "12."),
        ("abc", ""), ("12a", "12"), ("1a2.b3", "12.3"), ("RM 12.50", "12.50"), ("lunch", ""), ("1.2.3", "1.2"), ("5-", "5"), ("-", "-"), ("-a5", "-5"),
        ("1e3", "13"), ("\u{0661}2", "2"), ("5 😀", "5"), ("12.5 ringgit", "12.5"), (".5", ".5")])
    func limitsTypedDecimals(input: String, expected: String) {
        #expect(Money.limitDecimals(input) == expected)
    }

    @Test func wholeNumbersKeepOnlyDigits() {
        #expect(Money.wholeNumber("5a0%") == "50")
        #expect(Money.wholeNumber("-1.5") == "15")
        #expect(Money.wholeNumber("half") == "")
    }

    @Test func formats() {
        #expect(Money.format(1250) == "RM12.50")
        #expect(Money.format(5) == "RM0.05")
        #expect(Money.format(0) == "RM0.00")
        #expect(Money.format(123_456_789) == "RM1,234,567.89")
        #expect(Money.format(1_000_000_000) == "RM10,000,000.00")
        #expect(Money.format(-1200) == "-RM12.00")
        #expect(Money.format(Int.min).hasPrefix("-RM"))
    }

    @Test func plainRoundTrips() {
        for sen in [1, 50, 100, 1250, 123_456_789, Money.maxSen] {
            #expect(Money.parse(Money.plain(sen)) == .success(sen))
        }
    }

    @Test func balancesAllowZeroAndNegativeValues() {
        #expect(Money.parseBalance("RM0.00") == .success(0))
        #expect(Money.parseBalance("-RM90.14") == .success(-9014))
        #expect(Money.parseBalance("RM101.00") == .success(10100))
        #expect(Money.parseBalance("-RM10,000,000.01") == .failure(.tooLarge))
        #expect(Money.parse("-RM90.14") == .failure(.invalid))
    }
}
