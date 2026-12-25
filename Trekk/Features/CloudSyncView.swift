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
                    SignOutButton(engine: engine)
                } footer: {
                    Text("Backs up everything first. You get it back when you sign in again.")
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
        .modifier(ReplaceDataQuestion(engine: engine))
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
}

/// Asked when another account logs in while this phone still holds changes that were never uploaded. Otherwise it just switches.
struct ReplaceDataQuestion: ViewModifier {
    let engine: SyncEngine

    func body(content: Content) -> some View {
        content.alert("Not everything is backed up", isPresented: Binding(
            get: { engine.switching != nil }, set: { if !$0 { engine.switching = nil } }), presenting: engine.switching) { session in
            Button("Continue Anyway", role: .destructive) { Task { await engine.confirmSwitch(to: session) } }
            Button("Cancel", role: .cancel) {}
        } message: { session in
            Text(engine.switchMessage(session))
        }
    }
}

/// In Profile and Backup & Sync. RootView shows the login page afterwards.
struct SignOutButton: View {
    let engine: SyncEngine
    @State private var isAsking = false
    @State private var isLeaving = false
    /// Changes that couldn't be backed up.
    @State private var left = 0

    var body: some View {
        Button(role: .destructive) { isAsking = true } label: {
            HStack {
                Text(isLeaving ? "Backing up…" : "Sign Out")
                if isLeaving {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(isLeaving)
        .alert("Sign out of Trekk?", isPresented: $isAsking) {
            Button("Sign Out", role: .destructive) { signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Trekk backs up everything to your account first. You get it all back when you sign in again. Payments from your bank alerts are still logged."
                 + (engine.email?.isEmpty == true ? "\n\nMake sure you know your password. There's no email to reset it with." : ""))
        }
        .alert("Not everything is backed up", isPresented: Binding(get: { left > 0 }, set: { if !$0 { left = 0 } })) {
            Button("Try Again") { signOut() }
            Button("Sign Out Anyway", role: .destructive) { signOut(anyway: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(left) change\(left == 1 ? "" : "s") couldn't reach your account. If you sign out now, they stay locked on this phone and are backed up when you sign in here again.")
        }
    }

    private func signOut(anyway: Bool = false) {
        isLeaving = true
        Task {
            left = await engine.signOut(anyway: anyway)
            isLeaving = false
        }
    }
}
