import AuthenticationServices
import SwiftData
import SwiftUI

struct CloudSyncView: View {
    @State private var engine = SyncEngine.shared
    @Query private var profiles: [ProfileModel]
    @State private var confirmingDelete = false
    @Environment(\.webAuthenticationSession) private var browser

    var body: some View {
        Form {
            if let email = engine.email {
                Section {
                    LabeledContent("Account", value: email.isEmpty ? "Username and password" : email)
                    if let username = profiles.first?.username { LabeledContent("Username", value: username) }
                    LabeledContent("Last synced", value: engine.lastSynced.map {
                        $0.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: Ledger.timeZone))
                    } ?? "Not yet")
                    Button { Task { await engine.sync() } } label: {
                        HStack {
                            Text("Sync Now")
                            Spacer()
                            if engine.status == .syncing { ProgressView() }
                        }
                    }
                    .disabled(engine.status == .syncing)
                    problems
                } footer: {
                    Text("Trekk syncs after each change and when you open it. It also works offline.")
                }
                .listRowBackground(Theme.card)
                Section {
                    Button("Log Out") { Task { await engine.logOut() } }
                } footer: {
                    Text("Your data stays on this phone. Syncing stops until you log in again.\(email.isEmpty ? " Make sure you know your password: there's no email to reset it with." : "")")
                }
                .listRowBackground(Theme.card)
                Section {
                    Button("Delete Account and Cloud Data", role: .destructive) { confirmingDelete = true }
                } footer: {
                    Text("Removes everything Trekk stored online. The data on this phone stays.")
                }
                .listRowBackground(Theme.card)
            } else {
                Section {
                    Text("Back up Trekk and see the same data on all your phones. It's optional: Trekk works the same without an account.")
                        .foregroundStyle(Theme.muted)
                    Button {
                        Task {
                            await engine.logIn { url in
                                try await browser.authenticate(using: url, callback: .customScheme(CloudConfig.scheme),
                                                               additionalHeaderFields: [:])
                            }
                        }
                    } label: {
                        HStack {
                            Text("Continue with Google").font(Theme.font(.body, weight: .semibold))
                            Spacer()
                            if engine.status == .syncing { ProgressView() }
                        }
                    }
                    .disabled(engine.status == .syncing)
                    PasswordLogin(engine: engine)
                    PasswordLogin(engine: engine, creating: true)
                    problems
                } footer: {
                    Text("Everything in Trekk is uploaded to your account: transactions, balances, budgets, plans and the text of bank alerts in Review. Verification codes are never saved. If an account has the same name on two phones, it becomes one, so check your balances after the first sync.")
                }
                .listRowBackground(Theme.card)
            }
        }
        .font(Theme.font(.body))
        .themedForm()
        .navigationTitle("Backup & Sync")
        .navigationBarTitleDisplayMode(.inline)
        .task { await engine.checkPasswordLogin() }
        .confirmationDialog("Delete your account and cloud data?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await engine.deleteAccount() } }
        } message: {
            Text("This can't be undone. Your other phones stop syncing but keep the data they have.")
        }
        .alert("Replace the data on this phone?", isPresented: Binding(
            get: { engine.switching != nil }, set: { if !$0 { engine.switching = nil } }), presenting: engine.switching) { session in
            Button("Replace", role: .destructive) { Task { await engine.confirmSwitch(to: session) } }
            Button("Cancel", role: .cancel) {}
        } message: { session in
            Text(switchMessage(session))
        }
    }

    @ViewBuilder private var problems: some View {
        if case .failed(let message) = engine.status {
            Text(message).foregroundStyle(Theme.error)
        }
        if engine.refused > 0 {
            Text("\(engine.refused) item\(engine.refused == 1 ? "" : "s") couldn't be uploaded. They're safe on this phone.")
                .foregroundStyle(Theme.error)
        }
    }

    private func switchMessage(_ session: CloudSession) -> String {
        let unsaved = engine.unsavedChanges
        return "This phone holds another account's data. Continuing as \(session.email.isEmpty ? "another username" : session.email) removes it from this phone. Its cloud copy stays."
            + (unsaved == 0 ? "" : " \(unsaved) change\(unsaved == 1 ? " hasn't" : "s haven't") been uploaded and would be lost.")
    }
}
