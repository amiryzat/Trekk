import AuthenticationServices
import SwiftUI

/// The first page a new user sees. Google both signs in and signs up. Without Google it's a username and a password.
struct WelcomeView: View {
    private enum Mode: String, CaseIterable {
        case signIn = "Sign in", create = "Create account"

        var title: String { self == .signIn ? "Welcome back" : "Create your account" }
        var detail: String {
            self == .signIn
                ? "Get your transactions, balances, budgets and plans back on this phone."
                : "Back up Trekk and use it on all your phones with the same data."
        }
        var note: String {
            self == .signIn
                ? "New here? This works too: Trekk makes an account the first time you use a Google account."
                : "Already used this Google account here? This works too: you'll be signed in and get your data back."
        }
    }

    @State var engine = SyncEngine.shared
    let onDone: () -> Void
    @State private var mode = Mode.signIn
    @State private var isRemoving = false
    @Environment(\.webAuthenticationSession) private var browser

    private var isBusy: Bool { engine.status == .syncing }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                TrekkMark()
                    .fill(Theme.text)
                    .frame(width: 52, height: 52)
                    .accessibilityHidden(true)
                Text("Trekk")
                    .font(Theme.font(.largeTitle, weight: .bold))
                    .foregroundStyle(Theme.amber)
                Picker("Sign in or create an account", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .disabled(isBusy || engine.isLoggedIn)
                VStack(spacing: 8) {
                    Text(mode.title)
                        .font(Theme.font(.title2, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(mode.detail)
                        .foregroundStyle(Theme.muted)
                }
                .padding(.vertical, 12)
                if case .failed(let message) = engine.status {
                    Text(engine.isLoggedIn ? "You're signed in, but your data isn't here yet. \(message)" : message)
                        .foregroundStyle(Theme.error)
                }
                Button(action: signIn) {
                    HStack(spacing: 10) {
                        if isBusy { ProgressView().tint(Theme.onAction) }
                        Text(isBusy ? (engine.isLoggedIn ? "Getting your data…" : "Please wait…")
                             : engine.isLoggedIn ? "Try Again" : "Continue with Google")
                    }
                    .font(Theme.font(.headline, weight: .semibold))
                    .foregroundStyle(Theme.onAction)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Theme.actionFill, in: .rect(cornerRadius: 16))
                }
                .buttonStyle(.press)
                .disabled(isBusy)
                if !engine.isLoggedIn { PasswordLogin(engine: engine, boxed: true, creating: mode == .create).id(mode) }
                Button(engine.isLoggedIn ? "Continue to Trekk" : "Continue without an account") {
                    if engine.signedOut { isRemoving = true } else { onDone() }
                }
                    .font(Theme.font(.body, weight: .semibold))
                    .foregroundStyle(Theme.apricot)
                    .frame(minHeight: 44)
                    .disabled(isBusy)
                    .opacity(isBusy ? 0.5 : 1)
                if !engine.isLoggedIn {
                    VStack(spacing: 8) {
                        if engine.signedOut { Text(signedOutNote).foregroundStyle(Theme.text) }
                        Text(mode.note)
                        Text("With an account, everything in Trekk is uploaded, including the text of bank alerts in Review. Verification codes are never saved.\(engine.signedOut ? "" : " Without one, your data stays on this phone. You can sign in later in More → Backup & Sync.")")
                    }
                    .font(Theme.font(.footnote))
                    .foregroundStyle(Theme.muted)
                }
            }
            .multilineTextAlignment(.center)
            .padding(24)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .mainTabBackground()
        .task { await engine.checkPasswordLogin() }
        .modifier(ReplaceDataQuestion(engine: engine))
        .alert("Remove the data from this phone?", isPresented: $isRemoving) {
            Button("Remove and Continue", role: .destructive) { if engine.startWithoutAccount() { onDone() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Trekk starts empty. What is in your account stays there, and you get it back when you sign in.\(engine.unsavedWarning)")
        }
        .onChange(of: engine.status) { _, status in
            // Signed in and the first sync is through. A cancelled login also ends idle, but isn't signed in.
            if status == .idle, engine.isLoggedIn { onDone() }
        }
        .onChange(of: engine.isLoggedIn) { _, isLoggedIn in
            if isLoggedIn { AccessibilityNotification.Announcement("Getting your data").post() }
        }
    }

    private var signedOutNote: String {
        let count = engine.unsavedChanges
        return "You're signed out. Your data is safe and locked until you sign in again."
            + (count == 0 ? "" : " \(count) change\(count == 1 ? "" : "s") on this phone will be uploaded then.")
    }

    private func signIn() {
        Task {
            if engine.isLoggedIn { return await engine.sync() }
            await engine.logIn { url in
                try await browser.authenticate(using: url, callback: .customScheme(CloudConfig.scheme), additionalHeaderFields: [:])
            }
        }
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
