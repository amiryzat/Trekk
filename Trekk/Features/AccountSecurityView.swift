import AuthenticationServices
import LocalAuthentication
import SwiftData
import SwiftUI

/// Who is signed in and with what. Opened from Profile while logged in. What the server isn't set up for yet stays out
/// of sight (`LoginOptions`).
struct AccountSecurityView: View {
    @State var engine = SyncEngine.shared
    @Query private var profiles: [ProfileModel]
    @State private var info: LoginInfo?
    @State private var hasFailed = false
    @State private var isWorking = false
    @State private var problem: String?
    @State private var note: String?
    @State private var settingPassword = false
    @State private var changingEmail = false
    @State private var verifying = false
    @State private var disconnecting: String?
    @State private var confirmingDelete = false
    @Environment(\.webAuthenticationSession) private var browser
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if let problem { message(problem, Theme.error) } else if let note { message(note, Theme.muted) }
                SettingsGroup("Account") {
                    NavigationLink { EditUsernameView(engine: engine) } label: { row("person", "Username", profiles.first?.username ?? "None") }
                    emailRow
                }
                SettingsGroup("Sign-in methods") {
                    if let info {
                        Button { note = nil; settingPassword = true } label: {
                            row("lock", info.hasPassword ? "Change Password" : "Create Password", info.hasPassword ? "On" : "Off")
                        }
                        .disabled(engine.passwordLoginIsOn == false)
                        provider("google", "Google", "globe", info)
                        if engine.options.apple { provider("apple", "Apple", "apple.logo", info) }
                        if engine.options.emailCodes, engine.email?.isEmpty == false { row("envelope.badge", "Email code", "On") }
                    } else if hasFailed {
                        Button { Task { await load() } } label: { row("arrow.clockwise", "Try Again", "Couldn't reach the server") }
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 68)
                    }
                }
                SettingsGroup("") { SignOutButton(engine: engine).foregroundStyle(Theme.error).padding(.horizontal, 14).frame(minHeight: 54) }
                VStack(alignment: .leading, spacing: 8) {
                    SettingsGroup("") {
                        Button { confirmingDelete = true } label: {
                            Text("Delete Account").foregroundStyle(Theme.error).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                                .padding(.horizontal, 14).contentShape(.rect)
                        }
                        .confirmationDialog("Delete your account and cloud data?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) {
                                Task { if await ownerConfirmed("delete your Trekk account") { await engine.deleteAccount() } }
                            }
                        } message: {
                            Text("This can't be undone. Your other phones stop syncing but keep the data they have.")
                        }
                    }
                    Text("Removes everything Trekk stored online. The data on this phone stays, and your next account can take it over.")
                        .font(Theme.font(.footnote)).foregroundStyle(Theme.muted).padding(.horizontal, 14)
                }
            }
            .buttonStyle(.press)
            .disabled(isWorking)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .font(Theme.font(.body))
        .themedScroll()
        .navigationTitle("Account & Security")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if isWorking { ToolbarItem(placement: .topBarTrailing) { ProgressView() } } }
        .task { await load() }
        .onChange(of: engine.isLoggedIn) { _, isLoggedIn in if !isLoggedIn { dismiss() } }
        .sheet(isPresented: $settingPassword) {
            NewPasswordView(engine: engine, title: info?.hasPassword == true ? "Change Password" : "Create Password", username: profiles.first?.username ?? "") {
                info?.hasPassword = true
                note = "Password saved. Your other phones will ask you to sign in again."
            }
        }
        .sheet(isPresented: $changingEmail) {
            ChangeEmailView(engine: engine) {
                note = "Your email is now \(engine.email ?? "")."
                Task { await load() }
            }
        }
        .navigationDestination(isPresented: $verifying) {
            VerifyEmailView(engine: engine) { Task { await load() } }
        }
        .confirmationDialog("Disconnect \(disconnecting == "apple" ? "Apple" : "Google")?", isPresented: Binding(
            get: { disconnecting != nil }, set: { if !$0 { disconnecting = nil } }), titleVisibility: .visible, presenting: disconnecting) { provider in
            Button("Disconnect", role: .destructive) { change("disconnect it") { if let info { try await engine.disconnect(provider, from: info) } } }
        } message: { provider in
            Text("If it uses the same email address as this account, signing in with it connects it again.")
        }
    }

    @ViewBuilder private var emailRow: some View {
        let email = engine.email ?? "", typed = engine.typedEmail
        let value = email.isEmpty ? typed.map { "\($0)\nNot verified" } ?? "None" : "\(email) · Verified"
        HStack(spacing: 0) {
            if engine.options.emailCodes {
                Button { note = nil; changingEmail = true } label: { row("envelope", email.isEmpty && typed == nil ? "Add Email" : "Email", value) }
            } else {
                row("envelope", "Email", value)
            }
            if email.isEmpty, typed != nil { action("Verify", "Verify Email", verify) }
        }
    }

    private func verify() {
        problem = nil
        note = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await engine.startVerifying()
                verifying = true
            } catch { problem = (error as? CloudError)?.message ?? "That didn't work. Try again." }
        }
    }

    /// The word at the end of a row.
    private func action(_ title: String, _ label: String, _ work: @escaping () -> Void) -> some View {
        Button(title, action: work)
            .font(Theme.font(.subheadline, weight: .semibold))
            .foregroundStyle(Theme.apricot)
            .frame(minHeight: 44)
            .padding(.trailing, 14)
            .accessibilityLabel(label)
    }

    @ViewBuilder private func provider(_ id: String, _ name: String, _ symbol: String, _ info: LoginInfo) -> some View {
        let isConnected = info.has(id)
        let canChange = engine.options.linking && (!isConnected || info.canDisconnect(id, emailCodes: engine.options.emailCodes))
        HStack(spacing: 0) {
            row(symbol, name, isConnected ? "Connected" : "Not connected")
            if canChange {
                action(isConnected ? "Disconnect" : "Connect", "\(isConnected ? "Disconnect" : "Connect") \(name)") {
                    if isConnected { disconnecting = id } else {
                        change("connect it") {
                            try await engine.connect(id) { url in
                                try await browser.authenticate(using: url, callback: .customScheme(CloudConfig.scheme), additionalHeaderFields: [:])
                            }
                        }
                    }
                }
            }
        }
    }

    private func row(_ symbol: String, _ title: String, _ value: String) -> some View {
        CardRow(symbol: symbol, title: title, subtitle: value, subtitleLines: 2, drawsCard: false)
    }

    private func message(_ text: String, _ color: Color) -> some View {
        Text(text).font(Theme.font(.subheadline)).foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14)
    }

    private func load() async {
        hasFailed = false
        await engine.checkLoginOptions()
        do { info = try await engine.loginInfo() } catch { hasFailed = info == nil }
    }

    private func change(_ what: String, _ work: @escaping () async throws -> Void) {
        problem = nil
        note = nil
        Task {
            guard await ownerConfirmed("\(what)") else { return problem = "Trekk couldn't confirm it's you, so nothing changed." }
            isWorking = true
            do { try await work() } catch CloudError.cancelled {
            } catch { problem = (error as? CloudError)?.message ?? "That didn't work. Try again." }
            await load()
            isWorking = false
        }
    }
}

/// Someone holding an unlocked phone must not be able to take over the account. A phone without a passcode can't ask.
@MainActor func ownerConfirmed(_ what: String) async -> Bool {
    let context = LAContext()
    var problem: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &problem) else {
        return problem?.code == LAError.passcodeNotSet.rawValue
    }
    return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Confirm it's you to \(what).")) == true
}

private struct EditUsernameView: View {
    let engine: SyncEngine
    @Query private var profiles: [ProfileModel]
    @State private var draft: String?
    @State private var isFree: Bool?
    @State private var problem: String?
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    private var stored: String { profiles.first?.username ?? "" }

    var body: some View {
        Form {
            Section {
                ClearableTextField(title: "Username", text: Binding(get: { draft ?? stored }, set: { draft = $0; problem = nil }))
                    .usernameKeyboard()
                    .submitLabel(.done)
                    .onSubmit(save)
                if let problem { Text(problem).foregroundStyle(Theme.error)
                } else if let draft, draft != stored { UsernameAnswer(name: draft, isFree: $isFree) { await engine.isFree($0) } }
            } footer: {
                Text("Nobody else can have it. You can sign in with it and your password.")
            }
            .listRowBackground(Theme.card)
        }
        .font(Theme.font(.body))
        .themedForm()
        .navigationTitle("Username")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isSaving { ProgressView() } else { Button("Save", action: save).disabled(draft == nil || draft == stored) }
            }
        }
    }

    private func save() {
        guard let draft, draft != stored, !isSaving else { return }
        isSaving = true
        Task {
            problem = await engine.saveUsername(draft)
            isSaving = false
            if problem == nil { dismiss() }
        }
    }
}

struct NewPasswordView: View {
    let engine: SyncEngine
    let title: String
    let username: String
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var repeated = ""
    @State private var errorMessage: String?
    @State private var saving = false
    @FocusState private var focus: Int?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PasswordField(title: "New password", text: $password, isNew: true) { focus = 1 }.focused($focus, equals: 0)
                    PasswordField(title: "Repeat new password", text: $repeated, isNew: true, returnKey: .done) { Task { await save() } }
                        .focused($focus, equals: 1)
                    if let errorMessage { Text(errorMessage).foregroundStyle(Theme.error) }
                } footer: {
                    Text("Your other phones will ask you to sign in again.")
                }
                .listRowBackground(Theme.card)
            }
            .font(Theme.font(.body))
            .themedForm()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else { Button("Save") { Task { await save() } } }
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }

    private func save() async {
        errorMessage = PasswordRules.problem(password, repeated: repeated, username: username, email: engine.email ?? "")
        guard errorMessage == nil, !saving else { return }
        saving = true
        defer { saving = false }
        guard await ownerConfirmed("set your Trekk password") else {
            errorMessage = "Trekk couldn't confirm it's you, so the password wasn't changed."
            return
        }
        do {
            try await engine.setPassword(password)
            onSaved()
            dismiss()
        } catch CloudError.rejected { errorMessage = "The server didn't accept that password. Try again."
        } catch CloudError.offline { errorMessage = "Can't reach the server, so the password may not have changed. Try again."
        } catch { errorMessage = (error as? CloudError)?.message ?? "Couldn't set the password. Try again." }
    }
}

/// A code from each address, so neither a stolen phone nor a typing slip can take the account away.
/// An account with only a username has no old address, so there the new one is enough.
private struct ChangeEmailView: View {
    let engine: SyncEngine
    let onSaved: () -> Void
    @State private var new: String
    @State private var old: String
    @State private var isSent = false
    @State private var codes = ["", ""]  // the new address's, the old address's
    @State private var isConfirmed = [false, false]
    @State private var problem: String?
    @State private var isWorking = false
    @Environment(\.dismiss) private var dismiss

    init(engine: SyncEngine, onSaved: @escaping () -> Void) {
        self.engine = engine
        self.onSaved = onSaved
        _old = State(initialValue: engine.email ?? "")
        _new = State(initialValue: engine.typedEmail ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                if isSent {
                    code(0, new)
                    if !old.isEmpty { code(1, old) }
                } else {
                    Section {
                        ClearableTextField(title: "New email", text: $new).usernameKeyboard(.emailAddress).textContentType(.emailAddress)
                        if let meant = EmailAddress.suggestion(new) { Button("Did you mean \(meant)?") { new = meant } }
                    }
                    .listRowBackground(Theme.card)
                }
                if let problem { Section { Text(problem).foregroundStyle(Theme.error) }.listRowBackground(Theme.card) }
            }
            .font(Theme.font(.body))
            .themedForm()
            .navigationTitle(old.isEmpty ? "Add Email" : "Change Email")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isWorking { ProgressView() } else { Button(isSent ? "Save" : "Send Code", action: next).disabled(!isReady) }
                }
            }
            .interactiveDismissDisabled(isWorking)
        }
    }

    private var isReady: Bool {
        isSent ? (codes[0].count == 6 || isConfirmed[0]) && (old.isEmpty || codes[1].count == 6 || isConfirmed[1]) : !new.isEmpty
    }

    private func code(_ index: Int, _ address: String) -> some View {
        Section("Code sent to \(address)") {
            if isConfirmed[index] { Label("Confirmed", systemImage: "checkmark").foregroundStyle(Theme.income) } else {
                TextField("6-digit code", text: $codes[index])
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .monospacedDigit()
                    .onChange(of: codes[index]) { _, typed in
                        let digits = WaitingCode.digits(typed)
                        if digits != typed { codes[index] = digits }
                    }
            }
        }
        .listRowBackground(Theme.card)
    }

    private func next() {
        problem = nil
        new = EmailAddress.clean(new)
        guard EmailAddress.isValid(new) else { return problem = PasswordProblem.emailInvalid.message }
        guard EmailAddress.key(new) != EmailAddress.key(old) else { return problem = "That's already your email." }
        Task {
            if !isSent, !(await ownerConfirmed("change your email")) { return problem = "Trekk couldn't confirm it's you, so nothing changed." }
            isWorking = true
            defer { isWorking = false }
            do {
                if !isSent {
                    try await engine.changeEmail(to: new)
                    isSent = true
                    return
                }
                if old.isEmpty { try await engine.addEmail(new, code: codes[0]) } else {
                    for (index, address) in [new, old].enumerated() where !isConfirmed[index] {
                        let isDone = try await engine.confirmEmailChange(codes[index], for: address)
                        isConfirmed[index] = true
                        if isDone { break }
                    }
                }
                onSaved()
                dismiss()
            } catch { problem = (error as? CloudError)?.message ?? "That didn't work. Try again." }
        }
    }
}

/// Behind Verify, for the address typed at sign-up. Its code is on the way when this opens. Looks like the code page of signing up.
private struct VerifyEmailView: View {
    let engine: SyncEngine
    let onVerified: () -> Void
    @State private var address: String
    @State private var code = ""
    @State private var problem: String?
    @State private var isWorking = false
    @FocusState private var isTyping: Bool
    @Environment(\.dismiss) private var dismiss

    init(engine: SyncEngine, onVerified: @escaping () -> Void) {
        self.engine = engine
        self.onVerified = onVerified
        _address = State(initialValue: engine.typedEmail ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Enter the code").font(Theme.font(.largeTitle, weight: .bold)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Text("We sent it to \(address).").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                HStack(spacing: 12) {
                    Image(systemName: "number").foregroundStyle(Theme.muted).frame(width: 22).accessibilityHidden(true)
                    TextField("6-digit code", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .monospacedDigit()
                        .focused($isTyping)
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 54)
                .card(radius: 27)
                .allowsHitTesting(!isWorking)
                if let problem { Text(problem).font(Theme.font(.subheadline)).foregroundStyle(Theme.error) }
                TimelineView(.periodic(from: .now, by: 1)) { time in
                    let left = engine.verifyCodeSentAt.map { WaitingCode.secondsLeft(since: $0, at: time.date) } ?? 0
                    Button(left > 0 ? "Send again in \(WaitingCode.clock(left))" : "Send a new code") { run { try await engine.sendVerifyCode() } }
                        .buttonStyle(.press)
                        .font(Theme.font(.subheadline))
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                        .frame(minHeight: 44)
                        .disabled(left > 0 || isWorking)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                Button(action: check) {
                    HStack(spacing: 10) {
                        if isWorking { ProgressView().tint(Theme.onAction) }
                        Text("Verify")
                    }
                    .font(Theme.font(.headline, weight: .semibold))
                    .foregroundStyle(Theme.onAction)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Theme.actionFill, in: .capsule)
                }
                .buttonStyle(.press)
                .disabled(code.count < WaitingCode.length || isWorking)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
        .font(Theme.font(.body))
        .themedScroll()
        .navigationTitle("Verify Email")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { isTyping = true }
        .onChange(of: code) { _, typed in
            let digits = WaitingCode.digits(typed)
            if digits != typed { code = digits } else if digits.count == WaitingCode.length { check() }
        }
    }

    private func check() {
        guard code.count == WaitingCode.length else { return }
        run {
            try await engine.verifyEmail(code)
            onVerified()
            dismiss()
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        problem = nil
        Task {
            do { try await work() } catch {
                problem = (error as? CloudError)?.message ?? "That didn't work. Try again."
                code = ""
                isTyping = true
            }
            isWorking = false
        }
    }
}
