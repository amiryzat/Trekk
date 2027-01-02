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
        holder = extra.holder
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
                    AccountCardBack(details: details, edit: { sides.editing = QRTarget(id: card.id) }).transition(.identity)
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
    let details: QRDetails
    let edit: () -> Void
    @AppStorage(QRLook.layoutKey, store: .standard) private var layout = QRLayout.poster
    @AppStorage(QRLook.designKey, store: .standard) private var design = ""
    @AppStorage(QRLook.numberKey, store: .standard) private var hidesNumber = false
    @Environment(\.cardIsDragged) private var isDragged
    @State private var copied = false

    var body: some View {
        let ink = details.design.ink
        QRCardFace(details: details, design: details.design) {
            HStack(spacing: 6) {
                ShareLink(item: QRPicture(details: details, layout: layout, design: design, hidesNumber: hidesNumber),
                          preview: SharePreview("\(details.bank) QR")) { icon("square.and.arrow.up", ink) }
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
    }

    private func icon(_ name: String, _ ink: Color) -> some View {
        TrekkGlyph(name, size: 17).foregroundStyle(ink)
            .frame(width: 34, height: 34).background(ink.opacity(0.1), in: .circle)
            .frame(height: 44).contentShape(.rect)
    }
}

// MARK: The looks

/// What was last chosen for a shared picture, on this phone.
enum QRLook {
    static let layoutKey = "trekk.qr.layout", designKey = "trekk.qr.design", numberKey = "trekk.qr.hidesNumber"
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

/// Behind the shared picture: the design with its glow but no edge, under fine green waves.
private struct QRBackdrop: View {
    let design: CardDesign
    var reach: CGFloat = 200

    var body: some View {
        CardSurface(design: design, radius: 0, reach: reach, isEdged: false)
            .overlay {
                Canvas { context, size in
                    var waves = Path()
                    for row in stride(from: -20.0, through: size.height + 20, by: 13) {
                        for x in stride(from: 0.0, through: size.width + 4, by: 4) {
                            let point = CGPoint(x: x, y: row + 11 * sin(x / 52 + row / 61) + 5 * sin(x / 23 - row / 37))
                            if x == 0 { waves.move(to: point) } else { waves.addLine(to: point) }
                        }
                    }
                    context.stroke(waves, with: .color(Color(hex: 0x22C58A).opacity(0.38)), lineWidth: 1)
                }
            }
            .clipped()
    }
}

/// Lying like a card: the words on the left, the QR on the right.
private struct QRCardFace<Buttons: View>: View {
    let details: QRDetails
    let design: CardDesign
    var hidesNumber = false
    /// To be shared, not the other side of a card in the app.
    var isPicture = false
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
            QRTile(details: details, side: 168)
        }
        .foregroundStyle(design.ink)
        .padding(.leading, 16)
        .padding(.trailing, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { if isPicture { QRBackdrop(design: design) } else { CardSurface(design: design) } }
    }
}

/// What is sent: the bank on top, the QR, and whose it is.
private struct QRPoster: View {
    let details: QRDetails
    let layout: QRLayout
    /// A `CardDesign`, or empty for the card's own.
    let design: String
    let hidesNumber: Bool

    var body: some View {
        let design = CardDesign.find(design) ?? details.design
        Group {
            switch layout {
            case .card: QRCardFace(details: details, design: design, hidesNumber: hidesNumber, isPicture: true) { EmptyView() }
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
                .background(QRBackdrop(design: design, reach: 320))
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .dynamicTypeSize(.large)  // a picture is the same for everyone
    }
}

/// The picture that is sent. It is made when the user has chosen where it goes.
private struct QRPicture: Transferable {
    let details: QRDetails
    let layout: QRLayout
    let design: String
    let hidesNumber: Bool

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { try await $0.png() }
            .suggestedFileName { "\($0.details.bank) QR.png" }
    }

    @MainActor private func png() throws -> Data {
        let renderer = ImageRenderer(content: QRPoster(details: details, layout: layout, design: design, hidesNumber: hidesNumber))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

// MARK: The page

/// An account's QR: choosing it, what it is sent with, and how that looks.
struct AccountQRView: View {
    let repository: Repository
    let accountID: UUID

    @Query private var models: [AccountModel]
    @AppStorage(QRLook.layoutKey, store: .standard) private var layout = QRLayout.poster
    @AppStorage(QRLook.designKey, store: .standard) private var design = ""
    @AppStorage(QRLook.numberKey, store: .standard) private var hidesNumber = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
            if isReading {
                LoadingLabel("Reading QR").frame(maxWidth: .infinity, minHeight: 56).bottomPlace()
            } else if let details {
                ShareLink(item: QRPicture(details: details, layout: layout, design: design, hidesNumber: hidesNumber),
                          preview: SharePreview("\(details.bank) QR")) { Text("Share QR").bottomWords() }
                    .buttonStyle(.press)
                    .bottomPlace()
            } else {
                BottomButton("Choose QR image") { isPicking = true }
            }
        }
        .navigationTitle("Bank QR")
        .navigationBarTitleDisplayMode(.inline)
        .photosPicker(isPresented: $isPicking, selection: $photo, matching: .images, preferredItemEncoding: .current)
        .task(id: photo) { await read() }
        .task(id: [holder, number]) {
            guard stored != nil, (try? await Task.sleep(for: .seconds(0.6))) != nil else { return }
            save()
        }
        .onAppear {
            guard stored == nil else { return }
            holder = account?.extra.holder ?? ""
            number = account?.extra.number ?? ""
            stored = [holder, number]
        }
        .onDisappear(perform: save)
        .alert("Remove QR?", isPresented: $isRemoving) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { change { $0.qr = nil; $0.qrColor = nil } }
        }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func page(_ details: QRDetails) -> some View {
        Form {
            KindSelector("Layout", selection: $layout, options: QRLayout.allCases) { $0.title }
            Section {
                let scale = layout == .poster ? 0.7 : 0.9
                QRPoster(details: details, layout: layout, design: design, hidesNumber: hidesNumber)
                    .clipShape(.rect(cornerRadius: 30))
                    .scaleEffect(scale)
                    .frame(width: layout.size.width * scale, height: layout.size.height * scale)
                    .id(layout)
                    .transition(.swap)
                    .frame(maxWidth: .infinity)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: design)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section {
                designChoices(design, automatic: details.design) { design = $0 }
            } header: {
                Text("Background").foregroundStyle(Theme.muted)
            }
            .listRowBackground(Theme.card)
            Section {
                field("Name", $holder).textInputAutocapitalization(.words)
                field("Account number", $number).keyboardType(.numbersAndPunctuation)
                Toggle("Show account number", isOn: Binding(get: { !hidesNumber }, set: { hidesNumber = !$0 })).tint(Theme.controlAccent)
            }
            .listRowBackground(Theme.card)
            Section {
                HStack(spacing: 12) {
                    Button { isRemoving = true } label: { Text("Remove QR").besideButton(Theme.error) }
                    Button { isPicking = true } label: { Text("Change QR").besideButton(Theme.apricot, fill: Theme.amberWash) }
                }
                .buttonStyle(.press)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .tint(Theme.amber)
        .themedForm()
        .contentMargins(.top, 12, for: .scrollContent)
        .disabled(isReading)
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
