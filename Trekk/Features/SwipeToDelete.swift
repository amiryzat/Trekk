import SwiftUI

extension View {
    /// A swipe to the left shows Delete and stops there: it never deletes by itself, and the tap on it is the answer. The only way in the app;
    /// Android's is `SwipeDelete`. Not the system's `.swipeActions`: its button is a capsule, and in a card that is one row of a `List` it
    /// swipes the whole card. `inCard`: a row between others in one card (`rowsCard`). Else the row is a card itself.
    func swipeToDelete(_ word: String = "Delete", symbol: String = "trash", inCard: Bool = false, _ action: @escaping () -> Void) -> some View {
        modifier(SwipeToDelete(word: word, symbol: symbol, inCard: inCard, action: action))
            // Gone before the row below has come up to its place.
            .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.12))))
    }

    /// The card around rows that can be swiped: they stay inside it and fade out towards its edge.
    func rowsCard(radius: CGFloat = 24, edge: CGFloat = 18) -> some View {
        overlay(alignment: .leading) {
            LinearGradient(colors: [Theme.card, Theme.card.opacity(0)], startPoint: .leading, endPoint: .trailing)
                .frame(width: edge).allowsHitTesting(false)
        }
        .clipShape(.rect(cornerRadius: radius))
        .card(radius: radius)
    }
}

private struct SwipeToDelete: ViewModifier {
    let word: String
    let symbol: String
    let inCard: Bool
    let action: () -> Void

    @State private var x: CGFloat = 0
    @State private var isOpen = false
    /// The button is there, also while the row still slides back over it.
    @State private var shows = false
    @State private var place = Place()
    @ScaledMetric(relativeTo: .caption) private var width: CGFloat = 84
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Between the amount and the button.
    private static let gap: CGFloat = 12

    func body(content: Content) -> some View {
        content
            // A tap on the open row closes it instead of opening the page.
            .overlay { if isOpen { Color.clear.contentShape(.rect).onTapGesture { settle(false) }.accessibilityHidden(true) } }
            .geometryGroup()
            .modifier(Slide(x: x, place: place))
            .background(alignment: .trailing) { if shows { button } }
            .background { if isOpen { TouchElsewhere { settle(false) }.accessibilityHidden(true) } }
            .gesture(SidewaysPan(isOpen: isOpen, began: {
                // Caught where it is, also while it moves.
                place.start = place.x
                shows = true
            }, moved: { by in
                let to = min(place.start + by, 0), room = width + Self.gap
                // Past the button it only gives a little: there is nothing further.
                x = to < -room ? -room + (to + room) * 0.2 : to
            }, ended: { speed in
                settle(x + speed * 0.1 < -(width + Self.gap) / 2, speed: speed)
            }))
            .accessibilityAction(named: word, action)
    }

    private var button: some View {
        // Only as large as the room the row has left, or it would lie under the amount.
        let part = min(max((-x - Self.gap) / width, 0), 1)
        return Button {
            guard isOpen else { return }
            withAnimation(reduceMotion ? nil : .snappy) { action() }
            // If it is still there after that, it wasn't deleted.
            Task { try? await Task.sleep(for: .milliseconds(500)); settle(false) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                Text(word).font(Theme.font(.caption, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(Theme.onDelete)
            .padding(.horizontal, 6)
            .frame(width: width)
            .frame(maxHeight: .infinity)
            // As round as the corner of the card it is in or stands beside.
            .background(Theme.delete, in: .rect(cornerRadius: inCard ? 14 : 16))
        }
        .buttonStyle(.press)
        .padding(.vertical, inCard ? 4 : 0)
        .scaleEffect(part, anchor: .trailing)
        .opacity(part)
    }

    private func settle(_ opens: Bool, speed: CGFloat = 0) {
        isOpen = opens
        let to = opens ? -(width + Self.gap) : 0, way = to - x
        withAnimation(reduceMotion ? nil : .interpolatingSpring(.snappy, initialVelocity: way == 0 ? 0 : speed / way)) { x = to } completion: {
            if !isOpen, x == 0 { shows = false }
        }
    }

    /// Where the row is drawn right now, also in the middle of an animation. Nothing observes it.
    private final class Place { var x: CGFloat = 0, start: CGFloat = 0 }

    private struct Slide: ViewModifier, Animatable {
        var x: CGFloat
        let place: Place
        nonisolated var animatableData: CGFloat {
            get { x }
            set { x = newValue }
        }
        func body(content: Content) -> some View {
            place.x = x
            return content.offset(x: x)
        }
    }
}

/// A finger that moves sideways: to the left, or either way once the row is open. Up and down still scrolls, and a swipe to the right goes back.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let isOpen: Bool
    let began: () -> Void
    let moved: (CGFloat) -> Void
    let ended: (CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isOpen = false
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y) && (speed.x < 0 || isOpen)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }
    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { context.coordinator.isOpen = isOpen }
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began: began(); moved(pan.translation(in: pan.view).x)
        case .changed: moved(pan.translation(in: pan.view).x)
        case .ended: ended(pan.velocity(in: pan.view).x)
        case .cancelled, .failed: ended(0)
        default: break
        }
    }
}

/// Says when a finger comes down outside of it. It only watches: the touch still does what it was meant for.
private struct TouchElsewhere: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> Watcher { Watcher() }
    func updateUIView(_ view: Watcher, context: Context) { view.action = action }

    final class Watcher: UIView, UIGestureRecognizerDelegate {
        var action: () -> Void = {}
        private lazy var tap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer()
            tap.delegate = self
            return tap
        }()

        override func willMove(toWindow new: UIWindow?) {
            super.willMove(toWindow: new)
            isUserInteractionEnabled = false
            window?.removeGestureRecognizer(tap)
            new?.addGestureRecognizer(tap)
        }

        func gestureRecognizer(_ tap: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if !bounds.contains(touch.location(in: self)) { action() }
            return false
        }
    }
}
