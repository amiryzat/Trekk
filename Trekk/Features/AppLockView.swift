import LocalAuthentication
import SwiftUI
import UIKit

/// Covers Trekk until its owner unlocks it. Local to this phone. Only the screen is locked: Shortcuts still logs payments.
@MainActor @Observable final class AppLock {
    enum Answer { case yes, no, interrupted, noPasscode }

    static let shared = AppLock()
    private static let onKey = "trekk.appLock", delayKey = "trekk.appLock.delay"

    private(set) var isOn: Bool
    private(set) var isLocked: Bool
    private(set) var isAsking = false
    /// Seconds Trekk may be away before it locks.
    var delay: Int { didSet { UserDefaults.standard.set(delay, forKey: Self.delayKey) } }

    /// Asked since Trekk came back. Closing Face ID also activates the app, which must not ask again.
    @ObservationIgnored private var asked = false
    /// Not a date, which changes with the phone's clock.
    @ObservationIgnored private var leftAt: ContinuousClock.Instant?
    /// Its own window, because sheets and alerts are drawn above every view of the app's window.
    @ObservationIgnored private var window: UIWindow?

    private init() {
        let on = UserDefaults.standard.bool(forKey: Self.onKey)
        isOn = on
        isLocked = on
        delay = UserDefaults.standard.integer(forKey: Self.delayKey)
    }

    func start() {
        let events: [(Notification.Name, @MainActor (AppLock) -> Void)] = [
            (UIScene.willConnectNotification, { $0.cover() }),
            (UIScene.willDeactivateNotification, { $0.cover() }),  // the app switcher shows what is on screen now
            (UIScene.didEnterBackgroundNotification, { $0.left() }),
            (UIScene.willEnterForegroundNotification, { $0.returned() }),
            (UIScene.didActivateNotification, { $0.activated() }),
        ]
        for (name, action) in events {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                MainActor.assumeIsolated { action(.shared) }
            }
        }
    }

    /// Turning it on or off needs one unlock. Returns what to tell the user when it can't be done.
    func set(on: Bool) async -> String? {
        switch await confirm(on ? "Turn on App Lock." : "Turn off App Lock.") {
        case .no, .interrupted: return nil
        case .noPasscode where on: return "Set a passcode in the iPhone's Settings first."
        case .yes, .noPasscode: break
        }
        isOn = on
        UserDefaults.standard.set(on, forKey: Self.onKey)
        if !on { isLocked = false; uncover() }
        return nil
    }

    func unlock() async {
        guard isLocked, !isAsking else { return }
        asked = true
        switch await confirm("Unlock Trekk.") {
        case .yes, .noPasscode:  // without a passcode nothing could ever unlock it
            isLocked = false
            uncover()
        case .interrupted: asked = false
        case .no: break
        }
    }

    static var hasPasscode: Bool {
        var problem: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &problem) || problem?.code != LAError.passcodeNotSet.rawValue
    }

    private func confirm(_ reason: String) async -> Answer {
        guard Self.hasPasscode else { return .noPasscode }
        isAsking = true
        defer { isAsking = false }
        do {
            return try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) ? .yes : .no
        } catch let error as LAError where error.code == .systemCancel || error.code == .appCancel {
            return .interrupted
        } catch {
            return .no
        }
    }

    // MARK: Coming and going

    private func left() {
        guard isOn else { return }
        if !isAsking { asked = false }
        guard !isLocked else { return }
        // A keyboard would stay on top of the cover.
        window?.windowScene?.windows.forEach { $0.endEditing(true) }
        leftAt = .now
        if delay == 0 { isLocked = true }
    }

    private func returned() {
        if isOn, let leftAt, leftAt.duration(to: .now) >= .seconds(delay) { isLocked = true }
        leftAt = nil
        if isLocked { cover() }
    }

    private func activated() {
        guard isLocked else { return uncover() }
        cover()
        if !asked { Task { await unlock() } }
    }

    private func cover() {
        guard isOn, window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.overrideUserInterfaceStyle = UserDefaults.standard.string(forKey: "trekk.appearance") == AppAppearance.light.rawValue ? .light : .dark
        window.rootViewController = UIHostingController(rootView: LockCover(lock: self))
        window.accessibilityViewIsModal = true
        window.isHidden = false
        self.window = window
        hideOthersFromVoiceOver(true)
    }

    private func uncover() {
        hideOthersFromVoiceOver(false)
        window?.isHidden = true
        window = nil
    }

    private func hideOthersFromVoiceOver(_ hidden: Bool) {
        window?.windowScene?.windows.forEach { if $0 !== window { $0.accessibilityElementsHidden = hidden } }
    }
}

private struct LockCover: View {
    let lock: AppLock

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Theme.accentIcon)
                    .accessibilityHidden(true)
                if lock.isLocked {
                    Text("Trekk is locked").font(Theme.font(.title3, weight: .semibold)).foregroundStyle(Theme.text)
                    Button { Task { await lock.unlock() } } label: {
                        Text("Unlock").font(Theme.font(.headline)).foregroundStyle(Theme.onAction).padding(.horizontal, 20)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.actionFill)
                    .controlSize(.large)
                    .disabled(lock.isAsking)
                }
            }
            .padding(24)
        }
    }
}

struct AppLockView: View {
    let repository: Repository
    @State private var lock = AppLock.shared
    @State private var hasPasscode = AppLock.hasPasscode
    @State private var message: String?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section {
                Toggle("Lock Trekk", isOn: Binding(get: { lock.isOn }, set: { on in Task { message = await lock.set(on: on) } }))
                    .tint(Theme.controlAccent)
                    .disabled(lock.isAsking || (!hasPasscode && !lock.isOn))
                if lock.isOn {
                    Picker("Lock", selection: $lock.delay) {
                        Text("Immediately").tag(0)
                        Text("After 1 minute").tag(60)
                        Text("After 5 minutes").tag(300)
                    }.tint(Theme.muted)
                }
            } footer: {
                Text(hasPasscode
                     ? "Opens with Face ID or the iPhone's passcode, and hides Trekk in the app switcher. Payments are still logged while it is locked."
                     : "This iPhone has no passcode, so Trekk can't be locked. Set one in Settings first.").foregroundStyle(Theme.muted)
            }
            .listRowBackground(Theme.card)
        }
        .themedForm()
        .navigationTitle("App Lock")
        .onChange(of: scenePhase) { hasPasscode = AppLock.hasPasscode }
        .alert("Couldn't turn it on", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }
}
