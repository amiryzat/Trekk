import SwiftUI
import UIKit
import CoreText

/// Colors and shared pieces from the Stitch "Obsidian Amber" design.
enum Theme {
    enum FontWeight {
        case regular, medium, semibold, bold

        var name: String {
            switch self {
            case .regular: "Montserrat-Regular"
            case .medium: "Montserrat-Medium"
            case .semibold: "Montserrat-SemiBold"
            case .bold: "Montserrat-Bold"
            }
        }
    }

    private static let fontSizes: [Font.TextStyle: CGFloat] = [
        .largeTitle: 34, .title: 28, .title2: 22, .title3: 20,
        .headline: 17, .body: 17, .callout: 16, .subheadline: 15,
        .footnote: 13, .caption: 12, .caption2: 11,
    ]

    static func font(_ style: Font.TextStyle, weight: FontWeight = .regular) -> Font {
        .custom(weight.name, size: fontSizes[style] ?? 17, relativeTo: style)
    }

    static func registerFonts() {
        guard let url = Bundle.main.url(forResource: "Montserrat", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    @MainActor
    static func configureTypography() {
        let font: (FontWeight, CGFloat) -> UIFont = { weight, size in
            UIFont(name: weight.name, size: size) ?? .systemFont(ofSize: size)
        }
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: font(.bold, 34)]
        UINavigationBar.appearance().titleTextAttributes = [.font: font(.semibold, 17)]
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: font(.medium, 17)], for: .normal)
        UITabBarItem.appearance().setTitleTextAttributes([.font: font(.medium, 10)], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: font(.medium, 13)], for: .normal)
        UITextField.appearance().font = font(.regular, 17)
        UITextView.appearance().font = font(.regular, 17)
    }

    static let background = Color(hex: 0x080808)
    static let secondaryBackground = Color(hex: 0x111111)
    static let card = Color(hex: 0x191919)
    static let raised = Color(hex: 0x242424)
    static let text = Color.white
    static let muted = Color(hex: 0xA1A1A1)
    static let amber = Color(hex: 0xFF7938)
    static let apricot = Color(hex: 0xFFAA70)
    static let burntOrange = Color(hex: 0xE95D20)
    static let amberWash = amber.opacity(0.14)
    static let hairline = Color.white.opacity(0.10)
    static let chartColors = [
        apricot,
        amber.opacity(0.82),
        burntOrange.opacity(0.78),
        Color(hex: 0xC58E76),
        Color(hex: 0x92736A),
        Color(hex: 0x625955),
    ]

    static func providerGradient(_ provider: Provider) -> LinearGradient {
        let strength: Double = switch provider {
        case .maybank: 0.72
        case .gxbank: 0.62
        case .ryt: 0.54
        case .tng: 0.66
        case .cash: 0.46
        case .other: 0.40
        }
        return LinearGradient(
            stops: [
                .init(color: Theme.raised.opacity(0.55), location: 0),
                .init(color: Theme.burntOrange.opacity(strength * 0.45), location: 0.56),
                .init(color: Theme.amber.opacity(strength), location: 1)
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }

    static let allAccountsGradient = LinearGradient(
        stops: [
            .init(color: Theme.raised.opacity(0.6), location: 0),
            .init(color: Theme.burntOrange.opacity(0.28), location: 0.62),
            .init(color: Theme.amber.opacity(0.62), location: 1)
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
}

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension View {
    func card(radius: CGFloat = 16) -> some View {
        background(Theme.card, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.hairline))
    }

    /// A List row that draws its own card, so it slides with swipe-to-delete.
    func cardListRow() -> some View {
        listRowInsets(EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    func groupedCardListRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    func groupedCard(position: GroupedRowPosition) -> some View {
        background(Theme.card)
            .overlay(alignment: .bottom) {
                if position.showsDivider {
                    Rectangle()
                        .fill(Theme.hairline)
                        .frame(height: 0.5)
                        .padding(.leading, 66)
                        .padding(.trailing, 14)
                }
            }
            .clipShape(
                UnevenRoundedRectangle(
                    cornerRadii: .init(
                        topLeading: position.roundsTop ? 18 : 0,
                        bottomLeading: position.roundsBottom ? 18 : 0,
                        bottomTrailing: position.roundsBottom ? 18 : 0,
                        topTrailing: position.roundsTop ? 18 : 0
                    )
                )
            )
    }

    /// Dark canvas behind a List or Form.
    func themedScroll() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.background)
    }
}

enum GroupedRowPosition {
    case only, first, middle, last

    static func at(_ index: Int, count: Int) -> Self {
        if count == 1 { return .only }
        if index == 0 { return .first }
        if index == count - 1 { return .last }
        return .middle
    }

    var roundsTop: Bool { self == .only || self == .first }
    var roundsBottom: Bool { self == .only || self == .last }
    var showsDivider: Bool { self != .only && self != .last }
}

struct IconBadge: View {
    let symbol: String
    var highlighted = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Theme.apricot)
            .frame(width: 40, height: 40)
            .background(highlighted ? Theme.amberWash : Theme.raised, in: .rect(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

/// Badge, title and subtitle, with optional right-aligned amount and caption.
struct CardRow: View {
    let symbol: String
    var highlighted = false
    let title: String
    var subtitle: String?
    var amount: String?
    var amountColor = Theme.text
    var caption: String?
    var drawsCard = true

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(symbol: symbol, highlighted: highlighted)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                if let subtitle {
                    Text(subtitle).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if let amount {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(amount)
                        .font(Theme.font(.callout, weight: .semibold))
                        .foregroundStyle(amountColor)
                    if let caption {
                        Text(caption).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                }
                .lineLimit(1)
                .layoutPriority(1)
            }
        }
        .padding(14)
        .background {
            if drawsCard {
                RoundedRectangle(cornerRadius: 16).fill(Theme.card)
            }
        }
        .overlay {
            if drawsCard {
                RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.hairline)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Dark card with a frosted-glass gradient, used in the account carousel.
struct AccountCard: View {
    let title: String
    let subtitle: String
    let icon: String
    let gradient: LinearGradient
    let balance: Int
    let spending: Int
    let income: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Theme.apricot)
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.08), in: .rect(cornerRadius: 10))
                Text(subtitle.uppercased())
                    .font(Theme.font(.caption, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.72))
                Spacer()
                Image(systemName: "wave.3.right")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.white.opacity(0.72))
            }

            Spacer(minLength: 14)
            Text("CURRENT BALANCE")
                .font(Theme.font(.caption2, weight: .semibold))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.56))
            Text(Money.format(balance))
                .font(Theme.font(.title2, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Spacer(minLength: 14)
            HStack {
                Text(title)
                    .font(Theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
                Spacer()
                Text("IN \(Money.format(income))  ·  OUT \(Money.format(spending))")
                    .font(Theme.font(.caption2, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .frame(height: 204)
        .background {
            ZStack {
                Theme.secondaryBackground
                gradient
                LinearGradient(
                    colors: [.white.opacity(0.09), .clear, .black.opacity(0.18)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .clipShape(.rect(cornerRadius: 24))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.24), .white.opacity(0.04), Theme.apricot.opacity(0.22)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        }
        .shadow(color: Theme.amber.opacity(0.16), radius: 24, y: 12)
    }
}

/// Shared transaction list row used on Home and Transactions.
struct TransactionRow: View {
    let transaction: Transaction
    let accounts: [Account]
    let categories: [Category]
    var showDate = false
    var grouped = false

    var body: some View {
        let account = accounts.first { $0.id == transaction.accountID }?.name ?? "Unknown account"
        let destination = accounts.first { $0.id == transaction.destinationAccountID }?.name
        let category = categories.first { $0.id == transaction.categoryID }?.name
        let typeName = transaction.type?.rawValue.capitalized ?? "Transaction"
        let title = transaction.merchant ?? category ?? typeName
        let time = transaction.occurredAt?.formatted(
            Date.FormatStyle(date: showDate ? .abbreviated : .omitted, time: .shortened, timeZone: Ledger.timeZone))
        let detail = transaction.type == .transfer
            ? "\(account) → \(destination ?? "Unknown account")"
            : category ?? typeName
        let incoming = transaction.type == .income || transaction.type == .refund
        let subtitle = [detail == title ? nil : detail, time].compactMap { $0 }.joined(separator: " · ")

        return CardRow(
            symbol: symbol(type: transaction.type, category: category),
            highlighted: incoming,
            title: title,
            subtitle: subtitle,
            amount: amountText(transaction),
            amountColor: incoming ? Theme.apricot : transaction.type == .transfer ? Theme.muted : Theme.text,
            caption: transaction.type == .transfer ? "Transfer" : account,
            drawsCard: !grouped
        )
    }

    private func symbol(type: TransactionType?, category: String?) -> String {
        switch type {
        case .transfer: "arrow.left.arrow.right"
        case .income: "building.columns"
        case .refund: "arrow.uturn.backward"
        default: categorySymbol(category)
        }
    }

    private func amountText(_ t: Transaction) -> String {
        guard let sen = t.amountSen else { return "—" }
        switch t.type {
        case .expense: return "-" + Money.format(sen)
        case .income, .refund: return "+" + Money.format(sen)
        default: return Money.format(sen)
        }
    }
}
