import SwiftUI

/// The one loader while Trekk works on something: a ripple over nine dots. Android's is LoadingDots.kt.
struct LoadingDots: View {
    var color = Theme.muted
    var size: CGFloat = 20
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            Canvas { canvas, _ in
                let time = timeline.date.timeIntervalSinceReferenceDate
                for column in 0..<3 {
                    for row in 0..<3 {
                        let lit = reduceMotion ? 1 : Self.level(time, distance: hypot(Double(column - 1), Double(row - 1)))
                        let radius = size * 0.1 * (0.5 + 0.5 * lit)
                        let center = CGPoint(x: size * (0.1 + 0.4 * Double(column)), y: size * (0.1 + 0.4 * Double(row)))
                        canvas.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                                    with: .color(color.opacity(0.2 + 0.8 * lit)))
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Loading")
    }

    /// 0 to 1: how lit a dot is. Each step out from the centre runs 0.26 s later, in a 1.6 s loop.
    private static func level(_ time: Double, distance: Double) -> Double {
        var at = (time - 0.26 * distance).truncatingRemainder(dividingBy: 1.6)
        if at < 0 { at += 1.6 }
        func ease(_ x: Double) -> Double { x * x * (3 - 2 * x) }
        if at < 0.28 { return ease(at / 0.28) }
        if at < 0.45 { return 1 }
        return at < 0.8 ? 1 - ease((at - 0.45) / 0.35) : 0
    }
}

/// The loader beside what is being done.
struct LoadingLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(spacing: 12) {
            LoadingDots().accessibilityHidden(true)
            Text(text).font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Form cards that were just filled in arrive one after another, from the top. `veiled` hides them at once.
    func arrives(_ veiled: Bool, _ order: Int) -> some View {
        opacity(veiled ? 0 : 1)
            .offset(y: veiled ? 10 : 0)
            .animation(veiled ? nil : .smooth(duration: 0.45).delay(Double(order) * 0.09), value: veiled)
    }
}
