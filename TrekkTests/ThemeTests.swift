import SwiftUI
import Testing
import UIKit
@testable import Trekk

/// Measures the colours as they end up on screen, against WCAG 2.2 AA: 4.5 for text, 3 for icons, controls and charts.
struct ThemeTests {
    private struct Look: CustomTestStringConvertible, Sendable {
        let style: UIUserInterfaceStyle, contrast: UIAccessibilityContrast
        var testDescription: String { "\(style == .dark ? "Dark" : "Light")\(contrast == .high ? ", Increase Contrast" : "")" }
        static let all = [UIUserInterfaceStyle.light, .dark].flatMap { style in [UIAccessibilityContrast.normal, .high].map { Look(style: style, contrast: $0) } }

        typealias RGB = (r: CGFloat, g: CGFloat, b: CGFloat)
        /// `layers` from the page up; see-through ones are laid over what is below.
        func rgb(_ layers: [Color]) -> RGB {
            let traits = UITraitCollection { $0.userInterfaceStyle = style; $0.accessibilityContrast = contrast }
            return layers.reduce((0, 0, 0)) { below, color in
                var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
                UIColor(color).resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
                return (r * a + below.r * (1 - a), g * a + below.g * (1 - a), b * a + below.b * (1 - a))
            }
        }

        func ratio(_ ink: Color, on surface: [Color]) -> CGFloat {
            func light(_ c: RGB) -> CGFloat {
                func part(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
                return 0.2126 * part(c.r) + 0.7152 * part(c.g) + 0.0722 * part(c.b)
            }
            let (a, b) = (light(rgb(surface + [ink])), light(rgb(surface)))
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }
    }

    private static let pages: [(String, [Color])] = [("canvas", [Theme.canvas]), ("card", [Theme.card]), ("raised", [Theme.raised])]

    @Test func budgetColoursAreReadable() {
        for look in Look.all {
            for ink in [Theme.budgetWithin, Theme.budgetOver] {
                #expect(look.ratio(ink, on: [Theme.raised]) >= 4.5, "\(look.testDescription)")
                #expect(look.ratio(ink, on: [Theme.raised, Theme.tint(ink)]) >= 3, "\(look.testDescription)")
                #expect(look.ratio(ink, on: [Theme.raised, ink.opacity(0.22)]) >= 3, "\(look.testDescription)")
            }
        }
    }

    @Test(arguments: Look.all) private func textIsReadable(_ look: Look) {
        for (place, surface) in Self.pages {
            for (name, ink) in [("text", Theme.text), ("muted", Theme.muted), ("amber", Theme.amber), ("apricot", Theme.apricot),
                                ("income", Theme.income), ("error", Theme.error), ("warning", Theme.warning), ("caution", Theme.caution)] {
                let ratio = look.ratio(ink, on: surface)
                #expect(ratio >= 4.5, "\(name) on \(place): \(ratio)")
            }
        }
        for (name, ink, surface) in [("a button's label", Theme.onAction, [Theme.actionFill]), ("a chosen word", Theme.onSelected, [Theme.selected]), ("burntOrange on a card", Theme.burntOrange, [Theme.card]),
                                     ("amber on its wash", Theme.amber, [Theme.card, Theme.amberWash]), ("apricot on its wash", Theme.apricot, [Theme.canvas, Theme.amberWash]),
                                     ("a provider's initials when chosen", Theme.onSelected, [Theme.selected, .black.opacity(0.12)]),
                                     ("a tag", Theme.apricot, [Theme.card, Theme.tint(Theme.apricot)]), ("a rising tag", Theme.warning, [Theme.card, Theme.tint(Theme.warning)]),
                                     ("a falling tag", Theme.income, [Theme.card, Theme.tint(Theme.income)]), ("an even tag", Theme.muted, [Theme.card, Theme.tint(Theme.muted)]),
                                     ("text on its wash", Theme.text, [Theme.card, Theme.amberWash]), ("a finished step", .white, [Theme.success]), ("Delete behind a swiped row", Theme.onDelete, [Theme.delete]),
                                     ("a note on a charcoal card", .white.opacity(0.56), [Theme.accountSurface]), ("overdue there", Theme.accountAccent, [Theme.accountSurface])] {
            let ratio = look.ratio(ink, on: surface)
            #expect(ratio >= 4.5, "\(name): \(ratio)")
        }
    }

    @Test(arguments: Look.all) private func iconsControlsAndChartsStandOut(_ look: Look) {
        var pairs = Self.pages.flatMap { place, surface in
            [("accentIcon on \(place)", Theme.accentIcon, surface), ("controlAccent on \(place)", Theme.controlAccent, surface),
             ("the dot of another page on \(place)", Theme.inactive, surface),
             ("expenseIcon on \(place)", Theme.expenseIcon, surface)]
        }
        pairs += Theme.chartColors.enumerated().map { ("chart colour \($0)", $1, [Theme.card]) }
        pairs += [("no category in a chart", Theme.categoryIcon(nil), [Theme.card])]
        pairs += [("an icon on its badge", Theme.accentIcon, [Theme.badgeFill])]
        // The colours a category can have, and a check mark on each.
        for hex in [0xFF7938, 0xE8742E, 0x4ADE80, 0x60A5FA, 0xA78BFA, 0xF472B6, 0xFACC15, 0xFB7185, 0x22D3EE, 0x2DD4BF, 0xA3E635, 0x818CF8, 0xE879F9, 0xFDBA74, 0xF87171, 0x34D399, 0x94A3B8, 0xFFFFFF] {
            pairs += [("category \(String(hex, radix: 16))", Theme.categoryIcon(hex), [Theme.badgeFill]), ("category \(String(hex, radix: 16)) in a chart", Theme.categoryIcon(hex), [Theme.card]), ("an icon on \(String(hex, radix: 16))", Theme.onAction, [Theme.categoryIcon(hex)]), ("a mark on \(String(hex, radix: 16))", Theme.onCategorySwatch, [Color(hex: UInt32(hex))])]
        }
        if look.style == .light { pairs.append(("the trend line", Theme.lightTrendStroke, [Theme.card])) }
        if look.contrast == .high { pairs.append(("a card's border", Theme.hairline, [Theme.canvas])) }
        for (name, ink, surface) in pairs {
            let ratio = look.ratio(ink, on: surface)
            #expect(ratio >= 3, "\(name): \(ratio)")
        }
    }

    @Test(arguments: Look.all) private func surfacesAreToldApart(_ look: Look) {
        #expect(look.ratio(Theme.card, on: [Theme.canvas]) >= 1.08)
        #expect(look.ratio(Theme.raised, on: [Theme.card]) >= 1.15)
        #expect(look.ratio(Theme.hairline, on: [Theme.card]) >= 1.3)
    }

    @Test func accentRange() {
        for raw in ["", "hue:-1", "hue:360", "hue:nan", "obsolete"] {
            #expect(Accent(raw).choice == "Trekk Orange")
        }
        let dark = Look(style: .dark, contrast: .normal)
        let original = Accent("")
        let blue = Accent("Ocean Blue")
        let day = Look(style: .light, contrast: .normal)
        let ink = day.rgb([blue.ink])
        #expect([ink.r, ink.g, ink.b].map { Int(($0 * 255).rounded()) } == [7, 90, 155])
        for (color, value) in [(original.ink, 0xF2935F), (original.soft, 0xF5B185), (original.action, 0xF4B28A),
                               (blue.ink, 0x86C0FC), (blue.action, 0x9CCCFF), (original.selected, 0xF0E2D9), (Theme.categoryIcon(0xFF7938), 0xF2935F)] {
            let rgb = dark.rgb([color])
            let bytes = [rgb.r, rgb.g, rgb.b].map { Int(($0 * 255).rounded()) }
            #expect(bytes == [value >> 16, value >> 8 & 255, value & 255])
        }
        for hue in 0..<360 {
            let a = Accent("hue:\(hue)")
            #expect(a.hue == hue)
            for look in Look.all {
                for (_, surface) in Self.pages {
                    #expect(look.ratio(a.ink, on: surface) >= 4.5)
                    #expect(look.ratio(a.mark, on: surface) >= 3)
                    let minimumFillContrast = look.style == .light && look.contrast == .normal ? 1.35 : 3.0
                    #expect(look.ratio(a.selected, on: surface) >= minimumFillContrast)
                }
                #expect(look.ratio(a.soft, on: [Theme.card, Theme.tint(a.soft)]) >= 4.5)
                #expect(look.ratio(a.ink, on: [Theme.canvas, a.wash]) >= 4.5)
                #expect(look.ratio(a.mark, on: [Theme.canvas, a.wash]) >= 3)
                #expect(look.ratio(a.icon, on: [Theme.badgeFill]) >= 3)
                #expect(look.ratio(a.onSelected, on: [a.selected, .black.opacity(0.12)]) >= 4.5)
                #expect(look.ratio(Theme.onAction, on: [a.action]) >= 4.5)
            }
        }
    }
}
