import Charts
import SwiftUI

/// The category that was touched in a ring. Only what draws it reads it, so the page around isn't built again.
@Observable final class RingChoice {
    var name: String?
}

/// Categories as parts of a ring, in their own colours. A tap picks a part, a held finger goes from one to the next,
/// and the middle says what it is. The same part again, or the middle, lets go of it.
struct CategoryRing: View {
    @Environment(\.colorScheme) private var scheme
    let parts: [CategorySpend]
    let categories: [Category]
    /// What the whole ring is: "Spent".
    let title: String
    let totalSen: Int
    let choice: RingChoice
    var isLarge = false
    @State private var held: (first: String?, moved: Bool)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let chosen = parts.first { $0.name == choice.name }
        let side: CGFloat = isLarge ? 220 : 130
        Chart(parts) { part in
            let isOn = part.id == chosen?.id
            SectorMark(angle: .value("Amount", part.amountSen), innerRadius: .ratio(isOn ? 0.68 : 0.7), outerRadius: .ratio(isOn ? 1 : 0.94), angularInset: isLarge ? 1.6 : 1.2)
                .foregroundStyle(Theme.chartColor(of: part, in: categories))
                .opacity(chosen == nil || isOn ? 1 : 0.3)
                .cornerRadius(isLarge ? 5 : 3)
        }
        .chartLegend(.hidden)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: chosen?.id)
        .glidesWithPayments()
        .overlay { if parts.isEmpty { Circle().strokeBorder(Theme.hairline, lineWidth: 12) } }
        .mask {
            if isLarge {
                DrawnIn { at in
                    Circle().inset(by: side / 4).trim(from: 0, to: ChartDrawing.line(at: at)).stroke(lineWidth: side / 2).rotationEffect(.degrees(-90))
                }
            } else { Rectangle() }
        }
        .accessibilityHidden(true)  // the rows beside it say the same
        .overlay {
            VStack(spacing: 2) {
                Text(chosen?.name ?? title)
                    .font(Theme.font(isLarge ? .subheadline : .caption2)).foregroundStyle(Theme.muted)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .contentTransition(.identity)
                RollingText(Money.format(chosen?.amountSen ?? totalSen), font: Theme.font(isLarge ? .title3 : .caption, weight: .bold), side: .center)
                    .lineLimit(1).minimumScaleFactor(0.65)
                if isLarge, let chosen, totalSen > 0 {
                    RollingText("\(chosen.amountSen * 100 / totalSen)%", font: Theme.font(.caption, weight: .semibold), color: scheme == .light ? Theme.text : Theme.chartColor(of: chosen, in: categories), side: .center)
                }
            }
            .frame(width: side * 0.6)
            .accessibilityElement(children: .combine)
        }
        .frame(width: side, height: side)
        .contentShape(.circle)
        .gesture(SpatialTapGesture().onEnded { tap in
            let name = part(at: tap.location, side)
            choice.name = name == choice.name ? nil : name
        })
        .gesture(HoldRing { place in
            guard let place else {
                if let held, !held.moved, held.first == choice.name { choice.name = nil }  // a slow tap
                held = nil
                return
            }
            let name = part(at: place, side)
            if held == nil { held = (choice.name, false) }
            guard let name, name != choice.name else { return }
            held?.moved = true
            choice.name = name
        })
        .sensoryFeedback(.selection, trigger: choice.name)
    }

    private func part(at place: CGPoint, _ side: CGFloat) -> String? {
        RingMath.part(x: place.x / (side / 2) - 1, y: place.y / (side / 2) - 1, of: parts.map(\.amountSen)).map { parts[$0].name }
    }
}

/// A finger that rests on the ring first, so a swipe that starts there still scrolls the page. Nil when it leaves.
private struct HoldRing: UIGestureRecognizerRepresentable {
    let onMove: (CGPoint?) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.18
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onMove(context.converter.localLocation)
        case .ended, .cancelled, .failed: onMove(nil)
        default: break
        }
    }
}

/// A small ring with its categories beside it.
struct CategoryRingCard: View {
    let title: String
    /// Lines under the title: the period, and what is found.
    let notes: [String]
    let summary: (slices: [CategorySpend], totalNetSen: Int)
    let categories: [Category]
    var isIncome = false
    /// Narrows the page to a category. Without it, a tap on a name picks its part of the ring.
    var show: ((CategorySpend) -> Void)?
    @State private var choice = RingChoice()

    var body: some View {
        let total = max(summary.slices.reduce(0) { $0 + $1.amountSen }, 1)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                ForEach(Array(notes.enumerated()), id: \.offset) { RollingText($1, font: Theme.font(.caption), color: Theme.muted) }
            }
            HStack(spacing: 18) {
                CategoryRing(parts: summary.slices, categories: categories, title: isIncome ? "Received" : "Spent", totalSen: summary.totalNetSen, choice: choice)
                VStack(alignment: .leading, spacing: 0) {
                    if summary.slices.isEmpty {
                        Text(isIncome ? "No income to show" : "No spending to show")
                            .font(Theme.font(.caption))
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(summary.slices) { item in
                        let percent = "\(Int((Double(item.amountSen) / Double(total) * 100).rounded()))%", font = Theme.font(.caption, weight: .medium)
                        Button { if let show { show(item) } else { choice.name = choice.name == item.name ? nil : item.name } } label: {
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Theme.chartColor(of: item, in: categories))
                                    .frame(width: 10, height: 10)
                                Text(item.name)
                                    .font(Theme.font(.caption))
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(percent).font(font.monospacedDigit()).hidden()  // the room it needs
                            }
                            .overlay { RollingText(percent, font: font, color: Theme.muted, side: .trailing) }
                            .padding(.vertical, 5.5)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.press)
                        .accessibilityHint(show == nil ? "" : "Shows only these transactions")
                    }
                }
            }
        }
        .padding(18)
        .card(radius: 22)
    }
}
