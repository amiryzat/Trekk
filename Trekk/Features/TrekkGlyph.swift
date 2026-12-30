import SwiftUI
import UIKit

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
    init(_ title: LocalizedStringKey, glyph: String, size: CGFloat = 20) {
        self.init { Text(title) } icon: { TrekkGlyph(glyph, size: size) }
    }

    @_disfavoredOverload
    init(_ title: String, glyph: String, size: CGFloat = 20) {
        self.init { Text(title) } icon: { TrekkGlyph(glyph, size: size) }
    }
}

// Native menus extract the image from the label, so destructive ink travels with the image.
private func menuGlyph(_ glyph: String, role: ButtonRole?) -> Image {
    guard role == .destructive,
          let image = SharedIcon.names[glyph].flatMap(UIImage.init(named:)) ?? UIImage(systemName: glyph) else {
        return Image(trekkSymbol: glyph)
    }
    let appearance = UserDefaults.standard.string(forKey: "trekk.appearance").flatMap(AppAppearance.init(rawValue:)) ?? .dark
    let traits = UITraitCollection(userInterfaceStyle: appearance == .dark ? .dark : .light)
    let ink = UIColor(Theme.error).resolvedColor(with: traits)
    return Image(uiImage: image.withTintColor(ink, renderingMode: .alwaysOriginal)).renderingMode(.original)
}

// Native menus extract the action title and image from this label.
extension Button where Label == SwiftUI.Label<Text, Image> {
    init(_ title: LocalizedStringKey, glyph: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) {
            SwiftUI.Label { Text(title) } icon: { menuGlyph(glyph, role: role) }
        }
    }

    @_disfavoredOverload
    init(_ title: String, glyph: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) {
            SwiftUI.Label { Text(title) } icon: { menuGlyph(glyph, role: role) }
        }
    }
}

extension Menu where Label == SwiftUI.Label<Text, Image> {
    init(_ title: LocalizedStringKey, glyph: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) {
            SwiftUI.Label { Text(title) } icon: { Image(trekkSymbol: glyph) }
        }
    }
}

extension ContentUnavailableView where Label == SwiftUI.Label<Text, TrekkGlyph>, Description == EmptyView, Actions == EmptyView {
    init(_ title: String, glyph: String) {
        self.init {
            SwiftUI.Label { Text(title) } icon: { TrekkGlyph(glyph, size: 38) }
        }
    }
}
