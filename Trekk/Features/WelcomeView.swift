import AuthenticationServices
import SwiftUI

/// Signing in, signing up and a forgotten password. Nobody gets to Home without an account.
/// The first page is the sign-in form itself, below the moving logo. The pages slide, and the one main button glides to its
/// place under the fields. Signing up is an email, a password and a username, each on its own page. After the email comes a code, once
/// `login_options` says that codes can be sent.
struct WelcomeView: View {
    private enum Step { case start, email, create, code, password, details, newPassword, username }
    private enum Field { case email, name, password, repeated, code }

    /// How far Home is, behind the logo after a login.
    enum Home { case closed, built, open }

    let engine: SyncEngine
    @Binding var home: Home
    let onDone: () -> Void
    @State private var step = Step.start
    @State private var isForward = true
    @State private var email = ""
    @State private var name = ""
    @State private var password = ""
    @State private var repeated = ""
    @State private var code = ""
    @State private var codeStage = CodeField.Stage.typing
    @State private var waiting: WaitingCode?
    @State private var isRecovering = false
    /// Signed in by a code, but not kept until a username or a new password is chosen.
    @State private var fresh: CloudSession?
    @State private var isFree: Bool?
    @State private var isWorking = false
    /// Google's or Apple's page is open, so the main button has nothing to wait for.
    @State private var isWithProvider = false
    @State private var problem: String?
    /// Good news under the title, such as a changed password.
    @State private var note: String?
    @State private var isAskingAboutGuestData = false
    /// Opened with an account just made here: a first sync that fails must not keep a new person outside.
    @State private var isNewAccount = false
    /// How much of the page the keyboard covers, and how much is under the home indicator anyway.
    @State private var keyboard: CGFloat = 0
    @State private var bottomInset: CGFloat = 0
    /// Ticks while an email can't be sent again yet.
    @State private var time = Date.now
    @State private var hiding: Task<Void, Never>?
    /// The logo on the first page, so that the one in the middle can start from there and at the same moment of its movement.
    @State private var logo = LogoPlace()
    /// Set while the logo has the page to itself, from the login until Home.
    @State private var flight: LogoFlight?
    @State private var isLeaving = false
    /// Just signed in: the page stays as it is until the logo has taken over.
    @State private var isArriving = false
    /// The page has faded behind the logo, so it can change without being seen.
    @State private var isBehind = false
    @FocusState private var focus: Field?
    /// The empty field the button was tapped over.
    @State private var missing: (field: Field, words: String)?
    @Environment(\.webAuthenticationSession) private var browser
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isBusy: Bool { isWorking || engine.status == .syncing }
    private var isReady: Bool {
        switch step {
        case .start: engine.isLoggedIn || !name.isEmpty && !password.isEmpty
        case .email, .create: !email.isEmpty
        case .code: needsCode ? code.count == WaitingCode.length : secondsLeft == 0
        case .username, .details: !name.isEmpty
        case .password, .newPassword: !password.isEmpty && !repeated.isEmpty
        }
    }

    /// A reset email always has a link. The code is in it once the email texts are set up, as for new accounts.
    private var needsCode: Bool { !isRecovering || engine.options.emailCodes }
    private var isCountingDown: Bool { step == .code && !needsCode && !isReady }
    private var canGoBack: Bool { step != .start && step != .username }
    private var hasSignInForm: Bool { !isSignedIn && engine.passwordLoginIsOn != false }
    private var isTyping: Bool { keyboard > 0 }
    /// The field a mistake is about, or nil on a page without fields.
    private var mistaken: Field? {
        guard problem != nil, !isBusy else { return nil }
        if let missing, missing.words == problem { return missing.field }
        return switch step {
        case .start: hasSignInForm ? .password : nil
        case .email, .create: .email
        case .code: needsCode ? .code : nil
        case .username, .details: .name
        case .password, .newPassword: passwordProblem(repeated: password) == nil ? .repeated : .password
        }
    }
    /// Which of the three parts of signing up this is. The code belongs to the email.
    private var signUpPart: Int? {
        switch step {
        case .create: 1
        case .code: isRecovering ? nil : 1
        case .password: 2
        case .details: 3
        default: nil
        }
    }

    /// Signed in, and nothing to ask or to say: the data is on its way.
    private var isWaiting: Bool {
        if isLeaving { return true }
        guard engine.isLoggedIn, engine.resetLink == nil else { return false }
        if isArriving, step != .username { return true }
        if case .failed = engine.status, !isNewAccount { return false }
        return step == .start
    }
    /// Signed in, and the page has something to say about it.
    private var isSignedIn: Bool { engine.isLoggedIn && (!isWaiting || isBehind || logo.isSignedIn) }

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea().opacity(home == .open ? 0 : 1)
            pages
                .animation(reduceMotion ? nil : .easeOut(duration: flight == nil ? 0.3 : 0.12)) { $0.opacity(flight == nil ? 1 : 0) }
                .allowsHitTesting(flight == nil)
                .accessibilityHidden(flight != nil)
            if let flight {
                LogoFlightView(flight: flight).transition(.opacity)
                    .accessibilityElement()
                    .accessibilityLabel("Getting your data")
            }
        }
        .onChange(of: isWaiting, initial: true) { _, isWaiting in
            withAnimation(movement) { flight = isWaiting ? LogoFlight(clock: logo.clock, from: step == .start && !isTyping ? logo.frame : nil) : nil }
        }
    }

    private var pages: some View {
        VStack(spacing: 0) {
            Button(action: goBack) {
                TrekkGlyph("chevron.left", size: 22).frame(width: 44, height: 44, alignment: .leading)
            }
            .buttonStyle(.press)
            .foregroundStyle(Theme.text)
            .accessibilityLabel("Back")
            .opacity(canGoBack ? 1 : 0)
            .disabled(!canGoBack || isBusy)
            .accessibilityHidden(!canGoBack)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay { if let signUpPart { SignUpProgress(part: signUpPart).padding(.horizontal, 56).transition(.opacity) } }
            .padding(.horizontal, 24)
            GeometryReader { page in
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(spacing: 16) {
                            ZStack(alignment: .top) {
                                switch step {
                                case .start: start.transition(slide)
                                case .email: form("Forgot your password?") { emailField }.transition(slide)
                                case .create: form("Create Account") { emailField }.transition(slide)
                                case .code: codePage.transition(slide)
                                case .password: form("Create a password") { newPasswordFields }.transition(slide)
                                case .details, .username: form("Choose a username") { usernameField }.transition(slide)
                                case .newPassword: form(fresh?.hasPassword == true ? "New password" : "Create a password") { newPasswordFields }.transition(slide)
                                }
                            }
                            buttons
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 12)
                        .frame(maxWidth: 520)
                        .frame(maxWidth: .infinity, minHeight: page.size.height, alignment: step == .start ? .center : .top)
                        .background { Color.clear.contentShape(.rect).onTapGesture { focus = nil }.accessibilityHidden(true) }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: [focus.hashValue, keyboard.hashValue, problem.hashValue]) {
                        if let focus, isTyping { withAnimation(movement) { reader.scrollTo(focus) } }
                    }
                }
            }
            .padding(.bottom, max(0, keyboard - bottomInset))
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
        .ignoresSafeArea(.keyboard)
        .themedScroll()
        .task {
            if engine.person == .withoutUsername { return proceed() }
            // Trekk was closed while the email was on its way, for example to read it.
            if !isWorking, let left = WaitingCode.stored, left.isRecovering || engine.options.emailCodes {
                waiting = left
                email = left.email
                isRecovering = left.isRecovering
                go(.code)
            }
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
            leave()
        })
        .onChange(of: engine.status) { _, status in
            if case .failed(let message) = status { withAnimation(movement) { problem = said(message) } }
        }
        .onChange(of: problem) { _, problem in
            guard let problem else { return }
            AccessibilityNotification.Announcement(problem).post()
            // The way on is the Google button, and the keyboard hides it.
            if [PasswordProblem.emailIsGoogles, .noPassword].contains(where: { $0.message == problem }) { focus = nil }
        }
        .onChange(of: engine.isSigningIn) { _, isSigningIn in if !isSigningIn { isWithProvider = false; proceed() } }
        .onChange(of: engine.takenUsername) { _, _ in proceed() }
        .onChange(of: engine.isLoggedIn) { _, isLoggedIn in
            guard isLoggedIn, step != .username else { return }
            WaitingCode.stored = nil
            focus = nil
            problem = nil
            isBehind = false
            isArriving = true
            AccessibilityNotification.Announcement("Getting your data").post()
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                if engine.isLoggedIn, step != .username {
                    password = ""
                    repeated = ""
                    step = .start
                    isBehind = true
                }
                try? await Task.sleep(for: .milliseconds(500))
                isArriving = false
            }
        }
    }

    // MARK: Pages

    /// The logo takes the room that is left, and leaves when the keyboard needs it.
    private var start: some View {
        VStack(spacing: 16) {
            LogoDotsView(clock: logo.clock).frame(minHeight: 0, maxHeight: isTyping ? 0 : 320).opacity(isTyping || flight != nil ? 0 : 1)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { logo.frame = $0 }
            VStack(spacing: 6) {
                Text(title)
                    .font(Theme.font(.largeTitle, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                if let problem, mistaken == nil, !isBusy { Mistake(problem) } else if let note { line(note) }
            }
            .multilineTextAlignment(.center)
            if hasSignInForm { signInFields.transition(.opacity) }
        }
        .frame(maxWidth: .infinity)
        .animation(movement, value: isSignedIn)
        .onChange(of: title, initial: true) { _, title in logo.title = title }
        .onChange(of: isSignedIn) { _, isSignedIn in logo.isSignedIn = isSignedIn }
    }

    private var title: String {
        if isSignedIn { return "Almost there" }
        if isWaiting { return logo.title }
        return engine.repository.linkedUserID == nil ? "Trekk" : "Welcome back"
    }

    private func form(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(Theme.font(.largeTitle, weight: .bold))
                .foregroundStyle(Theme.text)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 12)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .allowsHitTesting(!isBusy)  // disabled fields would send the keyboard away, also after a mistake
    }

    private func field(_ label: String, _ which: Field, @ViewBuilder content: () -> some View) -> some View {
        SignInField(label: label, problem: mistaken == which ? problem : nil, content: content)
            .background { Color.clear.contentShape(.rect).onTapGesture { focus = which }.accessibilityHidden(true) }
            .id(which)
    }

    /// A mistake is gone as soon as something is typed. Changes that Trekk makes itself leave it.
    private func typed(_ text: Binding<String>) -> Binding<String> {
        Binding { text.wrappedValue } set: { new in
            guard new != text.wrappedValue else { return }
            text.wrappedValue = new
            if problem != nil { withAnimation(movement) { problem = nil } }
        }
    }

    private var emailField: some View {
        field("Email", .email) {
            ClearableTextField(title: "Email", text: typed($email), prompt: "you@example.com")
                .usernameKeyboard(.emailAddress)
                .focused($focus, equals: .email)
                .submitLabel(.continue)
                .onSubmit(submit)
        }
    }

    private var codePage: some View {
        CodePage(address: email, words: needsCode ? nil : "If \(email) can be reset by email, a link is on its way.",
                 problem: isBusy ? nil : problem, code: typed($code), stage: $codeStage, onFull: submit)
            .focused($focus, equals: .code)
            .id(Field.code)
            .allowsHitTesting(!isBusy)
    }

    private var secondsLeft: Int { waiting?.secondsLeft(at: time) ?? 0 }
    private var clock: String { WaitingCode.clock(secondsLeft) }

    @ViewBuilder private var signInFields: some View {
        VStack(alignment: .leading, spacing: 16) {
            field("Email or username", .name) {
                ClearableTextField(title: "Email or username", text: typed($name), prompt: "you@example.com")
                    .usernameKeyboard(.emailAddress)
                    .focused($focus, equals: .name)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
            }
            VStack(alignment: .leading, spacing: 6) {
                field("Password", .password) {
                    PasswordField(title: "Password", prompt: "Enter your password", text: typed($password), returnKey: .go, onSubmit: submit)
                        .focused($focus, equals: .password)
                }
                smallLink("Forgot password?") {
                    if name.contains("@") { email = name }
                    isRecovering = true
                    go(.email)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .allowsHitTesting(!isBusy)
    }

    @ViewBuilder private var usernameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            field("Username", .name) {
                ClearableTextField(title: "Username", text: typed($name), prompt: "Your username")
                    .usernameKeyboard()
                    .focused($focus, equals: .name)
                    .submitLabel(.continue)
                    .onSubmit(submit)
            }
            if mistaken == nil { UsernameAnswer(name: name, isFree: $isFree) { await engine.isFree($0, for: fresh) } }
        }
        if step == .username, problem != nil {
            smallLink("Not now") {
                engine.skipUsername()
                proceed()
            }
        }
    }

    @ViewBuilder private var newPasswordFields: some View {
        field("Password", .password) {
            PasswordField(title: "Password", prompt: "Enter your password", text: typed($password), isNew: true) { focus = .repeated }
                .focused($focus, equals: .password)
        }
        field("Confirm password", .repeated) {
            PasswordField(title: "Confirm password", prompt: "Re-enter your password", text: typed($repeated), isNew: true, returnKey: .go, onSubmit: submit)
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

    // MARK: Buttons

    @ViewBuilder private var buttons: some View {
        if !(isSignedIn && isBusy) {
            // The boxes of a code check themselves once they are full.
            if step == .code ? !needsCode : step != .start || isSignedIn || hasSignInForm { main.transition(late) }
            if step == .create || step == .start && !isSignedIn {
                if !isTyping { providers.transition(late) }
            }
            if step == .code, needsCode { ResendLine(secondsLeft: secondsLeft, action: sendCode).disabled(isBusy).transition(late) }
            if [.start, .create].contains(step) { bottomLink.transition(late) }
        }
    }

    /// Google, and Apple once it is switched on, under a line that says so when there is a form above it.
    private var providers: some View {
        VStack(spacing: 16) {
            if hasSignInForm {
                HStack(spacing: 16) {
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    Text("or continue with").font(Theme.font(.footnote)).foregroundStyle(Theme.muted).fixedSize()
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                }
            }
            HStack(spacing: 16) {
                if engine.options.apple {
                    provider("apple", "Sign in with Apple") { Image(systemName: "apple.logo").font(.title2).foregroundStyle(Theme.text) }
                }
                provider("google", "Sign in with Google") { Image(.googleG).resizable().frame(width: 24, height: 24) }
            }
        }
        .padding(.top, 4)
    }

    private func provider(_ id: String, _ title: String, @ViewBuilder logo: () -> some View) -> some View {
        Button { logIn(with: id) } label: { logo().frame(width: 60, height: 60).card(radius: 18).contentShape(.rect) }
            .buttonStyle(.press)
            .disabled(isBusy)
            .accessibilityLabel(title)
    }

    /// The one line under the button: the way to the other page, above the keyboard too. Leaving without a login is only for
    /// those who have an account.
    @ViewBuilder private var bottomLink: some View {
        if step == .create {
            link("Already have an account? \(Text("Sign in").foregroundStyle(Theme.apricot).fontWeight(.semibold))") {
                if !email.isEmpty { name = email }
                go(.start, back: true)
            }
                .foregroundStyle(Theme.muted)
                .accessibilityLabel("Sign in")
        } else if step == .start, isSignedIn || engine.wantsLogin {
            link(isSignedIn ? "Continue, sync later" : "Not now", action: isSignedIn ? leave : onDone)
        } else if engine.passwordLoginIsOn != false {
            link("Don't have an account? \(Text("Sign up").foregroundStyle(Theme.apricot).fontWeight(.semibold))", action: startSigningUp)
                .foregroundStyle(Theme.muted)
                .accessibilityLabel("Sign up")
        }
    }

    private func link(_ words: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(words).frame(minHeight: 44).contentShape(.rect) }
            .font(Theme.font(.subheadline))
            .buttonStyle(.press)
            .disabled(isBusy)
    }

    private var mainTitle: String {
        switch step {
        case .start where isSignedIn: "Try Again"
        case .email: "Send Reset Email"
        case .code where !needsCode: secondsLeft > 0 ? "Send Again in \(clock)" : "Send Again"
        case .start: "Sign In"
        case .create, .code, .password, .username: "Continue"
        case .details: "Sign Up"
        case .newPassword: "Save Password"
        }
    }

    /// The same button on every form, so it never leaves.
    private var main: some View {
        Button(action: submit) {
            HStack(spacing: 10) {
                if isBusy, !isWithProvider, ![.checking, .right].contains(codeStage) { LoadingDots(color: Theme.onAction) }
                Text(mainTitle).contentTransition(.opacity).monospacedDigit()
            }
            .signInButton()
        }
        .buttonStyle(.press)
        // Dim while something is missing, but it answers a tap and says what. Only the countdown waits.
        .disabled(isBusy || isCountingDown)
        .opacity(isReady || isBusy || isCountingDown ? 1 : 0.4)
        .animation(movement, value: isReady)
    }

    // MARK: Moving

    private var movement: Animation? { reduceMotion ? nil : .smooth(duration: 0.42) }

    /// The curve the keyboard itself moves on, measured on iOS 27: 0.27 s, a little shorter because it starts first.
    private var keyboardMovement: Animation? { reduceMotion ? nil : .spring(duration: 0.24, bounce: 0) }

    private var slide: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: isForward ? .trailing : .leading).combined(with: .opacity),
                                              removal: .move(edge: isForward ? .leading : .trailing).combined(with: .opacity))
    }

    /// What stands under the button waits until the button has passed.
    private var late: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.2)), removal: .opacity.animation(.easeOut(duration: 0.1)))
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
        // Going back and forth while signing up keeps the password.
        let signingUp: [Step] = [.create, .code, .password, .details]
        let staysInSignUp = !isRecovering && signingUp.contains(step) && signingUp.contains(next)
        // Together, so the page, the button and the keyboard move as one.
        withAnimation(movement) {
            step = next
            problem = nil
            code = ""
            codeStage = .typing
            if !staysInSignUp { password = ""; repeated = "" }
            note = nil
            if [.start, .create].contains(next) { isRecovering = false; fresh = nil }
        }
        focus = switch next {
        case .start: nil
        case .email, .create: .email
        case .code: needsCode ? .code : nil
        case .password, .newPassword: .password
        case .username, .details: .name
        }
    }

    private func goBack() {
        if engine.isLoggedIn { return onDone() }  // a reset link, opened while signed in
        switch step {
        case .code: WaitingCode.stored = nil; go(isRecovering ? .email : .create, back: true)
        case .password: go(.create, back: true)
        case .details: go(.password, back: true)
        case .email, .newPassword: go(.start, back: true)
        default: go(.start, back: true)
        }
    }

    private func startSigningUp() {
        if step == .start, name.contains("@") { email = name; name = "" }
        go(.create)
    }

    /// Offline, Trekk's usual words say that it keeps working. Here it can't.
    private func said(_ message: String) -> String {
        message == CloudError.offline.message && !engine.isLoggedIn ? "Can't reach the server. Check your connection." : message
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
        } else if engine.offersGuestData { isAskingAboutGuestData = true } else { leave() }
    }

    /// Home is built behind the finished logo, which then comes closer until it is past. Nothing is built while it moves.
    private func leave() {
        guard !isLeaving else { return }
        isLeaving = true
        Task {
            func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
            await wait(0.02)  // the logo may only come now
            if let flight, !reduceMotion {
                await wait(LogoFlight.arrival - Date.now.timeIntervalSince(flight.since))
                self.flight?.called = .now
                if !LogoDots.isComplete(at: Date.now.timeIntervalSince(flight.clock)) { await wait(LogoDots.callTime) }
            }
            // "Save Password?" and Google's page would cover it. Eight seconds at most, so nobody is kept outside.
            for _ in 0..<80 where !UIApplication.shared.isInFront { await wait(0.1) }
            home = .built
            await wait(0.2)
            flight?.zoomed = .now
            withAnimation(.easeInOut(duration: 0.4).delay(reduceMotion ? 0 : 0.42)) { home = .open }
            await wait(reduceMotion ? 0.4 : LogoDots.zoomTime)
            onDone()
            await wait(0.5)
            isLeaving = false  // only seen when the login ended on the way in
        }
    }

    // MARK: Actions

    private func logIn(with provider: String) {
        problem = nil
        isWithProvider = true
        focus = nil
        Task {
            await engine.logIn(with: provider) { url in
                try await browser.authenticate(using: url, callback: .customScheme(CloudConfig.scheme), additionalHeaderFields: [:])
            }
            isWithProvider = false
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        isWorking = true
        problem = nil
        Task {
            do { try await work() } catch {
                let error = error as? CloudError
                let words = said(error?.message ?? "That didn't work. Try again.")
                if step == .code, !isRecovering, [.password(.emailTaken), .password(.emailIsGoogles)].contains(error) {
                    // Signing up ends here, and the reason belongs under the email.
                    WaitingCode.stored = nil
                    waiting = nil
                    go(.create, back: true)
                    DispatchQueue.main.async { withAnimation(movement) { problem = words } }
                    isWorking = false
                    return
                }
                withAnimation(movement) { problem = words }
                if step == .code {
                    if codeStage == .checking { codeStage = .wrong }
                    code = ""
                    focus = .code
                }
            }
            isWorking = false
        }
    }

    /// Says which field is still empty, under it.
    private func ask() {
        let asked: (field: Field, words: String)? = switch step {
        case .start: name.isEmpty ? (.name, "Enter your email or username.") : (.password, "Enter your password.")
        case .email, .create: (.email, "Enter your email.")
        case .code: needsCode ? (.code, "Enter the 6-digit code.") : nil  // the button counts down
        case .username, .details: (.name, "Enter a username.")
        case .password, .newPassword: password.isEmpty ? (.password, "Enter a password.") : (.repeated, "Repeat your password.")
        }
        guard let asked else { return }
        missing = asked
        withAnimation(movement) { problem = asked.words }
        focus = asked.field
        AccessibilityNotification.Announcement(asked.words).post()
    }

    private func submit() {
        guard !isBusy else { return }
        guard isReady else { return ask() }
        if engine.isLoggedIn, step == .start { Task { await engine.sync(); proceed() }; return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        switch step {
        case .start:
            isNewAccount = false
            problem = nil
            Task { await engine.logIn(name: name, password: password) }
        case .username:
            isWorking = true
            Task {
                let answer = await engine.saveUsername(name)
                isWorking = false
                withAnimation(movement) { problem = answer }
                if answer == nil { proceed() }
            }
        case .email, .create:
            guard EmailAddress.isValid(email) else { return withAnimation(movement) { problem = PasswordProblem.emailInvalid.message } }
            if step == .create, !engine.options.emailCodes {
                return run {
                    try await engine.checkIsFree(email: email)
                    go(.password)
                }
            }
            // Back and forth with the same address: the code that is on its way still works.
            if let waiting, waiting.email == EmailAddress.clean(email), waiting.isRecovering == isRecovering, waiting.secondsLeft(at: .now) > 0 {
                WaitingCode.stored = waiting
                go(.code)
            } else { sendCode() }
        case .code where !needsCode: sendCode()
        case .code:
            codeStage = .checking
            run {
                let login = try await engine.verify(code, for: email, recovering: isRecovering)
                WaitingCode.stored = nil
                waiting = nil
                fresh = login
                await CodeField.show(.right, in: $codeStage)
                go(isRecovering ? .newPassword : .password)
            }
        case .password:
            guard checkPassword(username: "") else { return }
            if name.isEmpty || name.contains("@") { self.name = Username.suggestion(email: email) }
            go(.details)
        case .details:
            guard checkPassword(username: name) else { return }
            isNewAccount = true
            if let fresh { run { try await engine.finish(fresh, username: name, password: password) } }
            else { Task { await engine.signUp(username: name, password: password, email: email) } }
        case .newPassword:
            guard let fresh, checkPassword(username: "") else { return }
            run {
                try await engine.resetPassword(fresh, to: password)
                if engine.isLoggedIn { return onDone() }
                self.name = fresh.email
                focus = nil
                go(.start, back: true)
                DispatchQueue.main.async { note = fresh.hasPassword == true ? "Password changed." : "Password created." }
                // The page that leaves also has a password field, and would take the keyboard with it.
                try? await Task.sleep(for: .milliseconds(500))
                if step == .start, !engine.isLoggedIn, focus == nil { focus = .password }
            }
        }
    }

    private func checkPassword(username: String) -> Bool {
        withAnimation(movement) {
            problem = (step == .details ? Username.problem(username) : nil)
                ?? passwordProblem(username: username, repeated: repeated)
        }
        return problem == nil
    }

    private func passwordProblem(username: String = "", repeated: String) -> String? {
        PasswordRules.problem(password, repeated: repeated, username: username, email: fresh?.email ?? EmailAddress.clean(email))
    }

    private func sendCode() {
        email = EmailAddress.clean(email)
        run {
            var verifier: String?
            if isRecovering { verifier = try await engine.sendReset(to: email) } else { try await engine.startSignUp(email: email) }
            waiting = WaitingCode(email: email, sentAt: .now, isRecovering: isRecovering, verifier: verifier)
            WaitingCode.stored = waiting
            go(.code)
        }
    }

    /// From the email. Only works for a reset asked for on this phone.
    private func openReset(_ link: URL) {
        engine.resetLink = nil
        guard let left = WaitingCode.stored, left.isRecovering, let verifier = left.verifier else {
            if step == .start, engine.person != .nobody, !engine.wantsLogin { onDone() }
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
}

/// A field of the sign-in pages: its name above, and what is wrong with it right below.
struct SignInField<Content: View>: View {
    let label: String
    let problem: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Theme.font(.subheadline)).foregroundStyle(Theme.muted).padding(.leading, 2).accessibilityHidden(true)
            content
                .font(Theme.font(.body))
                .padding(.horizontal, 16)
                .frame(minHeight: 56)
                .card(radius: 16)
                .overlay { if problem != nil { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.error, lineWidth: 1).allowsHitTesting(false) } }
            if let problem { Mistake(problem) }
        }
    }
}

private struct Mistake: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Theme.font(.subheadline))
            .foregroundStyle(Theme.error)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 2)
            .transition(.opacity)
    }
}

extension View {
    /// The main button of the sign-in pages.
    func signInButton() -> some View {
        font(Theme.font(.headline, weight: .semibold))
            .foregroundStyle(Theme.onAction)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Theme.actionFill, in: .rect(cornerRadius: 16))
    }
}

/// Where a code was sent, so Trekk can be left to read it. Never the code.
struct WaitingCode: Codable, Equatable {
    static let length = 6
    /// A pasted code can have spaces or a dash in it.
    static func digits(_ typed: String) -> String { String(typed.filter { $0.isASCII && $0.isNumber }.prefix(length)) }
    /// The server sends one a minute.
    static func secondsLeft(since sent: Date, at now: Date) -> Int { min(60, max(0, 60 - Int(now.timeIntervalSince(sent)))) }
    static func clock(_ seconds: Int) -> String { "0:\(seconds < 10 ? "0" : "")\(seconds)" }
    /// Codes work for ten minutes, a reset for as long as the server allows, at most an hour.
    static func stillWorks(_ sent: Date, isRecovering: Bool = false) -> Bool { abs(sent.timeIntervalSinceNow) < (isRecovering ? 3600 : 600) }

    private static let key = "trekk.login.waiting"

    var email: String
    var sentAt: Date
    var isRecovering: Bool
    /// What the link in a reset email needs. Useless without that email.
    var verifier: String?

    func secondsLeft(at now: Date) -> Int { Self.secondsLeft(since: sentAt, at: now) }

    static var stored: WaitingCode? {
        get {
            let one = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
            return one.flatMap { stillWorks($0.sentAt, isRecovering: $0.isRecovering) ? $0 : nil }
        }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: key) }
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
            if name.isEmpty { Text(" ")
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
    let clock: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { time in
            Canvas { context, size in
                let dashes = reduceMotion ? LogoDots.shared.still : LogoDots.shared.dashes(at: time.date.timeIntervalSince(clock))
                context.draw(dashes, at: CGPoint(x: size.width / 2, y: size.height / 2), half: min(size.width, size.height) / 2)
            }
        }
        .accessibilityHidden(true)
    }
}

private extension GraphicsContext {
    func draw(_ dashes: [LogoDots.Dash], at centre: CGPoint, half: Double, alpha: Double = 1) {
        let style = StrokeStyle(lineWidth: half * 0.013, lineCap: .round), page = clipBoundingRect.insetBy(dx: -half * 0.05, dy: -half * 0.05)
        var paths: [Double: Path] = [:]  // one for each shade: the finished logo has a single one, so it is quick to draw however large
        for dash in dashes {
            let x = centre.x + dash.x * half, y = centre.y + dash.y * half
            guard page.contains(CGPoint(x: x, y: y)) else { continue }
            let dx = cos(dash.angle) * dash.length * half / 2, dy = sin(dash.angle) * dash.length * half / 2
            paths[dash.alpha, default: Path()].move(to: CGPoint(x: x - dx, y: y - dy))
            paths[dash.alpha]?.addLine(to: CGPoint(x: x + dx, y: y + dy))
        }
        for (shade, path) in paths { stroke(path, with: .color(Theme.text.opacity(shade * alpha)), style: style) }
    }
}

/// Where the logo of the first page is, and when it began to move. Not observed: nothing is built again for it.
private final class LogoPlace {
    let clock = Date.now
    var frame = CGRect.zero
    /// What the page showed before the logo took over, so that it fades as it was.
    var title = ""
    var isSignedIn = false
}

/// The logo from the first page to the middle of the screen, where it waits, and from there past the user into Home.
struct LogoFlight {
    static let arrival = 0.6
    let clock: Date
    /// Nil when there was no logo to start from.
    let from: CGRect?
    var since = Date.now
    var called: Date?
    var zoomed: Date?
}

private struct LogoFlightView: View {
    let flight: LogoFlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { time in
            Canvas { context, size in
                let middle = CGPoint(x: size.width / 2, y: size.height / 2), half = min(size.width * 0.8, 320) / 2
                guard !reduceMotion else {
                    return context.draw(LogoDots.shared.still, at: middle, half: half, alpha: flight.zoomed == nil ? 1 : 0)
                }
                func seconds(_ since: Date) -> Double { time.date.timeIntervalSince(since) }
                let clock = seconds(flight.clock), way = LogoDots.ease(seconds(flight.since) / LogoFlight.arrival)
                let called = flight.called.map { LogoDots.ease(seconds($0) / LogoDots.callTime) } ?? 0
                let zoomed = flight.zoomed.map { max(0, seconds($0)) } ?? 0
                // It hovers while it waits, and is still when it leaves.
                let hover = sin(clock * 1.7) * 7 * way * (1 - called)
                var centre = middle, size = half * (0.8 + 0.2 * way), alpha = way
                if let from = flight.from {
                    centre = CGPoint(x: from.midX + (middle.x - from.midX) * way, y: from.midY + (middle.y - from.midY) * way)
                    size = min(from.width, from.height) / 2
                    size += (half - size) * way
                    alpha = 1
                }
                centre.y += hover
                context.draw(LogoDots.shared.dashes(at: clock, called: called), at: centre, half: size * LogoDots.zoom(at: zoomed),
                             alpha: alpha * LogoDots.zoomAlpha(at: zoomed))
            }
        }
        .ignoresSafeArea()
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

/// Three parts, filled up to the page that is open.
private struct SignUpProgress: View {
    let part: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...3, id: \.self) { number in
                Capsule().fill(Theme.raised)
                    .overlay { Capsule().fill(Theme.actionFill).scaleEffect(x: number <= part ? 1 : 0, anchor: .leading) }
                    .clipShape(.capsule)
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel("Step \(part) of 3")
    }
}
