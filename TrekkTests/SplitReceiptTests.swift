import Foundation
import Testing
import UIKit
@testable import Trekk

@Suite("Split scanner — synthetic receipts")
struct SplitReceiptTests {
    @Test func mixedReceipt() throws {
        let scan = try #require(SplitReceipt.read("""
        SYNTHETIC MART
        Outlet 777
        30/11/2026 2:22 PM
        Kuantiti Harga Seunit
        Teh Ais 3 2.50 7.50
        Diskaun item 0.50
        Nasi 6.00
        Air 0.00
        Jumlah kecil 13.00
        DISCOUNT 1.30
        Caj perkhidmatan 1.20
        SST INCLUDED 0.80
        Pembundaran -0.01
        Jumlah MYR 12.89
        Tunai 20.00
        Baki 7.11
        POINTS 15.00
        """))
        #expect(scan.reconciled)
        #expect(scan.items.count == 3)
        #expect(scan.items.first == SplitReceipt.Item(name: "Teh Ais", quantity: 3, unitSen: 250, discountSen: 50))
        #expect(scan.changes.map(\.amountSen) == [-130, 120, 80, -1])
        #expect(scan.changes[2].included)
        #expect(scan.sum == 1289)
        #expect(scan.merchant == "SYNTHETIC MART")
        #expect(scan.date.map { Ledger.calendar.component(.hour, from: $0) } == 14)
    }

    @Test func ambiguous() throws {
        let merged = SplitReceipt.joined(["SHOP\nTEA 2.00\nTEA 2.00", "TEA 2.00\nMILO 350\nTOTAL 4.50"])
        #expect(merged.skipped == 1)
        let scan = try #require(SplitReceipt.read(merged.text))
        #expect(!scan.reconciled && scan.items.count == 2 && scan.warnings.count >= 3)
        #expect(SplitReceipt.read("SHOP\nTOTAL 2.00\nTOTAL 2.01")?.totalSen == nil)
        #expect(SplitReceipt.read("SHOP\nOTP 123456") == nil)
        #expect(SplitReceipt.read("SHOP\nTOTAL USD 2.00")?.foreign == true)
    }

    @Test func description() {
        for description in ["I had one rice plate, wedges and iced Milo. A had one rice plate and hot Milo. B only had one rice plate.",
                            "Aku ambik rice plate satu, wedges dengan Milo ais. A rice plate dengan Milo panas. B rice plate satu je."] {
            #expect(SplitReceipt.propose(description, people: ["Me", "A", "B"], items: ["Wedges", "1-PC Rice Plate", "Iced Milo", "Hot Milo"], quantities: [1, 3, 1, 1])
                    == [[1, 0, 0], [1, 1, 1], [1, 0, 0], [0, 1, 0]])
        }
        #expect(SplitReceipt.propose("I had Milo", people: ["Me"], items: ["Hot Milo", "Cold Milo"], quantities: [1, 1]) == [[0], [0]])
    }

    @Test @MainActor func syntheticImage() async throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 660, height: 420)).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 660, height: 420))
            for (i, line) in ["SYNTHETIC CAFE", "TEA  3.50", "COFFEE  5.00", "TOTAL  8.50"].enumerated() {
                (line as NSString).draw(at: CGPoint(x: 45, y: 40 + 80 * i), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 38, weight: .medium), .foregroundColor: UIColor.black])
            }
        }
        let data = try #require(image.jpegData(compressionQuality: 0.95))
        let result = try await Task.detached {
            let photo = try SplitPhoto.open(data)
            let rotated = try SplitPhoto.rotate(photo)
            #expect(rotated.height == photo.width)
            let start = ContinuousClock.now
            let read = try SplitPhoto.recognize(photo)
            print("Synthetic Vision OCR elapsed \(start.duration(to: .now))")
            return SplitReceipt.read(read)
        }.value
        #expect(result?.totalSen == 850)
        #expect(result?.items.map(\.amountSen) == [350, 500])
        #expect(result?.reconciled == true)

        let scan = try #require(result)
        let phone = try Phone(FakeServer(), clock: Clock())
        let bank = try phone.repo.createAccount(name: "Synthetic", provider: .cash, startingBalanceSen: 1000)
        var draft = SharedBill.start(scan: scan)
        let me = try #require(draft.me)
        let friend = BillPerson(name: "Synthetic friend")
        draft.people.append(friend)
        draft.accountID = bank.id
        try #require(draft.lines.count == 2)
        draft.lines[0].weights = [me.id.uuidString: 1]
        draft.lines[1].weights = [friend.id.uuidString: 1]
        let saved = try phone.repo.saveSharedBill(draft)
        #expect(saved.shareText().contains("Synthetic friend → Me: RM5.00"))
        #expect(try phone.repo.balanceSen(for: bank.id) == 150)
        try phone.repo.settle(BillPayment(billID: saved.id, from: friend.id, to: me.id, amountSen: 500), on: saved, accountID: bank.id)
        let reloaded = try #require(try phone.repo.sharedBill(saved.id))
        #expect(try reloaded.calculate().dues.isEmpty)
        #expect(try phone.repo.balanceSen(for: bank.id) == 650)
        #expect(try phone.confirmed().reduce(0) { $0 + $1.spendingSen } == 350)
    }
}
