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

    private static var accent: Accent { AccentPreference.shared.current }
    static var amber: Color { accent.ink }
    static var apricot: Color { accent.soft }
    static var accentIcon: Color { accent.icon }
    static var controlAccent: Color { accent.mark }
    static var actionFill: Color { accent.action }
    static let onAction = Color(hex: 0x171717)
    static var selected: Color { accent.selected }
    static var onSelected: Color { accent.onSelected }
    static var amberWash: Color { accent.wash }
    static let badgeFill = adaptive(light: 0xF3F3F3, dark: 0x303030)
    static let accountAccent = Color(hex: 0xF5B185)

    // Financial oranges remain fixed even when the interface is green.
    static let expenseIcon = adaptive(light: 0xCF5828, dark: 0xE87A48)
    static let burntOrange = adaptive(light: 0xAA401B, dark: 0xE87A48, strong: (0x852E13, 0xF5B185))
    static let financialHighlight = adaptive(light: 0xAA401B, dark: 0xF5B185, strong: (0x852E13, 0xF5B185))
    static let outgoing = adaptive(light: 0xCF5828, dark: 0xF2935F)

    // MARK: Status. Never by colour alone: a sign, a word or an icon says the same.

    static let income = adaptive(light: 0x146638, dark: 0x4ADE80)
    static let error = adaptive(light: 0xB42318, dark: 0xFF6B60)
    /// The button behind a swiped row: a calm red that doesn't shout next to the amounts, with its words.
    static let delete = adaptive(light: 0xFBE3E0, dark: 0x4A2826)
    static let onDelete = adaptive(light: 0xA82B20, dark: 0xFFB0A8)
    static let warning = adaptive(light: 0xB42318, dark: 0xF5B185)
    /// Nearly used up. Apart from `warning`, which is as red as `error` in Light.
    static let caution = adaptive(light: 0x854D0E, dark: 0xFACC15)
    static let budgetWithin = adaptive(light: 0x176945, dark: 0xA4C6AE)
    static let budgetOver = adaptive(light: 0xAD353D, dark: 0xF2A39D)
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

    static var lightTrendStroke: Color { controlAccent }
    static var lightTrendFill: Color { accent.trendFill }
    static let chartColors = [
        adaptive(light: 0xCF5828, dark: 0xF5B185),
        adaptive(light: 0xCC5337, dark: 0xF2935F, darkAlpha: 0.82),
        adaptive(light: 0xCC7814, dark: 0xE95D20, darkAlpha: 0.82),
        adaptive(light: 0xBC5D76, dark: 0xC58E76),
        adaptive(light: 0x80688B, dark: 0x9A7B71),
        adaptive(light: 0x606A77, dark: 0x877E7A),
    ]

    // MARK: Categories, in the user's own colours

    /// For its icon and in charts, so that both show the same colour. Nil is no category.
    static func categoryIcon(_ hex: Int?) -> Color {
        guard let hex else { return Color(hex: 0x7C7C7C) }
        let rgb = hex & 0xFFFFFF
        // The default colour is stored with the category.
        return rgb == 0xE8742E || rgb == 0xFF7938 ? adaptive(light: 0xDC5F2B, dark: 0xF2935F) : adaptive(light: UInt32(RingMath.onWhite(rgb)), dark: UInt32(rgb))
    }

    /// By name, as reports have it.
    static func chartColor(of name: String, in categories: [Category]) -> Color {
        categoryIcon(categories.first { $0.name == name }?.displayColor)
    }

    /// Separate aggregated Other from grey Uncategorised and the user’s own Other category.
    static func chartColor(of part: CategorySpend, in categories: [Category]) -> Color {
        part.categoryIDs.count > 1 ? adaptive(light: 0x495970, dark: 0xABBAD0) : chartColor(of: part.name, in: categories)
    }

    /// On a circle filled with one of them.
    static let onCategorySwatch = Color(hex: 0x171717)

    /// `strong`: with the phone's Increase Contrast on.
    static func adaptive(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1,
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
    func choiceBackground<S: InsettableShape>(_ on: Bool, in shape: S, idle: Color) -> some View {
        background(on ? Theme.selected : idle, in: shape)
    }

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
        modifier(CardPlace(insets: EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 20)))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    /// Section header aligned to the card edges (cards use 20pt row insets).
    func cardAlignedHeader() -> some View {
        modifier(CardPlace(insets: EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20), isHeader: true))
    }

    /// Plain canvas for add/edit forms. Its rows end under the title and its buttons: soft, they shone through between them.
    func themedForm() -> some View {
        scrollContentBackground(.hidden)
            .solidTop(Theme.background)
            .background(Theme.background)
            .labeledContentStyle(MutedValue())
    }

    /// What scrolls ends under the title, for a page whose title and buttons would otherwise lie over something bright.
    func solidTop(_ color: Color = Theme.canvas) -> some View {
        scrollEdgeEffectStyle(.hard, for: .top)
            .toolbarBackground(color, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
    }

    /// The page of every screen but the forms.
    func themedScroll() -> some View {
        scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .top)  // blurs and fades under the status bar, without the line of the automatic style
            .background { Theme.canvas.ignoresSafeArea() }
            .labeledContentStyle(MutedValue())
    }

    /// A page with nothing to show says so in its middle, in one line: no explanation and no buttons.
    func emptyPage(_ isEmpty: Bool, _ title: String, glyph: String) -> some View {
        overlay { if isEmpty { ContentUnavailableView(title, glyph: glyph) } }
    }

    /// The same under a card: in the middle of the room an iPhone has left there.
    func belowCards() -> some View { frame(maxWidth: .infinity, minHeight: 330) }
}

extension EnvironmentValues {
    @Entry fileprivate var isCardPage = false
}

/// A page of cards that hold payments. Not a `List`: that gives a row its new height at once, and the page jumps when a payment comes or goes.
struct CardPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View { ScrollView { CardStack { content } } }
}

/// The same inside a page that scrolls by itself.
struct CardStack<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View { LazyVStack(spacing: 0) { content }.environment(\.isCardPage, true) }
}

/// The room around a card or a header, in a list and on a `CardPage`.
private struct CardPlace: ViewModifier {
    let insets: EdgeInsets
    var isHeader = false
    @Environment(\.isCardPage) private var isCardPage

    func body(content: Content) -> some View {
        if isCardPage {
            content
                .font(isHeader ? Theme.font(.headline, weight: .semibold) : nil)
                .padding(insets)
                .padding(.top, isHeader ? 22 : 0)  // as a list keeps its sections apart
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            content.listRowInsets(insets)
        }
    }
}

/// A card that unfolds: what most people don't need every time.
struct FoldCard<Content: View>: View {
    let title: String
    var note: String?
    /// Until it is tapped.
    var opensByItself = false
    /// Where the page remembers what was tapped, when the card itself can go away.
    var kept: Binding<Bool?>?
    var foldsInPlace = false
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var own: Bool?

    var body: some View {
        let choice = kept ?? $own, isOpen = choice.wrappedValue ?? opensByItself
        VStack(spacing: 0) {
            Button { withAnimation(reduceMotion ? nil : foldsInPlace ? .smooth(duration: 0.32) : .snappy) { choice.wrappedValue = !isOpen } } label: {
                HStack(spacing: 8) {
                    Text(title).font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                    Spacer(minLength: 8)
                    if let note { RollingText(note, font: Theme.font(.subheadline), color: Theme.muted) }
                    TrekkGlyph("chevron.down", size: 14).foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            if isOpen { content.padding(.bottom, 8).transition(foldsInPlace ? AnyTransition(FoldInPlace()) : .opacity) }
        }
        .padding(.horizontal, 16)
        .rowsCard(radius: 20, edge: 16)
    }
}

/// A small link to a page with more, in or above a card.
struct MoreLink: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                TrekkGlyph("chevron.right", size: 13).accessibilityHidden(true)
            }
            .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.apricot)
            .padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(.press)
        // Touched in that room without taking it: a heading with a link stands as far from its card as one without.
        .padding(.vertical, -8)
    }
}

/// The one button a page is about, at its bottom.
struct BottomButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(.headline, weight: .semibold))
                .foregroundStyle(Theme.onAction)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Theme.actionFill, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.press)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background {
            Theme.canvas.ignoresSafeArea()
                .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
        }
    }
}

/// Every form in Trekk, instead of SwiftUI's own: the rows of a card are held together by its space, without lines.
/// Native form scrolling keeps the focused editor in the keyboard-adjusted viewport.
struct Form<Content: View>: View {
    var keyboardDismissal: ScrollDismissesKeyboardMode = .interactively
    /// Why Save did nothing: the form scrolls to that field (`formField`), or says it in an alert.
    var issue: Binding<FormIssue?> = .constant(nil)
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { form in
            SwiftUI.Form { Group { content }.listRowSeparator(.hidden) }
                .listSectionSpacing(22)
                .scrollDismissesKeyboard(keyboardDismissal)
                .background { FormBackgroundTap() }
                .onChange(of: issue.wrappedValue) { _, new in
                    guard let new, new.at != .form else { return }
                    AccessibilityNotification.Announcement(new.text).post()
                    withAnimation(reduceMotion ? nil : .snappy) { form.scrollTo(new.at, anchor: .center) }
                }
        }
        .alert("Couldn't save", isPresented: Binding(get: { issue.wrappedValue?.at == .form }, set: { if !$0 { issue.wrappedValue = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(issue.wrappedValue?.text ?? "")
        }
    }
}

/// Observe taps across the form, including hosted SwiftUI rows, without taking touches from controls.
private struct FormBackgroundTap: UIViewRepresentable {
    func makeUIView(context: Context) -> Watcher { Watcher() }
    func updateUIView(_ view: Watcher, context: Context) {}

    final class Watcher: UIView, UIGestureRecognizerDelegate {
        private lazy var tap: UITapGestureRecognizer = {
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
            recognizer.cancelsTouchesInView = false
            recognizer.delegate = self
            return recognizer
        }()

        override func willMove(toWindow next: UIWindow?) {
            super.willMove(toWindow: next)
            window?.removeGestureRecognizer(tap)
            next?.addGestureRecognizer(tap)
        }

        private weak var editorAtTouch: UIView?

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            editorAtTouch = nil
            guard let window, bounds.contains(touch.location(in: self)),
                  let editor = Self.focusedEditor(in: window) else { return false }
            let point = touch.location(in: window)
            guard !editor.convert(editor.bounds, to: window).contains(point) else { return false }
            var view = touch.view
            while let candidate = view {
                if candidate is UITextInput { return false }
                view = candidate.superview
            }
            editorAtTouch = editor
            return true
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        @objc private func dismissKeyboard() {
            guard let editor = editorAtTouch else { return }
            editorAtTouch = nil
            // Give the tapped control its action and any focus transfer first.
            DispatchQueue.main.async { [weak editor] in
                if let editor, editor.isFirstResponder { editor.resignFirstResponder() }
            }
        }

        private static func focusedEditor(in view: UIView) -> UIView? {
            if view.isFirstResponder, view is UITextInput { return view }
            return view.subviews.lazy.compactMap { focusedEditor(in: $0) }.first
        }
    }
}

extension View {
    /// The words of one of two buttons that stand side by side at the end of a page.
    func besideButton(_ color: Color, fill: Color = Theme.card) -> some View {
        font(Theme.font(.body, weight: .semibold)).foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 52)
            .background(fill, in: .capsule).contentShape(.capsule)
    }
}

/// What a form is about, such as Expense or Income, above its cards. A header, because a row is cut to the rounder corners of a card.
struct KindSelector<Option: Hashable>: View {
    let name: String
    @Binding var selection: Option
    let options: [Option]
    let title: (Option) -> String

    init(_ name: String, selection: Binding<Option>, options: [Option], title: @escaping (Option) -> String) {
        self.name = name
        _selection = selection
        self.options = options
        self.title = title
    }

    var body: some View {
        Section {} header: {
            SegmentedSelector(name, selection: $selection, options: options, onPage: true, title: title).listRowInsets(EdgeInsets())
        }
    }
}

struct AddPill: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Add", glyph: "plus")
                .font(Theme.font(.caption, weight: .semibold))
                .foregroundStyle(Theme.apricot)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.raised, in: .capsule)
        }
        .buttonStyle(.press)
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
            if let logo { Image(logo).resizable().scaledToFit().frame(width: 20, height: 20) } else { TrekkGlyph(symbol, size: 23) }
        }
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(color)
        .frame(width: 40, height: 40)
        .background(highlighted ? Theme.amberWash : Theme.badgeFill, in: .rect(cornerRadius: 12))
        .accessibilityHidden(true)
    }
}

/// Supporting copy under a form control or section.
struct FormFooterNote: View {
    let text: String
    var body: some View { Text(text).font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
}

/// Badge, title and subtitle, with optional right-aligned amount and caption.
struct CardRow: View {
    let symbol: String
    var accountStyle: CardStyle?
    var highlighted = false
    var iconColor = Theme.accentIcon
    var logo: ImageResource?
    let title: String
    var subtitle: String?
    var subtitleLines = 1
    var titleLines: Int? = 1
    var amount: String?
    var amountColor = Theme.text
    var caption: String?
    var drawsCard = true
    /// Tighter vertical padding and no side padding, for rows that sit inside another card.
    var compact = false
    var smallText = false
    /// How far a long title may shrink before it is cut off.
    var titleScale: CGFloat = 1
    /// Its numbers follow a filter, so they roll to their new values.
    var rolls = false
    /// A bar under the subtitle, as long as this part of the longest one in the list.
    var share: Double?
    var shareColor = Theme.controlAccent
    /// The plan a PayLater payment is for: its picture stands instead of the symbol.
    var plan: PlanLook?
    /// Every small row keeps this much room for the amount, so titles and amounts line up from row to row.
    @ScaledMetric(relativeTo: .caption2) var amountColumn: CGFloat = 80
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // With very large text the amount goes under the title: beside it, only two letters of a shop would be left.
        let stacked = textSize.isAccessibilitySize
        HStack(spacing: smallText ? 10 : 12) {
            if let plan {
                ProviderBadge(provider: plan.provider, logo: plan.logo, size: 40)
            } else if let accountStyle {
                AccountLogo(style: accountStyle)
            } else {
                IconBadge(symbol: symbol, highlighted: highlighted, color: iconColor, logo: logo)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.font(smallText ? .subheadline : .headline, weight: .semibold)).foregroundStyle(Theme.text)
                    .minimumScaleFactor(titleScale)
                if let subtitle {
                    number(subtitle, Theme.font(smallText ? .caption2 : .caption), Theme.muted).lineLimit(stacked ? 3 : subtitleLines)
                }
                if let share {
                    GeometryReader { Capsule().fill(shareColor).frame(width: max(4, $0.size.width * min(max(share, 0), 1))) }
                        .frame(height: 4).padding(.vertical, 2).accessibilityHidden(true)
                }
                if stacked { amounts(.leading, column: nil) }
            }
            .lineLimit(stacked ? titleLines.map { max(2, $0) } : titleLines)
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

    @ViewBuilder private func number(_ text: String, _ font: Font, _ color: Color) -> some View {
        if rolls { RollingText(text, font: font, color: color) } else { Text(text).font(font).foregroundStyle(color) }
    }

    @ViewBuilder private func amounts(_ side: HorizontalAlignment, column: CGFloat?) -> some View {
        if let amount {
            VStack(alignment: side, spacing: 3) {
                number(amount, Theme.font(smallText ? .footnote : .callout, weight: .semibold), amountColor)
                if let caption {
                    Text(caption).font(Theme.font(smallText ? .caption2 : .caption)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: column, alignment: .trailing)
                }
            }
            .frame(minWidth: column, alignment: .trailing)
        }
    }
}

/// The only way to choose a payment method: each with its icon, in the colour of its words.
struct PaymentMethodPicker: View {
    var title = "Payment method"
    @Binding var selection: PaymentMethod?

    var body: some View {
        // Not a Picker by itself: its row draws an icon larger and right against the word.
        HStack(spacing: 8) {
            Text(title).foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            Group {
                Text(selection?.displayName ?? "None").lineLimit(1)
                TrekkGlyph(selection?.symbol ?? "nosign", size: 20).frame(width: 32)  // below the category's
                TrekkGlyph("chevron.up.chevron.down", size: 14)
            }
            .foregroundStyle(Theme.muted)
        }
        .accessibilityHidden(true)
        // iOS turns a menu's label into the menu, so the row lies below it instead: it stays while the menu is open.
        .overlay {
            Menu {
                Picker(title, selection: $selection) {
                    Label("None", glyph: "nosign").tag(PaymentMethod?.none)
                    ForEach(PaymentMethod.allCases, id: \.self) { Label($0.displayName, glyph: $0.symbol).tag(PaymentMethod?.some($0)) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Color.clear.contentShape(.rect)
            }
            .buttonStyle(.plain)
            .tint(Theme.muted)  // the icons in the menu
            .accessibilityLabel(title)
            .accessibilityValue(selection?.displayName ?? "None")
        }
    }
}

/// What the row of a PayLater payment takes from its plan.
struct PlanLook: Equatable {
    let provider: PayLaterProvider
    let logo: Data?
    /// The note Trekk gives a payment by itself. It says less than the name of what was bought.
    let defaultNote: String
}

extension EnvironmentValues { @Entry var planLooks: [UUID: PlanLook] = [:] }

/// Shared transaction list row used on Home and Transactions.
struct TransactionRow: View {
    @Environment(\.planLooks) private var planLooks
    let transaction: Transaction
    let accounts: [Account]
    let categories: [Category]
    var showDate = false
    var grouped = false
    /// Row inside a card: tight padding, income in green, and (with `showDate`) a short date without the year.
    var compact = false
    var smallText = false

    var body: some View {
        let account = accounts.first { $0.id == transaction.accountID }?.name ?? (transaction.extra.groupID == nil ? "Unknown account" : "Share only")
        let destination = accounts.first { $0.id == transaction.destinationAccountID }?.name
        let categoryRecord = categories.first { $0.id == transaction.categoryID }
        let category = categoryRecord?.label(of: transaction.extra)
        let isAdjustment = transaction.type?.isBalanceAdjustment == true
        let typeName = transaction.type?.rawValue.capitalized ?? "Transaction"
        let isTransfer = transaction.type == .transfer
        let plan = transaction.payLaterPurchaseID.flatMap { planLooks[$0] }
            // One payment for several instalments looks like the lender's.
            ?? transaction.planParts.lazy.compactMap { planLooks[$0.purchaseID] }.first.map { PlanLook(provider: $0.provider, logo: nil, defaultNote: $0.defaultNote) }
        var named = transaction
        if named.note == plan?.defaultNote { named.note = nil }
        let title = isTransfer ? "\(account) → \(destination ?? "Unknown account")" : named.rowTitle(categoryName: category)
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
        let split = transaction.extra.groupID.map { _ in transaction.extra.personalSen.map { "Share " + Money.format($0) } ?? "Repayment" }
        let subtitle = [split ?? (detail == title ? nil : detail), automatic, time].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")

        return CardRow(
            symbol: symbol(type: transaction.type, category: categoryRecord?.symbol(of: transaction.extra)),
            iconColor: categoryRecord.map { Theme.categoryIcon($0.displayColor) } ?? Theme.financialHighlight,
            title: title,
            subtitle: subtitle,
            amount: amountText(transaction),
            amountColor: incoming ? (compact ? Theme.income : Theme.financialHighlight) : transaction.type == .transfer ? Theme.muted : Theme.text,
            caption: transaction.type == .transfer ? "Transfer" : account,
            drawsCard: !grouped,
            compact: compact,
            smallText: smallText,
            titleScale: isTransfer ? 0.8 : 1,
            plan: plan
        )
    }

    private func symbol(type: TransactionType?, category: String?) -> String {
        switch type {
        case .transfer: "arrow.left.arrow.right"
        case .income: category ?? "building.columns"
        case .refund: category ?? "arrow.uturn.backward"
        case .balanceIncrease, .balanceDecrease: "slider.horizontal.3"
        default: category ?? "tag"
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
                    TrekkGlyph("xmark.circle.fill").foregroundStyle(Theme.muted)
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
    var showsClear = true
    var compact = false
    var percent = false
    var emphasized = false
    var label: String?
    /// The digits of a form's big amount slide in as they are typed and make room for each other. The field itself is
    /// invisible under them, so typing, pasting and the cursor stay the system's.
    var slides = false

    @ScaledMetric(relativeTo: .largeTitle) var emphasizedSize = 37.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let numberFont = emphasized ? Font.system(size: emphasizedSize, weight: .semibold)
            : large ? Theme.font(.largeTitle, weight: .semibold) : nil
        let field = TextField(title, text: $text, prompt: Text(title).foregroundStyle(slides ? .clear : Theme.muted))
            .font(numberFont)
            .keyboardType(allowsNegative ? .numbersAndPunctuation : .decimalPad)
            .foregroundStyle(slides ? .clear : Theme.text)
            .numbersOnly($text)
            .accessibilityLabel((label ?? (title == "0.00" ? "Amount" : title)) + (percent ? " percent" : " in ringgit"))
        HStack(alignment: .firstTextBaseline, spacing: compact ? 5 : 8) {
            if !percent {
                Text("RM")
                    .font(Theme.font(large ? .title2 : .body, weight: .semibold))
                    .foregroundStyle(Theme.amber)
                    .accessibilityHidden(true)
            }
            if compact {
                // The sizing text gives one stable field the width of its current value.
                Text(text.isEmpty ? title : text)
                    .font(numberFont)
                    .lineLimit(1)
                    .padding(.trailing, 2)
                    .hidden()
                    .accessibilityHidden(true)
                    .overlay { field }
            } else if slides {
                field
                    .monospacedDigit()
                    .overlay(alignment: .leading) {
                        Text(text.isEmpty ? title : text)
                            .font(numberFont)
                            .monospacedDigit()
                            .foregroundStyle(text.isEmpty ? Theme.muted : Theme.text)
                            .contentTransition(.numericText())
                            .fixedSize()
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
            } else {
                field
            }
            if percent { Text("%").foregroundStyle(Theme.muted).accessibilityHidden(true) }
            if showsClear && !text.isEmpty {
                Button { text = "" } label: {
                    TrekkGlyph("xmark.circle.fill").foregroundStyle(Theme.muted)
                }
                .buttonStyle(.press)
                .accessibilityLabel("Clear amount")
            }
        }
        .transaction(value: text) { if slides && !reduceMotion { $0.animation = .snappy(duration: 0.25) } }
    }
}

/// The amount a form is about, big in the middle under its name.
struct HeroAmount<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(Theme.font(.caption, weight: .semibold)).tracking(1).foregroundStyle(Theme.muted)
            content
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }
}

/// A row in a card that is one row of a `List`: a tap opens it, holding it shows the menu. Never a `.contextMenu` there:
/// the list makes one for the whole card, and its Delete took the first payment, whichever was held.
struct HoldRow<Label: View, Items: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label
    @ViewBuilder let menu: Items

    var body: some View {
        Menu { menu } label: { label } primaryAction: { action() }
            .menuStyle(.button)
            .buttonStyle(.press)
    }
}

/// One of a few things side by side, the only such control in the app. The chosen one is orange and slides to its place.
struct SegmentedSelector<Option: Hashable>: View {
    let name: String
    @Binding var selection: Option
    let options: [Option]
    /// Directly on the page instead of in a card.
    let onPage: Bool
    let title: (Option) -> String
    let symbol: ((Option) -> String)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize

    init(_ name: String, selection: Binding<Option>, options: [Option], onPage: Bool = false, symbol: ((Option) -> String)? = nil, title: @escaping (Option) -> String) {
        self.name = name
        _selection = selection
        self.options = options
        self.onPage = onPage
        self.symbol = symbol
        self.title = title
    }

    var body: some View {
        let stacked = textSize.isAccessibilitySize && options.count > 2
        // One size for all of them: long or many words take the smaller one.
        let isTight = options.count * (options.map { title($0).count }.max() ?? 0) > 36
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let word = { (option: Option) in
            let text = Text(title(option))
                .font(Theme.font(isTight ? .footnote : .subheadline, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.6)
            return Group {
                if let symbol {
                    HStack(spacing: 4) { TrekkGlyph(symbol(option), size: 14).accessibilityHidden(true); text }
                } else { text }
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 40)
        }
        layout {
            ForEach(options, id: \.self) { option in
                // What depends on the choice moves along with it, on every page.
                Button { withAnimation(reduceMotion ? nil : .snappy) { selection = option } } label: {
                    word(option).foregroundStyle(Theme.text).contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
        .overlay {
            SlidingChoice(index: options.firstIndex(of: selection), count: options.count, stacked: stacked, radius: 9) {
                layout { ForEach(options, id: \.self) { word($0) } }
            }
        }
        .padding(4)
        .background(onPage ? Theme.card : Theme.raised, in: .rect(cornerRadius: 13))
        .animation(reduceMotion ? nil : .snappy, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}

/// The orange shape on the chosen one of a few equally large things, over their words. It is a single solid shape that slides, and it
/// brings the words in their other colour with it: two that fade into each other turn pale half way, and so do the words.
struct SlidingChoice<Words: View>: View {
    let index: Int?
    let count: Int
    var stacked = false
    var radius = CGFloat.infinity
    /// The same words in the same places.
    @ViewBuilder let words: Words

    var body: some View {
        if let index {
            let shape = Place(at: Double(index), count: count, stacked: stacked, radius: radius)
            ZStack {
                shape.fill(Theme.selected)
                words.foregroundStyle(Theme.onSelected).mask { shape }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private struct Place: Shape {
        var at: Double
        let count: Int, stacked: Bool, radius: CGFloat
        var animatableData: Double { get { at } set { at = newValue } }

        func path(in rect: CGRect) -> Path {
            let size = CGSize(width: stacked ? rect.width : rect.width / Double(count), height: stacked ? rect.height / Double(count) : rect.height)
            let part = CGRect(origin: CGPoint(x: rect.minX + (stacked ? 0 : at * size.width), y: rect.minY + (stacked ? at * size.height : 0)), size: size)
            return Path(roundedRect: part, cornerRadius: min(radius, size.height / 2))
        }
    }
}

extension AnyTransition {
    /// Halves of a page that take each other's place: the old one is gone before the new one can be read.
    static var swap: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.24).delay(0.06)), removal: .opacity.animation(.easeOut(duration: 0.1)))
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
