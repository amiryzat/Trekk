import SwiftUI
import UIKit

/// Colors and shared pieces from the Stitch "Obsidian Amber" design.
enum Theme {
    /// System (San Francisco) font; scales with Dynamic Type.
    static func font(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, weight: weight)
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
    static let income = Color(hex: 0x4ADE80)
    static let amberWash = amber.opacity(0.14)
    static let hairline = Color.white.opacity(0.10)
    /// Soft card edge: faint at the top, almost gone at the bottom.
    static let softEdge = LinearGradient(
        colors: [.white.opacity(0.12), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom)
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

    /// Calmer tint for the spending trend card so the line stays the focus.
    static let trendGradient = LinearGradient(
        stops: [
            .init(color: Theme.raised.opacity(0.6), location: 0),
            .init(color: Theme.burntOrange.opacity(0.10), location: 0.7),
            .init(color: Theme.amber.opacity(0.22), location: 1)
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    static let allAccountsGradient = LinearGradient(
        stops: [
            .init(color: Theme.raised.opacity(0.6), location: 0),
            .init(color: Theme.burntOrange.opacity(0.28), location: 0.62),
            .init(color: Theme.amber.opacity(0.62), location: 1)
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
}

/// App canvas: black with a soft orange glow in the top-right corner; glass cards refract it.
struct AppBackground: View {
    var body: some View {
        ZStack {
            Color.black
            RadialGradient(
                colors: [Color(hex: 0xE8742E).opacity(0.85), Color(hex: 0x8A2A0C).opacity(0.45), .clear],
                center: .topTrailing, startRadius: 0, endRadius: 340)
        }
        .ignoresSafeArea()
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension View {
    /// Liquid-glass card: refracts whatever is behind it.
    func card(radius: CGFloat = 16) -> some View {
        glassEffect(.regular, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.softEdge, lineWidth: 0.5))
    }

    /// Liquid-glass card over a colour wash: the glass refracts the wash and the screen behind it.
    func glassCard(radius: CGFloat = 24, tint: LinearGradient) -> some View {
        glassEffect(.regular, in: .rect(cornerRadius: radius))
            .background { tint.clipShape(.rect(cornerRadius: radius)) }
            .overlay {
                RoundedRectangle(cornerRadius: radius)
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

    /// Glass behind a Form/List row.
    func glassListRow() -> some View {
        listRowBackground(Color.clear.glassEffect(.regular, in: .rect))
    }

    /// A List row that draws its own card, so it slides with swipe-to-delete.
    func cardListRow() -> some View {
        listRowInsets(EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    /// Section header aligned to the card edges (cards use 20pt row insets).
    func cardAlignedHeader() -> some View {
        listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
    }

    func groupedCardListRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    /// One row of a grouped list. Each row is real glass, but its glass is extended past the edges it shares
    /// with a neighbour and clipped away, so the rim highlight does not draw hard lines between rows.
    func groupedCard(position: GroupedRowPosition) -> some View {
        let shape = rowShape(position)
        return background {
            Color.clear
                .glassEffect(.regular, in: shape)
                .padding(.top, position.roundsTop ? 0 : -16)
                .padding(.bottom, position.roundsBottom ? 0 : -16)
        }
        .clipShape(shape)
            .overlay {
                // Outer edge only: trim the 1pt strip on sides that touch a neighbouring row.
                shape.strokeBorder(Theme.softEdge, lineWidth: 0.5)
                    .mask {
                        Rectangle()
                            .padding(.top, position.roundsTop ? 0 : 1)
                            .padding(.bottom, position.roundsBottom ? 0 : 1)
                    }
            }
            .overlay(alignment: .bottom) {
                if position.showsDivider {
                    Rectangle()
                        .fill(.white.opacity(0.06))
                        .frame(height: 0.5)
                        .padding(.leading, 66)
                        .padding(.trailing, 14)
                }
            }
    }

    private func rowShape(_ position: GroupedRowPosition) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            cornerRadii: .init(
                topLeading: position.roundsTop ? 18 : 0,
                bottomLeading: position.roundsBottom ? 18 : 0,
                bottomTrailing: position.roundsBottom ? 18 : 0,
                topTrailing: position.roundsTop ? 18 : 0
            )
        )
    }

    /// Black-to-orange canvas behind a List or Form.
    func themedScroll() -> some View {
        scrollContentBackground(.hidden)
            .background { AppBackground() }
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
    /// Tighter vertical padding and no side padding, for rows that sit inside another card.
    var compact = false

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
            .minimumScaleFactor(0.85)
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
        .padding(compact ? EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0) : EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14))
        .glassEffect(drawsCard ? .regular : .identity, in: .rect(cornerRadius: 16))
        .overlay {
            if drawsCard {
                RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.softEdge, lineWidth: 0.5)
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
        .glassCard(tint: gradient)
    }
}

/// Shared transaction list row used on Home and Transactions.
struct TransactionRow: View {
    let transaction: Transaction
    let accounts: [Account]
    let categories: [Category]
    var showDate = false
    var grouped = false
    /// Home "Recent Activity" card: no year in the date, income in green, tight padding.
    var homeCard = false

    var body: some View {
        let account = accounts.first { $0.id == transaction.accountID }?.name ?? "Unknown account"
        let destination = accounts.first { $0.id == transaction.destinationAccountID }?.name
        let category = categories.first { $0.id == transaction.categoryID }?.name
        let typeName = transaction.type?.rawValue.capitalized ?? "Transaction"
        let title = transaction.merchant ?? category ?? typeName
        let time = transaction.occurredAt.map { date -> String in
            let zone = Date.FormatStyle(timeZone: Ledger.timeZone)
            if homeCard { return date.formatted(zone.day().month(.abbreviated)) + " · " + date.formatted(zone.hour().minute()) }
            return date.formatted(Date.FormatStyle(date: showDate ? .abbreviated : .omitted, time: .shortened, timeZone: Ledger.timeZone))
        }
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
            amountColor: incoming ? (homeCard ? Theme.income : Theme.apricot) : transaction.type == .transfer ? Theme.muted : Theme.text,
            caption: transaction.type == .transfer ? "Transfer" : account,
            drawsCard: !grouped,
            compact: homeCard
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
