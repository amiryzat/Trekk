import QuartzCore
import SwiftUI

extension View {
    /// The filters at the bottom of a page: which days, with a swipe, and everything else when it is pulled up.
    /// `count`: how many transactions are found now. `latest`: the day of the last one.
    func periodPanel(repository: Repository, filter: Binding<TransactionFilter>, accounts: [Account], categories: [Category],
                     count: Int, latest: Date, showsSort: Bool = false) -> some View {
        modifier(WithPeriodPanel(filter: filter, latest: latest,
                                 options: FilterOptions(repository: repository, accounts: accounts, categories: categories, count: count,
                                                        showsSort: showsSort, filter: filter)))
    }
}

private struct WithPeriodPanel: ViewModifier {
    @Binding var filter: TransactionFilter
    let latest: Date
    let options: FilterOptions
    @State private var isOpen = false
    /// No other page lies over this one.
    @State private var isShown = false
    @Environment(\.panelIsDown) private var isDown

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(isOpen)  // VoiceOver stays in the open panel
            .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: PeriodPanel.height) }
            .overlay { PeriodPanel(filter: $filter, latest: latest, options: options, isDown: isDown, onOpen: { isOpen = $0 }) }
            .preference(key: PanelRoom.self, value: PeriodPanel.height)
            .preference(key: PanelLook.Key.self, value: isShown ? PanelLook(filter: filter, latest: latest, options: options, isOpen: isOpen) : nil)
            .onAppear { isShown = true }
            .onDisappear { isShown = false }
    }
}

/// How much room the panel takes, for the bar that says what was logged.
struct PanelRoom: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// What the panel of a tab shows. When the user goes to another tab, that one draws it once more while it slides away.
struct PanelLook: Equatable {
    let filter: TransactionFilter
    let latest: Date
    let options: FilterOptions
    let isOpen: Bool

    struct Key: PreferenceKey {
        static var defaultValue: PanelLook? { nil }
        static func reduce(value: inout PanelLook?, nextValue: () -> PanelLook?) { value = nextValue() ?? value }
    }
}

/// A picture of the panel the user just left, over the tab they went to. It goes down with `isDown`.
struct LeavingPanel: View {
    let look: PanelLook
    let isDown: Bool

    var body: some View {
        PeriodPanel(filter: .constant(look.filter), latest: look.latest, options: look.options, isDown: isDown, leaves: look)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension EnvironmentValues {
    /// The tab isn't shown, so its panel waits below and comes up with it.
    @Entry var panelIsDown = false
}

/// Moved by a finger or by a spring, and caught where it is on screen.
struct Slide {
    private(set) var rest: CGFloat
    private var held: CGFloat?
    private var settle: DeckSettle?

    init(_ rest: CGFloat) { self.rest = rest }
    func at(_ date: Date) -> CGFloat { held ?? settle?.position(at: date) ?? rest }
    mutating func hold(_ value: CGFloat) { held = value; settle = nil }
    mutating func go(to end: CGFloat, speed: CGFloat = 0, still: Bool, spring: Spring = DeckSettle.spring) {
        let from = at(.now)
        settle = still || from == end ? nil : DeckSettle(from: from, to: end, speed: speed, start: .now, spring: spring)
        held = nil
        rest = end
    }
    mutating func stop() { settle = nil }
}

/// Where the panel is. Only the modifiers below read `frame`, so nothing in the panel is built again while it moves.
/// Drawn once for every frame of the screen, like Home's trend line: a `TimelineView`'s date jumps by half a frame when
/// something else changes too, and it can't ask for 120 Hz.
@Observable @MainActor private final class PanelMotion: NSObject {
    /// Comes to rest without going too far: on a panel this tall the way back was seen as trembling.
    private static let stiffness: CGFloat = 380
    private static let spring = Spring(mass: 1, stiffness: stiffness, damping: 2 * stiffness.squareRoot())

    /// 0 is closed, 1 is open.
    @ObservationIgnored private var open: Slide
    /// 0 is in its place, 1 is out of sight below.
    @ObservationIgnored private var away: Slide
    @ObservationIgnored private var page: Slide
    private(set) var isOpen: Bool
    private(set) var current: PeriodPage
    /// When the frame that is being drawn will be on the screen.
    private var frame = Date.now
    @ObservationIgnored private var restsAt = Date.distantPast
    @ObservationIgnored private var link: CADisplayLink?
    /// From the clock of the screen to that of `Date`.
    @ObservationIgnored private var clock: TimeInterval = 0

    init(isOpen: Bool, isAway: Bool, page: PeriodPage) {
        open = Slide(isOpen ? 1 : 0)
        away = Slide(isAway ? 1 : 0)
        self.page = Slide(CGFloat(page.rawValue))
        self.isOpen = isOpen
        current = page
    }

    var up: CGFloat { open.at(frame) }
    var gone: CGFloat { away.at(frame) }
    var pageAt: CGFloat { page.at(frame) }
    /// Where a finger catches it.
    var caught: (up: CGFloat, page: CGFloat) { (open.at(.now), page.at(.now)) }

    func hold(up: CGFloat) { open.hold(up); frame = .now }
    func hold(page at: CGFloat) { page.hold(at); frame = .now }

    func move(toOpen: Bool, speed: CGFloat = 0, still: Bool) {
        let end: CGFloat = toOpen ? 1 : 0, way = end - open.at(.now)
        // Faster than this it would go too far.
        let most = abs(way) * Self.stiffness.squareRoot()
        open.go(to: end, speed: min(max(speed, -most), most), still: still, spring: Self.spring)
        if isOpen != toOpen { isOpen = toOpen }
        draw()
    }

    func turn(to next: PeriodPage, speed: CGFloat = 0, still: Bool) {
        page.go(to: CGFloat(next.rawValue), speed: speed, still: still)
        if current != next { current = next }
        draw()
    }

    func leave(_ isAway: Bool, still: Bool) {
        away.go(to: isAway ? 1 : 0, still: still)
        draw()
    }

    /// Closed and out of sight at once.
    func hide() {
        away = Slide(1)
        open = Slide(0)
        if isOpen { isOpen = false }
        frame = .now
    }

    private func draw() {
        frame = .now
        restsAt = frame + DeckSettle.duration
        guard link == nil else { return }
        clock = frame.timeIntervalSinceReferenceDate - CACurrentMediaTime()
        link = CADisplayLink(target: self, selector: #selector(next))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
    }

    @objc private func next(_ link: CADisplayLink) {
        frame = Date(timeIntervalSinceReferenceDate: link.targetTimestamp + clock)
        guard frame >= restsAt else { return }
        open.stop()
        away.stop()
        page.stop()
        link.invalidate()
        self.link = nil
    }
}

/// Moves the panel as one picture. With `offset` every text and icon in it moves to whole pixels by itself, which trembles.
private struct PanelPlace: ViewModifier {
    let motion: PanelMotion
    let room: CGFloat
    let bottom: CGFloat

    func body(content: Content) -> some View {
        let up = motion.up
        content.transformEffect(CGAffineTransform(translationX: 0, y: room * (1 - up) + motion.gone * (PeriodPanel.height + room * up + bottom + 16)))
    }
}

private struct PagePlace: ViewModifier {
    let motion: PanelMotion
    let step: CGFloat
    func body(content: Content) -> some View { content.transformEffect(CGAffineTransform(translationX: -step * motion.pageAt, y: 0)) }
}

/// The filters come in with the first quarter of the way.
private struct PanelFade: ViewModifier {
    let motion: PanelMotion
    func body(content: Content) -> some View { content.opacity(min(1, motion.up * 4)) }
}

private struct PanelDim: View {
    let motion: PanelMotion
    var body: some View { Color.black.opacity(0.5 * min(max(motion.up, 0), 1) * min(max(1 - motion.gone, 0), 1)) }
}

struct PeriodPanel: View {
    /// Closed, without what lies under the home indicator or the tab bar.
    static let height: CGFloat = 92

    @Binding var filter: TransactionFilter
    let latest: Date
    let options: FilterOptions
    let isDown: Bool
    let isCopy: Bool
    let onOpen: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion: PanelMotion
    /// What each page shows. Swiping to it shows that again.
    @State private var kept: [PeriodPage: TransactionFilter]
    /// `start`: how far the finger was when the gesture began, or the panel would jump by that.
    @State private var drag: (isUp: Bool, from: CGFloat, start: CGSize)?
    /// Applies the dates of the page once it has arrived.
    @State private var showing: Task<Void, Never>?
    @GestureState private var isHeld = false
    /// The filters are built once the page has arrived, so the first pull doesn't have to.
    @State private var isBuilt: Bool
    @State private var closer = PanelCloser()

    init(filter: Binding<TransactionFilter>, latest: Date, options: FilterOptions, isDown: Bool, leaves look: PanelLook? = nil, onOpen: @escaping (Bool) -> Void = { _ in }) {
        _filter = filter
        self.latest = latest
        self.options = options
        self.isDown = isDown
        self.onOpen = onOpen
        isCopy = look != nil
        _isBuilt = State(initialValue: look?.isOpen == true)
        let now = filter.wrappedValue, page = now.page()
        _motion = State(initialValue: PanelMotion(isOpen: look?.isOpen == true, isAway: isDown && look == nil, page: page))
        var kept: [PeriodPage: TransactionFilter] = [.rolling: .dates(.last30Days), .calendar: .dates(.thisMonth),
                                                     .custom: TransactionFilter(from: Ledger.startOfMonth(containing: .now), to: Ledger.calendar.startOfDay(for: .now))]
        kept[page] = TransactionFilter().withDates(of: now)
        _kept = State(initialValue: kept)
    }

    private var current: PeriodPage { motion.current }
    private var isOpen: Bool { motion.isOpen }
    private var isNarrowed: Bool { filter.removing(.dates).isOn }

    var body: some View {
        GeometryReader { geometry in
            // In whole points, so that it is sharp where it rests.
            let room = max(120, min(geometry.size.height * 0.62, geometry.size.height - Self.height - 8)).rounded()
            ZStack(alignment: .bottom) {
                PanelDim(motion: motion)
                    .ignoresSafeArea()
                    .allowsHitTesting(isOpen)
                    .onTapGesture { move(toOpen: false) }
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    header(room: room)
                    Group {
                        if isBuilt { options.equatable().environment(\.panelCloser, closer) } else { Color.clear }
                    }
                    .frame(height: room)
                    .modifier(PanelFade(motion: motion))
                    .allowsHitTesting(isOpen)
                    .accessibilityHidden(!isOpen)
                }
                .background { surface.padding(.bottom, -400) }  // reaches under the tab bar, also when it is pulled too far
                .modifier(PanelPlace(motion: motion, room: room, bottom: geometry.safeAreaInsets.bottom))
            }
        }
        // The keyboard of the page's search may cover it. Its own may not.
        .ignoresSafeArea(.keyboard, edges: isOpen ? [] : .bottom)
        .task {
            closer.close = { move(toOpen: false) }
            guard !isCopy, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            isBuilt = true
        }
        .onChange(of: isDown) {
            // Its tab is gone already: what slides down is the copy in the other tab.
            if isDown, !isCopy { motion.hide() } else { motion.leave(isDown, still: reduceMotion) }
        }
        .task(id: isOpen) {
            // Both build something, so they wait until the panel has stopped.
            guard (try? await Task.sleep(for: .seconds(DeckSettle.duration))) != nil else { return }
            onOpen(isOpen)
            if !isOpen { closer.closed() }
        }
        .onChange(of: isHeld) {
            // The system took the finger away: back to where it was.
            guard !isHeld, let drag else { return }
            self.drag = nil
            if drag.isUp { move(toOpen: isOpen) } else { turn(to: current) }
        }
        .onChange(of: filter) { _, new in
            // Changed by something else, such as a saved filter.
            guard kept[current].map(new.hasDates) != true else { return }
            let page = new.page()
            kept[page] = TransactionFilter().withDates(of: new)
            motion.turn(to: page, still: reduceMotion)
        }
        .accessibilityAction(.escape) { move(toOpen: false) }
    }

    private var surface: some View {
        UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
            .fill(Theme.card.shadow(.drop(color: .black.opacity(0.18), radius: 12, y: -2)))
            .overlay { UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26).strokeBorder(Theme.hairline, lineWidth: 1) }
    }

    private func move(toOpen: Bool, speed: CGFloat = 0) {
        if !toOpen { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
        if !isBuilt { isBuilt = true }
        motion.move(toOpen: toOpen, speed: speed, still: reduceMotion)
    }

    private func turn(to page: PeriodPage, speed: CGFloat = 0) {
        motion.turn(to: page, speed: speed, still: reduceMotion)
        showing?.cancel()
        if reduceMotion { return show(page) }
        showing = Task {
            guard (try? await Task.sleep(for: .milliseconds(320))) != nil else { return }
            show(page)  // the list isn't built while the page still moves
        }
    }

    private func show(_ page: PeriodPage) {
        guard let dates = kept[page], !filter.hasDates(of: dates) else { return }
        filter = filter.withDates(of: dates)
    }

    private func choose(_ dates: TransactionFilter) {
        kept[current] = TransactionFilter().withDates(of: dates)
        withAnimation(reduceMotion ? nil : .snappy) { filter = filter.withDates(of: dates) }
    }

    // MARK: Closed

    private func header(room: CGFloat) -> some View {
        VStack(spacing: 0) {
            Capsule().fill(Theme.inactive).frame(width: 36, height: 5)
                .frame(maxWidth: .infinity).frame(height: 21)
                .contentShape(.rect)
                .onTapGesture { move(toOpen: !isOpen) }
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Filters")
                .accessibilityValue(isNarrowed ? "On" : "")
                .accessibilityHint(isOpen ? "Closes" : "Opens")
                .accessibilityAction { move(toOpen: !isOpen) }
            GeometryReader { geometry in
                let step = geometry.size.width + 10
                HStack(spacing: 10) {
                    rolling.frame(width: geometry.size.width).accessibilityHidden(current != .rolling)
                    calendar.frame(width: geometry.size.width).accessibilityHidden(current != .calendar)
                    custom.frame(width: geometry.size.width).accessibilityHidden(current != .custom)
                }
                .modifier(PagePlace(motion: motion, step: step))
                .contentShape(.rect)
                .highPriorityGesture(pull(step: step, room: room))
            }
            .clipShape(.capsule)
            .frame(height: 44)
            .padding(.horizontal, 16)
            HStack(spacing: PagerMath.gap) {
                ForEach(PeriodPage.allCases, id: \.self) { page in
                    Capsule().fill(page == current ? Theme.text : Theme.inactive)
                        .frame(width: PagerMath.dot + (page == current ? PagerMath.stretch : 0), height: PagerMath.dot)
                }
            }
            .animation(reduceMotion ? nil : .spring(DeckSettle.spring), value: current)
            .frame(maxWidth: .infinity).frame(height: 27)
            .contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Kind of period")
            .accessibilityValue(["Last days", "Calendar", "Own dates"][current.rawValue])
            .accessibilityAdjustableAction { direction in
                if let next = PeriodPage(rawValue: current.rawValue + (direction == .increment ? 1 : -1)) { turn(to: next) }
            }
        }
        .frame(height: Self.height)
        .font(Theme.font(.footnote, weight: .semibold))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .contentShape(.rect)
        .gesture(pull(step: nil, room: room))
        .sensoryFeedback(.selection, trigger: current)
    }

    /// Sideways for the kind of period, up and down for the filters. The first movement decides which.
    /// `step`: how far the pages are apart. Nil where they can't be swiped.
    private func pull(step: CGFloat?, room: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($isHeld) { _, held, _ in held = true }
            .onChanged { value in
                let by = value.translation
                guard let drag else {
                    let isUp = step == nil || abs(by.height) > abs(by.width)
                    drag = (isUp, isUp ? motion.caught.up : motion.caught.page, by)
                    if !isBuilt { isBuilt = true }
                    if !isUp { showing?.cancel() }
                    return
                }
                if drag.isUp { motion.hold(up: eased(drag.from - (by.height - drag.start.height) / room, in: 0...1)) }
                else if let step { motion.hold(page: eased(drag.from - (by.width - drag.start.width) / step, in: 0...2)) }
            }
            .onEnded { value in
                guard let drag else { return }
                self.drag = nil
                if drag.isUp {
                    let speed = -value.velocity.height / room
                    let heading = drag.from - (value.predictedEndTranslation.height - drag.start.height) / room
                    move(toOpen: heading > 0.5, speed: speed)
                } else if let step {
                    let from = drag.from.rounded()
                    let turned = DeckSettle.step(from: 0, to: drag.from - (value.translation.width - drag.start.width) / step - from,
                                                 projected: drag.from - (value.predictedEndTranslation.width - drag.start.width) / step - from)
                    turn(to: PeriodPage(rawValue: min(2, max(0, Int(from) + turned))) ?? .calendar, speed: -value.velocity.width / step)
                }
            }
    }

    /// Past the end it only gives a little.
    private func eased(_ value: CGFloat, in range: ClosedRange<CGFloat>) -> CGFloat {
        let inside = min(max(value, range.lowerBound), range.upperBound)
        return inside + DeckSettle.give(for: value - inside) * 0.5
    }

    private var rolling: some View {
        let chosen = kept[.rolling]?.period
        let word = { (period: DatePeriod) in
            Text(period.short)
                .font(Theme.font(.caption, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        return HStack(spacing: 0) {
            ForEach(DatePeriod.rolling, id: \.self) { period in
                Button { choose(.dates(period)) } label: {
                    word(period).foregroundStyle(Theme.text).contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityLabel(period.title)
                .accessibilityAddTraits(chosen == period ? .isSelected : [])
            }
        }
        .overlay {
            SlidingChoice(index: DatePeriod.rolling.firstIndex { $0 == chosen }, count: DatePeriod.rolling.count) {
                HStack(spacing: 0) { ForEach(DatePeriod.rolling, id: \.self) { word($0) } }
            }
            .animation(reduceMotion ? nil : .snappy, value: chosen)
        }
        .padding(4)
        .background(Theme.raised, in: .capsule)
    }

    private var calendar: some View {
        let dates = kept[.calendar] ?? .dates(.thisMonth)
        return HStack(spacing: 0) {
            arrow("chevron.left", "Earlier", dates.moved(by: -1, latest: latest))
            Menu {
                ForEach(TransactionFilter.current, id: \.self) { period in Button(period.title) { choose(.dates(period)) } }
                Button("All time") { choose(TransactionFilter()) }
            } label: {
                HStack(spacing: 6) {
                    Text(dates.spanTitle()).lineLimit(1).minimumScaleFactor(0.7).contentTransition(.identity)
                    TrekkGlyph("chevron.down", size: 10).font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(Theme.apricot)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
            }
            .menuOrder(.fixed)
            .accessibilityLabel("Period, \(dates.spanTitle())")
            arrow("chevron.right", "Later", dates.moved(by: 1, latest: latest))
        }
        .background(Theme.raised, in: .capsule)
    }

    private func arrow(_ symbol: String, _ label: String, _ dates: TransactionFilter?) -> some View {
        Button { if let dates { choose(dates) } } label: {
            TrekkGlyph(symbol, size: 22).foregroundStyle(Theme.text).frame(width: 52, height: 44).contentShape(.rect)
        }
        .buttonStyle(.press)
        .disabled(dates == nil)
        .accessibilityLabel(label)
    }

    private var custom: some View {
        let days = (kept[.custom] ?? filter).days() ?? Date.now...Date.now
        return HStack(spacing: 6) {
            day("From", days.lowerBound, in: .distantPast...days.upperBound) { set($0, days.upperBound) }
            Text("–").foregroundStyle(Theme.muted).accessibilityHidden(true)
            day("To", days.upperBound, in: days.lowerBound...(.distantFuture)) { set(days.lowerBound, $0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.raised, in: .capsule)
        .environment(\.calendar, Ledger.calendar)
        .environment(\.timeZone, Ledger.timeZone)
    }

    private func day(_ title: String, _ date: Date, in range: ClosedRange<Date>, set: @escaping (Date) -> Void) -> some View {
        DatePicker(title, selection: Binding { date } set: { set($0) }, in: range, displayedComponents: .date)
            .datePickerStyle(.compact)
            .labelsHidden()
            // The compact picker draws its own font. Keep its calendar, hit area and VoiceOver control.
            .overlay {
                Text(PayLaterFormat.dayYear(date))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(Theme.apricot)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.card, in: .capsule)
                    .background(Theme.raised)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }

    private func set(_ from: Date, _ to: Date) {
        choose(TransactionFilter(from: Ledger.calendar.startOfDay(for: from), to: Ledger.calendar.startOfDay(for: to)))
    }
}

/// Lets the filters close the panel. One object, so the filters aren't built again while the panel moves.
@MainActor final class PanelCloser {
    var close: () -> Void = {}
    /// The panel has gone down.
    var closed: () -> Void = {}
}

extension EnvironmentValues {
    @Entry var panelCloser: PanelCloser?
}

private extension DatePeriod {
    var short: String {
        switch self {
        case .last7Days: "7 days"
        case .last30Days: "30 days"
        case .last12Weeks: "12 weeks"
        case .last6Months: "6 months"
        case .last12Months: "1 year"
        default: title
        }
    }
}

/// A bounded chip row whose edges fade only while more content is available.
struct FadingChipScroll<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var edges = Edges()

    private struct Edges: Equatable {
        var leading = false
        var trailing = false
    }

    var body: some View {
        ScrollView(.horizontal) { content }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: Edges.self) { geometry in
                let offset = geometry.contentOffset.x + geometry.contentInsets.leading
                let maximum = geometry.contentSize.width + geometry.contentInsets.leading + geometry.contentInsets.trailing - geometry.containerSize.width
                return Edges(leading: offset > 1, trailing: offset < maximum - 1)
            } action: { _, value in edges = value }
            .mask {
                GeometryReader { geometry in
                    let fade = min(14 / max(geometry.size.width, 1), 0.5)
                    LinearGradient(stops: [
                        .init(color: edges.leading ? .clear : .black, location: 0),
                        .init(color: .black, location: fade),
                        .init(color: .black, location: 1 - fade),
                        .init(color: edges.trailing ? .clear : .black, location: 1)
                    ], startPoint: .leading, endPoint: .trailing)
                }
            }
    }
}

/// What is on, each with its own way off.
struct ActiveFilters: View {
    @Binding var filter: TransactionFilter
    let parts: [(part: TransactionFilter.Part, label: String)]
    let motion: Animation

    var body: some View {
        HStack(spacing: 0) {
            FadingChipScroll {
                HStack(spacing: 8) {
                    ForEach(parts, id: \.part) { part, label in
                        Button { withAnimation(motion) { filter = filter.removing(part) } } label: {
                            HStack(spacing: 6) {
                                Text(label).lineLimit(1)
                                TrekkGlyph("xmark", size: 10).font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.muted)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(Theme.card, in: .capsule)
                        }
                        .accessibilityLabel("Remove filter \(label)")
                    }
                }
                .padding(.trailing, 8)
            }

            Button { withAnimation(motion) { filter = TransactionFilter().withDates(of: filter) } } label: {
                TrekkGlyph("xmark.circle.fill").font(.title3).foregroundStyle(Theme.muted).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Clear filters")
        }
        .padding(.horizontal, 20)
        .buttonStyle(.press)
        .font(Theme.font(.subheadline, weight: .medium))
        .foregroundStyle(Theme.amber)
    }
}
