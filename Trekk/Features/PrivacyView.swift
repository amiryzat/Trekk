import SwiftUI

/// What the sign-in page used to explain, for whoever wants to know.
struct PrivacyView: View {
    var body: some View {
        Form {
            part("On this phone", "Everything you record. Each account's data is kept apart, and so is what you record without an account.")
            part("In your account", "When you're signed in, a copy of your records, categories, budgets, plans, username and picture. Only your login can open it.")
            part("Bank alerts", "Read on this phone. The text of an alert is uploaded only while it waits in Review or after you dismiss it, so your other phone can match it. Payments from before December 2026 can still have it. Verification codes are never saved.")
            part("Never", "No ads, no tracking, and nothing is sent to an AI service.")
        }
        .font(Theme.font(.body))
        .themedForm()
        .navigationTitle("Privacy & Data")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func part(_ title: String, _ text: String) -> some View {
        Section(title) { Text(text) }.listRowBackground(Theme.card)
    }
}
