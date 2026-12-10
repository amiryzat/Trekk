import SwiftUI
import Testing
@testable import Trekk

struct ThemeTests {
    @Test func lightPaletteBalancesBrandAndReadableText() {
        var light = EnvironmentValues()
        light.colorScheme = .light
        var dark = EnvironmentValues()
        dark.colorScheme = .dark

        func luminance(_ color: Color, in environment: EnvironmentValues) -> Float {
            let resolved = color.resolve(in: environment)
            return 0.2126 * resolved.linearRed + 0.7152 * resolved.linearGreen + 0.0722 * resolved.linearBlue
        }

        #expect(luminance(Theme.card, in: light) > 0.95)
        #expect(luminance(Theme.card, in: dark) < 0.02)
        #expect(luminance(Theme.accountSurface, in: light) == luminance(Theme.card, in: dark))

        for (ink, surface) in [(Theme.text, Theme.card), (Theme.muted, Theme.raised),
                               (Theme.amber, Theme.background), (Theme.apricot, Theme.raised),
                               (Theme.income, Theme.card), (Theme.error, Theme.background),
                               (Theme.onAction, Theme.actionFill), (Theme.categoryIcon(0xFFFFFF), Theme.raised)] {
            let first = luminance(ink, in: light)
            let second = luminance(surface, in: light)
            #expect((max(first, second) + 0.05) / (min(first, second) + 0.05) >= 4.5)
        }

        for ink in [Theme.accentIcon, Theme.expenseIcon, Theme.categoryIcon(0xE8742E)] {
            #expect((luminance(Theme.badgeFill, in: light) + 0.05) / (luminance(ink, in: light) + 0.05) >= 3)
        }
        #expect((luminance(Theme.card, in: light) + 0.05) / (luminance(Theme.lightTrendStroke, in: light) + 0.05) >= 3)
    }
}
