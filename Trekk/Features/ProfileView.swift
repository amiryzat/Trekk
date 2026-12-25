import LocalAuthentication
import PhotosUI
import SwiftData
import SwiftUI

/// The user's picture, else the first letter of their name, else a person.
struct ProfileAvatar: View {
    let size: CGFloat
    @Query private var profiles: [ProfileModel]

    var body: some View {
        Group {
            if let image = profiles.first?.picture.flatMap(UIImage.init(data:)) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let letter = profiles.first?.username?.first {
                Text(String(letter).uppercased())
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(Theme.accentIcon)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.badgeFill)
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .foregroundStyle(Theme.accentIcon, Theme.badgeFill)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

/// First card in More.
struct ProfileRow: View {
    @Query private var profiles: [ProfileModel]

    var body: some View {
        HStack(spacing: 12) {
            ProfileAvatar(size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(profiles.first?.username ?? "Profile")
                    .font(Theme.font(.headline, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(SyncEngine.shared.account ?? (profiles.first?.username == nil ? "Add your name and picture" : "Profile"))
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.muted)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
        }
        .padding(14)
        .card()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("profile-setting")
    }
}

struct ProfileView: View {
    private enum PasswordState: Equatable { case checking, failed, off, none, set }

    let repository: Repository
    @State var engine = SyncEngine.shared
    @Query private var profiles: [ProfileModel]
    /// Nil while the stored name is shown, so a name from another phone still appears.
    @State private var draft: String?
    @State private var photo: PhotosPickerItem?
    @State private var errorMessage: String?
    @State private var savingName = false
    @State private var password = PasswordState.checking
    @State private var settingPassword = false
    @State private var passwordSaved = false

    private var stored: String { profiles.first?.username ?? "" }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    ProfileAvatar(size: 96)
                    PhotosPicker(selection: $photo, matching: .images) { [isEmpty = profiles.first?.picture == nil] in
                        Text(isEmpty ? "Choose Picture" : "Change Picture")
                            .font(Theme.font(.body, weight: .semibold))
                            .foregroundStyle(Theme.apricot)
                            .frame(minHeight: 44)
                    }
                    if profiles.first?.picture != nil {
                        Button("Remove Picture", role: .destructive) { save { try repository.setProfilePicture(nil) } }
                            .foregroundStyle(Theme.error)
                            .frame(minHeight: 44)
                    }
                }
                .buttonStyle(.borderless)
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)

            Section {
                ClearableTextField(title: "Username", text: Binding(get: { draft ?? stored }, set: { draft = $0 }))
                    .usernameKeyboard()
                    .submitLabel(.done)
                    .onSubmit(saveName)
                if let errorMessage { Text(errorMessage).foregroundStyle(Theme.error) }
            } header: {
                Text("Username")
            } footer: {
                Text(engine.isLoggedIn ? "Nobody else can have your username. With a password, you can log in with it. It shows on all your phones."
                     : "Your username and picture stay on this phone until you log in under Backup & Sync. If your account already has a username, you get that one.")
            }
            .listRowBackground(Theme.card)

            Section("Password") { passwordRows }
                .listRowBackground(Theme.card)

            if engine.isLoggedIn {
                Section { SignOutButton(engine: engine) }
                    .listRowBackground(Theme.card)
            }
        }
        .font(Theme.font(.body))
        .themedForm()
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let draft, draft != stored {
                ToolbarItem(placement: .confirmationAction) {
                    if savingName { ProgressView() } else { Button("Save", action: saveName) }
                }
            }
        }
        .onDisappear { if draft != nil, !engine.isLoggedIn, !engine.signedOut { saveName() } }  // reserving a name can fail, so that needs Save
        .task(id: photo) { await loadPhoto() }
        .task(id: engine.isLoggedIn) { await checkPassword() }
        .sheet(isPresented: $settingPassword) {
            NewPasswordView(engine: engine, title: password == .set ? "Change Password" : "Create Password") {
                password = .set
                passwordSaved = true
            }
        }
    }

    @ViewBuilder private var passwordRows: some View {
        if !engine.isLoggedIn {
            Text("Log in under Backup & Sync to create a password.").foregroundStyle(Theme.muted)
        } else {
            switch password {
            case .checking: ProgressView()
            case .failed:
                Text("Couldn't check your password.").foregroundStyle(Theme.muted)
                Button("Try Again") { Task { await checkPassword() } }
            case .off: Text(PasswordProblem.switchedOff.message).foregroundStyle(Theme.muted)
            case .none, .set:
                Button(password == .set ? "Change Password" : "Create Password") { settingPassword = true }
                Text(passwordSaved ? "Password saved. Your other phones will ask you to log in again."
                     : engine.email?.isEmpty == true ? "There's no email to reset a forgotten password. While you're logged in, you can always set a new one here." : "Lets you log in with your username or email as well as Google.")
                    .font(Theme.font(.footnote))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func checkPassword() async {
        guard engine.isLoggedIn else { return }
        password = .checking
        await engine.checkPasswordLogin()
        switch engine.passwordLoginIsOn {
        case nil: password = .failed
        case false?: password = .off
        case true?:
            do { password = try await engine.hasPassword() ? .set : .none } catch { password = .failed }
        }
    }

    private func saveName() {
        guard let draft, !savingName else { return }
        guard draft.trimmingCharacters(in: .whitespacesAndNewlines) != stored else { self.draft = nil; errorMessage = nil; return }
        savingName = true
        Task {
            errorMessage = await engine.saveUsername(draft)
            if errorMessage == nil, self.draft == draft { self.draft = nil }
            savingName = false
        }
    }

    private func save(_ change: () throws -> Void) {
        do { try change(); errorMessage = nil } catch { errorMessage = userMessage(for: error) }
    }

    private func loadPhoto() async {
        guard let photo else { return }
        let data = try? await photo.loadTransferable(type: Data.self)
        let picture = await Task.detached { data.flatMap(ProfilePicture.jpeg) }.value
        guard !Task.isCancelled else { return }
        if let picture { save { try repository.setProfilePicture(picture) } }
        else { errorMessage = "Couldn't load that picture. Try another one." }
        self.photo = nil
    }
}

enum ProfilePicture {
    static let side = 320

    /// The middle square as a small new JPEG, so nothing from the original file (such as its location) is kept.
    static func jpeg(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              min(width, height) > 0,
              // Just large enough for the short side, so a big photo is never decoded whole.
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: min(4096, side * max(width, height) / min(width, height) + 1),
              ] as CFDictionary) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scale = CGFloat(side) / CGFloat(min(small.width, small.height))
        let size = CGSize(width: CGFloat(small.width) * scale, height: CGFloat(small.height) * scale)
        let square = CGRect(x: 0, y: 0, width: side, height: side)
        return UIGraphicsImageRenderer(bounds: square, format: format).jpegData(withCompressionQuality: 0.8) { context in
            UIColor.white.setFill()  // behind transparent pictures
            context.fill(square)
            UIImage(cgImage: small).draw(in: CGRect(x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2,
                                                    width: size.width, height: size.height))
        }
    }
}

private struct NewPasswordView: View {
    let engine: SyncEngine
    let title: String
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var repeated = ""
    @State private var errorMessage: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("New password", text: $password).textContentType(.newPassword)
                    SecureField("Repeat new password", text: $repeated).textContentType(.newPassword)
                    if let errorMessage { Text(errorMessage).foregroundStyle(Theme.error) }
                } footer: {
                    Text("At least 8 characters. Your other phones will ask you to log in again. If you forget it, set a new one here on a phone that is still logged in\(engine.email?.isEmpty == true ? "" : ", or log in with Google first").")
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
        errorMessage = PasswordRules.problem(password, repeated: repeated)
        guard errorMessage == nil, !saving else { return }
        saving = true
        defer { saving = false }
        guard await ownerConfirmed() else {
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

    /// Someone holding an unlocked phone must not be able to take over the account. A phone without a passcode can't ask.
    private func ownerConfirmed() async -> Bool {
        let context = LAContext()
        var problem: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &problem) else {
            return problem?.code == LAError.passcodeNotSet.rawValue
        }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Confirm it's you to set your Trekk password.")) == true
    }
}

/// Asks for a username after the first login without one, or when the one on this phone is someone else's.
struct UsernamePromptSheet: View {
    @State private var engine = SyncEngine.shared

    var body: some View {
        Color.clear.sheet(isPresented: Binding(get: { engine.usernamePrompt != nil }, set: { if !$0 { engine.usernamePrompt = nil } })) {
            ChooseUsernameView(engine: engine, taken: engine.usernamePrompt?.taken)
        }
    }
}

private struct ChooseUsernameView: View {
    let engine: SyncEngine
    let taken: String?
    @State private var name: String
    @State private var errorMessage: String?
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    init(engine: SyncEngine, taken: String?) {
        self.engine = engine
        self.taken = taken
        _name = State(initialValue: taken ?? Username.suggestion(email: engine.email))
        _errorMessage = State(initialValue: taken.map { "Someone else already has “\($0)”. Choose another one." })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ClearableTextField(title: "Username", text: $name)
                        .usernameKeyboard()
                        .submitLabel(.done)
                        .onSubmit(save)
                    if let errorMessage { Text(errorMessage).foregroundStyle(Theme.error) }
                } footer: {
                    Text("Nobody else can have the same one. To log in with it, also create a password in More → Profile. You can change both there later.")
                }
                .listRowBackground(Theme.card)
            }
            .font(Theme.font(.body))
            .themedForm()
            .navigationTitle("Choose a Username")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Not Now") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else { Button("Save", action: save).disabled(name.isEmpty) }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard !saving else { return }
        saving = true
        Task {
            errorMessage = await engine.saveUsername(name)  // closes this page when it worked
            saving = false
        }
    }
}

extension View {
    func usernameKeyboard(_ type: UIKeyboardType = .asciiCapable) -> some View {
        textContentType(.username).keyboardType(type).textInputAutocapitalization(.never).autocorrectionDisabled()
    }
}

/// "Use username and password", or signing up that way, for the welcome page and Backup & Sync. Empty until the server
/// allows password logins.
struct PasswordLogin: View {
    let engine: SyncEngine
    var boxed = false  // outside a Form
    var creating = false
    @State private var isOpen = false
    @State private var name = ""
    @State private var password = ""
    @State private var repeated = ""
    @State private var errorMessage: String?
    @FocusState private var focus: Field?

    private enum Field { case name, password, repeated }
    private var isReady: Bool { !name.isEmpty && !password.isEmpty && (!creating || !repeated.isEmpty) && engine.status != .syncing }

    var body: some View {
        if engine.passwordLoginIsOn == true { fields.tint(boxed ? Theme.apricot : Theme.controlAccent) }
    }

    @ViewBuilder private var fields: some View {
        if isOpen {
            Group {
                ClearableTextField(title: creating ? "Username" : "Username or email", text: $name)
                    .usernameKeyboard(creating ? .asciiCapable : .emailAddress)
                    .focused($focus, equals: .name)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
                SecureField("Password", text: $password)
                    .textContentType(creating ? .newPassword : .password)
                    .focused($focus, equals: .password)
                    .submitLabel(creating ? .next : .done)
                    .onSubmit { if creating { focus = .repeated } else if isReady { submit() } }
                if creating {
                    SecureField("Repeat password", text: $repeated)
                        .textContentType(.newPassword)
                        .focused($focus, equals: .repeated)
                        .submitLabel(.done)
                        .onSubmit { if isReady { submit() } }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(boxed ? 14 : 0)
            .card(visible: boxed)
            if let errorMessage { Text(errorMessage).foregroundStyle(Theme.error) }
            Button(creating ? "Create Account" : "Log In", action: submit)
                .font(Theme.font(.body, weight: .semibold))
                .frame(minHeight: boxed ? 44 : nil)
                .disabled(!isReady)
            Text(creating ? "Keep the password safe. Without an email, Trekk can't reset it for you. You can only change it on a phone that is still logged in."
                 : "Forgot it or never made one? Continue with Google, then set a password in More → Profile.")
                .font(Theme.font(.footnote))
                .foregroundStyle(Theme.muted)
        } else {
            Button(creating ? "Sign up with a username" : "Use username and password") {
                isOpen = true
                focus = .name
            }
                .font(Theme.font(.body, weight: .semibold))
                .frame(minHeight: boxed ? 44 : nil)
                .disabled(engine.status == .syncing)
        }
    }

    private func submit() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        errorMessage = creating ? Username.problem(name) ?? PasswordRules.problem(password, repeated: repeated) : nil
        guard errorMessage == nil else { return }
        Task {
            if creating { await engine.signUp(username: name, password: password) }
            else {
                await engine.logIn(name: name, password: password)
                password = ""
            }
        }
    }
}
