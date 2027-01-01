import Foundation
import Testing
@testable import Trekk

/// The profile is synthetic: made-up bytes around a property list, as in a signed one.
@Suite("Reminder to renew Trekk") struct RenewReminderTests {
    private func date(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

    @Test func theDateIsReadFromInsideTheSignedFile() {
        let list = """
            <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Name</key><string>Synthetic</string>\
            <key>ExpirationDate</key><date>2027-01-15T05:47:21Z</date></dict></plist>
            """
        let profile = Data([0x30, 0x82, 0xFF, 0x00]) + Data(list.utf8) + Data([0xA0, 0x82, 0x00])
        #expect(RenewReminder.expiry(in: profile) == date("2027-01-15T05:47:21Z"))
        #expect(RenewReminder.expiry(in: Data([0x30, 0x82])) == nil)
        #expect(RenewReminder.expiry(in: Data()) == nil)
    }

    @Test func theyComeAtNineThreeDaysAndOneDayBefore() {
        let now = date("2027-01-08T05:47:21Z")
        // 1:47 PM, just after midnight and just before midnight on 15 January in Kuala Lumpur.
        for expiry in ["2027-01-15T05:47:21Z", "2027-01-14T16:05:00Z", "2027-01-15T15:55:00Z"] {
            #expect(RenewReminder.alerts(expiry: date(expiry), now: now).map(\.fire) == [date("2027-01-12T01:00:00Z"), date("2027-01-14T01:00:00Z")])
        }
        // Too late to plan: iOS would never show it.
        #expect(RenewReminder.alerts(expiry: date("2027-01-15T05:47:21Z"), now: date("2027-01-12T01:00:00Z")).count == 1)
        #expect(RenewReminder.alerts(expiry: date("2027-01-15T05:47:21Z"), now: date("2027-01-14T01:00:00Z")).isEmpty)
    }
}
