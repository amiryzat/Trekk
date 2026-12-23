import Foundation
import Testing
@testable import Trekk

/// The same cases as Android's OwnTransfersTest. Synthetic wording: not claimed to be any bank's.
@Suite("Own transfers") struct OwnTransfersTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let came = "RM100.00 has been credited to your account. Balance RM812.33"

    func id(_ name: String) -> UUID { UUID(stable: name) }

    func sent(_ name: String = "ryt", at: Date? = nil, account: String = "ryt", type: TransactionType = .expense, sen: Int = 10_000) -> Trekk.Transaction {
        Transaction(id: id(name), type: type, amountSen: sen, occurredAt: at ?? now, accountID: id(account), merchant: "UJIAN",
                    source: .notification, status: .confirmed, paymentMethod: .bankTransfer, createdAt: at ?? now, updatedAt: at ?? now)
    }

    func alert(_ text: String, _ name: String = "mbb", at: Date? = nil, account: String = "mbb",
               why: String = "Unrecognised Maybank notification") -> Trekk.Transaction {
        let at = at ?? now + 60
        return Transaction(id: id(name), occurredAt: at, accountID: id(account), source: .notification, status: .needsReview,
                           rawNotificationText: text, reviewReason: why, createdAt: at, updatedAt: at)
    }

    @Test func directions() {
        for text in [came, "You have received RM5 from UJIAN", "RM5 was transferred to your account by UJIAN", "Duit masuk RM5 daripada UJIAN",
                     "Anda telah menerima RM5", "Incoming transfer of RM5"] {
            #expect(OwnTransfers.direction(text) == .income, "\(text)")
        }
        for text in ["You've sent RM5 to UJIAN", "RM5 has been debited from your account", "RM5 was sent from your account to UJIAN",
                     "You have transferred RM5 to your account at Bank Ujian", "Pemindahan RM5 kepada UJIAN berjaya", "Anda telah memindahkan RM5"] {
            #expect(OwnTransfers.direction(text) == .expense, "\(text)")
        }
        for text in ["RM5 paid at KEDAI UJIAN", "Card purchase RM5", "RM5 successful", "RM5 cashback credited", "RM5 received and sent"] {
            #expect(OwnTransfers.direction(text) == nil, "\(text)")
        }
    }

    /// Left in Review before Trekk knew the wording, then the other bank's alert arrives.
    @Test func knownWordingInReview() throws {
        var past = sent("past", at: now - 86_400)
        (past.type, past.destinationAccountID, past.merchant) = (.transfer, id("mbb"), "AHMAD AMIRUL TESTING B")
        var paid = sent("tng", account: "tng", type: .income)
        (paid.paymentMethod, paid.merchant) = (.qr, nil)
        func pay(_ who: String) -> Trekk.Transaction {
            alert("Maybank2u: Scan & Pay\nSuccessful payment of RM 100.00 to \(who). REF: QR00000000.", why: OwnTransfers.aiReason)
        }
        let pairs = OwnTransfers.find([past, pay("AHMADAMIRULTESTINGBINUJIAN"), paid])
        #expect(pairs.map(\.keep) == [id("tng")])
        #expect(pairs.first?.outgoing.accountID == id("mbb") && pairs.first?.outgoing.merchant == "AHMADAMIRULTESTINGBINUJIAN")
        #expect(OwnTransfers.find([past, pay("KEDAI UJIAN"), paid]).isEmpty)
    }

    /// AEON's alert says neither how nor to whom, so the other half decides. Real wording, made-up names.
    @Test(arguments: [("AHMAD AMIRUL TESTING BIN UJIAN", true), (nil, true), ("SITI UJIAN", false)] as [(String?, Bool)])
    func aeonNamesNobody(who: String?, moved: Bool) throws {
        let body = "You have performed a transaction amounting to RM 100.00 on 01 Jan 2026, 08:38:36 PM."
        #expect(NotificationParser.parse(provider: .aeon, text: body) == .parsed(.init(type: .expense, amountSen: 10_000, merchant: nil, paymentMethod: nil)))
        #expect(NotificationParser.parse(provider: .aeon, text: "You have received a DuitNow Transfer of RM 1.00 on 2026-01-01T20:25:19.846.")
            == .parsed(.init(type: .income, amountSen: 100, merchant: nil, paymentMethod: .bankTransfer)))
        var past = sent("past", at: now - 86_400)
        (past.type, past.destinationAccountID, past.merchant) = (.transfer, id("mbb"), "AHMAD AMIRUL TESTING B")
        var spent = sent("aeon", account: "aeon")
        (spent.merchant, spent.paymentMethod, spent.loggedBy) = (nil, nil, "X")
        var into = sent("ryt", at: now + 4, type: .income)
        (into.merchant, into.loggedBy) = (who, "I")
        // Waiting in Review from before.
        var waiting = alert("Your payment is successful!\n" + body, why: OwnTransfers.aiReason)
        waiting.accountID = id("aeon")
        #expect(OwnTransfers.find([past, waiting, into]).map(\.outgoing.accountID) == (moved ? [id("aeon")] : []))
        // On one phone, either alert first.
        for (new, old) in [(spent, into), (into, spent)] {
            let draft = TransactionDraft(type: new.type, amountSen: new.amountSen, occurredAt: new.occurredAt, accountID: new.accountID,
                                         merchant: new.merchant, source: .notification, paymentMethod: new.paymentMethod)
            #expect(TransferMatcher.match(draft, against: [past, old]) == (moved ? .matched(old) : .none))
            // On two phones, whichever syncs first.
            #expect(CrossPhone.resolve(incoming: [new], existing: [past, old]).pairs.count == (moved ? 1 : 0))
        }
    }

    @Test func pairsWithTheOtherBank() throws {
        for rows in [[sent(), alert(came)], [alert(came, at: now - 60), sent()]] {
            let pairs = OwnTransfers.find(rows)
            #expect(pairs.count == 1)
            let pair = try #require(pairs.first)
            #expect([pair.keep, pair.remove, pair.outgoing.accountID, pair.incoming.accountID] == [id("ryt"), id("mbb"), id("ryt"), id("mbb")])
        }
        let into = try #require(OwnTransfers.find([alert("RM100.00 was sent from your account"), sent(type: .income)]).first)
        #expect(into.outgoing.accountID == id("mbb") && into.incoming.accountID == id("ryt"))
        let unread = OwnTransfers.find([alert("You sent RM100 to UJIAN", "a", at: now, account: "bimb"), alert(came, "b")])
        #expect(unread.map(\.keep) == [id("a")], "two unread alerts, the earlier stays")
        #expect(OwnTransfers.find([sent(), alert(came, why: "Read by on-device AI. Check it.")]).count == 1)
    }

    @Test func leavesEverythingElseAlone() {
        func none(_ why: Comment, _ rows: Trekk.Transaction...) { #expect(OwnTransfers.find(rows).isEmpty, why) }
        var card = sent()
        card.paymentMethod = .card
        none("only one half", sent())
        none("other amount", sent(sen: 9_999), alert(came))
        none("same account", sent(account: "mbb"), alert(came))
        none("same direction", sent(), alert("You sent RM100.00 to UJIAN"))
        none("over 10 minutes", sent(), alert(came, at: now + 600.001))
        none("didn't go through", sent(), alert("Transfer of RM100.00 to your account failed"))
        none("not a transfer", sent(), alert("RM100.00 cashback credited to your account"))
        none("could be either", sent(), sent("ryt2"), alert(came))
        none("could be either", sent(), alert(came), alert(came, "bimb", account: "bimb"))
        none("handled elsewhere", sent(), alert(came, why: CrossPhone.possibleReason))
        none("shop payment", card, alert(came))
        none("both read", sent(), sent("tng", account: "tng", type: .income))
    }
}
