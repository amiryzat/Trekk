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

    @State private var motion = SwipeMotion()
    @ScaledMetric(relativeTo: .caption) private var width: CGFloat = 84
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Between the amount and the button.
    private static let gap: CGFloat = 12

    private var room: CGFloat { width + Self.gap }

    func body(content: Content) -> some View {
        content
            // A tap on the open row closes it instead of opening the page.
            .overlay { if motion.isOpen { Color.clear.contentShape(.rect).onTapGesture { close() }.accessibilityHidden(true) } }
            .geometryGroup()
            .modifier(RowPlace(motion: motion))
            .background(alignment: .trailing) { if motion.shows { button } }
            .background { if motion.isOpen { TouchElsewhere { close() }.accessibilityHidden(true) } }
            .gesture(SidewaysPan(isOpen: motion.isOpen, began: motion.grab, moved: { motion.pull($0, room: room) }, ended: { speed in
                motion.settle(motion.x + speed * 0.1 < -room / 2, room: room, speed: speed, still: reduceMotion)
            }))
            .onDisappear { motion.stop() }
            .accessibilityAction(named: word, action)
    }

    private func close() { motion.settle(false, room: room, still: reduceMotion) }

    private var button: some View {
        Button {
            guard motion.isOpen else { return }
            withAnimation(reduceMotion ? nil : .snappy) { action() }
            // If it is still there after that, it wasn't deleted.
            Task { try? await Task.sleep(for: .milliseconds(500)); close() }
        } label: {
            HStack(spacing: 5) {
                TrekkGlyph(symbol, size: 14).font(.system(size: 14, weight: .semibold))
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
        .modifier(ButtonPlace(motion: motion, gap: Self.gap, width: width))
    }
}

/// Where the row is. Drawn once for every frame of the screen, like the period panel: as a `@State` that the finger set, iOS drew
/// it only every second frame. Only the two modifiers below read `x`, so nothing in the row is built again while it moves.
@Observable @MainActor private final class SwipeMotion: NSObject {
    /// Comes to rest without going too far: a row that closed quickly shot past its place.
    private static let stiffness: CGFloat = 380
    private static let spring = Spring(mass: 1, stiffness: stiffness, damping: 2 * stiffness.squareRoot())

    private(set) var isOpen = false
    /// The button is there, also while the row still slides back over it.
    private(set) var shows = false
    /// When the frame that is being drawn will be on the screen.
    private var frame = Date.now
    @ObservationIgnored private var row = Slide(0)
    @ObservationIgnored private var caught: CGFloat = 0
    @ObservationIgnored private var restsAt = Date.distantPast
    @ObservationIgnored private var link: CADisplayLink?
    /// From the clock of the screen to that of `Date`.
    @ObservationIgnored private var clock: TimeInterval = 0

    var x: CGFloat { row.at(frame) }

    /// Caught where it is, also while it moves.
    func grab() {
        caught = row.at(.now)
        row.hold(caught)
        shows = true
        draw(until: .distantFuture)
    }

    /// Past the button it only gives a little: there is nothing further.
    func pull(_ by: CGFloat, room: CGFloat) {
        let to = min(caught + by, 0)
        row.hold(to < -room ? -room + (to + room) * 0.2 : to)
    }

    func settle(_ opens: Bool, room: CGFloat, speed: CGFloat = 0, still: Bool) {
        let end = opens ? -room : 0
        // Faster than this it would go too far.
        let most = abs(end - row.at(.now)) * Self.stiffness.squareRoot()
        row.go(to: end, speed: min(max(speed, -most), most), still: still, spring: Self.spring)
        if isOpen != opens { isOpen = opens }
        draw(until: .now + DeckSettle.duration)
    }

    func stop() {
        row.stop()
        link?.invalidate()
        link = nil
        if !isOpen, shows { shows = false }
    }

    private func draw(until end: Date) {
        restsAt = end
        guard link == nil else { return }
        frame = .now
        clock = frame.timeIntervalSinceReferenceDate - CACurrentMediaTime()
        link = CADisplayLink(target: self, selector: #selector(next))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
    }

    @objc private func next(_ link: CADisplayLink) {
        frame = Date(timeIntervalSinceReferenceDate: link.targetTimestamp + clock)
        if frame >= restsAt { stop() }
    }
}

/// Moves the row as one picture. With `offset` every text and icon in it moves to whole pixels by itself, which trembles.
private struct RowPlace: ViewModifier {
    let motion: SwipeMotion
    func body(content: Content) -> some View { content.transformEffect(CGAffineTransform(translationX: motion.x, y: 0)) }
}

/// Only as large as the room the row has left, or it would lie under the amount.
private struct ButtonPlace: ViewModifier {
    let motion: SwipeMotion
    let gap: CGFloat
    let width: CGFloat
    func body(content: Content) -> some View {
        let part = min(max((-motion.x - gap) / width, 0), 1)
        content.scaleEffect(part, anchor: .trailing).opacity(part)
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
        case .began:
            // From here, or the row would jump by the way the finger needs to be told from a tap.
            pan.setTranslation(.zero, in: pan.view)
            began()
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
