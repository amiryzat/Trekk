import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

private let activityRevealDuration = 0.84

struct SpendingActivityCard: View {
    let activity: SpendingActivity
    let filter: TransactionFilter
    let open: (Date) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.tabRest) private var tabRest
    @State private var selected: Date?
    @State private var depth = false
    @State private var camera = ActivityCamera.home
    @State private var pageStart: Date?
    @State private var visible = false
    @State private var elapsed = 0.0
    @State private var began: Date?
    @State private var revealedFilter: TransactionFilter?

    private var canReveal: Bool { visible && tabRest == nil && scenePhase == .active && !reduceMotion }

    var body: some View {
        let index = pageStart.flatMap { activity.starts.firstIndex(of: $0) } ?? activity.starts.count - 1
        let page = activity.page(at: index)
        let day = page.days.first { $0.date == selected && $0.inspectable }
        let pending = revealedFilter != filter
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack { title.fixedSize(); Spacer(minLength: 8); selector }
                VStack(alignment: .leading, spacing: 6) { title; selector }
            }
            VStack(alignment: .leading, spacing: 3) {
                RollingText(Money.format(activity.total), font: Theme.font(.title3, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.65)
                Text(activity.title).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    .accessibilityHint("Adjust to inspect elapsed dates in the selected period. Surrounding and future dates are unavailable.")
                    .accessibilityAdjustableAction { direction in
                        let days = page.days.filter(\.inspectable)
                        let at = days.firstIndex { $0.date == selected }
                        switch direction {
                        case .increment: selected = days.dropFirst((at ?? -1) + 1).first?.date ?? selected
                        case .decrement: selected = days.prefix(at ?? days.count).last?.date ?? selected
                        @unknown default: break
                        }
                    }
            }
            if activity.starts.count > 1 {
                HStack {
                    step(-1, label: "Earlier months", enabled: index > 0, index: index)
                    Text(ReportPeriod.text(page.start, "MMM yyyy") + " – " + ReportPeriod.text(page.end.addingTimeInterval(-1), "MMM yyyy"))
                        .font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
                    step(1, label: "Later months", enabled: index + 1 < activity.starts.count, index: index)
                }
            }

            ActivityLayout(page: page) {
                GeometryReader { proxy in
                    let bands = page.bands(width: proxy.size.width)
                    VStack(spacing: 8) {
                        ForEach(bands.indices, id: \.self) { index in
                            let band = bands[index]
                            ActivityGraph(page: band, neighbor: bands.first { $0.start != band.start }, period: activity.period, selected: day?.date, progress: depth ? 1 : 0, depth: depth,
                                          camera: $camera, elapsed: reduceMotion ? activityRevealDuration : pending ? 0 : elapsed,
                                          began: pending ? nil : began,
                                          select: { if selected != $0 { selected = $0 } }, reset: { moveCamera(.home) })
                                .frame(height: ActivityLayout.height(width: proxy.size.width, columns: band.columns))
                                .animation(reduceMotion ? nil : .easeInOut(duration: 0.34), value: band.days)
                                .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: depth)
                        }
                    }
                }
            }
            .transaction(value: filter) { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
            .onScrollVisibilityChange(threshold: 0.45) { visible = $0 }

            HStack(spacing: 4) {
                Text("Less")
                ForEach(0...4, id: \.self) { band in
                    RoundedRectangle(cornerRadius: 2).fill(activityTint(Double(band) / 4)).frame(width: 9, height: 9)
                        .accessibilityHidden(true)
                }
                Text("More")
                Spacer(minLength: 4)
                if depth || page.columns >= 10 {
                    Button(depth || camera.zoom > 1 ? "Reset view" : "Zoom in") {
                        if depth || camera.zoom > 1 { moveCamera(.home) }
                        else {
                            let focus = page.focused ? day.map { (Double($0.column) + 0.5) * 2 / Double(page.columns) - 1 } ?? 0 : 1
                            moveCamera(ActivityCamera(zoom: 2.6, focus: focus))
                        }
                    }
                    .buttonStyle(.press).foregroundStyle(Theme.apricot).frame(minHeight: 32)
                }
            }
            .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            if let day { detail(day) }
        }
        .padding(18)
        .card(radius: 22)
        .onChange(of: page.start) { camera = .home }
        .onChange(of: activity.period) {
            camera = .home
            pageStart = nil
            if let selected, !activity.period.contains(selected) { self.selected = nil }
        }
        .onDisappear { visible = false }
        .onChange(of: filter, initial: true) {
            revealedFilter = filter
            elapsed = reduceMotion ? activityRevealDuration : 0
            began = canReveal ? .now : nil
        }
        .onChange(of: canReveal) { _, running in
            if running, elapsed < activityRevealDuration { began = .now }
            else { pauseReveal() }
        }
        .onChange(of: tabRest == nil) { _, active in
            if !active { began = nil; elapsed = 0 }
        }
        .onChange(of: reduceMotion) { if reduceMotion { elapsed = activityRevealDuration; began = nil } }
        .task(id: began) {
            guard let start = began else { return }
            do { try await Task.sleep(for: .seconds(max(0, activityRevealDuration - elapsed))) }
            catch { return }
            if began == start { elapsed = activityRevealDuration; began = nil }
        }
    }

    private var title: some View {
        Text("Spending Activity").font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
            .accessibilityAddTraits(.isHeader)
    }

    private var selector: some View {
        let selection = Binding(get: { depth }, set: { if depth != $0 { depth = $0; camera = .home } })
        return SegmentedSelector("Activity view", selection: selection, options: [false, true],
                                 symbol: { $0 ? "shippingbox" : "square.grid.2x2" }) { $0 ? "3D" : "2D" }
            .frame(width: 116)
    }

    private func step(_ direction: Int, label: String, enabled: Bool, index: Int) -> some View {
        Button {
            pageStart = activity.starts[index + direction]
            selected = nil
        } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right").frame(width: 44, height: 34)
        }
        .buttonStyle(.press).foregroundStyle(enabled ? Theme.apricot : Theme.muted.opacity(0.35))
        .disabled(!enabled).accessibilityLabel(label)
    }

    private func detail(_ day: SpendingActivity.Day) -> some View {
        let count = day.count
        let text = "\(count) \(count == 1 ? "transaction" : "transactions")"
        let date = ReportPeriod.text(day.date, "d MMMM yyyy")
        let note = day.tracked ? text : "No tracked history"
        return ViewThatFits(in: .horizontal) {
            HStack {
                dayFigures(date: date, note: note, sen: day.sen).fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 6)
                dayLink(day)
            }
            VStack(alignment: .leading, spacing: 2) {
                dayFigures(date: date, note: note, sen: day.sen)
                dayLink(day)
            }
        }
    }

    private func dayFigures(date: String, note: String, sen: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(date).font(Theme.font(.caption, weight: .semibold))
            Text(note).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            Text(Money.format(sen)).font(Theme.font(.subheadline, weight: .semibold)).monospacedDigit()
        }
    }

    private func dayLink(_ day: SpendingActivity.Day) -> some View {
        Button("Transactions") { if day.count > 0 { open(day.date) } }
            .font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.apricot).buttonStyle(.press)
            .opacity(day.count > 0 ? 1 : 0).disabled(day.count == 0)
            .accessibilityHidden(day.count == 0)
    }

    private func pauseReveal() {
        if let began { elapsed = min(activityRevealDuration, elapsed + Date.now.timeIntervalSince(began)) }
        began = nil
    }

    private func moveCamera(_ to: ActivityCamera) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) { camera = to }
    }
}

private func activityTint(_ level: Double) -> Color {
    Theme.raised.mix(with: Theme.controlAccent, by: max(0, min(1, level)) * 0.76)
}

private let activityWeekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

private struct ActivityLayout: Layout {
    let page: SpendingActivity.Page
    static func height(width: Double, columns: Int) -> Double {
        17 + max(0, width - 26) / Double(columns) * 7
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 310
        let bands = page.bands(width: width)
        return CGSize(width: width, height: bands.reduce(0) { $0 + Self.height(width: width, columns: $1.columns) } + Double(bands.count - 1) * 8)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

private struct ActivityCamera {
    var yaw: Double = 0.36
    var pitch: Double = 0.87
    var zoom: Double = 1
    var focus: Double = 0
    var focusY: Double = 0
    static let home = Self()

    func moved(_ drag: CGSize, magnification: Double, anchor: CGPoint?, depth: Bool, room: CGSize, size: CGSize) -> Self {
        var value = self
        if depth {
            let angle = yaw + Double(drag.width) / max(1, size.width) * 1.35
            value.yaw = atan2(sin(angle), cos(angle))
            value.pitch = min(1.20, max(0.32, pitch + Double(drag.height) / max(1, size.height) * 0.36))
        } else {
            if room.width > 0 { value.focus = min(1, max(-1, focus - drag.width / room.width)) }
            if room.height > 0 { value.focusY = min(1, max(-1, focusY - drag.height / room.height)) }
        }
        if zoom == 1, let anchor {
            value.focus = min(1, max(-1, anchor.x))
            if !depth { value.focusY = min(1, max(-1, anchor.y)) }
        }
        value.zoom = min(depth ? 2.8 : 3.2, max(1, zoom * magnification))
        return value
    }
}

/// A single mesh with interpolated camera and extrusion. The entrance clock only changes cell scale and alpha.
private struct ActivityGraph: View, @MainActor Animatable {
    let page: SpendingActivity.Page
    let neighbor: SpendingActivity.Page?
    let period: ReportPeriod
    let selected: Date?
    var progress: Double
    let depth: Bool
    @Binding var camera: ActivityCamera
    let elapsed: Double
    let began: Date?
    let select: (Date) -> Void
    let reset: () -> Void
    @GestureState private var pinch: MagnifyGesture.Value?
    private var pose: ActivityCamera
    private var levels: Figures<Date>
    private var included: Figures<Date>

    init(page: SpendingActivity.Page, neighbor: SpendingActivity.Page?, period: ReportPeriod, selected: Date?, progress: Double, depth: Bool, camera: Binding<ActivityCamera>,
         elapsed: Double, began: Date?, select: @escaping (Date) -> Void, reset: @escaping () -> Void) {
        self.page = page; self.neighbor = neighbor; self.period = period; self.selected = selected; self.progress = progress; self.depth = depth; _camera = camera
        self.elapsed = elapsed; self.began = began; self.select = select; self.reset = reset
        pose = camera.wrappedValue
        levels = Figures(values: Dictionary(uniqueKeysWithValues: (page.days + (neighbor?.days ?? [])).map { ($0.date, $0.level) }))
        let dayMask = page.days.map { ($0.date, $0.selected ? 1.0 : 0.0) }
        let months = page.labels.map { ($0.month.addingTimeInterval(1), $0.emphasized ? 1.0 : 0.0) }
        included = Figures(values: Dictionary(uniqueKeysWithValues: dayMask + months))
    }

    typealias Pose = AnimatablePair<Double, AnimatablePair<Double, AnimatablePair<Double, AnimatablePair<Double, AnimatablePair<Double, Double>>>>>
    var animatableData: AnimatablePair<Pose, AnimatablePair<Figures<Date>, Figures<Date>>> {
        get { .init(.init(progress, .init(pose.yaw, .init(pose.pitch, .init(pose.zoom, .init(pose.focus, pose.focusY))))), .init(levels, included)) }
        set {
            let motion = newValue.first
            progress = motion.first
            pose = ActivityCamera(yaw: motion.second.first, pitch: motion.second.second.first,
                                  zoom: motion.second.second.second.first, focus: motion.second.second.second.second.first,
                                  focusY: motion.second.second.second.second.second)
            levels = newValue.second.first
            included = newValue.second.second
        }
    }

    private var p: Double { min(1, max(0, progress)) }
    private var ready: Bool { depth ? p > 0.98 : p < 0.02 }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let room = ActivityProjection.panRoom(size: size, page: page, zoom: pose.zoom)
            let current = pose.moved(.zero, magnification: Double(pinch?.magnification ?? 1),
                                     anchor: pinch.map { CGPoint(x: $0.startAnchor.x * 2 - 1, y: $0.startAnchor.y * 2 - 1) },
                                     depth: depth, room: room, size: size)
            let scene = ActivityProjection(page: page, size: size, progress: p, camera: current, levels: levels)
            let pickDay = { (point: CGPoint) -> SpendingActivity.Day? in
                if let index = scene.pick(point, depth: depth) { return page.days[index] }
                guard let neighbor else { return nil }
                let offset = (size.height + 8) * (neighbor.start > page.start ? 1 : -1)
                let shifted = CGPoint(x: point.x, y: point.y - offset)
                guard scene.viewport.contains(shifted) else { return nil }
                let other = ActivityProjection(page: neighbor, size: size, progress: p, camera: current, levels: levels)
                return other.pick(shifted, depth: depth).map { neighbor.days[$0] }
            }
            TimelineView(.animation(paused: began == nil)) { frame in
                let wave = min(1, (elapsed + (began.map { max(0, frame.date.timeIntervalSince($0)) } ?? 0)) / activityRevealDuration)
                Canvas { context, _ in draw(scene, in: context, wave: wave) }
            }
            .contentShape(.rect)
            .gesture(ActivityTouch(period: period, waits: depth || camera.zoom > 1, active: ready && pinch == nil,
                                   hit: { pickDay($0)?.inspectable == true },
                                   select: { if let day = pickDay($0), day.inspectable { select(day.date) } },
                                   pan: { delta in
                                       camera = camera.moved(delta, magnification: 1, anchor: nil, depth: depth, room: room, size: size)
                                   }))
            .simultaneousGesture(SpatialTapGesture(count: 2).onEnded {
                if scene.pick($0.location, depth: depth) == nil { reset() }
            }, isEnabled: depth)
            .simultaneousGesture(MagnifyGesture()
                .updating($pinch) { value, state, _ in if ready { state = value } }
                .onEnded {
                    if ready {
                        camera = camera.moved(.zero, magnification: Double($0.magnification),
                                              anchor: CGPoint(x: $0.startAnchor.x * 2 - 1, y: $0.startAnchor.y * 2 - 1),
                                              depth: depth, room: room, size: size)
                    }
                }, isEnabled: depth || page.columns >= 10)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private func draw(_ scene: ActivityProjection, in context: GraphicsContext, wave: Double) {
        var cells = context
        cells.clip(to: Path(scene.plot))
        let labelsAlpha = max(0, 1 - p / 0.42)
        let neutral = Theme.card.mix(with: Theme.raised, by: 0.25)
        if wave < 1 {
            for floor in scene.floors where floor.bounds.intersects(scene.plot) {
                cells.fill(floor.path(flat: p < 0.001), with: .color(neutral))
            }
        }
        for face in scene.faces {
            let day = page.days[face.index]
            guard face.bounds.intersects(scene.plot) else { continue }
            let later = neighbor.map { $0.start > page.start ? $0.days.count / 7 : 0 } ?? 0
            let totalWeeks = (page.days.count + (neighbor?.days.count ?? 0)) / 7
            let start = 0.70 * Double(later + page.days.count / 7 - 1 - day.column) / Double(max(1, totalWeeks - 1))
                + Double(day.row % 4) * 0.012
            let t = min(1, max(0, (wave - start) / 0.25))
            guard t > 0 else { continue }
            let eased = 1 - (1 - t) * (1 - t) * (1 - t)
            let weight = day.selected ? min(1, max(0, included[day.date])) : 0
            let level = levels[day.date]
            let base = level < 0 ? Theme.raised.mix(with: Theme.muted, by: min(0.35, -level)) : activityTint(level)
            let includedTint = abs(level) < 0.001 && (day.future || !day.tracked)
                ? Theme.card.mix(with: Theme.raised, by: day.future ? 0.47 : 0.76) : base
            let tint = neutral.mix(with: includedTint, by: weight)
            let path = face.path(flat: p < 0.001, scale: 0.65 + 0.35 * eased)
            var cell = cells
            cell.opacity = eased
            cell.fill(path, with: .color(tint))
            if face.shade > 0 { cell.fill(path, with: .color(.black.opacity(face.shade))) }
            if selected == day.date {
                cell.stroke(path, with: .color(Theme.text), lineWidth: min(1.25, scene.scale * 0.17))
            }
        }
        guard labelsAlpha > 0 else { return }
        var labels = context
        labels.opacity = labelsAlpha
        var lastLabelX = -Double.infinity
        for month in page.labels {
            let position = scene.origin.x + Double(month.index) * scene.scale
            let x = min(position, scene.viewport.width - 18)
            guard x >= 25, position < scene.viewport.width, x - lastLabelX >= 23 else { continue }
            let contrast = page.focused ? min(1, max(0, included[month.month.addingTimeInterval(1)])) : 0
            labels.draw(Text(month.text).font(.system(size: 9, weight: .medium))
                .foregroundStyle(Theme.muted.mix(with: Theme.text, by: contrast * 0.75)),
                        at: CGPoint(x: x, y: 14), anchor: .bottomLeading)
            lastLabelX = x
        }
        for (row, name) in activityWeekdays.enumerated() {
            let y = scene.origin.y + (Double(row) + 0.5) * scene.rowStep
            guard y >= scene.plot.minY + 4, y <= scene.plot.maxY - 4 else { continue }
            labels.draw(Text(name).font(.system(size: min(9, scene.rowStep - 1))).foregroundStyle(Theme.muted),
                        at: CGPoint(x: 1, y: y), anchor: .leading)
        }
    }
}

/// Perspective projection and back-to-front face order shared by drawing and hit testing.
private struct ActivityProjection {
    struct Face {
        let index: Int
        let points: [CGPoint]
        let shade: Double
        var top: Bool { shade == 0 }
        var center: CGPoint { points.reduce(.zero) { CGPoint(x: $0.x + $1.x / 4, y: $0.y + $1.y / 4) } }
        let bounds: CGRect

        init(index: Int, points: [CGPoint], shade: Double) {
            self.index = index; self.points = points; self.shade = shade
            let left = points.map(\.x).min()!, top = points.map(\.y).min()!
            bounds = CGRect(x: left, y: top, width: points.map(\.x).max()! - left, height: points.map(\.y).max()! - top)
        }

        func path(flat: Bool = false, scale: Double = 1) -> Path {
            if flat {
                let b = bounds, inset = (1 - scale) / 2
                return Path(roundedRect: b.insetBy(dx: b.width * inset, dy: b.height * inset), cornerRadius: min(4, b.height * 0.16))
            }
            let center = points.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x / 4, y: $0.y + $1.y / 4) }
            return Path { path in
                path.addLines(points.map { CGPoint(x: center.x + ($0.x - center.x) * scale, y: center.y + ($0.y - center.y) * scale) })
                path.closeSubpath()
            }
        }
    }

    let faces: [Face]
    let floors: [Face]
    let scale: Double
    let origin: CGPoint
    let viewport: CGRect
    let plot: CGRect

    let rowStep: Double
    private let days: [SpendingActivity.Day]

    static func panRoom(size: CGSize, page: SpendingActivity.Page, zoom: Double) -> CGSize {
        CGSize(width: max(0, (size.width - 26) * (zoom - 1) / 2),
               height: max(0, (size.height - 17) * (zoom - 1) / 2))
    }

    func pick(_ point: CGPoint, depth: Bool) -> Int? {
        guard plot.contains(point), scale > 0, rowStep > 0 else { return nil }
        if depth { return faces.reversed().first { $0.bounds.contains(point) && $0.path().contains(point) }?.index }
        let x = Int(floor((point.x - origin.x) / scale)), y = Int(floor((point.y - origin.y) / rowStep))
        guard x >= 0, y >= 0, y < 7, x < days.count / 7 else { return nil }
        let index = x * 7 + y
        return days[index].placeholder ? nil : index
    }

    init(page: SpendingActivity.Page, size: CGSize, progress p: Double, camera: ActivityCamera, levels: Figures<Date>) {
        days = page.days
        viewport = CGRect(origin: .zero, size: size)
        let margin = 26 * (1 - p)
        let header = 17 * (1 - p)
        plot = CGRect(x: margin, y: header, width: max(0, size.width - margin), height: max(0, size.height - header))
        let halfWidth = Double(page.columns) / 2, halfHeight = 3.5
        let cy = cos(camera.yaw * p), sy = sin(camera.yaw * p), cp = cos(camera.pitch * p), sp = sin(camera.pitch * p)
        let rise = min(1, max(0, (p - 0.10) / 0.90))
        let height = min(4.6, 1.1 + Double(page.columns) * 0.12) * rise * rise * (3 - 2 * rise)
        let distance = max(36.0, Double(page.columns) * 2)
        func raw(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
            let v = x * sy + y * cy
            let factor = 1 / (1 - (v * sp + z * cp) * p / distance)
            return CGPoint(x: (x * cy - y * sy) * factor, y: (v * cp - z * sp) * factor)
        }
        let bounds = [-halfWidth, halfWidth].flatMap { x in [-halfHeight, halfHeight].flatMap { y in [raw(x, y, 0), raw(x, y, height)] } }
        let left = bounds.map(\.x).min()!, right = bounds.map(\.x).max()!
        let top = bounds.map(\.y).min()!, bottom = bounds.map(\.y).max()!
        let width = max(0, plot.width - 8 * p), room = max(0, plot.height - 8 * p)
        let fit = min(width / (right - left), room / (bottom - top))
        scale = fit * camera.zoom
        rowStep = scale
        let scale = self.scale
        let pan = max(0, (scale * (right - left) - width) / 2) * camera.focus
        let centerX = plot.midX - pan
        let centerY = plot.midY - max(0, (scale * (bottom - top) - room) / 2) * camera.focusY
        origin = CGPoint(x: centerX - halfWidth * scale, y: centerY - halfHeight * scale)
        func project(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
            let q = raw(x, y, z)
            return CGPoint(x: centerX + (q.x - (left + right) / 2) * scale, y: centerY + (q.y - (top + bottom) / 2) * scale)
        }
        let eyeX = distance * sy * sp / max(0.001, p), eyeY = distance * cy * sp / max(0.001, p)
        func distanceToCell(_ index: Int) -> Double {
            let day = page.days[index]
            let dx = Double(day.column) + 0.5 - halfWidth - eyeX, dy = Double(day.row) + 0.5 - halfHeight - eyeY
            return dx * dx + dy * dy
        }
        let order = p < 0.001 ? Array(page.days.indices) : page.days.indices.sorted { distanceToCell($0) > distanceToCell($1) }
        var faces: [Face] = [], floors: [Face] = []
        for i in order {
            let day = page.days[i]
            guard !day.placeholder else { continue }
            let x = Double(day.column) + 0.5 - halfWidth, y = Double(day.row) + 0.5 - halfHeight
            let dx = 0.44, dy = 0.44
            let corners = [(x - dx, y - dy), (x + dx, y - dy), (x + dx, y + dy), (x - dx, y + dy)]
            let z = day.selected ? height * max(0, levels[day.date]) : 0
            let floor = corners.map { project($0.0, $0.1, 0) }
            let roof = z > 0 ? corners.map { project($0.0, $0.1, z) } : floor
            floors.append(Face(index: i, points: floor, shade: 0))
            if z > 0 {
                for a in 0..<4 {
                    let b = (a + 1) % 4
                    let u = floor[a], v = floor[b], w = roof[b]
                    if (v.x - u.x) * (w.y - u.y) - (v.y - u.y) * (w.x - u.x) > 0 {
                        faces.append(Face(index: i, points: [u, v, w, roof[a]], shade: a.isMultiple(of: 2) ? 0.13 : 0.23))
                    }
                }
            }
            faces.append(Face(index: i, points: roof, shade: 0))
        }
        self.faces = faces
        self.floors = floors
    }
}

/// Overview takes a horizontal scrub. A vertical swipe can still begin scrolling Statistics.
private struct ActivityTouch: UIGestureRecognizerRepresentable {
    let period: ReportPeriod
    let waits, active: Bool
    let hit: (CGPoint) -> Bool
    let select: (CGPoint) -> Void
    let pan: (CGSize) -> Void

    func makeUIGestureRecognizer(context: Context) -> Touch { Touch() }

    func updateUIGestureRecognizer(_ gesture: Touch, context: Context) {
        if gesture.period != period { gesture.stop(); gesture.period = period }
        gesture.waits = waits
        gesture.active = active
        gesture.hit = hit
        gesture.preview = select
        gesture.location = { [converter = context.converter] in converter.localLocation }
    }

    func handleUIGestureRecognizerAction(_ gesture: Touch, context: Context) {
        switch gesture.mode {
        case .tap, .scrub: select(context.converter.localLocation)
        case .pan: pan(gesture.delta)
        case .idle: break
        }
    }

    final class Touch: UIGestureRecognizer {
        enum Mode { case idle, tap, scrub, pan }
        var mode = Mode.idle
        var period: ReportPeriod?
        var waits = false
        var active = true
        var hit: (CGPoint) -> Bool = { _ in false }
        var preview: (CGPoint) -> Void = { _ in }
        var location: () -> CGPoint = { .zero }
        var delta = CGSize.zero
        private var start = CGPoint.zero
        private var previous = CGPoint.zero
        private var valid = false
        private var tracking = false
        private var hold: Task<Void, Never>?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard active, !tracking, touches.count == 1, let touch = touches.first else { cancel(); return }
            tracking = true
            start = touch.location(in: view)
            previous = start
            let point = location()
            valid = hit(point)
            guard waits || valid else { state = .failed; return }
            if valid {
                if !waits { preview(point) }

                hold = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                    guard let self, self.state == .possible else { return }
                    self.mode = .scrub
                    self.state = .began
                }
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let touch = touches.first else { return }
            let point = touch.location(in: view)
            if mode == .idle {
                let x = point.x - start.x, y = point.y - start.y
                guard hypot(x, y) > 7 else { return }
                hold?.cancel()
                if !waits, abs(y) > abs(x) { state = .failed; return }
                mode = waits ? .pan : .scrub
                delta = .zero
                state = .began
            } else {
                delta = CGSize(width: point.x - previous.x, height: point.y - previous.y)
                state = .changed
            }
            previous = point
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            hold?.cancel()
            if mode == .idle {
                guard valid else { state = .failed; return }
                mode = .tap
            }
            delta = .zero
            state = .ended
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { cancel() }

        override func reset() {
            hold?.cancel()
            hold = nil
            mode = .idle
            valid = false
            tracking = false
            delta = .zero
            super.reset()
        }

        func stop() { if tracking { cancel() } }

        private func cancel() {
            hold?.cancel()
            mode = .idle
            state = state == .possible ? .failed : .cancelled
        }
    }
}
