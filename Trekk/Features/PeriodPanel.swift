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
private struct Slide: Equatable {
    private(set) var rest: CGFloat
    private var held: CGFloat?
    private var settle: DeckSettle?

    init(_ rest: CGFloat) { self.rest = rest }
    static func == (a: Slide, b: Slide) -> Bool { a.rest == b.rest && a.held == b.held && a.settle?.start == b.settle?.start }

    var isMoving: Bool { settle != nil }
    func at(_ date: Date) -> CGFloat { held ?? settle?.position(at: date) ?? rest }
    mutating func hold(_ value: CGFloat) { held = value; settle = nil }
    mutating func go(to end: CGFloat, speed: CGFloat = 0, still: Bool) {
        let from = at(.now)
        settle = still || from == end ? nil : DeckSettle(from: from, to: end, speed: speed, start: .now)
        held = nil
        rest = end
    }
    mutating func stop() { settle = nil }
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
    /// 0 is closed, 1 is open.
    @State private var open: Slide
    /// 0 is in its place, 1 is out of sight below.
    @State private var away: Slide
    @State private var page: Slide
    /// What each page shows. Swiping to it shows that again.
    @State private var kept: [PeriodPage: TransactionFilter]
    @State private var drag: (isUp: Bool, from: CGFloat)?
    @GestureState private var isHeld = false
    /// The filters are built once the page has arrived, so the first pull doesn't have to.
    @State private var isBuilt: Bool
    @State private var closer = PanelCloser()
    @Namespace private var selection

    init(filter: Binding<TransactionFilter>, latest: Date, options: FilterOptions, isDown: Bool, leaves look: PanelLook? = nil, onOpen: @escaping (Bool) -> Void = { _ in }) {
        _filter = filter
        self.latest = latest
        self.options = options
        self.isDown = isDown
        self.onOpen = onOpen
        isCopy = look != nil
        _open = State(initialValue: Slide(look?.isOpen == true ? 1 : 0))
        _isBuilt = State(initialValue: look?.isOpen == true)
        _away = State(initialValue: Slide(isDown && look == nil ? 1 : 0))
        let now = filter.wrappedValue, page = now.page()
        _page = State(initialValue: Slide(CGFloat(page.rawValue)))
        var kept: [PeriodPage: TransactionFilter] = [.rolling: .dates(.last30Days), .calendar: .dates(.thisMonth),
                                                     .custom: TransactionFilter(from: Ledger.startOfMonth(containing: .now), to: Ledger.calendar.startOfDay(for: .now))]
        kept[page] = TransactionFilter().withDates(of: now)
        _kept = State(initialValue: kept)
    }

    private var current: PeriodPage { PeriodPage(rawValue: Int(page.rest)) ?? .calendar }
    private var isOpen: Bool { open.rest == 1 }
    private var isNarrowed: Bool { filter.removing(.dates).isOn }

    var body: some View {
        GeometryReader { geometry in
            let room = max(120, min(geometry.size.height * 0.62, geometry.size.height - Self.height - 8))
            TimelineView(.animation(paused: !open.isMoving && !page.isMoving && !away.isMoving)) { time in
                let up = open.at(time.date), gone = away.at(time.date)
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.5 * min(max(up, 0), 1) * min(max(1 - gone, 0), 1))
                        .ignoresSafeArea()
                        .allowsHitTesting(isOpen)
                        .onTapGesture { move(toOpen: false) }
                        .accessibilityHidden(true)
                    VStack(spacing: 0) {
                        header(page: page.at(time.date), room: room)
                        Group {
                            if isBuilt { options.equatable().environment(\.panelCloser, closer) } else { Color.clear }
                        }
                        .frame(height: room)
                        .opacity(min(1, up * 4))
                        .allowsHitTesting(isOpen)
                        .accessibilityHidden(!isOpen)
                    }
                    .background { surface.padding(.bottom, -400) }  // reaches under the tab bar, also when it is pulled too far
                    .offset(y: room * (1 - up) + gone * (Self.height + room * up + geometry.safeAreaInsets.bottom + 16))
                }
            }
        }
        // The keyboard of the page's search may cover it. Its own may not.
        .ignoresSafeArea(.keyboard, edges: isOpen ? [] : .bottom)
        .task {
            closer.close = { move(toOpen: false) }
            guard !isCopy, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            isBuilt = true
        }
        .task(id: page) {
            guard page.isMoving, (try? await Task.sleep(for: .milliseconds(320))) != nil else { return }
            show(current)  // the list isn't built while the page still moves
            guard (try? await Task.sleep(for: .milliseconds(480))) != nil else { return }
            page.stop()
        }
        .task(id: open) {
            guard open.isMoving, (try? await Task.sleep(for: .seconds(DeckSettle.duration))) != nil else { return }
            open.stop()
        }
        .task(id: away) {
            guard away.isMoving, (try? await Task.sleep(for: .seconds(DeckSettle.duration))) != nil else { return }
            away.stop()
        }
        .onChange(of: isDown) {
            // Its tab is gone already: what slides down is the copy in the other tab.
            if isDown, !isCopy { away = Slide(1); open = Slide(0) } else { away.go(to: isDown ? 1 : 0, still: reduceMotion) }
        }
        .onChange(of: isOpen) { onOpen(isOpen) }
        .task(id: isOpen) {
            guard !isOpen, (try? await Task.sleep(for: .seconds(DeckSettle.duration))) != nil else { return }
            closer.closed()  // out of sight, so nothing is built while the panel moves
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
            self.page.go(to: CGFloat(page.rawValue), still: reduceMotion)
        }
        .accessibilityAction(.escape) { move(toOpen: false) }
    }

    private var surface: some View {
        UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
            .fill(Theme.card)
            .overlay { UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26).strokeBorder(Theme.hairline, lineWidth: 1) }
            .shadow(color: .black.opacity(0.18), radius: 12, y: -2)
    }

    private func move(toOpen: Bool, speed: CGFloat = 0) {
        if !toOpen { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
        isBuilt = true
        open.go(to: toOpen ? 1 : 0, speed: speed, still: reduceMotion)
    }

    private func turn(to page: PeriodPage, speed: CGFloat = 0) {
        self.page.go(to: CGFloat(page.rawValue), speed: speed, still: reduceMotion)
        if reduceMotion { show(page) }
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

    private func header(page at: CGFloat, room: CGFloat) -> some View {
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
                .offset(x: -step * at)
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
                let isUp = drag?.isUp ?? (step == nil || abs(by.height) > abs(by.width))
                let from = drag?.from ?? (isUp ? open.at(.now) : page.at(.now))
                if drag == nil { drag = (isUp, from); isBuilt = true }
                if isUp { open.hold(eased(from - by.height / room, in: 0...1)) }
                else if let step { page.hold(eased(from - by.width / step, in: 0...2)) }
            }
            .onEnded { value in
                guard let drag else { return }
                self.drag = nil
                if drag.isUp {
                    let speed = -value.velocity.height / room
                    let heading = drag.from - value.predictedEndTranslation.height / room
                    move(toOpen: heading > 0.5, speed: speed)
                } else if let step {
                    let from = drag.from.rounded()
                    let turned = DeckSettle.step(from: 0, to: drag.from - value.translation.width / step - from,
                                                 projected: drag.from - value.predictedEndTranslation.width / step - from)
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
        return HStack(spacing: 0) {
            ForEach(DatePeriod.rolling, id: \.self) { period in
                Button { choose(.dates(period)) } label: {
                    Text(period.short)
                        .font(Theme.font(.caption, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(chosen == period ? Theme.onAction : Theme.text)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background { if chosen == period { Capsule().fill(Theme.actionFill).matchedGeometryEffect(id: "rolling", in: selection) } }
                        .contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityLabel(period.title)
                .accessibilityAddTraits(chosen == period ? .isSelected : [])
            }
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
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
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
            Image(systemName: symbol).foregroundStyle(Theme.text).frame(width: 52, height: 44).contentShape(.rect)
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

/// What is on, each with its own way off.
struct ActiveFilters: View {
    @Binding var filter: TransactionFilter
    let parts: [(part: TransactionFilter.Part, label: String)]
    let motion: Animation

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(parts, id: \.part) { part, label in
                        Button { withAnimation(motion) { filter = filter.removing(part) } } label: {
                            HStack(spacing: 6) {
                                Text(label).lineLimit(1)
                                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.muted)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(Theme.card, in: .capsule)
                        }
                        .accessibilityLabel("Remove filter \(label)")
                    }
                }
                .padding(.leading, 20)
                .padding(.trailing, 8)
            }
            .scrollIndicators(.hidden)

            Button { withAnimation(motion) { filter = TransactionFilter().withDates(of: filter) } } label: {
                Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(Theme.muted).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Clear filters")
            .padding(.trailing, 20)
        }
        .buttonStyle(.press)
        .font(Theme.font(.subheadline, weight: .medium))
        .foregroundStyle(Theme.amber)
    }
}
