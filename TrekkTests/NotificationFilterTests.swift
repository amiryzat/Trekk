import Testing
@testable import Trekk

@Suite("NotificationFilter")
struct NotificationFilterTests {
    @Test(arguments: [
        "Your OTP is 123456",
        "TAC: 789012. Do not share.",
        "Your verification code is 5555",
        "Kod pengesahan anda ialah 1234",
        "Kata laluan sekali: 9999",
        "TAC123456 for your transfer",
        "Your mTAC is 123456",
        "Never share OTPs"
    ])
    func discardsOTP(text: String) {
        #expect(NotificationFilter.isOTP(text))
    }

    @Test(arguments: [
        "Payment of RM12.50 to Grab",
        "You received RM100.00 from Ali",
        "Reload RM50.00 successful",
        "RM12.00 paid at TACO BELL TEST using your Main Account.",
        "RM12.00 paid at KEDAI TEST. Not you? Contact us.",
        ""
    ])
    func passesNonOTP(text: String) {
        #expect(!NotificationFilter.isOTP(text))
    }
}
