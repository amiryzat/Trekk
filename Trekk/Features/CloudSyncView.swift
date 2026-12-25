import SwiftData
import SwiftUI

struct CloudSyncView: View {
    @State private var engine = SyncEngine.shared
    @Query private var profiles: [ProfileModel]
    @State private var isAsking = false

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
                    NavigationLink("Account & Security") { AccountSecurityView(engine: engine) }
                    if engine.hasGuestData { Button("Add Data From Before You Signed In") { isAsking = true } }
                }
                    .listRowBackground(Theme.card)
            } else {
                Section {
                    Text("Back up Trekk and see the same data on all your phones.").foregroundStyle(Theme.muted)
                    LoginButtons(engine: engine)
                    problems
                } footer: {
                    Text("Accounts with the same name on two phones become one, so check your balances after the first sync.")
                }
                .listRowBackground(Theme.card)
            }
        }
        .font(Theme.font(.body))
        .themedForm()
        .modifier(GuestDataQuestion(engine: engine, isAsking: $isAsking))
        .navigationTitle("Backup & Sync")
        .navigationBarTitleDisplayMode(.inline)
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

/// In Account & Security. AppView shows the login page afterwards.
struct SignOutButton: View {
    let engine: SyncEngine
    @State private var isAsking = false
    @State private var isLeaving = false

    var body: some View {
        Button(role: .destructive) { isAsking = true } label: {
            HStack {
                Text(isLeaving ? "Backing up…" : "Sign Out")
                Spacer()
                if isLeaving { ProgressView() }
            }
            .contentShape(.rect)
        }
        .disabled(isLeaving)
        .alert("Sign out of Trekk?", isPresented: $isAsking) {
            Button("Sign Out", role: .destructive) {
                isLeaving = true
                Task { await engine.signOut(); isLeaving = false }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your data stays in your account and opens again when you sign in."
                 + (engine.email?.isEmpty == true ? "\n\nMake sure you know your password. There's no email to reset it with." : ""))
        }
    }
}

/// Asked once after signing in, and again from Backup & Sync. Never copied without an answer.
struct GuestDataQuestion: ViewModifier {
    let engine: SyncEngine
    @Binding var isAsking: Bool
    var onDone: () -> Void = {}
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .alert("Add the data on this phone?", isPresented: $isAsking) {
                Button("Add to My Account") {
                    problem = engine.addGuestData()
                    if problem == nil { onDone() }
                }
                Button("Keep Separate", role: .cancel, action: onDone)
            } message: { Text(engine.guestQuestion) }
            .alert("Couldn't add it", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", action: onDone)
            } message: { Text(problem ?? "") }
    }
}
