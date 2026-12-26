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

    /// The brand colour, in the shades each appearance needs. A new brand colour only changes these; `ThemeTests` measures
    /// every pair of colours the app uses. Android has the same values in `ui/Theme.kt`; change both.
    private enum Brand {
        static let dark: UInt32 = 0xFF8248, darkSoft: UInt32 = 0xFFAA70, darkDeep: UInt32 = 0xF26A2E
        static let light: UInt32 = 0xC9501B, lightText: UInt32 = 0xB84412, lightStrong: UInt32 = 0x8F330B
        /// What stands on a surface filled with it.
        static let onDark: UInt32 = 0x171717, onLight: UInt32 = 0xFFFFFF
    }

    // MARK: Surfaces, from the page up

    static let canvas = adaptive(light: 0xF5F5F5, dark: 0x181818)
    /// The page of a form, and fields inside a card.
    static let background = canvas
    static let card = adaptive(light: 0xFFFFFF, dark: 0x242424)
    /// Chips, badges and tracks on a card.
    static let raised = adaptive(light: 0xEDEDED, dark: 0x303030)
    /// Big charcoal cards, the same in both appearances.
    static let accountSurface = Color(hex: 0x242424)

    // MARK: Text

    static let text = adaptive(light: 0x171717, dark: 0xF5F5F5, strong: (0x000000, 0xFFFFFF))
    /// Second lines, labels and placeholders.
    static let muted = adaptive(light: 0x606060, dark: 0xA6A6A6, strong: (0x404040, 0xD0D0D0))

    /// Dots of the pages that aren't shown, and the handle of a panel.
    static let inactive = muted.opacity(0.75)

    // MARK: Accent

    static let amber = adaptive(light: Brand.lightText, dark: Brand.dark, strong: (Brand.lightStrong, Brand.darkSoft))
    static let apricot = adaptive(light: Brand.lightText, dark: Brand.darkSoft, strong: (Brand.lightStrong, Brand.darkSoft))
    static let burntOrange = adaptive(light: Brand.lightText, dark: Brand.darkDeep, strong: (Brand.lightStrong, Brand.darkSoft))
    static let accentIcon = adaptive(light: Brand.light, dark: Brand.darkSoft)
    static let expenseIcon = adaptive(light: Brand.light, dark: Brand.darkDeep)
    /// Switches, rings, progress and chart lines.
    static let controlAccent = adaptive(light: Brand.light, dark: Brand.dark)
    /// Main buttons and what is selected, with `onAction` on it.
    static let actionFill = adaptive(light: Brand.light, dark: Brand.dark)
    static let onAction = adaptive(light: Brand.onLight, dark: Brand.onDark)
    static let amberWash = adaptive(light: Brand.light, dark: Brand.dark, lightAlpha: 0.06, darkAlpha: 0.14)
    static let badgeFill = adaptive(light: 0xFFF3EC, dark: 0x303030)
    static let incomeMetricFill = adaptive(light: 0xFFF3EC, dark: Brand.darkSoft, darkAlpha: 0.14)
    static let expenseMetricFill = adaptive(light: 0xFFF3EC, dark: Brand.darkDeep, darkAlpha: 0.14)
    /// On `accountSurface`.
    static let accountAccent = Color(hex: Brand.darkSoft)

    // MARK: Status. Never by colour alone: a sign, a word or an icon says the same.

    static let income = adaptive(light: 0x146638, dark: 0x4ADE80)
    static let error = adaptive(light: 0xB42318, dark: 0xFF6B60)
    static let warning = adaptive(light: 0xB42318, dark: Brand.darkSoft)
    /// A finished step, with white on it.
    static let success = Color(hex: 0x15803D)

    /// Behind a word or an icon in the same colour.
    static func tint(_ color: Color) -> Color { color.opacity(0.12) }

    // MARK: Lines

    static let hairline = adaptive(light: 0xDADADA, dark: 0x3A3A3A, strong: (0x767676, 0x8A8A8A))
    static let divider = hairline
    static let gridline = adaptive(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.07)
    static let chartGuide = adaptive(light: 0x000000, dark: 0xFFFFFF).opacity(0.28)
    static let chartReadoutShadow = adaptive(light: 0x000000, dark: 0x000000, lightAlpha: 0.08, darkAlpha: 0.7)

    // MARK: Charts

    static let lightTrendStroke = Color(hex: 0xEA6A2A)
    static let lightTrendFill = Color(hex: 0xF97316)
    static let chartColors = [
        adaptive(light: 0xEA6A2A, dark: Brand.darkSoft),
        adaptive(light: 0xCC5337, dark: Brand.dark, darkAlpha: 0.82),
        adaptive(light: 0xCC7814, dark: 0xE95D20, darkAlpha: 0.82),
        adaptive(light: 0xBC5D76, dark: 0xC58E76),
        adaptive(light: 0x80688B, dark: 0x9A7B71),
        adaptive(light: 0x606A77, dark: 0x877E7A),
    ]

    // MARK: Categories, in the user's own colours

    static func categoryIcon(_ hex: Int) -> Color {
        let rgb = UInt32(truncatingIfNeeded: hex)
        if rgb == 0xE8742E || rgb == 0xFF7938 { return controlAccent }  // the default colour, stored with the category
        // Keep the hue legible against light badge surfaces, even for pale custom colors.
        let dimmed = ((rgb >> 16 & 255) * 2 / 5) << 16
            | ((rgb >> 8 & 255) * 2 / 5) << 8 | (rgb & 255) * 2 / 5
        return adaptive(light: dimmed, dark: rgb)
    }

    /// On a circle filled with one of them.
    static let onCategorySwatch = Color(hex: 0x171717)

    /// `strong`: with the phone's Increase Contrast on.
    private static func adaptive(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1,
                                 strong: (light: UInt32, dark: UInt32)? = nil) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            var rgb = isDark ? dark : light
            if let strong, traits.accessibilityContrast == .high { rgb = isDark ? strong.dark : strong.light }
            return UIColor(red: CGFloat(rgb >> 16 & 255) / 255,
                           green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255,
                           alpha: isDark ? darkAlpha : lightAlpha)
        })
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// The system's grey is too pale for a section's title, so this takes the place of its `Section("…")`.
extension Section where Parent == Text, Content: View, Footer == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { Text(title).foregroundStyle(Theme.muted) })
    }
}

/// The same for the values beside a label.
private struct MutedValue: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent { configuration.content.foregroundStyle(Theme.muted) } label: { configuration.label }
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
            .labeledContentStyle(MutedValue())
    }

    /// The page of every screen but the forms.
    func themedScroll() -> some View {
        scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .top)  // blurs and fades under the status bar, without the line of the automatic style
            .background { Theme.canvas.ignoresSafeArea() }
            .labeledContentStyle(MutedValue())
    }

    /// A page with nothing to show says so in its middle.
    func emptyPage(_ isEmpty: Bool, _ title: String, systemImage: String, _ text: String = "") -> some View {
        overlay { if isEmpty { ContentUnavailableView(title, systemImage: systemImage, description: Text(text).foregroundStyle(Theme.muted)) } }
    }

    /// The same under a card: in the middle of the room an iPhone has left there.
    func belowCards() -> some View { frame(maxWidth: .infinity, minHeight: 330) }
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
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // With very large text the amount goes under the title: beside it, only two letters of a shop would be left.
        let stacked = textSize.isAccessibilitySize
        HStack(spacing: smallText ? 10 : 12) {
            IconBadge(symbol: symbol, highlighted: highlighted, color: iconColor, logo: logo)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.font(smallText ? .subheadline : .headline, weight: .semibold)).foregroundStyle(Theme.text)
                    .minimumScaleFactor(titleScale)
                if let subtitle {
                    Text(subtitle).font(Theme.font(smallText ? .caption2 : .caption)).foregroundStyle(Theme.muted).lineLimit(stacked ? 3 : subtitleLines)
                }
                if stacked { amounts(.leading, column: nil) }
            }
            .lineLimit(stacked ? 2 : 1)
            Spacer(minLength: 8)
            if !stacked {
                amounts(.trailing, column: smallText ? amountColumn : nil)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
        }
        .padding(compact ? EdgeInsets(top: smallText ? 6 : 8, leading: 0, bottom: smallText ? 6 : 8, trailing: 0) : EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14))
        .card(visible: drawsCard)
        .contentShape(Rectangle())
    }

    @ViewBuilder private func amounts(_ side: HorizontalAlignment, column: CGFloat?) -> some View {
        if let amount {
            VStack(alignment: side, spacing: 3) {
                Text(amount)
                    .font(Theme.font(smallText ? .footnote : .callout, weight: .semibold))
                    .foregroundStyle(amountColor)
                if let caption {
                    Text(caption).font(Theme.font(smallText ? .caption2 : .caption)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: column, alignment: .trailing)
                }
            }
            .frame(minWidth: column, alignment: .trailing)
        }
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

    var body: some View {
        HStack(spacing: 8) {
            TextField(title, text: $text,
                      prompt: Text(prompt ?? title).foregroundStyle(Theme.muted),
                      axis: axis)
                .foregroundStyle(Theme.text)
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

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("RM")
                .font(Theme.font(large ? .title2 : .body, weight: .semibold))
                .foregroundStyle(Theme.amber)
                .accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text(title).foregroundStyle(Theme.muted))
                .font(large ? Theme.font(.largeTitle, weight: .semibold) : nil)
                .keyboardType(allowsNegative ? .numbersAndPunctuation : .decimalPad)
                .foregroundStyle(Theme.text)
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
