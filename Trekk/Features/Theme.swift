import SwiftUI

/// Colors and shared pieces from the Stitch "Obsidian Amber" design.
/// ponytail: system fonts stand in for Plus Jakarta Sans / Inter / JetBrains Mono, which would need bundling.
enum Theme {
    static let background = Color(hex: 0x131313)
    static let card = Color(hex: 0x1F1F1F)
    static let raised = Color(hex: 0x353534)
    static let text = Color(hex: 0xE5E2E1)
    static let muted = Color(hex: 0xA78B80)
    static let amber = Color(hex: 0xFF7938)
    static let apricot = Color(hex: 0xFFB596)
    static let amberWash = Color(hex: 0x422712)
    static let hairline = Color.white.opacity(0.08)

    static func providerGradient(_ provider: Provider) -> LinearGradient {
        let colors: [Color] = switch provider {
        case .tng:     [Color(hex: 0x1565C0), Color(hex: 0x0D47A1)]
        case .ryt:     [Color(hex: 0x283593), Color(hex: 0x1A237E)]
        case .maybank: [Color(hex: 0xF9A825), Color(hex: 0xF57F17)]
        case .gxbank:  [Color(hex: 0x6A1B9A), Color(hex: 0x4A148C)]
        case .cash:    [Color(hex: 0x2E7D32), Color(hex: 0x1B5E20)]
        case .other:   [Color(hex: 0x424242), Color(hex: 0x212121)]
        }
        return LinearGradient(
            stops: [
                .init(color: colors[0].opacity(0.5), location: 0),
                .init(color: colors[1].opacity(0.25), location: 0.6),
                .init(color: .clear, location: 1)
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }

    static let allAccountsGradient = LinearGradient(
        stops: [
            .init(color: Color(hex: 0xFF7938).opacity(0.3), location: 0),
            .init(color: Color(hex: 0xFF7938).opacity(0.1), location: 0.6),
            .init(color: .clear, location: 1)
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

    /// Dark canvas behind a List or Form.
    func themedScroll() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.background)
    }
}

struct IconBadge: View {
    let symbol: String
    var highlighted = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Theme.apricot)
            .frame(width: 44, height: 44)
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

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(symbol: symbol, highlighted: highlighted)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(Theme.text)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if let amount {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(amount)
                        .font(.system(.callout, design: .monospaced, weight: .semibold))
                        .foregroundStyle(amountColor)
                    if let caption {
                        Text(caption).font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                .lineLimit(1)
                .layoutPriority(1)
            }
        }
        .padding(14)
        .card()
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
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.12), in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(.white)
                    Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Current balance")
                    .font(.caption2).foregroundStyle(.white.opacity(0.6))
                Text(Money.format(balance))
                    .font(.system(.title2, design: .monospaced, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.top, 14)
            Spacer()
            Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Income").font(.caption2).foregroundStyle(.white.opacity(0.6))
                    Text(Money.format(income))
                        .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Spent").font(.caption2).foregroundStyle(.white.opacity(0.6))
                    Text(Money.format(spending))
                        .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .padding(.top, 12)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .frame(height: 210)
        .background {
            ZStack {
                Color(red: 0.06, green: 0.06, blue: 0.08)
                gradient
            }
            .clipShape(.rect(cornerRadius: 20))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.15), .white.opacity(0.03)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.5
                )
        }
    }
}

/// Shared transaction list row used on Home and Transactions.
struct TransactionRow: View {
    let transaction: Transaction
    let accounts: [Account]
    let categories: [Category]
    var showDate = false

    var body: some View {
        let account = accounts.first { $0.id == transaction.accountID }?.name ?? "Unknown account"
        let destination = accounts.first { $0.id == transaction.destinationAccountID }?.name
        let category = categories.first { $0.id == transaction.categoryID }?.name
        let isAdjustment = transaction.type?.isBalanceAdjustment == true
        let typeName = transaction.type?.rawValue.capitalized ?? "Transaction"
        let title = isAdjustment ? "Balance adjustment" : transaction.merchant ?? category ?? typeName
        let time = transaction.occurredAt?.formatted(
            Date.FormatStyle(date: showDate ? .abbreviated : .omitted, time: .shortened, timeZone: Ledger.timeZone))
        let detail = isAdjustment ? (transaction.note ?? account) : transaction.type == .transfer
            ? "\(account) → \(destination ?? "Unknown account")"
            : category ?? typeName
        let incoming = transaction.type == .income || transaction.type == .refund || transaction.type == .balanceIncrease
        let subtitle = [detail == title ? nil : detail, time].compactMap { $0 }.joined(separator: " · ")

        return CardRow(
            symbol: symbol(type: transaction.type, category: category),
            highlighted: incoming,
            title: title,
            subtitle: subtitle,
            amount: amountText(transaction),
            amountColor: incoming ? Theme.apricot : transaction.type == .transfer ? Theme.muted : Theme.text,
            caption: transaction.type == .transfer ? "Transfer" : account
        )
    }

    private func symbol(type: TransactionType?, category: String?) -> String {
        switch type {
        case .transfer: "arrow.left.arrow.right"
        case .income: "building.columns"
        case .refund: "arrow.uturn.backward"
        case .balanceIncrease, .balanceDecrease: "slider.horizontal.3"
        default: categorySymbol(category)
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
