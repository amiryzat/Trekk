import AuthenticationServices
import SwiftUI

/// Signing in, signing up and a forgotten password: everything about who uses Trekk happens here, before Home.
/// One thing at a time. The pages slide, and the main button stays where the thumb is and rides up with the keyboard.
/// A new account starts with an email once `login_options` says that codes can be sent; until then with a username.
struct WelcomeView: View {
    private enum Step { case start, email, logIn, create, code, details, newPassword, username }
    private enum Field { case email, name, password, repeated, code }

    let engine: SyncEngine
    let onDone: () -> Void
    @State private var step = Step.start
    @State private var isForward = true
    @State private var email = ""
    @State private var name = ""
    @State private var password = ""
    @State private var repeated = ""
    @State private var code = ""
    @State private var waiting: WaitingCode?
    @State private var isRecovering = false
    /// Signed in by a code, but not kept until a username or a new password is chosen.
    @State private var fresh: CloudSession?
    @State private var isFree: Bool?
    @State private var isWorking = false
    @State private var problem: String?
    /// Good news under the log-in fields, such as a changed password.
    @State private var note: String?
    @State private var isAskingAboutGuestData = false
    /// Opened with an account just made here: a first sync that fails must not keep a new person outside.
    @State private var isNewAccount = false
    /// How much of the page the keyboard covers, and how much is under the home indicator anyway.
    @State private var keyboard: CGFloat = 0
    /// Room for the title and its line below the logo.
    @ScaledMetric private var wordsHeight: CGFloat = 110
    @State private var bottomInset: CGFloat = 0
    /// Ticks while an email can't be sent again yet.
    @State private var time = Date.now
    @State private var hiding: Task<Void, Never>?
    @FocusState private var focus: Field?
    @Environment(\.webAuthenticationSession) private var browser
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isBusy: Bool { isWorking || engine.status == .syncing }
    private var isReady: Bool {
        switch step {
        case .start: true
        case .email: !email.isEmpty
        case .code: needsCode ? code.count == WaitingCode.length : secondsLeft == 0
        case .username: !name.isEmpty
        case .logIn: !name.isEmpty && !password.isEmpty
        case .create, .details: !name.isEmpty && !password.isEmpty && !repeated.isEmpty
        case .newPassword: !password.isEmpty && !repeated.isEmpty
        }
    }

    /// A reset email always has a link. The code is in it once the email texts are set up, as for new accounts.
    private var needsCode: Bool { !isRecovering || engine.options.emailCodes }
    private var canGoBack: Bool { step != .start && step != .username }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: goBack) {
                Image(systemName: "chevron.left").font(Theme.font(.title3, weight: .semibold)).frame(width: 44, height: 44, alignment: .leading)
            }
            .buttonStyle(.press)
            .foregroundStyle(Theme.text)
            .accessibilityLabel("Back")
            .opacity(canGoBack ? 1 : 0)
            .disabled(!canGoBack || isBusy)
            .accessibilityHidden(!canGoBack)
            .frame(maxWidth: .infinity, alignment: .leading)
            ZStack {
                switch step {
                case .start: start.transition(slide)
                case .email: page(isRecovering ? "Forgot your password?" : "What's your email?") { emailField }.transition(slide)
                case .logIn, .create: page(step == .create ? "Create account" : "Welcome back") { loginFields }.transition(slide)
                case .code: page(isRecovering ? "Check your email" : "Enter the code") { codeField }.transition(slide)
                case .details: page("Almost done") { detailFields }.transition(slide)
                case .newPassword: page("New password") { newPasswordFields }.transition(slide)
                case .username: page("Choose a username") { usernameField }.transition(slide)
                }
            }
            .frame(maxHeight: .infinity)
            buttons
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
        .ignoresSafeArea(.keyboard)
        .mainTabBackground()
        .task {
            if engine.person == .withoutUsername { return proceed() }
            // Trekk was closed while the email was on its way, for example to read it.
            if !isWorking, let left = WaitingCode.stored, left.isRecovering || engine.options.emailCodes {
                waiting = left
                email = left.email
                isRecovering = left.isRecovering
                go(.code)
            } else if let page = engine.wantsLogin { open(page) }
            await engine.checkLoginOptions()
        }
        .task(id: waiting) {
            time = .now
            while secondsLeft > 0 {
                guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                time = .now
            }
        }
        .onChange(of: engine.resetLink, initial: true) { _, link in if let link { openReset(link) } }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            hiding?.cancel()
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            withAnimation(keyboardMovement) { keyboard = frame?.height ?? 0 }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            guard focus != nil else { return withAnimation(keyboardMovement) { keyboard = 0 } }
            // iOS swaps the keyboard for the password one, and that comes right back. The button waits for it.
            hiding = Task {
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { withAnimation(keyboardMovement) { keyboard = 0 } }
            }
        }
        .modifier(GuestDataQuestion(engine: engine, isAsking: $isAskingAboutGuestData) {
            engine.offersGuestData = false
            onDone()
        })
        .onChange(of: engine.status) { _, status in
            if case .failed(let message) = status { withAnimation(movement) { problem = message } }
        }
        .onChange(of: engine.isSigningIn) { _, isSigningIn in if !isSigningIn { proceed() } }
        .onChange(of: engine.takenUsername) { _, _ in proceed() }
        .onChange(of: engine.isLoggedIn) { _, isLoggedIn in
            guard isLoggedIn, step != .username else { return }
            WaitingCode.stored = nil
            go(.start, back: true)
            AccessibilityNotification.Announcement("Getting your data").post()
        }
    }

    // MARK: Pages

    private var start: some View {
        GeometryReader { page in
            ScrollView {
                VStack(spacing: 8) {
                    LogoDotsView().frame(height: min(320, max(100, page.size.height - wordsHeight)))
                    Spacer(minLength: 0)
                    Text(title)
                        .font(Theme.font(.largeTitle, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle)
                        .font(Theme.font(.body))
                        .foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: page.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
        }
    }

    private var title: String {
        engine.isLoggedIn ? (!isBusy ? "Almost there" : isNewAccount ? "Setting up your account…" : "Getting your data…") : engine.signedOut ? "Welcome back" : "Trekk"
    }

    private var subtitle: String {
        if engine.isLoggedIn { return isBusy ? "This takes a moment." : "You're signed in, but your data isn't here yet." }
        guard engine.signedOut else { return "Know where your money goes." }
        let count = engine.unsavedChanges
        return count == 0 ? "Your data is safe. Sign in to open it."
            : "Your data is safe. \(count) change\(count == 1 ? "" : "s") will upload when you sign in."
    }

    private func page(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(Theme.font(.largeTitle, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.vertical, 12)
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(!isBusy)  // disabled fields would send the keyboard away, also after a mistake
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    @ViewBuilder private var emailField: some View {
        field("envelope") {
            ClearableTextField(title: "Email", text: $email)
                .usernameKeyboard(.emailAddress)
                .focused($focus, equals: .email)
                .submitLabel(.continue)
                .onSubmit(submit)
        }
        if isRecovering { line("An account without an email can't be reset this way.") }
        if let meant = EmailAddress.suggestion(email) {
            Button { email = meant } label: { Text("Did you mean \(Text(meant).foregroundStyle(Theme.apricot).fontWeight(.semibold))?") }
                .buttonStyle(.press)
                .font(Theme.font(.subheadline))
                .foregroundStyle(Theme.muted)
                .frame(minHeight: 32)
        }
        if !isRecovering { smallLink("Log in instead") { go(.logIn) } }
    }

    @ViewBuilder private var codeField: some View {
        line(!isRecovering ? "We sent it to \(email)." : "If \(email) has an account, an email is on its way. Open the link in it on this phone\(needsCode ? ", or enter the code" : "").")
        if needsCode { codeBox }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { codeLinks(spacer: true) }
            VStack(alignment: .leading, spacing: 0) { codeLinks(spacer: false) }
        }
    }

    private var codeBox: some View {
        field("number") {
            TextField("6-digit code", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .monospacedDigit()
                .focused($focus, equals: .code)
        }
        .onChange(of: code) { _, typed in
            // A pasted code can have spaces or a dash in it.
            let digits = String(typed.filter { $0.isASCII && $0.isNumber }.prefix(WaitingCode.length))
            if digits != typed { code = digits } else if digits.count == WaitingCode.length { submit() }
        }
    }

    @ViewBuilder private func codeLinks(spacer: Bool) -> some View {
        smallLink("Change email", action: goBack)
        if spacer { Spacer(minLength: 12) }
        if needsCode {
            smallLink(secondsLeft > 0 ? "Send again in \(clock)" : isRecovering ? "Send again" : "Send a new code", action: sendCode)
                .monospacedDigit()
                .disabled(secondsLeft > 0)
        }
    }

    private var secondsLeft: Int { waiting?.secondsLeft(at: time) ?? 0 }
    private var clock: String { "0:\(secondsLeft < 10 ? "0" : "")\(secondsLeft)" }

    @ViewBuilder private var loginFields: some View {
        let isNew = step == .create
        field("person") {
            ClearableTextField(title: isNew ? "Username" : "Username or email", text: $name)
                .usernameKeyboard(isNew ? .asciiCapable : .emailAddress)
                .focused($focus, equals: .name)
                .submitLabel(.next)
                .onSubmit { focus = .password }
        }
        field("lock") {
            PasswordField(title: "Password", text: $password, isNew: isNew, returnKey: isNew ? .next : .go) { if isNew { focus = .repeated } else { submit() } }
                .focused($focus, equals: .password)
        }
        if isNew {
            repeatedField.transition(.opacity)
            line("Keep it safe. There's no email to reset it with.").transition(.opacity)
            smallLink("Log in instead") { go(.logIn) }
        } else {
            if let note { Text(note).font(Theme.font(.subheadline)).foregroundStyle(Theme.muted) }
            ViewThatFits(in: .horizontal) {
                HStack { logInLinks(spacer: true) }
                VStack(alignment: .leading, spacing: 4) { logInLinks(spacer: false) }
            }
            .transition(.opacity)
        }
    }

    /// In the form and not at the bottom, where the keyboard hid "Create account" from everyone who needed it.
    @ViewBuilder private func logInLinks(spacer: Bool) -> some View {
        smallLink("Create account") { startCreating() }
        if spacer { Spacer(minLength: 12) }
        smallLink("Forgot password?") {
            if name.contains("@") { email = name }
            isRecovering = true
            go(.email)
        }
    }

    @ViewBuilder private var usernameField: some View {
        field("person") {
            ClearableTextField(title: "Username", text: $name)
                .usernameKeyboard()
                .focused($focus, equals: .name)
                .submitLabel(.continue)
                .onSubmit(submit)
        }
        UsernameAnswer(name: name, isFree: $isFree) { await engine.isFree($0) }
        if problem != nil {
            smallLink("Not now") {
                engine.skipUsername()
                proceed()
            }
        }
    }

    @ViewBuilder private var detailFields: some View {
        field("person") {
            ClearableTextField(title: "Username", text: $name)
                .usernameKeyboard()
                .focused($focus, equals: .name)
                .submitLabel(.next)
                .onSubmit { focus = .password }
        }
        UsernameAnswer(name: name, isFree: $isFree) { await engine.isFree($0, for: fresh) }
        newPasswordFields
    }

    @ViewBuilder private var newPasswordFields: some View {
        field("lock") {
            PasswordField(title: "Password", text: $password, isNew: true) { focus = .repeated }
                .focused($focus, equals: .password)
        }
        repeatedField
    }

    @ViewBuilder private var repeatedField: some View {
        PasswordLength(password: password)
        field("lock") {
            PasswordField(title: "Repeat password", text: $repeated, isNew: true, returnKey: .go, onSubmit: submit)
                .focused($focus, equals: .repeated)
        }
    }

    private func line(_ text: String) -> some View {
        Text(text).font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
    }

    private func smallLink(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.press)
            .font(Theme.font(.subheadline))
            .foregroundStyle(Theme.muted)
            .frame(minHeight: 32)
            .disabled(isBusy)
    }

    private func field(_ symbol: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.muted).frame(width: 22).accessibilityHidden(true)
            content()
        }
        .font(Theme.font(.body))
        .padding(.horizontal, 18)
        .frame(minHeight: 54)
        .card(radius: 27)
    }

    // MARK: Buttons

    private var buttons: some View {
        VStack(spacing: 12) {
            if let problem, !isBusy {
                Text(problem)
                    .font(Theme.font(.subheadline))
                    .foregroundStyle(Theme.error)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                    .transition(.opacity)
            }
            if !(engine.isLoggedIn && isBusy) {
                if step == .start, !engine.isLoggedIn {
                    VStack(spacing: 12) {
                        providerButton("Continue with Google", "google") { Image(.googleG).resizable().frame(width: 20, height: 20) }
                        if engine.options.apple { providerButton("Continue with Apple", "apple") { Image(systemName: "apple.logo") } }
                    }
                    .transition(.asymmetric(insertion: reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity),
                                            removal: .opacity.animation(reduceMotion ? nil : .easeOut(duration: 0.12))))
                }
                if step != .start || engine.isLoggedIn { main } else if engine.passwordLoginIsOn != false {
                    pillButton("Create Account", action: startCreating)
                    pillButton("Log In") { go(.logIn) }
                }
                if step == .start { guestLink }
            }
            Color.clear.frame(height: max(0, keyboard - bottomInset - 12))
        }
        .padding(.top, step == .start ? 24 : 16)
    }

    private func pillButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { pill(fill: Theme.raised, ink: Theme.text) { Text(title) } }
            .buttonStyle(.press)
            .disabled(isBusy)
    }

    /// The only way to Home without a login, and only on the first page.
    private var guestLink: some View {
        VStack(spacing: 0) {
            Button(engine.isLoggedIn ? "Continue, sync later" : engine.wantsLogin != nil ? "Not now" : "Continue without an account") {
                if !engine.isLoggedIn, engine.wantsLogin == nil { engine.startWithoutAccount() }
                onDone()
            }
            .font(Theme.font(.subheadline, weight: .semibold))
            .foregroundStyle(Theme.text)
            .frame(minHeight: 44)
            .buttonStyle(.press)
            .disabled(isBusy)
            if !engine.isLoggedIn {
                Text("Signing in keeps a copy of your data in your account.").font(Theme.font(.footnote)).foregroundStyle(Theme.muted)
            }
        }
        .multilineTextAlignment(.center)
    }

    private func providerButton(_ title: String, _ provider: String, @ViewBuilder logo: () -> some View) -> some View {
        Button { logIn(with: provider) } label: {
            pill(fill: Theme.text, ink: Theme.canvas) {
                if isBusy { ProgressView().tint(Theme.canvas) } else { logo() }
                Text(title)
            }
        }
        .buttonStyle(.press)
        .disabled(isBusy)
    }

    private var mainTitle: String {
        switch step {
        case .start where engine.isLoggedIn: "Try Again"
        case .email where isRecovering: "Send Reset Email"
        case .code where !needsCode: secondsLeft > 0 ? "Send Again in \(clock)" : "Send Again"
        case .start, .email, .code, .username: "Continue"
        case .logIn: "Log In"
        case .create, .details: "Create Account"
        case .newPassword: "Save Password"
        }
    }

    /// The same button on every form, so it never leaves.
    private var main: some View {
        Button(action: submit) {
            pill(fill: Theme.actionFill, ink: Theme.onAction) {
                if isBusy { ProgressView().tint(Theme.onAction) }
                Text(mainTitle).contentTransition(.opacity).monospacedDigit()
            }
        }
        .buttonStyle(.press)
        .disabled(isBusy || !isReady)
        .animation(movement, value: isReady)
    }

    private func pill(fill: Color, ink: Color, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 10, content: content)
            .font(Theme.font(.headline, weight: .semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(fill, in: .capsule)
    }

    // MARK: Moving

    private var movement: Animation? { reduceMotion ? nil : .smooth(duration: 0.42) }

    /// The curve the keyboard itself moves on, measured on iOS 27: 0.27 s, a little shorter because it starts first.
    private var keyboardMovement: Animation? { reduceMotion ? nil : .spring(duration: 0.24, bounce: 0) }

    private var slide: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: isForward ? .trailing : .leading).combined(with: .opacity),
                                              removal: .move(edge: isForward ? .leading : .trailing).combined(with: .opacity))
    }

    private func go(_ next: Step, back: Bool = false) {
        guard next != step else { return }
        guard isForward != back else {
            // The page that leaves has to know the direction before it starts.
            isForward = !back
            return DispatchQueue.main.async { move(to: next) }
        }
        move(to: next)
    }

    private func move(to next: Step) {
        // Together, so the page, the button and the keyboard move as one.
        withAnimation(movement) {
            step = next
            problem = nil
            repeated = ""
            code = ""
            password = ""
            note = nil
            if [.start, .logIn, .create].contains(next) { isRecovering = false; fresh = nil }
        }
        focus = switch next {
        case .start: nil
        case .email: .email
        case .code: needsCode ? .code : nil
        case .newPassword: .password
        case .username: .name
        case .logIn, .create, .details: name.isEmpty ? .name : .password
        }
    }

    private func goBack() {
        if engine.isLoggedIn { return onDone() }  // a reset link, opened while signed in
        switch step {
        case .code: WaitingCode.stored = nil; go(.email, back: true)
        case .email where isRecovering: go(.logIn, back: true)
        case .newPassword: go(.logIn, back: true)
        default: go(.start, back: true)
        }
    }

    private func open(_ page: SyncEngine.LoginPage) {
        if page == .create { startCreating() } else { go(.logIn) }
    }

    private func startCreating() {
        isRecovering = false
        go(engine.options.emailCodes ? .email : .create)
    }

    /// The next thing after a login: fetch, a username, the question about guest data, Home.
    private func proceed() {
        guard engine.isLoggedIn else { return }
        if case .failed = engine.status, !isNewAccount { return }  // Try Again, or go on without
        if engine.needsUsername {
            if name.isEmpty || engine.takenUsername != nil { name = engine.takenUsername ?? Username.suggestion(email: engine.email) }
            go(.username)
            if let taken = engine.takenUsername {
                DispatchQueue.main.async { problem = "Someone else already has “\(taken)”. Choose another one." }
            }
        } else if engine.offersGuestData { isAskingAboutGuestData = true } else { onDone() }
    }

    // MARK: Actions

    private func logIn(with provider: String) {
        problem = nil
        Task {
            await engine.logIn(with: provider) { url in
                try await browser.authenticate(using: url, callback: .customScheme(CloudConfig.scheme), additionalHeaderFields: [:])
            }
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        isWorking = true
        problem = nil
        Task {
            do { try await work() } catch {
                withAnimation(movement) { problem = (error as? CloudError)?.message ?? "That didn't work. Try again." }
                if step == .code { code = ""; focus = .code }
            }
            isWorking = false
        }
    }

    private func submit() {
        guard isReady, !isBusy else { return }
        if engine.isLoggedIn, step == .start { Task { await engine.sync(); proceed() }; return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        switch step {
        case .start: break
        case .username:
            isWorking = true
            Task {
                let answer = await engine.saveUsername(name)
                isWorking = false
                withAnimation(movement) { problem = answer }
                if answer == nil { proceed() }
            }
        case .email:
            guard EmailAddress.isValid(email) else { return withAnimation(movement) { problem = PasswordProblem.emailInvalid.message } }
            // Back and forth with the same address: the code that is on its way still works.
            if let waiting, waiting.email == EmailAddress.clean(email), waiting.isRecovering == isRecovering, waiting.secondsLeft(at: .now) > 0 {
                WaitingCode.stored = waiting
                go(.code)
            } else { sendCode() }
        case .code where !needsCode: sendCode()
        case .code:
            run {
                guard let login = try await engine.verify(code, for: email, recovering: isRecovering) else { return }
                WaitingCode.stored = nil
                waiting = nil
                fresh = login
                if !isRecovering { self.name = Username.suggestion(email: email) }
                if isRecovering { return go(.newPassword) }
                isNewAccount = true
                go(.details)
            }
        case .logIn: Task { await engine.logIn(name: name, password: password) }
        case .create:
            guard checkPassword(username: name) else { return }
            isNewAccount = true
            Task { await engine.signUp(username: name, password: password) }
        case .details: if checkPassword(username: name) { finish() }
        case .newPassword:
            guard let fresh, checkPassword(username: "") else { return }
            run {
                try await engine.resetPassword(fresh, to: password)
                if engine.isLoggedIn { return onDone() }
                self.name = fresh.email
                focus = nil
                go(.logIn, back: true)
                DispatchQueue.main.async { note = "Password changed. Log in with the new one." }
                // The page that leaves also has a password field, and would take the keyboard with it.
                try? await Task.sleep(for: .milliseconds(500))
                if step == .logIn, focus == nil { focus = .password }
            }
        }
    }

    private func checkPassword(username: String) -> Bool {
        withAnimation(movement) {
            problem = (step == .newPassword ? nil : Username.problem(username))
                ?? PasswordRules.problem(password, repeated: repeated, username: username, email: fresh?.email ?? "")
        }
        return problem == nil
    }

    private func sendCode() {
        email = EmailAddress.clean(email)
        run {
            var verifier: String?
            if isRecovering { verifier = try await engine.sendReset(to: email) } else { try await engine.sendCode(to: email) }
            waiting = WaitingCode(email: email, sentAt: .now, isRecovering: isRecovering, verifier: verifier)
            WaitingCode.stored = waiting
            go(.code)
        }
    }

    /// From the email. Only works for a reset asked for on this phone.
    private func openReset(_ link: URL) {
        engine.resetLink = nil
        guard let left = WaitingCode.stored, left.isRecovering, let verifier = left.verifier else {
            if step == .start, engine.person != .nobody, engine.wantsLogin == nil { onDone() }
            return
        }
        waiting = left
        email = left.email
        isRecovering = true
        run {
            do {
                fresh = try await engine.openReset(link, verifier: verifier)
                WaitingCode.stored = nil
                waiting = nil
                go(.newPassword)
            } catch CloudError.offline { throw CloudError.offline } catch {
                // What is stored stays: this may be the link of an earlier email, and the newest still has to work.
                waiting = nil
                go(.email)
                DispatchQueue.main.async { problem = "That link has expired or was already used. Send a new one." }
            }
        }
    }

    private func finish() {
        guard let fresh else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        run { try await engine.finish(fresh, username: name, password: password) }
    }
}

/// Where a code was sent, so Trekk can be left to read it. Never the code.
private struct WaitingCode: Codable, Equatable {
    static let length = 6
    private static let key = "trekk.login.waiting"

    var email: String
    var sentAt: Date
    var isRecovering: Bool
    /// What the link in a reset email needs. Useless without that email.
    var verifier: String?

    /// The server sends one a minute.
    func secondsLeft(at now: Date) -> Int { min(60, max(0, 60 - Int(now.timeIntervalSince(sentAt)))) }

    /// Codes work for ten minutes, a reset for as long as the server allows, at most an hour.
    static var stored: WaitingCode? {
        get {
            let one = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
            return one.flatMap { abs($0.sentAt.timeIntervalSinceNow) < ($0.isRecovering ? 3600 : 600) ? $0 : nil }
        }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: key) }
    }
}

/// Length is the only rule, so this says how far along it is.
struct PasswordLength: View {
    let password: String

    var body: some View {
        let count = PasswordRules.length(password)
        Text(count >= PasswordRules.minimum ? "Long enough" : "\(count) of \(PasswordRules.minimum)")
            .font(Theme.font(.footnote))
            .monospacedDigit()
            .foregroundStyle(count >= PasswordRules.minimum ? Theme.income : Theme.muted)
            .accessibilityLabel(count >= PasswordRules.minimum ? "Long enough" : "\(count) of at least \(PasswordRules.minimum) characters")
    }
}

/// Whether a username can still be had, while it is typed. Says nothing when the server doesn't.
struct UsernameAnswer: View {
    let name: String
    @Binding var isFree: Bool?
    let ask: (String) async -> Bool?

    var body: some View {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        Group {
            if name.isEmpty { Text("3 to 20 letters, numbers, dots or underscores").foregroundStyle(Theme.muted)
            } else if let problem = Username.problem(name) { Text(problem).foregroundStyle(Theme.muted)
            } else if let isFree { Text(isFree ? "Available" : "Taken").foregroundStyle(isFree ? Theme.income : Theme.error)
            } else { Text(" ") }
        }
        .font(Theme.font(.footnote))
        .task(id: name) {
            isFree = nil
            guard Username.problem(name) == nil, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            let answer = await ask(name)
            if !Task.isCancelled { isFree = answer }
        }
    }
}

/// Dashes that gather into the logo. The logo by itself with Reduce Motion.
struct LogoDotsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { time in
            Canvas { context, size in
                let dashes = reduceMotion ? LogoDots.shared.still : LogoDots.shared.dashes(at: time.date.timeIntervalSince(start))
                let half = min(size.width, size.height) / 2
                let style = StrokeStyle(lineWidth: half * 0.013, lineCap: .round)
                for dash in dashes {
                    let x = size.width / 2 + dash.x * half, y = size.height / 2 + dash.y * half
                    let dx = cos(dash.angle) * dash.length * half / 2, dy = sin(dash.angle) * dash.length * half / 2
                    context.stroke(Path { $0.move(to: CGPoint(x: x - dx, y: y - dy)); $0.addLine(to: CGPoint(x: x + dx, y: y + dy)) },
                                   with: .color(Theme.text.opacity(dash.alpha)), style: style)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The logo. The same shape is in AppIcon.icon and Android's ic_trekk.
struct TrekkMark: Shape {
    func path(in rect: CGRect) -> Path {
        // Arms measured from the original artwork: the upright is slightly wider than the crossbar.
        let left = rect.width * 0.396, right = rect.width - left
        let top = rect.height * 0.4051, bottom = rect.height - top
        var path = Path()
        path.move(to: CGPoint(x: left, y: 0))
        path.addLine(to: CGPoint(x: right, y: 0))
        path.addLine(to: CGPoint(x: right, y: top))
        path.addLine(to: CGPoint(x: rect.width, y: top))
        path.addLine(to: CGPoint(x: rect.width, y: bottom))
        let k = 0.5523  // how far a curve's handles reach to draw a quarter circle
        path.addCurve(to: CGPoint(x: right, y: rect.height),
                      control1: CGPoint(x: rect.width - left * k, y: bottom),
                      control2: CGPoint(x: right, y: rect.height - top * k))
        path.addLine(to: CGPoint(x: left, y: rect.height))
        path.addLine(to: CGPoint(x: left, y: bottom))
        path.addLine(to: CGPoint(x: 0, y: bottom))
        path.addLine(to: CGPoint(x: 0, y: top))
        path.addCurve(to: CGPoint(x: left, y: 0),
                      control1: CGPoint(x: left * k, y: top),
                      control2: CGPoint(x: left, y: top * k))
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}
