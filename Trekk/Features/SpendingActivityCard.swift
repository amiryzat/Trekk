import SwiftUI

private let activityRevealDuration = 0.84

struct SpendingActivityCard: View {
    let activity: SpendingActivity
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

    var body: some View {
        let index = pageStart.flatMap { activity.starts.firstIndex(of: $0) } ?? activity.starts.count - 1
        let page = activity.page(at: index)
        let day = page.days.first { $0.date == selected && $0.selected }
        let identity = "\(page.start.timeIntervalSinceReferenceDate):\(page.end.timeIntervalSinceReferenceDate):\(page.monthly)"
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack { title.fixedSize(); Spacer(minLength: 8); selector }
                VStack(alignment: .leading, spacing: 6) { title; selector }
            }
            VStack(alignment: .leading, spacing: 3) {
                RollingText(Money.format(activity.total), font: Theme.font(.title3, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.65)
                Text(activity.title).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    .accessibilityHint("Adjust to explore dates.")
                    .accessibilityAdjustableAction { direction in
                        let days = page.days.filter(\.selected)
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
            } else if page.monthly, activity.period.kind != .month {
                Text(ReportPeriod.text(page.start, "MMMM yyyy")).font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.muted)
            }

            ActivityLayout(page: page) {
                ActivityGraph(page: page, selected: day?.date, progress: depth ? 1 : 0, depth: depth,
                              camera: $camera, elapsed: reduceMotion ? activityRevealDuration : elapsed, began: began,
                              select: { selected = $0 }, reset: { moveCamera(.home) })
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.34), value: page.days)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: depth)
            }
            .id(identity)
            .transition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.26), value: identity)
            .onScrollVisibilityChange(threshold: page.rows > 7 ? 0.35 : 0.58) { visible = $0 }

            HStack(spacing: 4) {
                Text("Less")
                ForEach(0...4, id: \.self) { band in
                    RoundedRectangle(cornerRadius: 2).fill(activityTint(Double(band) / 4)).frame(width: 9, height: 9)
                        .accessibilityHidden(true)
                }
                Text("More")
                Spacer(minLength: 4)
                if depth || !page.monthly {
                    Button(depth || camera.zoom > 1 ? "Reset view" : "Zoom in") {
                        if depth || camera.zoom > 1 { moveCamera(.home) }
                        else {
                            let focus = day.map { (Double($0.column) + 0.5) * 2 / Double(page.columns) - 1 } ?? 1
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
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.26), value: identity)
        .onChange(of: identity) { camera = .home }
        .onChange(of: activity.period) {
            if let selected, !activity.period.contains(selected) { self.selected = nil }
        }
        .onDisappear { visible = false }
        .onChange(of: visible && tabRest == nil && scenePhase == .active && !reduceMotion, initial: true) { _, running in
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
        let count = "\(day.count) \(day.count == 1 ? "transaction" : "transactions")"
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ReportPeriod.text(day.date, "d MMM yyyy") + " · " + (day.future ? "Future date · " + count : !day.tracked ? "No tracked history" : count))
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                RollingText(Money.format(day.sen), font: Theme.font(.subheadline, weight: .semibold))
            }
            Spacer(minLength: 6)
            if day.count > 0 {
                Button("Transactions") { open(day.date) }.font(Theme.font(.caption, weight: .semibold))
                    .foregroundStyle(Theme.apricot).buttonStyle(.press)
            }
        }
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
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 310
        return CGSize(width: width, height: page.monthly ? 22 + width / 7 * 0.625 * Double(page.rows) : 124)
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
    static let home = Self()

    func moved(_ drag: CGSize, magnification: Double, anchor: Double?, depth: Bool, room: Double, size: CGSize) -> Self {
        var value = self
        if depth {
            let angle = yaw + Double(drag.width) / max(1, size.width) * 1.35
            value.yaw = atan2(sin(angle), cos(angle))
            value.pitch = min(1.20, max(0.32, pitch + Double(drag.height) / max(1, size.height) * 0.36))
        } else if room > 0 {
            value.focus = min(1, max(-1, focus - drag.width / room))
        }
        if zoom == 1, let anchor { value.focus = min(1, max(-1, anchor)) }
        value.zoom = min(depth ? 2.8 : 3.2, max(1, zoom * magnification))
        return value
    }
}

/// A single mesh with interpolated camera and extrusion. The entrance clock only changes cell scale and alpha.
private struct ActivityGraph: View, @MainActor Animatable {
    let page: SpendingActivity.Page
    let selected: Date?
    var progress: Double
    let depth: Bool
    @Binding var camera: ActivityCamera
    let elapsed: Double
    let began: Date?
    let select: (Date) -> Void
    let reset: () -> Void
    @Environment(\.colorScheme) private var scheme
    @GestureState private var drag = CGSize.zero
    @GestureState private var pinch: MagnifyGesture.Value?
    private var pose: ActivityCamera
    private var levels: Figures<Date>
    private var included: Figures<Date>

    init(page: SpendingActivity.Page, selected: Date?, progress: Double, depth: Bool, camera: Binding<ActivityCamera>,
         elapsed: Double, began: Date?, select: @escaping (Date) -> Void, reset: @escaping () -> Void) {
        self.page = page; self.selected = selected; self.progress = progress; self.depth = depth; _camera = camera
        self.elapsed = elapsed; self.began = began; self.select = select; self.reset = reset
        pose = camera.wrappedValue
        levels = Figures(values: Dictionary(uniqueKeysWithValues: page.days.map { ($0.date, $0.level) }))
        included = Figures(values: Dictionary(uniqueKeysWithValues: page.days.map { ($0.date, $0.selected ? 1 : 0) }))
    }

    typealias Pose = AnimatablePair<Double, AnimatablePair<Double, AnimatablePair<Double, AnimatablePair<Double, Double>>>>
    var animatableData: AnimatablePair<Pose, AnimatablePair<Figures<Date>, Figures<Date>>> {
        get { .init(.init(progress, .init(pose.yaw, .init(pose.pitch, .init(pose.zoom, pose.focus)))), .init(levels, included)) }
        set {
            let motion = newValue.first
            progress = motion.first
            pose = ActivityCamera(yaw: motion.second.first, pitch: motion.second.second.first,
                                  zoom: motion.second.second.second.first, focus: motion.second.second.second.second)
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
            let current = pose.moved(pinch == nil ? drag : .zero, magnification: Double(pinch?.magnification ?? 1),
                                     anchor: pinch.map { Double($0.startAnchor.x * 2 - 1) }, depth: depth, room: room, size: size)
            let scene = ActivityProjection(page: page, size: size, progress: p, camera: current, levels: levels)
            TimelineView(.animation(paused: began == nil)) { frame in
                let wave = min(1, (elapsed + (began.map { max(0, frame.date.timeIntervalSince($0)) } ?? 0)) / activityRevealDuration)
                Canvas { context, _ in draw(scene, in: context, wave: wave) }
            }
            .contentShape(.rect)
            .gesture(SpatialTapGesture().onEnded { _ = pick($0.location, scene: scene) })
            .highPriorityGesture(SpatialTapGesture(count: 2).onEnded { if !pick($0.location, scene: scene) { reset() } }, isEnabled: depth)
            .highPriorityGesture(DragGesture(minimumDistance: 8)
                .updating($drag) { value, state, _ in if ready { state = value.translation } }
                .onEnded { if ready, pinch == nil { camera = camera.moved($0.translation, magnification: 1, anchor: nil, depth: depth, room: room, size: size) } },
                isEnabled: depth || !page.monthly && camera.zoom > 1)
            .simultaneousGesture(MagnifyGesture()
                .updating($pinch) { value, state, _ in if ready { state = value } }
                .onEnded {
                    if ready { camera = camera.moved(.zero, magnification: Double($0.magnification), anchor: Double($0.startAnchor.x * 2 - 1), depth: depth, room: room, size: size) }
                }, isEnabled: depth || !page.monthly)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private func draw(_ scene: ActivityProjection, in context: GraphicsContext, wave: Double) {
        var cells = context
        cells.clip(to: Path(scene.plot))
        let labelsAlpha = max(0, 1 - p / 0.42)
        for face in scene.faces {
            let day = page.days[face.index]
            guard face.bounds.intersects(scene.plot) else { continue }
            let start = 0.70 * Double(page.columns - 1 - day.column) / Double(max(1, page.columns - 1))
                + Double(day.row % 4) * 0.012
            let t = min(1, max(0, (wave - start) / 0.25))
            guard t > 0 else { continue }
            let eased = 1 - (1 - t) * (1 - t) * (1 - t)
            let weight = min(1, max(0, included[day.date]))
            let level = levels[day.date]
            let base = level < 0 ? Theme.raised.mix(with: Theme.muted, by: min(0.35, -level))
                : activityTint(level * (0.38 + 0.62 * weight))
            let tint = day.future && day.count == 0 ? Theme.card
                : base.mix(with: Theme.card, by: !day.tracked && day.count == 0 ? 0.72 : (1 - weight) * 0.32)
            let path = face.path(flat: p < 0.001, scale: 0.65 + 0.35 * eased)
            var cell = cells
            cell.opacity = eased
            cell.fill(path, with: .color(tint))
            if face.shade > 0 { cell.fill(path, with: .color(.black.opacity(face.shade))) }
            if selected == day.date {
                cell.stroke(path, with: .color(Theme.apricot), lineWidth: min(1.4, scene.scale * 0.20))
            } else if day.future, face.top {
                cell.stroke(path, with: .color(Theme.hairline), style: StrokeStyle(lineWidth: 0.65, dash: [2, 2]))
            }
            if page.monthly, face.top, labelsAlpha > 0 {
                let ink = weight < 0.5 || day.future ? Theme.muted
                    : scheme == .dark && level > 0.73 ? Theme.onAction : Theme.text
                cell.draw(Text("\(day.number)").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ink.opacity(labelsAlpha)), at: face.center)
            }
        }
        guard labelsAlpha > 0 else { return }
        var labels = context
        labels.opacity = labelsAlpha
        if page.monthly {
            for (i, name) in activityWeekdays.enumerated() {
                labels.draw(Text(name).font(.system(size: 10)).foregroundStyle(Theme.muted),
                            at: CGPoint(x: scene.origin.x + (Double(i) + 0.5) * scene.scale, y: 9))
            }
            for month in page.labels {
                labels.draw(Text(month.text).font(Theme.font(.caption2, weight: .semibold)).foregroundStyle(Theme.muted),
                            at: CGPoint(x: scene.origin.x + 3, y: scene.origin.y + (Double(month.index) + 0.5) * scene.rowStep), anchor: .leading)
            }
        } else {
            for month in page.labels {
                let x = scene.origin.x + Double(month.index) * scene.scale
                guard x >= 20, x < scene.viewport.width - 5 else { continue }
                labels.draw(Text(month.text).font(.system(size: 8, weight: .medium)).foregroundStyle(Theme.muted),
                            at: CGPoint(x: min(scene.viewport.width - 18, x), y: scene.origin.y - 4), anchor: .bottomLeading)
            }
            for (row, name) in activityWeekdays.enumerated() {
                labels.draw(Text(name).font(.system(size: 7)).foregroundStyle(Theme.muted),
                            at: CGPoint(x: 1, y: scene.origin.y + (Double(row) + 0.5) * scene.rowStep), anchor: .leading)
            }
        }
    }

    @discardableResult private func pick(_ point: CGPoint, scene: ActivityProjection) -> Bool {
        guard ready else { return true }
        guard scene.plot.contains(point), scene.scale > 0, scene.rowStep > 0 else { return false }
        let day: SpendingActivity.Day?
        if depth {
            day = scene.faces.reversed().first { $0.bounds.contains(point) && $0.path().contains(point) }.map { page.days[$0.index] }
        } else {
            let x = Int(floor((point.x - scene.origin.x) / scene.scale))
            let y = Int(floor((point.y - scene.origin.y) / scene.rowStep))
            day = page.days.first { $0.column == x && $0.row == y }
        }
        guard let day else { return false }
        if day.selected { select(day.date) }
        return true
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
    let scale: Double
    let origin: CGPoint
    let viewport: CGRect
    let plot: CGRect

    let rowStep: Double

    private static func unit(_ size: CGSize, _ page: SpendingActivity.Page) -> Double {
        max(0, (size.width - (page.monthly ? 0 : 22)) / Double(page.columns))
    }

    private static func ratio(_ size: CGSize, _ page: SpendingActivity.Page, _ zoom: Double) -> Double {
        page.monthly ? 0.625 : max(1, 10.5 / max(1, unit(size, page) * zoom))
    }

    static func panRoom(size: CGSize, page: SpendingActivity.Page, zoom: Double) -> Double {
        guard !page.monthly else { return 0 }
        let ratio = ratio(size, page, zoom)
        let scale = min(unit(size, page) * zoom, (size.height - 20) / (Double(page.rows) * ratio))
        return max(0, (scale * Double(page.columns) - size.width + 22) / 2)
    }

    init(page: SpendingActivity.Page, size: CGSize, progress p: Double, camera: ActivityCamera, levels: Figures<Date>) {
        viewport = CGRect(origin: .zero, size: size)
        let margin = (page.monthly ? 0 : 22) * (1 - p)
        let header = 20 * (1 - p)
        plot = CGRect(x: margin, y: header, width: max(0, size.width - margin), height: max(0, size.height - header))
        let ratio = Self.ratio(size, page, camera.zoom)
        let halfWidth = Double(page.columns) / 2, halfHeight = Double(page.rows) * ratio / 2
        let cy = cos(camera.yaw * p), sy = sin(camera.yaw * p), cp = cos(camera.pitch * p), sp = sin(camera.pitch * p)
        let rise = min(1, max(0, (p - 0.10) / 0.90))
        let height = (page.monthly ? 1.55 : 4.6) * rise * rise * (3 - 2 * rise)
        let distance = page.monthly ? 36.0 : 100.0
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
        let zoomed = fit * camera.zoom
        scale = zoomed - max(0, zoomed - room / (2 * halfHeight)) * max(0, 1 - 4 * p)
        rowStep = ratio * scale
        let scale = self.scale
        let pan = max(0, (scale * (right - left) - width) / 2) * camera.focus
        let centerX = plot.midX - pan, centerY = plot.midY
        origin = CGPoint(x: centerX - halfWidth * scale, y: centerY - halfHeight * scale)
        func project(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
            let q = raw(x, y, z)
            return CGPoint(x: centerX + (q.x - (left + right) / 2) * scale, y: centerY + (q.y - (top + bottom) / 2) * scale)
        }
        let eyeX = distance * sy * sp / max(0.001, p), eyeY = distance * cy * sp / max(0.001, p)
        func distanceToCell(_ index: Int) -> Double {
            let day = page.days[index]
            let dx = Double(day.column) + 0.5 - halfWidth - eyeX, dy = (Double(day.row) + 0.5) * ratio - halfHeight - eyeY
            return dx * dx + dy * dy
        }
        let order = p < 0.001 ? Array(page.days.indices) : page.days.indices.sorted { distanceToCell($0) > distanceToCell($1) }
        var faces: [Face] = []
        for i in order {
            let day = page.days[i]
            let x = Double(day.column) + 0.5 - halfWidth, y = (Double(day.row) + 0.5) * ratio - halfHeight
            let dx = page.monthly ? 0.462 : 0.43, dy = (page.monthly ? 0.45 : 0.43) * ratio
            let corners = [(x - dx, y - dy), (x + dx, y - dy), (x + dx, y + dy), (x - dx, y + dy)]
            let z = height * max(0, levels[day.date])
            let roof = corners.map { project($0.0, $0.1, z) }
            if z > 0 {
                let floor = corners.map { project($0.0, $0.1, 0) }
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
    }
}
