import PhotosUI
import SwiftData
import SwiftUI

struct QRTarget: Identifiable, Equatable {
    /// The account's.
    let id: UUID
}

/// Which card shows its other side, and which account's QR page is open. The page with the cards keeps it. An object and not
/// closures: a card compares equal then, and isn't built again for every frame of a moving deck.
@MainActor @Observable final class CardSides {
    var turned: UUID?
    var editing: QRTarget?
    /// In a stack only the open card has the button: the others show a strip, which is easily touched by mistake.
    let isStack: Bool
    var open: UUID?

    init(isStack: Bool = false) { self.isStack = isStack }

    func hasButton(_ id: UUID) -> Bool { !isStack || open == id }

    /// Whether a tap on the card was used to turn it back.
    func turnsBack(_ id: UUID?) -> Bool {
        guard let id, turned == id else { return false }
        turned = nil
        return true
    }
}

extension Account {
    /// Money can be received there, so its card offers a QR.
    var takesQR: Bool { extra.qr != nil || ![.cash, .creditCard, .paylater].contains(provider) }
}

/// What the other side of a card and a shared picture say.
struct QRDetails: Equatable, Sendable {
    let bank: String
    let logo: BankLogo?
    let holder: String?
    let number: String?
    let text: String
    let color: Int
    let design: CardDesign

    /// Nil without a QR.
    init?(name: String, style: CardStyle, extra: AccountExtra) {
        guard let text = extra.qr else { return nil }
        self.text = text
        bank = style.logo?.name ?? name
        logo = style.logo
        holder = extra.holder?.uppercased()  // as a bank writes it
        number = extra.number
        color = extra.qrColor ?? 0
        design = style.design
    }
}

// MARK: On the card

/// In the corner of a card: turns it over to its QR, or adds one.
struct CardQRButton: View {
    let card: AccountCard
    let sides: CardSides
    @Environment(\.cardIsDragged) private var isDragged

    var body: some View {
        let shows = sides.hasButton(card.id)
        // On a card that moves with the finger, the end of a short drag counts as a tap.
        Button { if !isDragged { act() } } label: {
            TrekkGlyph("qrcode", size: 19)
                .frame(width: 36, height: 36)
                .background(card.style.design.ink.opacity(0.1), in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.press)
        .opacity(shows ? 1 : 0)
        .animation(.easeOut(duration: 0.2), value: shows)
        .allowsHitTesting(shows)
    }

    func act() {
        if card.extra.qr == nil { sides.editing = QRTarget(id: card.id) } else { sides.turned = card.id }
    }
}

/// Turns a card over in its place. The other side is built when it is first asked for.
struct TurningCard: ViewModifier {
    let card: AccountCard
    let sides: CardSides
    @State private var wasTurned = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isTurned = sides.turned == card.id
        ZStack {
            content
                .modifier(CardSide(angle: isTurned ? 180 : 0, isFlat: reduceMotion))
                .allowsHitTesting(!isTurned)
                .accessibilityHidden(isTurned)
            ZStack {
                if isTurned || wasTurned, let details = QRDetails(name: card.name, style: card.style, extra: card.extra) {
                    AccountCardBack(accountID: card.id, details: details, edit: { sides.editing = QRTarget(id: card.id) }).transition(.identity)
                }
            }
            .modifier(CardSide(angle: isTurned ? 0 : -180, isFlat: reduceMotion))
            .allowsHitTesting(isTurned)
            .accessibilityHidden(!isTurned)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.5), value: isTurned)
        .onChange(of: isTurned) { if $1 { wasTurned = true } }
        .onChange(of: card.extra.qr) { if $1 == nil, isTurned { sides.turned = nil } }
    }
}

/// One side at an angle. It gets a little smaller on the way, so the near edge stays inside the deck, which is as high as a card.
private struct CardSide: ViewModifier, @MainActor Animatable {
    var angle: Double
    /// Fades instead of turning.
    let isFlat: Bool
    var animatableData: Double { get { angle } set { angle = newValue } }

    func body(content: Content) -> some View {
        let front = cos(angle * .pi / 180)
        content
            .rotation3DEffect(.degrees(isFlat ? 0 : angle), axis: (x: 0, y: 1, z: 0), perspective: 0.3)
            .scaleEffect(isFlat ? 1 : 1 - 0.15 * abs(sin(angle * .pi / 180)))
            .opacity(isFlat ? max(0, front) : front > 0 ? 1 : 0)
    }
}

/// The QR on the other side of a card, with the fastest way to send it.
private struct AccountCardBack: View {
    let accountID: UUID
    let details: QRDetails
    let edit: () -> Void
    @Query private var items: [ItemModel]
    @State private var shared: URL?
    @Environment(\.cardIsDragged) private var isDragged
    @State private var copied = false

    var body: some View {
        let ink = details.design.ink
        QRCardFace(details: details, design: details.design) {
            HStack(spacing: 6) {
                QRShareLink(file: shared) { icon("square.and.arrow.up", ink) }
                    .accessibilityLabel("Share QR")
                if let number = details.number {
                    Button {
                        guard !isDragged else { return }
                        UIPasteboard.general.string = number
                        copied = true
                    } label: { icon(copied ? "checkmark" : "doc.on.doc", ink) }
                        .accessibilityLabel(copied ? "Copied" : "Copy account number")
                        .task(id: copied) {
                            guard copied, (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
                            copied = false
                        }
                }
                Button { if !isDragged { edit() } } label: { icon("pencil", ink) }.accessibilityLabel("Edit QR")
            }
            .buttonStyle(.press)
            .allowsHitTesting(!isDragged)
        }
        .frame(maxWidth: .infinity)
        .frame(height: AccountCard.height)
        .contentShape(.rect(cornerRadius: 24))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .makes(QRPicture(details: details, look: items.qrLook(accountID), photo: items.qrPhoto(accountID)?.data), into: $shared)
    }

    private func icon(_ name: String, _ ink: Color) -> some View {
        TrekkGlyph(name, size: 17).foregroundStyle(ink)
            .frame(width: 34, height: 34).background(ink.opacity(0.1), in: .circle)
            .frame(height: 44).contentShape(.rect)
    }
}

// MARK: The looks

extension [ItemModel] {
    /// The account's own. Until it has one, it takes the layout, design and hidden number that all accounts had, but not the photo.
    fileprivate func qrLook(_ account: UUID) -> QRLook {
        let looks = values(QRLook.self), id = QRLook.id(of: account)
        if let own = looks.first(where: { $0.id == id }) { return own }
        var look = looks.first { $0.id == UUID(stable: QRLook.kind) } ?? QRLook()
        look.id = id
        if look.design == QRPhoto.id { look.design = nil }
        (look.blur, look.poster, look.card) = (nil, nil, nil)
        return look
    }
    fileprivate func qrPhoto(_ account: UUID) -> ItemModel? {
        let id = QRBackground.id(of: account)
        return first { $0.id == id }
    }
}

extension QRLook {
    var shape: QRLayout { layout.flatMap(QRLayout.init) ?? .poster }
}

enum QRLayout: String, CaseIterable, Sendable {
    case poster, card

    var title: String { self == .poster ? "Poster" : "Card" }
    /// Points, drawn three times as large: the poster is an Instagram post, 1080 × 1350.
    var size: CGSize { self == .poster ? CGSize(width: 360, height: 450) : CGSize(width: 360, height: 226) }
}

/// The QR on white, with the room around it that scanners need.
private struct QRTile: View {
    let details: QRDetails
    let side: CGFloat
    /// Working out the squares takes longer than drawing them.
    private static var known: [String: QRCode] = [:]

    var body: some View {
        let code = Self.known[details.text] ?? QRCode(details.text)
        let _ = Self.known[details.text] = code
        RoundedRectangle(cornerRadius: side * 0.1).fill(.white)
            .overlay { code?.fill(Color(hex: UInt32(details.color))).padding(side * 0.09) }
            .frame(width: side, height: side)
            .accessibilityElement()
            .accessibilityLabel("QR code")
            .accessibilityAddTraits(.isImage)
    }
}

private struct QRLogo: View {
    let logo: BankLogo
    let size: CGFloat

    var body: some View {
        Image(logo.imageName).resizable().scaledToFill().frame(width: size, height: size).clipShape(.rect(cornerRadius: size / 4))
            .accessibilityHidden(true)
    }
}

/// The shared picture has a font of its own, as the user asked. The app keeps the system's.
private func pictureFont(_ size: CGFloat, _ weight: String = "SemiBold") -> Font { .custom("Montserrat-\(weight)", fixedSize: size) }

/// The user's own picture behind a shared QR. Each account has its own, the same on every phone.
enum QRPhoto {
    static let id = "photo"

    /// `item`: the stored `QRBackground`, as its item keeps it.
    static func data(_ item: Data?) -> Data? { item.flatMap { try? JSONDecoder().decode(QRBackground.self, from: $0) }?.photo }
    static func image(_ item: Data?) -> UIImage? { data(item).flatMap { UIImage(data: $0) }?.preparingForDisplay() }

    /// Small enough to travel, and for the other phone to keep (see `QRBackground`).
    static func packed(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 1600 / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        var jpeg = Data()
        for quality in [0.8, 0.6, 0.4] {
            jpeg = renderer.jpegData(withCompressionQuality: quality) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            if jpeg.count <= 500_000 { break }
        }
        return jpeg
    }

    /// Where a layout frames it.
    static func crop(_ layout: QRLayout, in look: QRLook) -> ImageCrop {
        var crop = ImageCrop()
        if let kept = layout == .poster ? look.poster : look.card, kept.count == 3 {
            crop = ImageCrop(zoom: kept[0], x: kept[1], y: kept[2])
        }
        crop.aspect = layout.size.width / layout.size.height
        return crop
    }

    static func setCrop(_ crop: ImageCrop, _ layout: QRLayout, in look: inout QRLook) {
        let kept = [crop.zoom, crop.x, crop.y]
        if layout == .poster { look.poster = kept } else { look.card = kept }
    }

    /// Until build 252 the look and the photo stayed on each phone. The iPhone's are the ones every phone gets.
    @MainActor static func bringOver(_ repository: Repository) {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "trekk.qr.synced") else { return }
        let file = URL.applicationSupportDirectory.appending(path: "qr-background.jpg")
        let photo = (try? Data(contentsOf: file)).flatMap { packed($0) }
        var look = QRLook()
        look.design = defaults.string(forKey: "trekk.qr.design").flatMap { $0.isEmpty ? nil : $0 }
        look.layout = defaults.string(forKey: "trekk.qr.layout")
        look.hidesNumber = defaults.object(forKey: "trekk.qr.hidesNumber") as? Bool
        look.blur = defaults.object(forKey: "trekk.qr.blur") as? Double
        look.poster = defaults.array(forKey: "trekk.qr.crop.poster") as? [Double]
        look.card = defaults.array(forKey: "trekk.qr.crop.card") as? [Double]
        guard photo != nil || look != QRLook() else { return }
        do {
            if let photo { try repository.save(QRBackground(photo: photo)) }
            try repository.save(look)
            defaults.set(true, forKey: "trekk.qr.synced")
        } catch {}  // tried again at the next start
    }

    /// The part of the photo inside a crop.
    static func framed(_ photo: UIImage, _ crop: ImageCrop) -> UIImage {
        guard let image = photo.cgImage else { return photo }
        let part = crop.part(width: image.width, height: image.height)
        return image.cropping(to: CGRect(x: part.x, y: part.y, width: part.width, height: part.height)).map { UIImage(cgImage: $0) } ?? photo
    }
}

/// Behind the shared picture: the user's photo, or the design's glow without an edge under a fine grain.
private struct QRBackdrop: View {
    let design: CardDesign
    var photo: UIImage?
    /// Of the photo, from 0 to 1.
    var blur = 0.0
    var reach: CGFloat = 200

    var body: some View {
        if let photo {
            Color.clear
                // What fills past the edges is hidden but would still take touches, such as those of the switch above.
                .overlay { Image(uiImage: photo).resizable().scaledToFill().blur(radius: blur * 16, opaque: true).allowsHitTesting(false) }
                .clipped()
                .overlay { Color.black.opacity(0.45) }  // white words stay readable on any picture
        } else {
            CardSurface(design: design, radius: 0, reach: reach, isEdged: false)
                .overlay { Image(decorative: Self.grain, scale: 2).resizable(resizingMode: .tile) }
        }
    }

    /// Light and dark specks, made once.
    private static let grain: CGImage = {
        let side = 256
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for i in 0..<side * side {
            let value = Int.random(in: -34...34)
            let alpha = UInt8(abs(value)), light = value > 0 ? alpha : 0
            pixels[i * 4] = light
            pixels[i * 4 + 1] = light
            pixels[i * 4 + 2] = light
            pixels[i * 4 + 3] = alpha
        }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }()
}

/// Lying like a card: the words on the left, the QR on the right.
private struct QRCardFace<Buttons: View>: View {
    let details: QRDetails
    let design: CardDesign
    var hidesNumber = false
    /// To be shared, not the other side of a card in the app.
    var isPicture = false
    var photo: UIImage?
    var blur = 0.0
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                if let logo = details.logo { QRLogo(logo: logo, size: 32).padding(.bottom, 8) }
                Text(details.bank).font(isPicture ? pictureFont(15) : Theme.font(.subheadline, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                if let holder = details.holder { Text(holder).font(isPicture ? pictureFont(12, "Medium") : Theme.font(.caption, weight: .medium)).lineLimit(2) }
                if !hidesNumber, let number = details.number {
                    Text(number).font(isPicture ? pictureFont(12, "Regular") : Theme.font(.caption)).monospacedDigit().opacity(0.72).lineLimit(1).padding(.top, 2)
                }
                buttons.padding(.bottom, -5)  // they are touched in more room than they show
            }
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 168)
            QRTile(details: details, side: isPicture ? 168 : 136)
        }
        .foregroundStyle(design.ink)
        .padding(.leading, 16)
        .padding(.trailing, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { if isPicture { QRBackdrop(design: design, photo: photo, blur: blur) } else { CardSurface(design: design) } }
    }
}

/// What is sent: the bank on top, the QR, and whose it is.
private struct QRPoster: View {
    let details: QRDetails
    let layout: QRLayout
    /// A `CardDesign`, or empty for the card's own.
    let design: String
    let hidesNumber: Bool
    /// In place of the design.
    var photo: UIImage?
    var blur = 0.0

    var body: some View {
        // On a photo the words are white, as on a dark card.
        let design = photo == nil ? CardDesign.find(design) ?? details.design : CardDesign.all[0]
        Group {
            switch layout {
            case .card: QRCardFace(details: details, design: design, hidesNumber: hidesNumber, isPicture: true, photo: photo, blur: blur) { EmptyView() }
            case .poster:
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        if let logo = details.logo { QRLogo(logo: logo, size: 34) }
                        Text(details.bank).font(pictureFont(20))
                    }
                    Spacer(minLength: 16)
                    QRTile(details: details, side: 224)  // 0.62 of the width, about the golden section
                    Spacer(minLength: 16)
                    if let holder = details.holder { Text(holder).font(pictureFont(16)) }
                    if !hidesNumber, let number = details.number {
                        Text(number).font(pictureFont(15, "Medium")).monospacedDigit().opacity(0.8).padding(.top, 5)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(design.ink)
                .padding(.vertical, 40)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(QRBackdrop(design: design, photo: photo, blur: blur, reach: 320))
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .dynamicTypeSize(.large)  // a picture is the same for everyone
    }
}

/// What the picture that is sent is made from. It is made before the tap: made at the tap, it froze the page until the
/// share sheet came.
private struct QRPicture: Equatable {
    let details: QRDetails
    let look: QRLook
    /// The photo's item as stored, opened only when a picture is made.
    let photo: Data?

    /// Drawn here, as it must be; read and compressed away from the main thread.
    @MainActor func file() async throws -> URL {
        let design = look.design ?? "", layout = look.shape, framing = QRPhoto.crop(layout, in: look)
        let item = design == QRPhoto.id ? photo : nil
        let framed = await Task.detached { QRPhoto.image(item).map { QRPhoto.framed($0, framing) } }.value
        let renderer = ImageRenderer(content: QRPoster(details: details, layout: layout, design: design, hidesNumber: look.hidesNumber ?? false,
                                                      photo: framed, blur: look.blur ?? 0))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let image = renderer.uiImage else { throw CocoaError(.fileWriteUnknown) }
        // A folder of its own: two accounts at one bank have the same file name, and one must never send the other's QR.
        let folder = URL.temporaryDirectory.appending(path: "qr-\(UUID().uuidString)")
        let file = folder.appending(path: "\(details.bank.replacingOccurrences(of: "/", with: " ")) QR.jpg")
        try await Task.detached {
            // A JPEG is about half the PNG's size, and chat apps make one of it anyway.
            guard let data = image.jpegData(compressionQuality: 0.85) else { throw CocoaError(.fileWriteUnknown) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        }.value
        return file
    }
}

/// Sends the made picture; faint and without effect for the moment in which there is none. The system's own share
/// sheet gets the file itself: WhatsApp and Telegram could not open one wrapped by `ShareLink` (black, or nothing at all).
private struct QRShareLink<Label: View>: View {
    let file: URL?
    @ViewBuilder let label: Label

    var body: some View {
        // A button also while there is no picture, or the tap would reach the card below.
        Button { if let file { share(file) } } label: { label.opacity(file == nil ? 0.4 : 1) }
    }

    /// Presented over whatever is on screen: a `.sheet` on a card in a list is built anew when Trekk comes back.
    private func share(_ file: URL) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        guard var top = scene?.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = top.view
        top.present(sheet, animated: true)
    }
}

extension View {
    /// Keeps `file` the picture of `picture`, made once the page has come to rest.
    fileprivate func makes(_ picture: QRPicture?, into file: Binding<URL?>) -> some View {
        task(id: picture) {
            if let old = file.wrappedValue { try? FileManager.default.removeItem(at: old.deletingLastPathComponent()) }
            file.wrappedValue = nil
            guard let picture, (try? await Task.sleep(for: .seconds(0.6))) != nil else { return }
            let made = try? await picture.file()
            if !Task.isCancelled { file.wrappedValue = made }
        }
    }
}

// MARK: The page

/// An account's QR: choosing it, what it is sent with, and how that looks.
struct AccountQRView: View {
    let repository: Repository
    let accountID: UUID

    @Query private var models: [AccountModel]
    @Query private var items: [ItemModel]
    /// What was changed here and isn't stored yet: a moving slider writes once it rests.
    @State private var chosen: QRLook?
    @State private var shared: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var backdrop: UIImage?
    /// Picks the background and frames it. The other picker is for the QR.
    @State private var chooser = PictureChooser(.backdrop(aspect: 1))
    @State private var holder = ""
    @State private var number = ""
    /// What is stored of both fields. Nil until they are filled in. Without a change nothing is written, as the other phone may have been used.
    @State private var stored: [String]?
    @State private var isPicking = false
    @State private var photo: PhotosPickerItem?
    @State private var isReading = false
    @State private var isRemoving = false
    @State private var problem: String?

    var body: some View {
        let account = models.first { $0.id == accountID }?.value
        let details = account.flatMap { QRDetails(name: $0.name, style: $0.style, extra: typed(into: $0.extra)) }
        Group {
            if let details { page(details) } else {
                ContentUnavailableView("No QR yet", glyph: "qrcode").frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { Theme.background.ignoresSafeArea() }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isReading || chooser.isLoading {
                LoadingLabel(isReading ? "Reading QR" : "Adding photo").frame(maxWidth: .infinity, minHeight: 56).bottomPlace()
            } else if details == nil {
                BottomButton("Choose QR image") { isPicking = true }
            }
        }
        .toolbar {
            if details != nil {
                ToolbarItem(placement: .primaryAction) {
                    QRShareLink(file: shared) { Label("Share QR", glyph: "square.and.arrow.up") }
                        .disabled(isReading || chooser.isLoading)
                }
            }
        }
        .makes(details.map { QRPicture(details: $0, look: look, photo: items.qrPhoto(accountID)?.data) }, into: $shared)
        .navigationTitle("Bank QR")
        .navigationBarTitleDisplayMode(.inline)
        .photosPicker(isPresented: $isPicking, selection: $photo, matching: .images, preferredItemEncoding: .current)
        .task(id: photo) { await read() }
        .task(id: [holder, number]) {
            guard stored != nil, (try? await Task.sleep(for: .seconds(0.6))) != nil else { return }
            save()
        }
        .task(id: chosen) {
            guard chosen != nil, (try? await Task.sleep(for: .seconds(0.6))) != nil else { return }
            keepLook()
        }
        .onChange(of: items.qrLook(accountID)) { if chosen == $1 { chosen = nil } }
        .onChange(of: items.qrPhoto(accountID)?.updatedAt) { loadPhoto() }  // also when the other phone's arrives
        .onAppear {
            guard stored == nil else { return }
            loadPhoto()
            holder = account?.extra.holder ?? ""
            number = account?.extra.number ?? ""
            stored = [holder, number]
        }
        .onDisappear {
            save()
            keepLook()
        }
        .alert("Remove QR?", isPresented: $isRemoving) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { change { $0.qr = nil; $0.qrColor = nil } }
        }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private var look: QRLook { chosen ?? items.qrLook(accountID) }

    private func choose(_ change: (inout QRLook) -> Void) {
        var next = look
        change(&next)
        chosen = next
    }

    private func keepLook() {
        guard let next = chosen else { return }
        do {
            if try repository.items(QRLook.self).contains(next) { chosen = nil } else { try repository.save(next) }
        } catch { problem = userMessage(for: error) }
    }

    /// A scrolling page and not a form, which gives a row its new height at once: the preview and the cards below glide here.
    private func page(_ details: QRDetails) -> some View {
        let look = look, layout = look.shape, design = look.design ?? ""
        let scale = layout == .poster ? 0.7 : 0.9
        return ScrollView {
            VStack(spacing: 22) {
                SegmentedSelector("Layout", selection: Binding(get: { layout }, set: { value in choose { $0.layout = value.rawValue } }), options: QRLayout.allCases, onPage: true) { $0.title }
                ZStack(alignment: .top) {
                    QRPoster(details: details, layout: layout, design: design, hidesNumber: look.hidesNumber ?? false,
                             photo: design == QRPhoto.id ? backdrop.map { QRPhoto.framed($0, QRPhoto.crop(layout, in: look)) } : nil, blur: look.blur ?? 0)
                        .clipShape(.rect(cornerRadius: 30))
                        .scaleEffect(scale)
                        .frame(width: layout.size.width * scale, height: layout.size.height * scale)
                        .id(layout)
                        .transition(.swap)
                }
                .frame(maxWidth: .infinity)
                .frame(height: layout.size.height * scale, alignment: .top)
                .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: design)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Background").font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.muted)
                        .padding(.leading, 16).accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        designChoices(design, automatic: details.design, leading: photoChoice) { value in choose { $0.design = value.isEmpty ? nil : value } }
                        if design == QRPhoto.id, backdrop != nil {
                            HStack(spacing: 16) {
                                Text("Blur").font(Theme.font(.body)).foregroundStyle(Theme.text).accessibilityHidden(true)
                                Slider(value: Binding(get: { look.blur ?? 0 }, set: { value in choose { $0.blur = value } }), in: 0...1).tint(Theme.controlAccent).accessibilityLabel("Blur")
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                            .transition(.swap)
                        }
                    }
                    .card(radius: 22)
                    .clipShape(.rect(cornerRadius: 22))
                }
                VStack(spacing: 0) {
                    field("Name", $holder).textInputAutocapitalization(.words).frame(minHeight: 52)
                    field("Account number", $number).keyboardType(.numbersAndPunctuation).frame(minHeight: 52)
                    Toggle("Show account number", isOn: Binding(get: { !(look.hidesNumber ?? false) }, set: { shows in choose { $0.hidesNumber = !shows } }))
                        .tint(Theme.controlAccent).frame(minHeight: 52)
                }
                .font(Theme.font(.body))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 16)
                .card(radius: 22)
                HStack(spacing: 12) {
                    Button { isRemoving = true } label: { Text("Remove QR").besideButton(Theme.error) }
                    Button { isPicking = true } label: { Text("Change QR").besideButton(Theme.apricot, fill: Theme.amberWash) }
                }
                .buttonStyle(.press)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .animation(reduceMotion ? nil : .snappy, value: design == QRPhoto.id)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { FormBackgroundTap() }
        .tint(Theme.amber)
        .solidTop(Theme.background)
        .background { Theme.background.ignoresSafeArea() }
        .disabled(isReading || chooser.isLoading)
        .crops(chooser) { keep($0) }
    }

    /// The first of the backgrounds.
    private var photoChoice: some View {
        let design = look.design
        return choice("Photo", isOn: design == QRPhoto.id, pick: pickPhoto) {
            Group {
                if let backdrop { Image(uiImage: backdrop).resizable().scaledToFill().allowsHitTesting(false) }
                else { TrekkGlyph("plus").foregroundStyle(Theme.muted) }
            }
            .frame(width: 78, height: 50)
            .background(Theme.raised)
            .clipShape(.rect(cornerRadius: 10))
        }
        // A photo that is already chosen offers what to do with it.
        .accessibilityHidden(design == QRPhoto.id && backdrop != nil)
        .overlay {
            if design == QRPhoto.id, backdrop != nil {
                Menu {
                    Button("Choose Another", glyph: "photo", action: choosePhoto)
                    Button("Adjust", glyph: "crop", action: adjustPhoto)
                } label: { Color.clear.contentShape(.rect) }
                    .accessibilityLabel("Photo")
                    .accessibilityAddTraits(.isSelected)
            }
        }
        .id(QRPhoto.id)
    }

    /// Takes the photo that is there; asks for one when there is none.
    private func pickPhoto() {
        if backdrop != nil { choose { $0.design = QRPhoto.id } } else { choosePhoto() }
    }

    /// The crop page frames it as the layout on screen shows it.
    private func choosePhoto() {
        chooser.use = .backdrop(aspect: look.shape.size.width / look.shape.size.height)
        chooser.isPicking = true
    }

    private func adjustPhoto() {
        guard let stored = QRPhoto.data(items.qrPhoto(accountID)?.data) else { return choosePhoto() }
        chooser.use = .backdrop(aspect: look.shape.size.width / look.shape.size.height)
        chooser.adjust(stored, crop: QRPhoto.crop(look.shape, in: look))
    }

    private func loadPhoto() { backdrop = QRPhoto.image(items.qrPhoto(accountID)?.data) }

    private func keep(_ data: Data) {
        guard let cropped = chooser.last else { return }
        var next = look
        do {
            if data != QRPhoto.data(items.qrPhoto(accountID)?.data) {  // a new photo, which the other layout frames in its middle
                guard let packed = QRPhoto.packed(data) else { return problem = "Couldn't add photo" }
                try repository.save(QRBackground(id: QRBackground.id(of: accountID), photo: packed))
                (next.poster, next.card) = (nil, nil)
                backdrop = UIImage(data: packed)
            }
            QRPhoto.setCrop(cropped.crop, next.shape, in: &next)
            next.design = QRPhoto.id
            chosen = next
            try repository.save(next)
        } catch { problem = userMessage(for: error) }
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        HStack(spacing: 16) {
            Text(title).accessibilityHidden(true)
            ClearableTextField(title: title, text: text, prompt: "Optional").multilineTextAlignment(.trailing)
        }
    }

    /// The picture follows what is typed at once; it is saved a moment later.
    private func typed(into extra: AccountExtra) -> AccountExtra {
        guard stored != nil else { return extra }
        var extra = extra
        func trimmed(_ typed: String) -> String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }
        extra.holder = trimmed(holder).isEmpty ? nil : trimmed(holder)
        extra.number = trimmed(number).isEmpty ? nil : trimmed(number)
        return extra
    }

    private func save() {
        guard let stored, stored != [holder, number], models.contains(where: { $0.id == accountID }) else { return }
        change { $0 = typed(into: $0) }
    }

    private func change(_ change: (inout AccountExtra) -> Void) {
        do {
            try repository.updateDetails(ofAccount: accountID, change)
            stored = [holder, number]
        } catch { problem = userMessage(for: error) }
    }

    private func read() async {
        guard let photo else { return }
        isReading = true
        let data = try? await photo.loadTransferable(type: Data.self)
        let found = await Task.detached { data.flatMap { CropPicture($0) }.flatMap { QRReader.read($0.image) } }.value
        if found == nil { try? await Task.sleep(for: .seconds(0.5)) }  // iOS drops an alert while the photo picker is still closing
        isReading = false
        self.photo = nil  // so that the same photo can be chosen again
        guard let found else { return problem = "No QR found" }
        if holder.isEmpty, let name = PaymentQR.name(in: found.text) { holder = name }
        change {
            $0 = typed(into: $0)
            $0.qr = found.text
            $0.qrColor = found.color
        }
    }
}

/// The same, opened from a card.
struct AccountQRSheet: View {
    let repository: Repository
    let accountID: UUID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AccountQRView(repository: repository, accountID: accountID)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
        .environment(\.tabRest, nil)
    }
}
