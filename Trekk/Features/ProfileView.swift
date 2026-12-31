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
                    .foregroundStyle(Theme.apricot)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.badgeFill)
            } else {
                TrekkGlyph("person.crop.circle.fill", size: size)
                    .dynamicTypeSize(.large)
                    .foregroundStyle(Theme.accentIcon)
                    .background(Theme.badgeFill)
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
        HStack(spacing: 14) {
            ProfileAvatar(size: 68)
            VStack(alignment: .leading, spacing: 4) {
                Text(profiles.first?.username ?? "Profile")
                    .font(Theme.font(.title2, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(SyncEngine.shared.account ?? "Signed out. Sign in again")
                    .font(Theme.font(.subheadline))
                    .foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.apricot)
                .frame(width: 30, height: 30)
                .background(Theme.amberWash, in: .circle)
                .accessibilityHidden(true)
        }
        .padding(20)
        .card(radius: 24)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("profile-setting")
    }
}

/// The one page about the user: picture, username, email, ways to sign in, signing out and deleting the account.
struct ProfileView: View {
    let repository: Repository
    @State var engine = SyncEngine.shared
    @Query private var profiles: [ProfileModel]
    /// Nil while the stored name is shown, so a name from another phone still appears.
    @State private var draft: String?
    @State private var chooser = PictureChooser(.profile)
    @State private var errorMessage: String?
    @State private var savingName = false

    private var stored: String { profiles.first?.username ?? "" }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                picture
                if engine.isLoggedIn {
                    AccountSection(engine: engine)
                } else {
                    Text("Your login expired. Sign in again to keep syncing.")
                        .font(Theme.font(.subheadline)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    SettingsGroup("") {
                        Button { engine.wantsLogin = true } label: {
                            Text("Sign In").foregroundStyle(Theme.apricot).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                                .padding(.horizontal, 14).contentShape(.rect)
                        }
                    }
                    SettingsGroup("Username") {
                        ClearableTextField(title: "Username", text: Binding(get: { draft ?? stored }, set: { draft = $0 }))
                            .usernameKeyboard()
                            .submitLabel(.done)
                            .onSubmit(saveName)
                            .padding(.horizontal, 14).frame(minHeight: 54)
                    }
                }
            }
            .buttonStyle(.press)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .font(Theme.font(.body))
        .themedScroll()
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !engine.isLoggedIn, let draft, draft != stored {
                ToolbarItem(placement: .confirmationAction) {
                    if savingName { ProgressView() } else { Button("Save", action: saveName) }
                }
            }
        }
        .onDisappear { if draft != nil, !engine.isLoggedIn, !engine.signedOut { saveName() } }  // reserving a name can fail, so that needs Save
        .crops(chooser) { picture in save { try repository.setProfilePicture(picture) } }
    }

    private var picture: some View {
        VStack(spacing: 0) {
            ProfileAvatar(size: 80)
            PictureButton(chooser: chooser, picture: profiles.first?.picture, remove: { save { try repository.setProfilePicture(nil) } }) {
                Text(profiles.first?.picture == nil ? "Choose Picture" : "Edit Picture")
                    .font(Theme.font(.body, weight: .semibold))
                    .foregroundStyle(Theme.apricot)
                    .frame(minHeight: 44)
            }
            if let errorMessage { Text(errorMessage).foregroundStyle(Theme.error).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity)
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
}

extension View {
    func usernameKeyboard(_ type: UIKeyboardType = .asciiCapable) -> some View {
        textContentType(.username).keyboardType(type).textInputAutocapitalization(.never).autocorrectionDisabled()
    }
}
