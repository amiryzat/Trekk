import SwiftData
import SwiftUI

struct CloudSyncView: View {
    let repository: Repository
    @State private var engine = SyncEngine.shared
    @Query private var profiles: [ProfileModel]
    @State private var isAsking = false

    var body: some View {
        Form {
            if let email = engine.email {
                Section {
                    LabeledContent("Account", value: email.isEmpty ? engine.typedEmail ?? "Username and password" : email)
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
                    Text("Trekk syncs after each change and when you open it. It also works offline.").foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)
                Section {
                    NavigationLink("Profile") { ProfileView(repository: repository) }
                    if engine.hasGuestData { Button("Add Data From Before You Signed In") { isAsking = true } }
                }
                    .listRowBackground(Theme.card)
            } else {
                Section {
                    Text("Your login expired. Sign in again to keep syncing.").foregroundStyle(Theme.muted)
                    Button("Sign In") { engine.wantsLogin = true }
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

/// In Profile. AppView shows the login page afterwards.
struct SignOutButton: View {
    let engine: SyncEngine
    @State private var isAsking = false
    @State private var isLeaving = false

    var body: some View {
        Button { isAsking = true } label: {
            HStack(spacing: 8) {
                if isLeaving { ProgressView() }
                Text(isLeaving ? "Backing up…" : "Sign Out")
            }
            .font(Theme.font(.body, weight: .semibold)).foregroundStyle(Theme.apricot)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Theme.amberWash, in: .capsule).contentShape(.capsule)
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
                 + (engine.email?.isEmpty == true ? "\n\nMake sure you know your password. It can't be reset by email yet." : ""))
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
