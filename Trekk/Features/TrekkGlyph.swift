import SwiftUI

extension Image {
    init(trekkSymbol: String) {
        if let asset = SharedIcon.names[trekkSymbol] {
            self.init(asset)
        } else {
            self.init(systemName: trekkSymbol)
        }
    }
}

struct TrekkGlyph: View {
    let symbol: String
    private let nominalSize: CGFloat
    @ScaledMetric private var scaledSize: CGFloat

    private var size: CGFloat { min(scaledSize, nominalSize * 1.25) }

    init(_ symbol: String, size: CGFloat = 18) {
        self.symbol = symbol
        nominalSize = size
        _scaledSize = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        if let asset = SharedIcon.names[symbol] {
            Image(asset)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .accessibilityLabel(symbol.replacing(".", with: " "))
        } else {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
        }
    }
}

extension Label where Title == Text, Icon == TrekkGlyph {
    @MainActor init(_ title: LocalizedStringKey, glyph: String, size: CGFloat = 20) {
        self.init { Text(title) } icon: { TrekkGlyph(glyph, size: size) }
    }

    @_disfavoredOverload
    @MainActor init(_ title: String, glyph: String, size: CGFloat = 20) {
        self.init { Text(title) } icon: { TrekkGlyph(glyph, size: size) }
    }
}

extension Button where Label == SwiftUI.Label<Text, TrekkGlyph> {
    @MainActor init(_ title: LocalizedStringKey, glyph: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label(title, glyph: glyph, size: 22) }
    }

    @_disfavoredOverload
    @MainActor init(_ title: String, glyph: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label(title, glyph: glyph, size: 22) }
    }
}

extension Menu where Label == SwiftUI.Label<Text, TrekkGlyph> {
    @MainActor init(_ title: LocalizedStringKey, glyph: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SwiftUI.Label(title, glyph: glyph, size: 22) }
    }
}

extension ContentUnavailableView where Label == SwiftUI.Label<Text, TrekkGlyph>, Description == EmptyView, Actions == EmptyView {
    @MainActor init(_ title: String, glyph: String) {
        self.init {
            SwiftUI.Label { Text(title) } icon: { TrekkGlyph(glyph, size: 38) }
        }
    }
}
