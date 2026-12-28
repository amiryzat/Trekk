import CoreText
import SwiftUI

/// A text whose numbers roll to their new value, digit by digit, instead of jumping (`NumberRoll`). For everything that follows
/// a filter, a search or a period. At rest it is a plain `Text`, and `lineLimit` and `minimumScaleFactor` work as on one.
struct RollingText: View {
    let text: String
    let font: Font
    var color = Theme.text
    /// Set where the text stands at one side or in the middle of a fixed place, which it then fills: only the text itself is laid out for
    /// each frame, and it stays on its line. Without it the text's edge glides with the card and rolls at the same time, and starts with a jump.
    var side: Alignment?

    @Environment(\.fontResolutionContext) private var fontContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turn: Turn?
    /// More than one line, which can't roll.
    @State private var wraps = false

    init(_ text: String, font: Font, color: Color = Theme.text, side: Alignment? = nil) {
        self.text = text
        self.font = font.monospacedDigit()  // or the digits push each other around while they turn
        self.color = color
        self.side = side
    }

    @MainActor private struct Turn {
        let roll: NumberRoll
        let glyphs: Glyphs
        let words: [String: Path]
        let color: Color
        let id = UUID()
        private let clock = Clock()

        func at(_ date: Date) -> Double { min(clock.time(date) / NumberRoll.time, 1) }
    }

    /// Counts the frames that were really drawn. With the time of day, a moment in which the phone was busy made the number jump.
    @MainActor private final class Clock {
        private var last: Date?
        private var time = 0.0

        func time(_ date: Date) -> Double {
            if let last { time += min(max(date.timeIntervalSince(last), 0), 1 / 30) }
            last = max(last ?? date, date)
            return time
        }
    }

    private struct Shown: Equatable {
        let text: String
        let color: Color
    }

    var body: some View {
        let glyphs = Glyphs.of(font.resolve(in: fontContext))
        let lines = glyphs.size * 1.9
        placed(TimelineView(.animation(paused: turn == nil)) { time in
            let at = turn?.at(time.date) ?? 1
            let look = wraps ? nil : turn?.roll.look(at: at)
            Room(width: look?.width, natural: turn?.roll.goal.width ?? 0, bleed: glyphs.bleed) {
                // Kept while the digits roll, for its size and for VoiceOver.
                Text(text).font(font).foregroundStyle(look == nil ? color : .clear)
                    .onGeometryChange(for: Bool.self) { $0.size.height > lines } action: { wraps = $0 }
                if let turn, let look {
                    Canvas { context, size in
                        draw(look, turn, color: turn.color.mix(with: color, by: NumberRoll.faded(at: at)), in: context, size)
                    }
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                }
            }
        })
        // The clock gives every step. Without this, the change of a filter fades the old and the new number through each other.
        .transaction { $0.animation = nil }
        .geometryGroup()  // still moves with its card
        .onChange(of: Shown(text: text, color: color)) { old, new in
            guard old.text != new.text else { return }
            let from = turn.map { $0.roll.look(at: $0.at(.distantPast)) } ?? glyphs.look(old.text)
            guard !reduceMotion, !wraps, let roll = NumberRoll(from: from, to: glyphs.look(new.text)) else { turn = nil; return }
            let words = Set((roll.goal.pieces + from.pieces).map(\.text))
            turn = Turn(roll: roll, glyphs: glyphs, words: Dictionary(uniqueKeysWithValues: words.map { ($0, glyphs.path($0)) }), color: old.color)
        }
        .task(id: turn?.id) {
            // A little longer, for frames that were missed.
            guard turn != nil, (try? await Task.sleep(for: .seconds(NumberRoll.time + 0.4))) != nil else { return }
            turn = nil
        }
    }

    /// A frame only where it is needed: even an empty one offers the text its own width of this moment again, and a growing one wraps.
    @ViewBuilder private func placed(_ text: some View) -> some View {
        if let side { text.frame(maxWidth: .infinity, alignment: side) } else { text }
    }

    private func draw(_ look: NumberRoll.Look, _ turn: Turn, color: Color, in context: GraphicsContext, _ size: CGSize) {
        let glyphs = turn.glyphs, em = glyphs.size, row = em * 1.1
        var context = context
        // The view is as wide as the text is now, so a text that had to shrink gives its scale away.
        context.translateBy(x: glyphs.bleed, y: size.height - glyphs.bleed)
        let scale = min(1, (size.width - 2 * glyphs.bleed) / max(look.width, 1))
        context.scaleBy(x: scale, y: scale)
        // Digits fade out above and below their line.
        let top = -em * 1.04, bottom = em * 0.33
        let fade = Gradient(stops: [.init(color: color.opacity(0), location: 0), .init(color: color, location: 0.19),
                                    .init(color: color, location: 0.81), .init(color: color.opacity(0), location: 1)])
        for piece in look.pieces where piece.alpha > 0 {
            var place = context
            place.opacity = piece.alpha
            place.translateBy(x: piece.x, y: 0)
            guard let wheel = piece.wheel else {
                if let path = turn.words[piece.text] { place.fill(path, with: .color(color)) }
                continue
            }
            let above = wheel.rounded(.down)
            for digit in [above, above + 1] {
                let y = (digit - wheel) * row
                guard y < row * 0.99 else { continue }
                var place = place
                place.translateBy(x: 0, y: y)
                if em < 16, abs(y) >= 0.01 {
                    // Small ones fade as a whole: it looks the same, and a gradient for each digit in each frame is slow.
                    place.opacity *= min(max((0.9 - abs(y) / row) / 0.7, 0), 1)
                    place.fill(glyphs.digits[(Int(digit) % 10 + 10) % 10], with: .color(color))
                    continue
                }
                place.fill(glyphs.digits[(Int(digit) % 10 + 10) % 10], with: abs(y) < 0.01 ? .color(color)
                           : .linearGradient(fade, startPoint: CGPoint(x: 0, y: top - y), endPoint: CGPoint(x: 0, y: bottom - y)))
            }
        }
    }

    /// Takes as much room as the number needs at that moment, so what stands beside it glides along.
    private struct Room: Layout {
        /// Nil at rest.
        let width: Double?
        /// The width of the new text, unless it has to shrink.
        let natural: Double
        let bleed: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
            var size = subviews[0].sizeThatFits(proposal)
            guard let width, natural > 0 else { return size }
            let wide = size.width + (width - natural) * min(1, size.width / natural)
            size.width = max(0, min(wide, max(proposal.width ?? .infinity, size.width)))
            return size
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
            subviews[0].place(at: bounds.origin, proposal: proposal)
            guard subviews.count > 1 else { return }
            let baseline = subviews[0].dimensions(in: proposal)[VerticalAlignment.firstTextBaseline]
            subviews[1].place(at: CGPoint(x: bounds.minX - bleed, y: bounds.minY - bleed),
                              proposal: ProposedViewSize(width: bounds.width + 2 * bleed, height: baseline + 2 * bleed))
        }

        func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGFloat? {
            bounds.minY + subviews[0].dimensions(in: proposal)[guide]
        }

        func spacing(subviews: Subviews, cache: inout Void) -> ViewSpacing { subviews[0].spacing }
    }
}

/// The outlines of a font's digits, and where the characters of a text stand.
@MainActor private struct Glyphs {
    let font: CTFont
    let size: CGFloat
    let digits: [Path]
    /// Room around the text for digits on their way in or out.
    var bleed: CGFloat { size * 0.45 }

    private static var known: [Font.Resolved: Glyphs] = [:]

    static func of(_ font: Font.Resolved) -> Glyphs {
        if let found = known[font] { return found }
        let made = Glyphs(font.ctFont)
        known[font] = made
        return made
    }

    private init(_ font: CTFont) {
        self.font = font
        size = CTFontGetSize(font)
        digits = (0...9).map { Self.path("\($0)", font) }
    }

    func path(_ text: String) -> Path { Self.path(text, font) }

    func look(_ text: String) -> NumberRoll.Look {
        let line = Self.line(text, font)
        var offsets = [0.0], at = 0
        for character in text {
            at += character.utf16.count
            offsets.append(CTLineGetOffsetForStringIndex(line, at, nil))
        }
        return NumberRoll.still(text, offsets: offsets)
    }

    private static func line(_ text: String, _ font: CTFont) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
    }

    private static func path(_ text: String, _ font: CTFont) -> Path {
        var path = Path()
        for run in CTLineGetGlyphRuns(line(text, font)) as! [CTRun] {
            let count = CTRunGetGlyphCount(run), attributes = CTRunGetAttributes(run) as NSDictionary
            let font = attributes[kCTFontAttributeName].map { $0 as! CTFont } ?? font  // another one for a character this font lacks
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &places)
            for (glyph, place) in zip(glyphs, places) {
                guard let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
                path.addPath(Path(outline), transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: place.x, ty: -place.y))
            }
        }
        return path
    }
}
