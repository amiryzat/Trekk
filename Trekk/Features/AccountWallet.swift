import QuartzCore
import SwiftUI
import UIKit

/// Where the cards of the accounts screen are, from one moment to the next. Worked out for every frame with `DeckSettle`,
/// as the deck on Home is, so a finger can take hold of a moving card where it is on screen.
struct WalletMotion {
    /// How much of a covered card shows.
    static let step: CGFloat = 64
    /// The edges that show in the pile below an opened card.
    static let edge: CGFloat = 9
    /// How far an opened card is dragged down until the others are back.
    static let reach: CGFloat = 300

    /// From top to bottom.
    private(set) var ids: [UUID]
    /// The card that is open, or on its way back.
    private(set) var front: UUID?
    private(set) var isOpen = false
    /// The card held to move it to another place.
    private(set) var lifted: UUID?
    /// Where an opened card rests and where the pile starts. The screen sets these.
    var top: CGFloat = 0
    var pile: CGFloat = 0

    private var moves: [UUID: DeckSettle] = [:]
    private var opening: DeckSettle?
    /// Under a finger.
    private var held: [UUID: CGFloat] = [:]
    private var heldOpenness: CGFloat?
    private var grabbed: (places: [UUID: CGFloat], openness: CGFloat)?

    init(ids: [UUID], opened: UUID? = nil) {
        self.ids = ids
        front = opened.flatMap { ids.contains($0) ? $0 : nil }
        isOpen = front != nil
    }

    // MARK: Where things are

    var isMoving: Bool { !moves.isEmpty || opening != nil }
    var isPulled: Bool { heldOpenness != nil }
    /// When the last movement is over.
    var restsAt: Date? { (moves.values.map(\.start) + [opening?.start].compactMap(\.self)).max()?.addingTimeInterval(DeckSettle.duration) }

    func place(of id: UUID, at date: Date) -> CGFloat { held[id] ?? moves[id]?.position(at: date) ?? rest(of: id) }

    /// 0 with every card in the stack, 1 with one open.
    func openness(at date: Date) -> CGFloat { heldOpenness ?? opening?.position(at: date) ?? (isOpen ? 1 : 0) }

    private func rest(of id: UUID) -> CGFloat { isOpen ? (id == front ? top : inPile(id)) : inStack(id) }
    private func inStack(_ id: UUID) -> CGFloat { CGFloat(ids.firstIndex(of: id) ?? 0) * Self.step }
    private func inPile(_ id: UUID) -> CGFloat {
        let others = ids.filter { $0 != front }
        return pile + CGFloat(max(0, (others.firstIndex(of: id) ?? 0) - max(0, others.count - 4))) * Self.edge
    }

    // MARK: Moving

    /// Springs everything from where it is, with the speed it has, to where it belongs after `change`.
    private mutating func move(at now: Date, animated: Bool, speeds: [UUID: CGFloat] = [:], _ change: (inout WalletMotion) -> Void) {
        let before = Dictionary(uniqueKeysWithValues: ids.map { ($0, (place(of: $0, at: now), speeds[$0] ?? moves[$0]?.speed(at: now) ?? 0)) })
        let openness = openness(at: now), opens = opening?.speed(at: now) ?? 0
        change(&self)
        moves = [:]
        opening = nil
        guard animated else { return }
        for id in ids where held[id] == nil {
            let to = rest(of: id)
            // A new card comes up from below.
            let (from, speed) = before[id] ?? (to + AccountCard.height, 0)
            if abs(to - from) > 0.5 || abs(speed) > 1 { moves[id] = DeckSettle(from: from, to: to, speed: speed, start: now) }
        }
        let to: CGFloat = isOpen ? 1 : 0
        if abs(to - openness) > 0.01 { opening = DeckSettle(from: openness, to: to, speed: opens, start: now) }
    }

    /// All cards come out of one pile, one after another. The lowest one lies on top of the others, so it goes first:
    /// otherwise they come out from under it at the bottom.
    mutating func fanOut(at now: Date, after delay: Double = 0) {
        let gap = min(0.04, 0.22 / Double(max(1, ids.count)))
        for (index, id) in ids.enumerated() where index > 0 {
            moves[id] = DeckSettle(from: 0, to: rest(of: id), speed: 0, start: now + delay + Double(ids.count - 1 - index) * gap)
        }
    }

    mutating func open(_ id: UUID, at now: Date, animated: Bool) {
        move(at: now, animated: animated) { $0.front = id; $0.isOpen = true }
    }

    mutating func close(at now: Date, animated: Bool) {
        move(at: now, animated: animated) { $0.isOpen = false }
        if !animated { settle() }
    }

    /// The accounts changed: one was added or deleted, or another phone rearranged them.
    mutating func show(_ ids: [UUID], at now: Date, animated: Bool) {
        guard ids != self.ids else { return }
        move(at: now, animated: animated) {
            $0.ids = ids
            $0.held = [:]
            $0.lifted = nil
            if let front = $0.front, !ids.contains(front) { $0.front = nil; $0.isOpen = false }
        }
    }

    /// Nothing moves any more.
    mutating func settle() {
        moves = [:]
        opening = nil
        if !isOpen, heldOpenness == nil { front = nil }
    }

    // MARK: Moving a card to another place

    mutating func lift(_ id: UUID, at now: Date) {
        grabbed = ([id: place(of: id, at: now)], 0)
        held = [id: place(of: id, at: now)]
        moves[id] = nil
        lifted = id
    }

    mutating func drag(by distance: CGFloat, at now: Date, animated: Bool) {
        guard let id = lifted, let from = grabbed?.places[id], let index = ids.firstIndex(of: id) else { return }
        let place = min(max(from + distance, -Self.step / 2), (CGFloat(ids.count) - 0.5) * Self.step)
        held[id] = place
        // ponytail: the page does not scroll along; with more cards than fit, moving one across the screen takes two drags.
        let slot = min(max(Int((place / Self.step).rounded()), 0), ids.count - 1)
        if slot != index {
            move(at: now, animated: animated) { $0.ids.move(fromOffsets: [index], toOffset: slot > index ? slot + 1 : slot) }
        }
    }

    mutating func drop(at now: Date, animated: Bool) {
        move(at: now, animated: animated) { $0.held = [:]; $0.lifted = nil }
        grabbed = nil
    }

    // MARK: Dragging the opened card down

    mutating func pull(by distance: CGFloat, at now: Date) {
        guard let front else { return }
        let grabbed = grabbed ?? (Dictionary(uniqueKeysWithValues: ids.map { ($0, place(of: $0, at: now)) }), openness(at: now))
        self.grabbed = grabbed
        moves = [:]
        opening = nil
        // Upwards there is nothing to reach, so it only gives a little.
        let openness = min(1, max(0, grabbed.openness - distance / Self.reach))
        heldOpenness = openness
        for id in ids {
            let from = grabbed.places[id] ?? 0
            held[id] = id == front ? from + (distance > 0 ? distance : distance / 5) : from + (openness - grabbed.openness) * (inPile(id) - inStack(id))
        }
    }

    /// `speed` in points per second.
    mutating func release(speed: CGFloat, at now: Date, animated: Bool) {
        guard let front, let openness = heldOpenness else { return }
        let speed = min(2500, max(-2500, speed))
        var speeds = Dictionary(uniqueKeysWithValues: ids.map { ($0, -speed / Self.reach * (inPile($0) - inStack($0))) })
        speeds[front] = speed
        if openness == 0 || openness == 1 { speeds = [front: speed] }
        let stays = openness - speed * 0.2 / Self.reach > 0.65
        move(at: now, animated: animated, speeds: speeds) { $0.held = [:]; $0.heldOpenness = nil; $0.isOpen = stays }
        grabbed = nil
        if !animated { settle() }
    }
}

/// The time of the frame that is being drawn, for as long as something moves. Not a `TimelineView`: its date jumps by half a
/// frame when something else changes too, and it can't ask for 120 Hz.
@Observable @MainActor final class FrameClock: NSObject {
    private(set) var frame = Date.now
    @ObservationIgnored private var restsAt = Date.distantPast
    @ObservationIgnored private var link: CADisplayLink?
    /// From the clock of the screen to that of `Date`.
    @ObservationIgnored private var shift: TimeInterval = 0

    func run(until end: Date) {
        restsAt = end
        guard link == nil else { return }
        shift = Date.now.timeIntervalSinceReferenceDate - CACurrentMediaTime()
        link = CADisplayLink(target: self, selector: #selector(next))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
    }

    @objc private func next(_ link: CADisplayLink) {
        frame = Date(timeIntervalSinceReferenceDate: link.targetTimestamp + shift)
        guard frame >= restsAt else { return }
        link.invalidate()
        self.link = nil
    }
}

/// Moves a card as one picture. With `offset` every text and logo on it moves to whole pixels by itself, which trembles.
/// Only this and `WalletDetailsPlace` read the clock, so no card is built again while it moves.
private struct WalletPlace: ViewModifier {
    let motion: WalletMotion
    let clock: FrameClock
    let id: UUID

    func body(content: Content) -> some View {
        content.transformEffect(CGAffineTransform(translationX: 0, y: motion.place(of: id, at: motion.isMoving ? clock.frame : .distantPast)))
    }
}

private struct WalletDetailsPlace: ViewModifier {
    let motion: WalletMotion
    let clock: FrameClock

    func body(content: Content) -> some View {
        let openness = motion.openness(at: motion.isMoving ? clock.frame : .distantPast)
        content
            .opacity(max(0, openness * 1.6 - 0.6))
            .transformEffect(CGAffineTransform(translationX: 0, y: motion.top + AccountCard.height + 8 + (1 - openness) * 60))
    }
}

/// The accounts as cards in a wallet. Tap one to view it, hold one to move it.
struct AccountWallet<Details: View>: View {
    static var space: String { "wallet" }

    let cards: [AccountCard]
    /// The height that can be seen.
    let viewport: CGFloat
    @Binding var motion: WalletMotion
    let onArrange: ([UUID]) -> Void
    @ViewBuilder let details: (UUID) -> Details

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(CardSides.self) private var sides: CardSides?
    @State private var clock = FrameClock()
    @State private var isReady = false
    /// Where a card was taken.
    @State private var start: CGFloat = 0
    /// Where the stack starts in what can be seen.
    @State private var y: CGFloat = 0
    @GestureState private var pulling = false

    var body: some View {
        ZStack(alignment: .top) {
            if let front = motion.front {
                details(front)
                    .frame(height: max(0, motion.pile - motion.top - AccountCard.height - 8), alignment: .top)
                    .modifier(WalletDetailsPlace(motion: motion, clock: clock))
                    .allowsHitTesting(motion.isOpen)
                    .id(front)
            }
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                let lifted = motion.lifted == card.id
                card
                    .scaleEffect(lifted ? 1.03 : 1)
                    .shadow(color: .black.opacity(lifted ? 0.35 : 0), radius: 14, y: 6)
                    .animation(reduceMotion ? nil : .spring(duration: 0.25), value: lifted)
                    .modifier(WalletCardActions(id: card.id, index: index, count: cards.count, motion: motion, act: act))
                    .modifier(WalletPlace(motion: motion, clock: clock, id: card.id))
                    .zIndex(lifted ? 1000 : Double(motion.ids.firstIndex(of: card.id) ?? 0))
                    .onTapGesture { act(.tap(card.id)) }
                    .gesture(HoldToMove(space: Self.space, isEnabled: motion.front == nil && cards.count > 1) { hold($0, card.id) })
                    .highPriorityGesture(DragGesture(minimumDistance: 6, coordinateSpace: .named(Self.space))
                        .updating($pulling) { _, pulling, _ in pulling = true }
                        .onChanged { motion.pull(by: $0.translation.height, at: .now) }
                        .onEnded { motion.release(speed: $0.velocity.height, at: .now, animated: !reduceMotion) },
                             isEnabled: motion.front == card.id)
            }
        }
        .frame(height: CGFloat(max(0, cards.count - 1)) * WalletMotion.step + AccountCard.height, alignment: .top)
        .coordinateSpace(.named(Self.space))
        .opacity(isReady ? 1 : 0)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("accounts")).minY } action: { place(at: $0) }
        .onChange(of: viewport) { place(at: y) }
        .onChange(of: cards.map(\.id)) { _, ids in motion.show(ids, at: .now, animated: !reduceMotion) }
        .onChange(of: motion.isOpen ? motion.front : nil, initial: true) { _, open in
            sides?.open = open
            if sides?.turned != open { sides?.turned = nil }
        }
        .onChange(of: pulling) {
            // The system took the gesture away.
            if !pulling, motion.isPulled { motion.release(speed: 0, at: .now, animated: !reduceMotion) }
        }
        .onChange(of: motion.restsAt, initial: true) { if let end = motion.restsAt { clock.run(until: end) } }
        .task(id: motion.restsAt) {
            guard let end = motion.restsAt, (try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))) != nil else { return }
            if motion.restsAt == end { motion.settle() }
        }
        .sensoryFeedback(.impact, trigger: motion.lifted) { $1 != nil }
        .sensoryFeedback(.selection, trigger: motion.ids) { _, _ in motion.lifted != nil }
    }

    /// An opened card belongs at the top of what can be seen, wherever the stack was scrolled to.
    private func place(at y: CGFloat) {
        self.y = y
        // On its side a phone has no room for the card and its buttons, so part of the card goes up out of sight.
        motion.top = 8 - y - min(150, max(0, AccountCard.height + 140 - viewport))
        motion.pile = viewport - 46 - y
        guard !isReady else { return }
        isReady = true
        // Later than the page itself, which is still sliding in.
        if !motion.isOpen, !reduceMotion { motion.fanOut(at: .now, after: 0.08) }
    }

    private func act(_ action: WalletAction) {
        let now = Date.now
        switch action {
        case .tap(let id):
            if sides?.turnsBack(id) == true { return }
            if motion.isOpen { motion.close(at: now, animated: !reduceMotion) }
            else if motion.front == nil || motion.front == id || motion.openness(at: now) < 0.1 { motion.open(id, at: now, animated: !reduceMotion) }
        case .move(let id, let step):
            var ids = motion.ids
            guard let index = ids.firstIndex(of: id), ids.indices.contains(index + step) else { return }
            ids.swapAt(index, index + step)
            onArrange(ids)
        }
    }

    private func hold(_ event: HoldToMove.Event, _ id: UUID) {
        let now = Date.now
        switch event {
        case .began(let point):
            start = point.y
            motion.lift(id, at: now)
        case .moved(let point): motion.drag(by: point.y - start, at: now, animated: !reduceMotion)
        case .ended, .cancelled:
            guard motion.lifted == id else { return }
            motion.drop(at: now, animated: !reduceMotion)
            if motion.ids != cards.map(\.id) { onArrange(motion.ids) }
        }
    }
}

enum WalletAction {
    case tap(UUID)
    case move(UUID, Int)
}

/// What a screen reader can do with a card.
private struct WalletCardActions: ViewModifier {
    let id: UUID
    let index: Int
    let count: Int
    let motion: WalletMotion
    let act: (WalletAction) -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(motion.isOpen ? "Goes back to all cards" : "Opens the card")
            .accessibilityAction { act(.tap(id)) }
            .accessibilityActions {
                if !motion.isOpen {
                    if index > 0 { Button("Move up") { act(.move(id, -1)) } }
                    if index < count - 1 { Button("Move down") { act(.move(id, 1)) } }
                }
            }
            .accessibilityIdentifier("wallet-card-\(index)")
            .accessibilityHidden(motion.isOpen && motion.front != id)
    }
}

/// Hold, then drag. UIKit's recogniser gives way to scrolling until the hold is recognised, and stops it from then on.
struct HoldToMove: UIGestureRecognizerRepresentable {
    enum Event { case began(CGPoint), moved(CGPoint), ended(CGPoint), cancelled }

    let space: String
    let isEnabled: Bool
    let onEvent: (Event) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.3
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) { recognizer.isEnabled = isEnabled }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let point = context.converter.location(in: .named(space))
        switch recognizer.state {
        case .began: onEvent(.began(point))
        case .changed: onEvent(.moved(point))
        case .ended: onEvent(.ended(point))
        case .cancelled, .failed: onEvent(.cancelled)
        default: break
        }
    }
}
