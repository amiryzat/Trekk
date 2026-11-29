import Testing
@testable import Trekk

@Suite("NotificationFilter")
struct NotificationFilterTests {
    @Test(arguments: [
        "Your OTP is 123456",
        "TAC: 789012. Do not share.",
        "Your verification code is 5555",
        "Kod pengesahan anda ialah 1234",
        "Kata laluan sekali: 9999"
    ])
    func discardsOTP(text: String) {
        #expect(NotificationFilter.isOTP(text))
    }

    @Test(arguments: [
        "Payment of RM12.50 to Grab",
        "You received RM100.00 from Ali",
        "Reload RM50.00 successful",
        ""
    ])
    func passesNonOTP(text: String) {
        #expect(!NotificationFilter.isOTP(text))
    }
}
