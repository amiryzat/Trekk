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

    /// How strongly a provider's bank card blooms (0...1).
    static func providerBloom(_ provider: Provider) -> Double {
        switch provider {
        case .maybank: 0.72
        case .gxbank: 0.62
        case .ryt: 0.54
        case .tng: 0.66
        case .cash: 0.46
        case .creditCard: 0.58
        case .other: 0.40
        }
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

    static let allAccountsBloom = 0.62
}

/// App canvas: black with a soft orange glow in the top-right corner; glass cards refract it.
struct AppBackground: View {
    var body: some View {
        ZStack {
            Color.black
            RadialGradient(
                colors: [Color(hex: 0xE8742E).opacity(0.55), Color(hex: 0x8A2A0C).opacity(0.28), .clear],
                center: .topTrailing, startRadius: 0, endRadius: 340)
        }
        .ignoresSafeArea()
    }
}

extension Color {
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
    }

    /// Dark glass bank card. The colour lives inside the rounded edge only: a bloom along the bottom
    /// and lower corners, a soft inner edge glow and a rim light. Nothing is drawn outside the card.
    func bloomCard(strength: Double, radius: CGFloat = 24) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        let strength = min(strength * 1.35, 1)  // provider strength scales the bloom; 1 is the richest
        return glassEffect(.regular, in: shape)
            .background {
                ZStack {
                    Color.black.opacity(0.5)  // dark base
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.5),
                            .init(color: Theme.burntOrange.opacity(0.38 * strength), location: 0.85),
                            .init(color: Theme.amber.opacity(0.85 * strength), location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom)
                    RadialGradient(
                        colors: [Theme.apricot.opacity(0.55 * strength), .clear],
                        center: .bottom, startRadius: 0, endRadius: 150)
                    RadialGradient(
                        colors: [Theme.amber.opacity(0.5 * strength), .clear],
                        center: .bottomLeading, startRadius: 0, endRadius: 130)
                    RadialGradient(
                        colors: [Theme.amber.opacity(0.5 * strength), .clear],
                        center: .bottomTrailing, startRadius: 0, endRadius: 130)
                }
                .clipShape(shape)
            }
            .overlay {
                // Inner edge glow, strongest at the bottom; clipped so it cannot leak outside.
                shape.stroke(Theme.apricot.opacity(0.7 * strength), lineWidth: 5)
                    .blur(radius: 7)
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: UnitPoint(x: 0.5, y: 0.45), endPoint: .bottom))
                    .clipShape(shape)
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.22), .white.opacity(0.05), Theme.apricot.opacity(0.45 * strength)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.8)
            }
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

    /// Plain dark canvas for add/edit forms (solid rows, no glow, no glass).
    func themedForm() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.background)
    }

    /// Black canvas with a corner glow behind a List or Form.
    func themedScroll() -> some View {
        scrollContentBackground(.hidden)
            .background { AppBackground() }
    }
}

struct IconBadge: View {
    let symbol: String
    var highlighted = false
    var color = Theme.apricot

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 40, height: 40)
            .background(highlighted ? Theme.amberWash : Theme.raised, in: .rect(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

/// Badge, title and subtitle, with optional right-aligned amount and caption.
struct CardRow: View {
    let symbol: String
    var highlighted = false
    var iconColor = Theme.apricot
    let title: String
    var subtitle: String?
    var amount: String?
    var amountColor = Theme.text
    var caption: String?
    var drawsCard = true
    /// Tighter vertical padding and no side padding, for rows that sit inside another card.
    var compact = false
    var smallText = false

    var body: some View {
        HStack(spacing: smallText ? 10 : 12) {
            IconBadge(symbol: symbol, highlighted: highlighted, color: iconColor)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.font(smallText ? .subheadline : .headline, weight: .semibold)).foregroundStyle(Theme.text)
                if let subtitle {
                    Text(subtitle).font(Theme.font(smallText ? .caption2 : .caption)).foregroundStyle(Theme.muted)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if let amount {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(amount)
                        .font(Theme.font(smallText ? .footnote : .callout, weight: .semibold))
                        .foregroundStyle(amountColor)
                    if let caption {
                        Text(caption).font(Theme.font(smallText ? .caption2 : .caption)).foregroundStyle(Theme.muted)
                    }
                }
                .lineLimit(1)
                .layoutPriority(1)
            }
        }
        .padding(compact ? EdgeInsets(top: smallText ? 6 : 8, leading: 0, bottom: smallText ? 6 : 8, trailing: 0) : EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14))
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
    let bloom: Double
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
        .bloomCard(strength: bloom)
    }
}

/// Shared transaction list row used on Home and Transactions.
struct TransactionRow: View {
    let transaction: Transaction
    let accounts: [Account]
    let categories: [Category]
    var showDate = false
    var grouped = false
    /// Row inside a card: tight padding, income in green, and (with `showDate`) a short date without the year.
    var compact = false
    var smallText = false

    var body: some View {
        let account = accounts.first { $0.id == transaction.accountID }?.name ?? "Unknown account"
        let destination = accounts.first { $0.id == transaction.destinationAccountID }?.name
        let categoryRecord = categories.first { $0.id == transaction.categoryID }
        let category = categoryRecord?.name
        let isAdjustment = transaction.type?.isBalanceAdjustment == true
        let typeName = transaction.type?.rawValue.capitalized ?? "Transaction"
        let title = transaction.rowTitle(categoryName: category)
        let time = transaction.occurredAt.map { date -> String in
            let zone = Date.FormatStyle(timeZone: Ledger.timeZone)
            if compact {
                let t = date.formatted(zone.hour().minute())
                return showDate ? date.formatted(zone.day().month(.abbreviated)) + " · " + t : t
            }
            return date.formatted(Date.FormatStyle(date: showDate ? .abbreviated : .omitted, time: .shortened, timeZone: Ledger.timeZone))
        }
        let detail = isAdjustment ? (transaction.note ?? account) : transaction.type == .transfer
            ? "\(account) → \(destination ?? "Unknown account")"
            : category ?? typeName
        let incoming = transaction.type == .income || transaction.type == .refund || transaction.type == .balanceIncrease
        let subtitle = [detail == title ? nil : detail, time].compactMap { $0 }.joined(separator: " · ")

        return CardRow(
            symbol: symbol(type: transaction.type, category: categoryRecord),
            highlighted: incoming,
            iconColor: categoryRecord.map { Color(hex: UInt32($0.colorHex)) } ?? Theme.apricot,
            title: title,
            subtitle: subtitle,
            amount: amountText(transaction),
            amountColor: incoming ? (compact ? Theme.income : Theme.apricot) : transaction.type == .transfer ? Theme.muted : Theme.text,
            caption: transaction.type == .transfer ? "Transfer" : account,
            drawsCard: !grouped,
            compact: compact,
            smallText: smallText
        )
    }

    private func symbol(type: TransactionType?, category: Category?) -> String {
        switch type {
        case .transfer: "arrow.left.arrow.right"
        case .income: "building.columns"
        case .refund: "arrow.uturn.backward"
        case .balanceIncrease, .balanceDecrease: "slider.horizontal.3"
        default: category?.displaySymbol ?? categorySymbol(nil)
        }
    }

    private func amountText(_ t: Transaction) -> String {
        guard let sen = t.amountSen else { return "—" }
        switch t.type {
        case .expense: return "-" + Money.format(sen)
        case .income, .refund, .balanceIncrease: return "+" + Money.format(sen)
        case .balanceDecrease: return "-" + Money.format(sen)
        default: return Money.format(sen)
        }
    }
}

// MARK: - Form fields

/// Text field with a one-tap clear (×) button, shown while the field has text.
struct ClearableTextField: View {
    let title: String
    @Binding var text: String
    var axis: Axis = .horizontal

    var body: some View {
        HStack(spacing: 8) {
            TextField(title, text: $text, axis: axis)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear \(title)")
            }
        }
    }
}

/// Money input: "RM" prefix, two-decimal typing guard and a clear (×) button.
/// `allowsNegative` switches to the keyboard with a minus sign (opening balances, balance targets).
struct MoneyField: View {
    var title = "0.00"
    @Binding var text: String
    var allowsNegative = false
    var large = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("RM")
                .font(Theme.font(large ? .title2 : .body, weight: .semibold))
                .foregroundStyle(Theme.amber)
                .accessibilityHidden(true)
            TextField(title, text: $text)
                .font(large ? Theme.font(.largeTitle, weight: .semibold) : nil)
                .keyboardType(allowsNegative ? .numbersAndPunctuation : .decimalPad)
                .onChange(of: text) { _, new in
                    let limited = Money.limitDecimals(new)
                    if limited != new { text = limited }
                }
                .accessibilityLabel("\(title == "0.00" ? "Amount" : title) in ringgit")
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear amount")
            }
        }
    }
}
