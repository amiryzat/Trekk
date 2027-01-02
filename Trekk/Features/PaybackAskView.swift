import SwiftData
import SwiftUI

/// What to send somebody who owes the user: a message, and the QR of the account the money should go to.
struct PaybackAskView: View {
    let person: PaybackLedger.Person

    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query private var items: [ItemModel]
    @Environment(\.dynamicTypeSize) private var textSize
    /// Stays with this phone: the account of the last QR that was asked with.
    @AppStorage("trekk.paybacks.qr") private var lastAccount = ""
    @State private var amountText: String
    /// Once the user has changed it, it stays as they wrote it.
    @State private var ownMessage: String?
    @State private var copied = false
    @State private var backdrop: UIImage?
    @State private var file: URL?

    init(person: PaybackLedger.Person) {
        self.person = person
        _amountText = State(initialValue: moneyText(person.netSen))
    }

    var body: some View {
        let accounts = moneyAccounts(accountModels).filter { $0.extra.qr != nil }
        let account = accounts.first { $0.id.uuidString == lastAccount } ?? accounts.first
        let details = account.flatMap { QRDetails(name: $0.name, style: $0.style, extra: $0.extra) }
        let look = account.map { items.qrLook($0.id) } ?? QRLook(), photo = account.flatMap { items.qrPhoto($0.id)?.data }
        let message = ownMessage ?? person.request((try? Money.parse(amountText).get()) ?? person.netSen, pay: details.flatMap { pay($0, look) })
        CardPage {
            HeroAmount(title: "AMOUNT") { MoneyField(text: $amountText, large: true, slides: true).fixedSize() }.cardListRow()
            if let account, let details { preview(details, look).accessibilityLabel("QR of \(account.name)").cardListRow() }
            if accounts.count > 1 {
                AccountPicker(title: "Pay to", accounts: accounts, selection: Binding(get: { account?.id }, set: { lastAccount = $0?.uuidString ?? "" }))
                    .padding(16).card(radius: 22).cardListRow()
            }
            Section {
                ClearableTextField(title: "Message", text: Binding(get: { message }, set: { ownMessage = $0 }), axis: .vertical)
                    .font(Theme.font(.body)).padding(16).card(radius: 22).cardListRow()
            } header: { Text("Message").foregroundStyle(Theme.muted).cardAlignedHeader() }
        }
        .navigationTitle("Ask for payment")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .themedScroll()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button { UIPasteboard.general.string = message; copied = true } label: { Text(copied ? "Copied" : "Copy message").besideButton(Theme.text) }
                if details == nil {
                    Button { shareSheet(message) } label: { Text("Share").besideButton(Theme.onAction, fill: Theme.actionFill) }
                } else {
                    // Without the words: WhatsApp on the iPhone takes a picture or a text, and loses one of two.
                    QRShareLink(file: file) { Text("Share QR").besideButton(Theme.onAction, fill: Theme.actionFill) }
                }
            }
            .buttonStyle(.press)
            .bottomPlace()
        }
        .task(id: copied) {
            guard copied, (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
            copied = false
        }
        .task(id: photo) { backdrop = await Task.detached { QRPhoto.image(photo) }.value }
        .makes(details.map { QRPicture(details: $0, look: look, photo: photo) }, into: $file)
    }

    private func pay(_ details: QRDetails, _ look: QRLook) -> String? {
        guard look.hidesNumber != true, let number = details.number else { return nil }
        return ["\(details.bank) \(number)", details.holder.map { "(\($0))" }].compactMap { $0 }.joined(separator: " ")
    }

    private func preview(_ details: QRDetails, _ look: QRLook) -> some View {
        let layout = look.shape, design = look.design ?? "", scale = layout == .poster ? 0.55 : 0.85
        return QRPoster(details: details, layout: layout, design: design, hidesNumber: look.hidesNumber ?? false,
                        photo: design == QRPhoto.id ? backdrop.map { QRPhoto.framed($0, QRPhoto.crop(layout, in: look)) } : nil, blur: look.blur ?? 0)
            .clipShape(.rect(cornerRadius: 30))
            .scaleEffect(scale)
            .frame(width: layout.size.width * scale, height: layout.size.height * scale)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isImage)
    }
}
