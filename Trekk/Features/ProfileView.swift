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
                Text(profiles.first?.username ?? (SyncEngine.shared.person == .guest ? "Guest" : "Profile"))
                    .font(Theme.font(.headline, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(SyncEngine.shared.account ?? (SyncEngine.shared.person == .guest ? "Not backed up. Create an account" : "Signed out. Log in again"))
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
    let repository: Repository
    @State var engine = SyncEngine.shared
    @Query private var profiles: [ProfileModel]
    /// Nil while the stored name is shown, so a name from another phone still appears.
    @State private var draft: String?
    @State private var photo: PhotosPickerItem?
    @State private var errorMessage: String?
    @State private var savingName = false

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

            if engine.isLoggedIn {
                Section {
                    if let errorMessage { Text(errorMessage).foregroundStyle(Theme.error) }
                    if !stored.isEmpty { LabeledContent("Username", value: stored) }
                    if let email = engine.email, !email.isEmpty { LabeledContent("Email", value: "\(email) · Verified") }
                    NavigationLink("Account & Security") { AccountSecurityView(engine: engine) }
                }
                .listRowBackground(Theme.card)
            } else {
                Section {
                    Text(engine.person == .guest ? "You're using Trekk as a guest. Your data is only on this phone." : "Your login expired. Log in again to keep syncing.")
                        .foregroundStyle(Theme.muted)
                    LoginButtons(engine: engine)
                }
                .listRowBackground(Theme.card)
                Section {
                    ClearableTextField(title: "Username", text: Binding(get: { draft ?? stored }, set: { draft = $0 }))
                        .usernameKeyboard()
                        .submitLabel(.done)
                        .onSubmit(saveName)
                    if let errorMessage { Text(errorMessage).foregroundStyle(Theme.error) }
                } header: {
                    Text("Username")
                } footer: {
                    Text("Shown on this phone.")
                }
                .listRowBackground(Theme.card)
            }
        }
        .font(Theme.font(.body))
        .themedForm()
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
        .task(id: photo) { await loadPhoto() }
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

/// Straight to the sign-in pages.
struct LoginButtons: View {
    let engine: SyncEngine

    var body: some View {
        if engine.person == .guest { Button("Create Account") { engine.wantsLogin = .create }.font(Theme.font(.body, weight: .semibold)) }
        Button("Log In") { engine.wantsLogin = .logIn }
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

extension View {
    func usernameKeyboard(_ type: UIKeyboardType = .asciiCapable) -> some View {
        textContentType(.username).keyboardType(type).textInputAutocapitalization(.never).autocorrectionDisabled()
    }
}
