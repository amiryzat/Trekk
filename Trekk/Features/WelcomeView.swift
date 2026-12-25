import AuthenticationServices
import SwiftUI

/// Signing in and signing up: the first page of a new phone, the page after Sign Out, and what Backup & Sync opens.
/// One thing at a time. The pages slide, and the main button stays where the thumb is and rides up with the keyboard.
struct WelcomeView: View {
    private enum Step { case start, logIn, create }
    private enum Field { case name, password, repeated }

    @State var engine = SyncEngine.shared
    let onDone: () -> Void
    @State private var step = Step.start
    @State private var name = ""
    @State private var password = ""
    @State private var repeated = ""
    @State private var problem: String?
    @State private var isRemoving = false
    @State private var isExplaining = false
    @State private var hasForgotten = false
    /// How much of the page the keyboard covers, and how much is under the home indicator anyway.
    @State private var keyboard: CGFloat = 0
    /// Room for the title and its line below the logo.
    @ScaledMetric private var wordsHeight: CGFloat = 110
    @State private var bottomInset: CGFloat = 0
    @State private var hiding: Task<Void, Never>?
    @FocusState private var focus: Field?
    @Environment(\.webAuthenticationSession) private var browser
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isBusy: Bool { engine.status == .syncing }
    private var isReady: Bool { !name.isEmpty && !password.isEmpty && (step == .logIn || !repeated.isEmpty) }

    var body: some View {
        VStack(spacing: 0) {
            Button { go(.start) } label: {
                Image(systemName: "chevron.left").font(Theme.font(.title3, weight: .semibold)).frame(width: 44, height: 44, alignment: .leading)
            }
            .buttonStyle(.press)
            .foregroundStyle(Theme.text)
            .accessibilityLabel("Back")
            .opacity(step == .start ? 0 : 1)
            .disabled(step == .start || isBusy)
            .accessibilityHidden(step == .start)
            .frame(maxWidth: .infinity, alignment: .leading)
            ZStack {
                if step == .start {
                    start.transition(slide(.leading))
                } else {
                    form.transition(slide(.trailing))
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
        .task { await engine.checkPasswordLogin() }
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
        .modifier(ReplaceDataQuestion(engine: engine))
        .alert("Remove the data from this phone?", isPresented: $isRemoving) {
            Button("Remove and Continue", role: .destructive) { if engine.startWithoutAccount() { onDone() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Trekk starts empty. What is in your account stays there, and you get it back when you sign in.\(engine.unsavedWarning)")
        }
        .alert("What gets uploaded?", isPresented: $isExplaining) {
        } message: {
            Text("With an account, everything in Trekk is uploaded to it, including the text of bank alerts in Review. Verification codes are never saved. Without an account, your data stays on this phone.")
        }
        .alert("Forgot your password?", isPresented: $hasForgotten) {
        } message: {
            Text("Continue with Google, then set a new one in More → Profile. An account with only a username has no email, so its password can't be reset.")
        }
        .onChange(of: engine.status) { _, status in
            if case .failed(let message) = status { withAnimation(movement) { problem = message } }
            // Signed in and the first sync is through. A cancelled login also ends idle, but isn't signed in.
            if status == .idle, engine.isLoggedIn { onDone() }
        }
        .onChange(of: engine.isLoggedIn) { _, isLoggedIn in
            guard isLoggedIn else { return }
            go(.start)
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
        engine.isLoggedIn ? (isBusy ? "Getting your data…" : "Almost there") : engine.signedOut ? "Welcome back" : "Trekk"
    }

    private var subtitle: String {
        if engine.isLoggedIn { return isBusy ? "This takes a moment." : "You're signed in, but your data isn't here yet." }
        guard engine.signedOut else { return "Know where your money goes." }
        let count = engine.unsavedChanges
        return count == 0 ? "Your data is safe. Sign in to open it."
            : "Your data is safe. \(count) change\(count == 1 ? "" : "s") will upload when you sign in."
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(step == .create ? "Create account" : "Welcome back")
                    .font(Theme.font(.largeTitle, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.vertical, 12)
                field("person") {
                    ClearableTextField(title: step == .create ? "Username" : "Username or email", text: $name)
                        .usernameKeyboard(step == .create ? .asciiCapable : .emailAddress)
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                }
                field("lock") {
                    SecureField("Password", text: $password)
                        .textContentType(step == .create ? .newPassword : .password)
                        .focused($focus, equals: .password)
                        .submitLabel(step == .create ? .next : .go)
                        .onSubmit { if step == .create { focus = .repeated } else { submit() } }
                }
                if step == .create {
                    field("lock") {
                        SecureField("Repeat password", text: $repeated)
                            .textContentType(.newPassword)
                            .focused($focus, equals: .repeated)
                            .submitLabel(.go)
                            .onSubmit(submit)
                    }
                    .transition(.opacity)
                    Text("Keep it safe. There's no email to reset it with.")
                        .font(Theme.font(.footnote))
                        .foregroundStyle(Theme.muted)
                        .transition(.opacity)
                } else {
                    Button("Forgot password?") { hasForgotten = true }
                        .buttonStyle(.press)
                        .font(Theme.font(.subheadline))
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, minHeight: 32, alignment: .trailing)
                        .transition(.opacity)
                }
            }
            .disabled(isBusy)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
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
                    .padding(.top, 8)
                    .transition(.opacity)
            }
            if !(engine.isLoggedIn && isBusy) {
                if step == .start, !engine.isLoggedIn {
                    Button(action: google) {
                        pill(fill: Theme.text, ink: Theme.canvas) {
                            if isBusy { ProgressView().tint(Theme.canvas) } else { Image(.googleG).resizable().frame(width: 20, height: 20) }
                            Text("Continue with Google")
                        }
                    }
                    .buttonStyle(.press)
                    .disabled(isBusy)
                    .transition(.asymmetric(insertion: slide(.leading), removal: .opacity.animation(reduceMotion ? nil : .easeOut(duration: 0.12))))
                }
                if step != .start || engine.isLoggedIn || engine.passwordLoginIsOn != false { main }
                links
                    .frame(minHeight: max(0, keyboard - bottomInset), alignment: .top)
            }
        }
        .padding(.top, step == .start ? 32 : 16)
    }

    /// Both sets keep their room and the keyboard slides over it, so the button above makes one movement.
    private var links: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                Button(engine.isLoggedIn ? "Continue, sync later" : engine.wantsLogin ? "Not now" : "Continue without an account") {
                    if engine.signedOut { isRemoving = true } else { onDone() }
                }
                .font(Theme.font(.subheadline, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(minHeight: 44)
                if !engine.isLoggedIn {
                    Button("What gets uploaded?") { isExplaining = true }
                        .font(Theme.font(.footnote))
                        .foregroundStyle(Theme.muted)
                        .frame(minHeight: 32)
                }
            }
            .shown(step == .start && keyboard == 0)
            Button { go(step == .create ? .logIn : .create) } label: {
                Text("\(Text(step == .create ? "Already have an account?" : "New here?").foregroundStyle(Theme.muted)) \(Text(step == .create ? "Log in" : "Create account").foregroundStyle(Theme.text).fontWeight(.semibold))")
            }
            .font(Theme.font(.subheadline))
            .frame(minHeight: 44)
            .shown(step != .start && keyboard == 0)
        }
        .multilineTextAlignment(.center)
        .buttonStyle(.press)
        .disabled(isBusy)
    }

    /// The button that never leaves. On the first page it opens the form, on the form it sends it.
    private var main: some View {
        let sends = step != .start || engine.isLoggedIn
        return Button {
            if engine.isLoggedIn { Task { await engine.sync() } } else if step == .start { go(.logIn) } else { submit() }
        } label: {
            pill(fill: sends ? Theme.actionFill : Theme.raised, ink: sends ? Theme.onAction : Theme.text) {
                if sends, isBusy { ProgressView().tint(Theme.onAction) }
                Text(engine.isLoggedIn ? "Try Again" : step == .start ? "Use a username" : step == .create ? "Create Account" : "Log In")
                    .contentTransition(.opacity)
            }
        }
        .buttonStyle(.press)
        .disabled(isBusy || (step != .start && !isReady))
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

    // MARK: Actions

    private var movement: Animation? { reduceMotion ? nil : .smooth(duration: 0.42) }

    /// The curve the keyboard itself moves on, measured on iOS 27: 0.27 s, a little shorter because it starts first.
    private var keyboardMovement: Animation? { reduceMotion ? nil : .spring(duration: 0.24, bounce: 0) }

    private func slide(_ edge: Edge) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    private func go(_ next: Step) {
        guard next != step else { return }
        // Together, so the page, the button and the keyboard move as one.
        withAnimation(movement) {
            step = next
            problem = nil
            repeated = ""
            if next == .start { password = "" }
        }
        focus = next == .start ? nil : name.isEmpty ? .name : .password
    }

    private func google() {
        problem = nil
        Task {
            await engine.logIn { url in
                try await browser.authenticate(using: url, callback: .customScheme(CloudConfig.scheme), additionalHeaderFields: [:])
            }
        }
    }

    private func submit() {
        guard isReady, !isBusy else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let isNew = step == .create
        withAnimation(movement) { problem = isNew ? Username.problem(name) ?? PasswordRules.problem(password, repeated: repeated) : nil }
        guard problem == nil else { return }
        Task {
            if isNew { await engine.signUp(username: name, password: password) } else { await engine.logIn(name: name, password: password) }
        }
    }
}

private extension View {
    func shown(_ isShown: Bool) -> some View {
        opacity(isShown ? 1 : 0).allowsHitTesting(isShown).accessibilityHidden(!isShown)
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
