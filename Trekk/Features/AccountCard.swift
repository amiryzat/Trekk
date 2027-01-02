import SwiftData
import SwiftUI

/// The amounts on an account's card.
struct AccountFigures: Equatable {
    var balanceSen = 0
    var incomeSen = 0
    var spendingSen = 0

    /// Adds up every account's transactions, so work it out where the data changes and never for each frame.
    static func all(_ data: PayLaterSnapshot, monthOf date: Date) -> [UUID: AccountFigures] {
        let confirmed = data.transactions.filter { $0.status == .confirmed }
        let byAccount = Dictionary(grouping: confirmed, by: \.accountID)
        let profiled = Set(data.profiles.map(\.id))
        return Dictionary(uniqueKeysWithValues: data.accounts.map { account in
            let month = Ledger.totals(for: byAccount[account.id, default: []], inMonthOf: date)
            // PayLater cards show what is owed, including instalments paid before tracking started.
            let balance = profiled.contains(account.id)
                ? (data.ledger.creditSen[account.id] ?? 0) - data.ledger.outstandingSen(for: account.id)
                : Ledger.balanceSen(for: account, transactions: confirmed)
            return (account.id, AccountFigures(balanceSen: balance, incomeSen: month.incomeSen, spendingSen: month.spendingSen))
        })
    }

    /// The user's own money: no debts, and nothing left out of Net Worth.
    static func availableSen(_ accounts: [Account], _ figures: [UUID: AccountFigures]) -> Int {
        accounts.filter { $0.provider != .paylater && $0.provider != .creditCard && $0.extra.leftOutOfNetWorth != true }
            .reduce(0) { $0 + (figures[$1.id]?.balanceSen ?? 0) }
    }
}

/// An account as a bank card: on Home, in the accounts screen and in the editor. Looks the same in Dark and Light.
struct AccountCard: View, Identifiable {
    static let height: CGFloat = 212

    let id: UUID
    let name: String
    let style: CardStyle
    let figures: AccountFigures
    private(set) var extra = AccountExtra()
    private var takesQR = false
    private let logoSize: CGFloat
    /// Only where a card can be turned over: not in the editor.
    @Environment(CardSides.self) private var sides: CardSides?
    @AppStorage(HideBalancesButton.key, store: .standard) private var hidden = false

    init(id: UUID, name: String, style: CardStyle, figures: AccountFigures, logoSize: CGFloat = 34) {
        self.id = id
        self.name = name
        self.style = style
        self.figures = figures
        self.logoSize = logoSize
    }

    init(_ account: Account, _ figures: AccountFigures?, logoSize: CGFloat = 34) {
        self.init(id: account.id, name: account.name, style: account.style, figures: figures ?? AccountFigures(), logoSize: logoSize)
        extra = account.extra
        takesQR = account.takesQR
    }

    var body: some View {
        if let sides, takesQR { front.modifier(TurningCard(card: self, sides: sides)) } else { front }
    }

    private var front: some View {
        let ink = style.design.ink
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                AccountLogo(style: style, ink: ink, size: logoSize)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(ink)
                    Text(style.kind).font(Theme.font(.footnote)).foregroundStyle(ink.opacity(0.62))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                if let sides, takesQR {
                    CardQRButton(card: self, sides: sides).foregroundStyle(ink).padding(.vertical, -4).padding(.trailing, -6)
                }
            }
            .frame(minHeight: 40)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                CardAmount(sen: figures.balanceSen, hidden: hidden).foregroundStyle(ink)
                HideBalancesButton().foregroundStyle(ink.opacity(0.62))
            }
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                figure("Income this month", figures.incomeSen, ink)
                Rectangle().fill(ink.opacity(0.14)).frame(width: 1, height: 24)
                figure("Spent this month", figures.spendingSen, ink)
            }
        }
        .padding(EdgeInsets(top: 14, leading: 18, bottom: 16, trailing: 18))
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .background(CardSurface(design: style.design))
        .contentShape(.rect(cornerRadius: 24))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)  // the card keeps its size
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityActions {
            Button(hidden ? "Show balances" : "Hide balances") { hidden.toggle() }
            if let sides, takesQR, sides.hasButton(id) {
                Button(extra.qr == nil ? "Add QR" : "Show QR") { CardQRButton(card: self, sides: sides).act() }
            }
        }
    }

    private func figure(_ title: String, _ sen: Int, _ ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(Theme.font(.caption2)).foregroundStyle(ink.opacity(0.72))
            Text(hidden ? "RM ••••" : Money.format(sen))
                .font(Theme.font(.footnote, weight: .medium)).foregroundStyle(ink)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.2), value: hidden)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var spoken: String {
        guard !hidden else { return "\(name), \(style.kind), amounts hidden" }
        return "\(name), \(style.kind), balance \(Money.format(figures.balanceSen)), income this month \(Money.format(figures.incomeSen)), spent this month \(Money.format(figures.spendingSen))"
    }
}

/// The page after the last account in the deck on Home.
struct ManageCard: View {
    let availableSen: Int
    @AppStorage(HideBalancesButton.key, store: .standard) private var hidden = false

    var body: some View {
        let ink = CardDesign.all[0].ink
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text("Available funds").font(Theme.font(.subheadline)).foregroundStyle(ink.opacity(0.62)).lineLimit(1)
                    HideBalancesButton().foregroundStyle(ink.opacity(0.62)).padding(.vertical, -12)
                }
                CardAmount(sen: availableSen, hidden: hidden, style: .title).foregroundStyle(ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            TrekkGlyph("plus")
                .font(.system(size: 20, weight: .medium)).foregroundStyle(ink)
                .frame(width: 44, height: 44)
                .background(ink.opacity(0.1), in: .circle)
                .overlay(Circle().strokeBorder(ink.opacity(0.35), lineWidth: 0.5))
            Spacer(minLength: 0)
            Text("Manage cards").font(Theme.font(.headline, weight: .semibold)).foregroundStyle(ink)
            Text("Add, reorder & customise your accounts").font(Theme.font(.caption)).foregroundStyle(ink.opacity(0.62))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(18)
        .frame(maxWidth: .infinity)
        .frame(height: AccountCard.height)
        .background(CardSurface(design: CardDesign.all[0]))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Manage cards. Available funds \(hidden ? "hidden" : Money.format(availableSen))")
        .accessibilityAction(named: hidden ? "Show balances" : "Hide balances") { hidden.toggle() }
    }
}

/// "RM 1,250.50" with the ringgit big, or dots while balances are hidden.
struct CardAmount: View {
    let sen: Int
    let hidden: Bool
    var style = Font.TextStyle.largeTitle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let digits = Money.format(sen).drop { "-RM".contains($0) }
        // Both always take their room, so the eye stays under the finger.
        ZStack(alignment: .leading) {
            Text("\(small(sen < 0 ? "− " : ""))\(unit)\(large(String(digits.dropLast(3))))\(Text(digits.suffix(3)).font(Theme.font(.title2, weight: .semibold)))")
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .animation(.snappy, value: sen)
                .opacity(hidden ? 0 : 1)
            Text("\(unit)\(large("••••"))").opacity(hidden ? 1 : 0)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .animation(.easeOut(duration: 0.2), value: hidden)
    }

    private var unit: Text { small("RM ") }
    private func small(_ text: String) -> Text { Text(text).font(Theme.font(.title3, weight: .medium)) }
    private func large(_ text: String) -> Text { Text(text).font(Theme.font(style, weight: .bold)) }
}

extension EnvironmentValues {
    @Entry var cardIsDragged = false
}

/// The eye. Hides the amounts on every card and in the accounts screen of this phone.
struct HideBalancesButton: View {
    static let key = "trekk.hideBalances"
    @AppStorage(key, store: .standard) private var hidden = false
    @Environment(\.cardIsDragged) private var isDragged

    var body: some View {
        // On a card that moves with the finger, the end of a short drag counts as a tap.
        Button { if !isDragged { hidden.toggle() } } label: {
            TrekkGlyph(hidden ? "eye.slash" : "eye")
                .font(Theme.font(.subheadline, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy, value: hidden)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityLabel(hidden ? "Show balances" : "Hide balances")
    }
}

/// The bank's logo, or the plain icon on a tile.
struct AccountLogo: View {
    let style: CardStyle
    var ink = Theme.text
    var size: CGFloat = 40
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var profiles: [PayLaterAccountModel]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size / 4)
        let providerName = style.payLaterAccountID.flatMap { id in
            profiles.first { $0.id == id }.flatMap { PayLaterProvider(rawValue: $0.providerRaw)?.imageName }
        }
        let providerImage = providerName.flatMap { UIImage(named: $0) }
        let shown = style.logo?.id ?? (providerImage == nil ? style.icon.id : providerName ?? style.icon.id)
        ZStack {
            if let logo = style.logo {
                Image(logo.imageName).resizable().scaledToFill()
            } else if let providerImage {
                Image(uiImage: providerImage).resizable().scaledToFill()
            } else {
                ink.opacity(0.08)
                TrekkGlyph(style.icon.symbolName, size: size * 0.42).dynamicTypeSize(.large).foregroundStyle(ink)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(ink.opacity(0.12), lineWidth: 0.5))
        .id(shown)
        .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
        .animation(.spring(duration: 0.4, bounce: 0.4), value: shown)
        .accessibilityHidden(true)
    }
}

/// Near black with a glow from the bottom right corner, or silver for a light design.
struct CardSurface: View {
    let design: CardDesign
    var radius: CGFloat = 24
    /// How far the glow comes.
    var reach: CGFloat = 200
    /// The thin line around a card.
    var isEdged = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        let glow = design.glow.map { Color(hex: UInt32($0)) } ?? .white
        let light = design.glow == nil ? 0.0 : 1
        let sheen: [Color] = design.isLight ? [Color(hex: 0xEEF0F4), Color(hex: 0xFBFCFD), Color(hex: 0xCFD4DC)]
            : [Color(hex: 0x1D1D20), Color(hex: 0x202023), Color(hex: 0x111113)]
        shape
            .fill(LinearGradient(stops: zip(sheen, [0, 0.4, 0.8]).map { Gradient.Stop(color: $0, location: $1) },
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                shape.fill(RadialGradient(stops: [.init(color: glow.opacity(0.95 * light), location: 0),
                                                  .init(color: glow.opacity(0.5 * light), location: 0.4),
                                                  .init(color: glow.opacity(0.12 * light), location: 0.75),
                                                  .init(color: glow.opacity(0), location: 1)],
                                          center: .bottomTrailing, startRadius: 0, endRadius: reach))
            }
            .overlay {
                if isEdged {
                    shape.strokeBorder(LinearGradient(colors: design.isLight ? [.white, .black.opacity(0.12)]
                                                      : [glow.opacity(0.2 + 0.4 * light), glow.opacity(0.08), glow.opacity(0.08 + 0.2 * light)],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                }
            }
    }
}

extension CardDesign {
    var ink: Color { isLight ? Color(hex: 0x17171C) : .white }
}
