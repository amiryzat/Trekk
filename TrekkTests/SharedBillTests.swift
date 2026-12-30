import Foundation
import Testing
@testable import Trekk

/// Arithmetic from the acceptance example with synthetic identities and no receipt metadata.
@Suite("Shared bills") struct SharedBillTests {
    let a = BillPerson(name: "A", isMe: true, amountSen: 1_843, basisPoints: 5_000)
    let b = BillPerson(name: "B", amountSen: 1_034, basisPoints: 3_000)
    let c = BillPerson(name: "C", amountSen: 899, basisPoints: 2_000, paidSen: 3_776)

    var sample: SharedBill {
        SharedBill(title: "Synthetic", totalSen: 3_776, method: .items, people: [a, b, c], lines: [
            BillLine(name: "Side", unitSen: 799, weights: [a.id.uuidString: 1]),
            BillLine(name: "Plate", quantity: 3, unitSen: 999,
                     weights: [a.id.uuidString: 1, b.id.uuidString: 1, c.id.uuidString: 1], byQuantity: true),
            BillLine(name: "Cold", unitSen: 250, weights: [a.id.uuidString: 1]),
            BillLine(name: "Hot", unitSen: 150, weights: [b.id.uuidString: 1])
        ], charges: [BillCharge(name: "Discount", amountSen: -420)], receipt: "Private")
    }

    @Test func inactiveReceiptDoesNotBlockEqualSplit() throws {
        var bill = sample
        bill.lines[0].unitSen += 10
        #expect(throws: PeopleProblem.self) { try bill.calculate() }
        bill.method = .equal
        let result = try bill.calculate()
        #expect(result.shares.values.reduce(0, +) == bill.totalSen)
        #expect(result.breakdown.isEmpty)
        #expect(bill.lines[0].unitSen == 809)
    }

    // Same synthetic rows as SharedBillWireTest on Android.
    @Test func sameJSONAsAndroid() throws {
        let bill = Data(#"{"accountID":"11111111-2222-4333-8444-55555555FFFF","charges":[{"amountSen":3,"basisPoints":0,"equal":false,"id":"11111111-2222-4333-8444-55555555DDDD","included":false,"lines":["11111111-2222-4333-8444-55555555CCCC"],"manual":{"11111111-2222-4333-8444-55555555AAAA":3},"name":"Bag","people":["11111111-2222-4333-8444-55555555AAAA"]}],"date":819820800.5,"id":"11111111-2222-4333-8444-55555555EEEE","lines":[{"byQuantity":true,"discountSen":0,"id":"11111111-2222-4333-8444-55555555CCCC","name":"Tea","quantity":2,"unitSen":50,"weights":{"11111111-2222-4333-8444-55555555AAAA":1,"11111111-2222-4333-8444-55555555BBBB":1}}],"linked":false,"merchant":"","method":"items","people":[{"amountSen":0,"basisPoints":0,"favourite":false,"id":"11111111-2222-4333-8444-55555555AAAA","isMe":true,"name":"A","paidSen":103},{"amountSen":0,"basisPoints":0,"favourite":true,"id":"11111111-2222-4333-8444-55555555BBBB","isMe":false,"name":"B","paidSen":0}],"receipt":"","title":"","totalSen":103}"#.utf8)
        let payment = Data(#"{"amountSen":50,"billID":"11111111-2222-4333-8444-55555555EEEE","date":819820800.5,"from":"11111111-2222-4333-8444-55555555BBBB","id":"11111111-2222-4333-8444-55555555ABCD","linked":true,"to":"11111111-2222-4333-8444-55555555AAAA","transactionID":"11111111-2222-4333-8444-55555555BCDE"}"#.utf8)
        var value = try JSONDecoder().decode(SharedBill.self, from: bill)
        let settlement = try JSONDecoder().decode(BillPayment.self, from: payment)
        #expect(try value.calculate().dues == [BillDue(from: settlement.from, to: settlement.to, amountSen: 50)])
        value.payments = [settlement]
        #expect(try value.calculate().dues.isEmpty)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(try encoder.encode(value) == bill)
        #expect(try encoder.encode(settlement) == payment)
    }

    @Test func acceptanceAndSharing() throws {
        var bill = sample
        let result = try bill.calculate()
        #expect(bill.linesSen == 3_776)
        #expect(result.shares == [a.id: 1_843, b.id: 1_034, c.id: 899])
        #expect(result.net == [a.id: -1_843, b.id: -1_034, c.id: 2_877])
        #expect(result.dues == [BillDue(from: a.id, to: c.id, amountSen: 1_843), BillDue(from: b.id, to: c.id, amountSen: 1_034)])
        #expect(bill.people.map { result.breakdown[$0.id]?.last?.amountSen } == [-205, -115, -100])
        #expect(bill.shareText().contains("A → C: RM18.43"))
        #expect(!bill.shareText().contains("Private"))
        #expect(!bill.shareText(person: a.id).contains("Hot"))
        #expect(!bill.shareText(summary: true).contains("Plate"))
        bill.method = .equal
        #expect(try bill.calculate().shares == [a.id: 1_259, b.id: 1_259, c.id: 1_258])
        bill.method = .uneven
        #expect(try bill.calculate().shares == result.shares)
        bill.method = .percentage
        #expect(try bill.calculate().shares == [a.id: 1_888, b.id: 1_133, c.id: 755])
    }

    @Test func partialSettlementReversalAndChangedShares() throws {
        var bill = sample
        bill.payments = [BillPayment(billID: bill.id, from: a.id, to: c.id, amountSen: 1_000)]
        #expect(try bill.calculate().net[a.id] == -843)
        bill.payments.append(BillPayment(billID: bill.id, from: a.id, to: c.id, amountSen: 843))
        #expect(try bill.calculate().net[a.id] == 0)
        #expect(try bill.calculate().dues.count == 1)
        bill.payments.append(BillPayment(billID: bill.id, from: b.id, to: c.id, amountSen: 1_034))
        #expect(try bill.calculate().dues.isEmpty)
        bill.method = .equal
        #expect(try bill.calculate().net[a.id] == 584)
        #expect(try bill.calculate().net[c.id] == -359)
        let json = try JSONEncoder().encode(bill)
        var read = try JSONDecoder().decode(SharedBill.self, from: json)
        #expect(read.payments.isEmpty)
        read.payments = try JSONDecoder().decode([BillPayment].self, from: JSONEncoder().encode(bill.payments))
        #expect(read == bill)
        read.payments.removeLast()
        #expect(try read.calculate().net[b.id] == -1_259)
    }

    @Test func scopedChargesAndMultiplePayers() throws {
        let line = BillLine(name: "Dish", unitSen: 1_100, discountSen: 100, weights: [a.id.uuidString: 1])
        let other = BillLine(name: "Dish", unitSen: 500, weights: [b.id.uuidString: 1])
        var bill = SharedBill(totalSen: 1_670, method: .items, people: [a, b], lines: [line, other], charges: [
            BillCharge(name: "Discount", basisPoints: -1_000, lines: [other.id]),
            BillCharge(name: "SST", basisPoints: 600, lines: [line.id]),
            BillCharge(name: "Included tax", amountSen: 30, included: true),
            BillCharge(name: "Service", basisPoints: 1_000),
            BillCharge(name: "Bag", amountSen: 6, equal: true),
            BillCharge(name: "Tip", amountSen: 10, manual: [a.id.uuidString: 9, b.id.uuidString: 1]),
            BillCharge(name: "Rounding", amountSen: -1, people: [b.id])
        ])
        bill.people[0].paidSen = 1_100
        bill.people[1].paidSen = 570
        #expect(try bill.calculate().shares == [a.id: 1_172, b.id: 498])
        #expect(try bill.calculate().dues == [BillDue(from: a.id, to: b.id, amountSen: 72)])
    }

    @Test func invalidInputsNeverPost() {
        var bill = sample
        bill.lines[1].weights.removeValue(forKey: a.id.uuidString)
        #expect(throws: PeopleProblem.self) { try bill.calculate() }
        bill.lines[1].weights[a.id.uuidString] = 2
        #expect(throws: PeopleProblem.self) { try bill.calculate() }
        bill.lines[1].unitSen = Int.max
        #expect(throws: PeopleProblem.self) { try bill.calculate() }
        bill = sample
        bill.charges = []
        #expect(throws: PeopleProblem.self) { try bill.calculate() }
        bill = sample
        bill.method = .percentage
        bill.people[0].basisPoints += 1
        #expect(throws: PeopleProblem.self) { try bill.calculate() }
        bill.method = .uneven
        bill.people[0].amountSen += 1
        #expect(throws: PeopleProblem.self) { try bill.calculate() }
        bill = sample
        let p = BillPayment(billID: bill.id, from: a.id, to: c.id, amountSen: 1)
        bill.payments = [p, p]
        #expect(throws: PeopleProblem.self) { try bill.calculate() }
        bill.payments = [p]
        bill.people.removeFirst()
        #expect(throws: PeopleProblem.self) { try bill.calculate() }
    }

    @Test func variedSharesAlwaysReconcile() throws {
        for count in 2...16 {
            for price in [1, 9, 100, 119, 999, 735_681] {
                var people = (0..<count).map { BillPerson(name: String($0), isMe: $0 == 0) }
                let weights = Dictionary(uniqueKeysWithValues: people.enumerated().map { ($1.id.uuidString, $0 + 1) })
                let item = BillLine(name: "Shared", quantity: count, unitSen: price, weights: weights)
                let total = price * count + 1
                people[0].paidSen = total / 2
                people[1].paidSen = total - people[0].paidSen
                let bill = SharedBill(totalSen: total, method: .items, people: people, lines: [item],
                                      charges: [BillCharge(name: "Fee", amountSen: 1)])
                let result = try bill.calculate()
                #expect(result.shares.values.reduce(0, +) == total)
                #expect(result.net.values.reduce(0, +) == 0)
                var settled = bill
                settled.payments = result.dues.map { BillPayment(billID: bill.id, from: $0.from, to: $0.to, amountSen: $0.amountSen) }
                #expect(try settled.calculate().dues.isEmpty)
            }
        }
    }
}
