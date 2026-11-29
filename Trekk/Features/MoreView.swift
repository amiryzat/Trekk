import AppIntents
import SwiftUI

struct MoreView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        AutomationSetupView()
                    } label: {
                        CardRow(symbol: "bolt.fill", highlighted: true,
                                title: "Set Up Notifications",
                                subtitle: "Auto-log TNG & Ryt Bank payments")
                    }
                    .buttonStyle(.plain)
                    .cardListRow()
                }
            }
            .listStyle(.plain)
            .navigationTitle("More")
            .themedScroll()
        }
    }
}

private struct AutomationSetupView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: "bell.badge")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.amber)
                    .padding(.top, 24)

                Text("Notification Logging")
                    .font(.title2.bold())
                    .foregroundStyle(Theme.text)

                Text("Automatically log expenses when you get payment notifications from TNG or Ryt Bank.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                ShortcutsLink()
                    .shortcutsLinkStyle(.automaticOutline)
                    .padding(.horizontal)

                VStack(spacing: 16) {
                    stepCard(1, title: "Open Shortcuts",
                             text: "Go to the Automation tab and tap +.")
                    stepCard(2, title: "Pick the trigger",
                             text: "Choose \"App Notification\" and select Touch 'n Go eWallet (or Ryt Bank).")
                    stepCard(3, title: "Add the action",
                             text: "Search for \"Log Transaction\". Set the Provider and pass the notification text as Shortcut Input.")
                    stepCard(4, title: "Run immediately",
                             text: "Turn off \"Ask Before Running\" so it logs without a prompt.")
                }

                Button {
                    if let url = URL(string: "shortcuts://") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Theme.amber, in: .rect(cornerRadius: 14))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
        }
        .navigationTitle("Setup")
        .themedScroll()
    }

    private func stepCard(_ n: Int, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(n)")
                .font(.headline).foregroundStyle(Theme.amber)
                .frame(width: 32, height: 32)
                .background(Theme.amberWash, in: .circle)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(Theme.text)
                Text(text).font(.subheadline).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .card()
        .padding(.horizontal, 20)
    }
}
