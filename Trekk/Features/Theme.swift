import SwiftUI
import UIKit

enum AppAppearance: String {
    case dark, light

    var title: String { self == .dark ? "Dark" : "Light" }
    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
}

enum Theme {
    /// System (San Francisco) font; scales with Dynamic Type.
    static func font(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, weight: weight)
    }

    static let canvas = adaptive(light: 0xF5F5F7, dark: 0x000000)
    static let background = adaptive(light: 0xF2F2F7, dark: 0x080808)
    static let secondaryBackground = adaptive(light: 0xEBEBF0, dark: 0x111111)
    static let card = adaptive(light: 0xFFFFFF, dark: 0x191919)
    static let raised = adaptive(light: 0xEBEBF0, dark: 0x242424)
    static let text = adaptive(light: 0x17171C, dark: 0xFFFFFF)
    static let muted = adaptive(light: 0x565662, dark: 0xA1A1A1)
    private static let lightAccentText: UInt32 = 0xB5471D
    private static let lightAccentIcon: UInt32 = 0xDA5D25
    static let amber = adaptive(light: lightAccentText, dark: 0xFF7938)
    static let apricot = adaptive(light: lightAccentText, dark: 0xFFAA70)
    static let burntOrange = adaptive(light: lightAccentText, dark: 0xE95D20)
    static let accentIcon = adaptive(light: lightAccentIcon, dark: 0xFFAA70)
    static let expenseIcon = adaptive(light: lightAccentIcon, dark: 0xE95D20)
    static let controlAccent = adaptive(light: lightAccentIcon, dark: 0xFF7938)
    static let income = adaptive(light: 0x146638, dark: 0x4ADE80)
    static let error = adaptive(light: 0xB42318, dark: 0xFF453A)
    static let warning = adaptive(light: 0xB42318, dark: 0xFFAA70)
    static let actionFill = adaptive(light: 0xFB7A3C, dark: 0xFF7938)
    static let onAction = adaptive(light: 0x17171C, dark: 0xFFFFFF)
    static let onRangeSelection = adaptive(light: 0x17171C, dark: 0x080808)
    static let amberWash = adaptive(light: 0xF97316, dark: 0xFF7938, lightAlpha: 0.10, darkAlpha: 0.14)
    static let badgeFill = adaptive(light: 0xFFF3EC, dark: 0x242424)
    static let incomeMetricFill = adaptive(light: 0xFFF3EC, dark: 0xFFAA70, darkAlpha: 0.14)
    static let expenseMetricFill = adaptive(light: 0xFFF3EC, dark: 0xE95D20, darkAlpha: 0.14)
    static let hairline = adaptive(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.10)
    static let divider = adaptive(light: 0x000000, dark: 0xFFFFFF).opacity(0.08)
    static let gridline = adaptive(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.05)
    static let chartGuide = adaptive(light: 0x000000, dark: 0xFFFFFF).opacity(0.28)
    static let chartReadoutShadow = adaptive(light: 0x000000, dark: 0x000000, lightAlpha: 0.08, darkAlpha: 0.7)
    static let accountSurface = Color(hex: 0x191919)
    static let accountAccent = Color(hex: 0xFFAA70)
    static let lightTrendStroke = Color(hex: 0xEA6A2A)
    static let lightTrendFill = Color(hex: 0xF97316)
    static let chartColors = [
        adaptive(light: 0xEA6A2A, dark: 0xFFAA70),
        adaptive(light: 0xCC5337, dark: 0xFF7938, darkAlpha: 0.82),
        adaptive(light: 0xCC7814, dark: 0xE95D20, darkAlpha: 0.78),
        adaptive(light: 0xBC5D76, dark: 0xC58E76),
        adaptive(light: 0x80688B, dark: 0x92736A),
        adaptive(light: 0x606A77, dark: 0x625955),
    ]

    static func categoryIcon(_ hex: Int) -> Color {
        let rgb = UInt32(truncatingIfNeeded: hex)
        if rgb == 0xE8742E || rgb == 0xFF7938 {
            return adaptive(light: lightAccentIcon, dark: rgb)
        }
        // Keep the hue legible against light badge surfaces, even for pale custom colors.
        let dimmed = ((rgb >> 16 & 255) * 2 / 5) << 16
            | ((rgb >> 8 & 255) * 2 / 5) << 8 | (rgb & 255) * 2 / 5
        return adaptive(light: dimmed, dark: rgb)
    }

    static let onCategorySwatch = adaptive(light: 0x17171C, dark: 0xFFFFFF)

    private static func adaptive(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let rgb = isDark ? dark : light
            return UIColor(red: CGFloat(rgb >> 16 & 255) / 255,
                           green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255,
                           alpha: isDark ? darkAlpha : lightAlpha)
        })
    }
}

struct AppBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Theme.canvas
            if colorScheme == .dark {
                RadialGradient(
                    colors: [Color(hex: 0xE8742E).opacity(0.55), Color(hex: 0x8A2A0C).opacity(0.28), .clear],
                    center: .topTrailing, startRadius: 0, endRadius: 340)
            }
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
    func card(radius: CGFloat = 16, visible: Bool = true, account: Bool = false) -> some View {
        background {
            if visible {
                RoundedRectangle(cornerRadius: radius)
                    .fill(account ? Theme.accountSurface : Theme.card)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius)
                            .strokeBorder(account ? .white.opacity(0.10) : Theme.hairline, lineWidth: 0.5)
                    }
                    .allowsHitTesting(false)
            }
        }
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

    /// Plain canvas for add/edit forms.
    func themedForm() -> some View {
        scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .background(Theme.background)
    }

    /// Solid canvas for secondary screens.
    func themedScroll() -> some View {
        scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .background { Theme.canvas.ignoresSafeArea() }
    }

    /// A page with nothing to show says so in its middle.
    func emptyPage(_ isEmpty: Bool, _ title: String, systemImage: String, _ text: String = "") -> some View {
        overlay { if isEmpty { ContentUnavailableView(title, systemImage: systemImage, description: Text(text)) } }
    }

    /// The same under a card: in the middle of the room an iPhone has left there.
    func belowCards() -> some View { frame(maxWidth: .infinity, minHeight: 330) }

    /// The ambient glow belongs to the four main tab screens.
    func mainTabBackground() -> some View {
        scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .top)  // blurs and fades under the status bar, without the line of the automatic style
            .background { AppBackground() }
    }
}

struct AddPill: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Add", systemImage: "plus")
                .font(Theme.font(.caption, weight: .semibold))
                .foregroundStyle(Theme.apricot)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.raised, in: .capsule)
        }
        .buttonStyle(.press)
    }
}

/// Chips on as many lines as they need.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = frames(subviews, width: width)
        return CGSize(width: width.isFinite ? width : frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(_ views: Subviews, width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        return views.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)  // a long name is cut, not pushed off the screen
            if x > 0, x + size.width > width { (x, y, line) = (0, y + line + spacing, 0) }
            defer { x += size.width + spacing; line = max(line, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

/// A chip that is on or off.
struct ToggleChip: View {
    let title: String
    var symbol: String?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(Theme.font(.caption, weight: .semibold)) }
                Text(title).font(Theme.font(.subheadline, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(isOn ? Theme.onAction : Theme.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(isOn ? Theme.actionFill : Theme.raised, in: .capsule)
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct IconBadge: View {
    let symbol: String
    var highlighted = false
    var color = Theme.accentIcon
    /// A company's logo in its own colours, instead of the symbol.
    var logo: ImageResource?

    var body: some View {
        Group {
            if let logo { Image(logo).resizable().scaledToFit().frame(width: 20, height: 20) } else { Image(systemName: symbol) }
        }
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(color)
        .frame(width: 40, height: 40)
        .background(highlighted ? Theme.amberWash : Theme.badgeFill, in: .rect(cornerRadius: 12))
        .accessibilityHidden(true)
    }
}

/// Badge, title and subtitle, with optional right-aligned amount and caption.
struct CardRow: View {
    let symbol: String
    var highlighted = false
    var iconColor = Theme.accentIcon
    var logo: ImageResource?
    let title: String
    var subtitle: String?
    var subtitleLines = 1
    var amount: String?
    var amountColor = Theme.text
    var caption: String?
    var drawsCard = true
    /// Tighter vertical padding and no side padding, for rows that sit inside another card.
    var compact = false
    var smallText = false
    /// How far a long title may shrink before it is cut off.
    var titleScale: CGFloat = 1
    /// Every small row keeps this much room for the amount, so titles and amounts line up from row to row.
    @ScaledMetric(relativeTo: .caption2) var amountColumn: CGFloat = 80

    var body: some View {
        HStack(spacing: smallText ? 10 : 12) {
            IconBadge(symbol: symbol, highlighted: highlighted, color: iconColor, logo: logo)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.font(smallText ? .subheadline : .headline, weight: .semibold)).foregroundStyle(Theme.text)
                    .minimumScaleFactor(titleScale)
                if let subtitle {
                    Text(subtitle).font(Theme.font(smallText ? .caption2 : .caption)).foregroundStyle(Theme.muted).lineLimit(subtitleLines)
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
                            .frame(maxWidth: smallText ? amountColumn : nil, alignment: .trailing)
                    }
                }
                .lineLimit(1)
                .frame(minWidth: smallText ? amountColumn : nil, alignment: .trailing)
                .layoutPriority(1)
            }
        }
        .padding(compact ? EdgeInsets(top: smallText ? 6 : 8, leading: 0, bottom: smallText ? 6 : 8, trailing: 0) : EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14))
        .card(visible: drawsCard)
        .contentShape(Rectangle())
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
        let isTransfer = transaction.type == .transfer
        let title = isTransfer ? "\(account) → \(destination ?? "Unknown account")" : transaction.rowTitle(categoryName: category)
        let time = transaction.occurredAt.map { date -> String in
            let zone = Date.FormatStyle(timeZone: Ledger.timeZone)
            if compact {
                let t = date.formatted(zone.hour().minute())
                return showDate ? date.formatted(zone.day().month(.abbreviated)) + " · " + t : t
            }
            return date.formatted(Date.FormatStyle(date: showDate ? .abbreviated : .omitted, time: .shortened, timeZone: Ledger.timeZone))
        }
        let detail = isAdjustment ? (transaction.note ?? account) : isTransfer ? transaction.note : category ?? typeName
        let incoming = transaction.type == .income || transaction.type == .refund || transaction.type == .balanceIncrease
        let automatic = transaction.categoryIsAutomatic == true && category != nil ? "Auto" : nil
        let subtitle = [detail == title ? nil : detail, automatic, time].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")

        return CardRow(
            symbol: symbol(type: transaction.type, category: categoryRecord),
            highlighted: incoming,
            iconColor: categoryRecord.map { Theme.categoryIcon($0.colorHex) } ?? Theme.accentIcon,
            title: title,
            subtitle: subtitle,
            amount: amountText(transaction),
            amountColor: incoming ? (compact ? Theme.income : Theme.apricot) : transaction.type == .transfer ? Theme.muted : Theme.text,
            caption: transaction.type == .transfer ? "Transfer" : account,
            drawsCard: !grouped,
            compact: compact,
            smallText: smallText,
            titleScale: isTransfer ? 0.8 : 1
        )
    }

    private func symbol(type: TransactionType?, category: Category?) -> String {
        switch type {
        case .transfer: "arrow.left.arrow.right"
        case .income: category?.displaySymbol ?? "building.columns"
        case .refund: category?.displaySymbol ?? "arrow.uturn.backward"
        case .balanceIncrease, .balanceDecrease: "slider.horizontal.3"
        default: category?.displaySymbol ?? "tag"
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
    /// Shown while empty, when that isn't the title.
    var prompt: String?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 8) {
            TextField(title, text: $text,
                      prompt: colorScheme == .light ? Text(prompt ?? title).foregroundStyle(Theme.muted) : prompt.map { Text($0) },
                      axis: axis)
                .accessibilityLabel(title)  // with a prompt, iOS reads only that
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted)
                }
                .buttonStyle(.press)
                .accessibilityLabel("Clear \(title)")
            }
        }
    }
}

extension View {
    /// Keeps letters out of a number field, also from a paste or a full keyboard.
    func numbersOnly(_ text: Binding<String>, whole: Bool = false) -> some View {
        onChange(of: text.wrappedValue) { _, new in
            let number = whole ? Money.wholeNumber(new) : Money.limitDecimals(new)
            if number != new { text.wrappedValue = number }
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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("RM")
                .font(Theme.font(large ? .title2 : .body, weight: .semibold))
                .foregroundStyle(Theme.amber)
                .accessibilityHidden(true)
            TextField(title, text: $text, prompt: colorScheme == .light ? Text(title).foregroundStyle(Theme.muted) : nil)
                .font(large ? Theme.font(.largeTitle, weight: .semibold) : nil)
                .keyboardType(allowsNegative ? .numbersAndPunctuation : .decimalPad)
                .numbersOnly($text)
                .accessibilityLabel("\(title == "0.00" ? "Amount" : title) in ringgit")
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted)
                }
                .buttonStyle(.press)
                .accessibilityLabel("Clear amount")
            }
        }
    }
}

/// Looks like `.plain` until touched. It answers the finger at once, then springs back.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration) }

    private struct Label: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let pressed = configuration.isPressed
            configuration.label
                .opacity(isEnabled ? (pressed ? 0.7 : 1) : 0.4)
                .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
                .animation(pressed ? .easeOut(duration: 0.08) : .spring(duration: 0.3, bounce: 0), value: pressed)
        }
    }
}

extension ButtonStyle where Self == PressStyle {
    static var press: PressStyle { PressStyle() }
}
