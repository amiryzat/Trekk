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
