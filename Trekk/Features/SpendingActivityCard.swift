import SwiftUI

private let activityRevealDuration = 0.84

struct SpendingActivityCard: View {
    let activity: SpendingActivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.tabRest) private var tabRest
    @State private var selected: Date?
    @State private var depth = false
    @State private var camera = ActivityCamera.home
    @State private var visible = false
    @State private var elapsed = 0.0
    @State private var began: Date?

    var body: some View {
        let day = activity.days.first { $0.date == selected && $0.inRange }
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack { title.fixedSize(); Spacer(minLength: 8); selector }
                VStack(alignment: .leading, spacing: 6) { title; selector }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(Money.format(activity.total)).font(Theme.font(.title3, weight: .semibold)).foregroundStyle(Theme.text)
                Text("\(ReportPeriod.text(activity.start, "d MMM yyyy")) – \(ReportPeriod.text(activity.today, "d MMM yyyy"))")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            ActivityGraph(activity: activity, selected: selected, progress: depth ? 1 : 0, depth: depth,
                          camera: $camera, elapsed: reduceMotion ? activityRevealDuration : elapsed, began: began,
                          select: { selected = $0 }, reset: reset)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: depth)
                .background(Theme.canvas, in: .rect(cornerRadius: 10))
                .onScrollVisibilityChange(threshold: 0.6) { visible = $0 }
                .onDisappear { visible = false }
            HStack(spacing: 4) {
                Text("Less")
                ForEach(0...4, id: \.self) { band in
                    RoundedRectangle(cornerRadius: 2).fill(activityTint(band)).frame(width: 9, height: 9)
                        .accessibilityHidden(true)
                }
                Text("More")
                Spacer(minLength: 4)
                Button(depth || camera.zoom > 1 ? "Reset view" : "Zoom in") {
                    if depth || camera.zoom > 1 { reset() }
                    else {
                        let week = day.flatMap { date in activity.days.firstIndex { $0.date == date.date } }.map { $0 / 7 }
                        moveCamera(ActivityCamera(yaw: camera.yaw, pitch: camera.pitch, zoom: 2.6,
                                                  focus: week.map { (Double($0) + 0.5) * 2 / Double(activity.weeks) - 1 } ?? 1))
                    }
                }
                .buttonStyle(.press).foregroundStyle(Theme.apricot).frame(minHeight: 36)
                .accessibilityHint(depth ? "Drag the chart to orbit. Pinch to zoom. Column heights use a square-root scale." : "Pinch to zoom or tap a date for details.")
            }
            .font(Theme.font(.caption))
            .foregroundStyle(Theme.muted)
            detail(day)
        }
        .padding(14)
        .card(radius: 20)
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

    private func pauseReveal() {
        if let began { elapsed = min(activityRevealDuration, elapsed + Date.now.timeIntervalSince(began)) }
        began = nil
    }

    private var title: some View {
        Text("Spending Activity").font(Theme.font(.headline)).foregroundStyle(Theme.text)
            .accessibilityAddTraits(.isHeader)
    }

    private var selector: some View {
        let selection = Binding(get: { depth }, set: { depth = $0; camera = .home })
        return SegmentedSelector("Activity view", selection: selection, options: [false, true],
                                 symbol: { $0 ? "shippingbox" : "square.grid.2x2" }) { $0 ? "3D" : "2D" }
            .frame(width: 126)
    }

    private func moveCamera(_ to: ActivityCamera) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) { camera = to }
    }

    private func reset() { moveCamera(.home) }

    private func detail(_ day: SpendingActivity.Day?) -> some View {
        let detail: String
        let caption: String
        if let day {
            detail = "\(ReportPeriod.text(day.date, "d MMM yyyy")) · \(Money.format(day.sen))"
            caption = !day.tracked ? "No tracked history" : "\(day.count) \(day.count == 1 ? "transaction" : "transactions")"
        } else if let highest = activity.highest {
            detail = "\(ReportPeriod.text(highest.date, "d MMM")) · \(Money.format(highest.sen))"
            caption = "Highest spending day"
        } else {
            detail = "No positive spending days"
            caption = "Spending Activity"
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text(caption).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            Text(detail).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Adjust to explore dates.")
        .accessibilityAdjustableAction { direction in
            let days = activity.days.filter(\.inRange)
            let index = days.firstIndex { $0.date == selected }
            switch direction {
            case .increment: if let next = days.dropFirst((index ?? -1) + 1).first { selected = next.date }
            case .decrement: if let previous = days.prefix(index ?? days.count).last { selected = previous.date }
            @unknown default: break
            }
        }
    }
}

private func activityTint(_ band: Int) -> Color {
    Theme.raised.mix(with: Theme.controlAccent, by: [0.0, 0.28, 0.45, 0.63, 0.82][band])
}

private struct ActivityCamera {
    var yaw: Double = 0.36
    var pitch: Double = 0.87
    var zoom: Double = 1
    var focus: Double = 0
    static let home = Self()

    func moved(_ drag: CGSize, magnification: Double, anchor: Double?, depth: Bool, room: Double) -> Self {
        var value = self
        if depth {
            let angle = yaw + Double(drag.width) * 0.012
            value.yaw = atan2(sin(angle), cos(angle))
            value.pitch = min(1.20, max(0.32, pitch + Double(drag.height) * 0.008))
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
    let activity: SpendingActivity
    let selected: Date?
    var progress: Double
    let depth: Bool
    @Binding var camera: ActivityCamera
    let elapsed: Double
    let began: Date?
    let select: (Date) -> Void
    let reset: () -> Void
    @GestureState private var drag = CGSize.zero
    @GestureState private var pinch: MagnifyGesture.Value?
    private var pose: ActivityCamera

    init(activity: SpendingActivity, selected: Date?, progress: Double, depth: Bool, camera: Binding<ActivityCamera>,
         elapsed: Double, began: Date?, select: @escaping (Date) -> Void, reset: @escaping () -> Void) {
        self.activity = activity; self.selected = selected; self.progress = progress; self.depth = depth; _camera = camera
        self.elapsed = elapsed; self.began = began; self.select = select; self.reset = reset
        pose = camera.wrappedValue
    }

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, AnimatablePair<Double, AnimatablePair<Double, Double>>>> {
        get { .init(progress, .init(pose.yaw, .init(pose.pitch, .init(pose.zoom, pose.focus)))) }
        set {
            progress = newValue.first
            pose = ActivityCamera(yaw: newValue.second.first, pitch: newValue.second.second.first,
                                  zoom: newValue.second.second.second.first, focus: newValue.second.second.second.second)
        }
    }

    private var p: Double { min(1, max(0, progress)) }
    private var ready: Bool { depth ? p > 0.98 : p < 0.02 }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let room = ActivityProjection.panRoom(size: size, weeks: activity.weeks, zoom: pose.zoom)
            let current = pose.moved(pinch == nil ? drag : .zero, magnification: Double(pinch?.magnification ?? 1),
                                     anchor: pinch.map { Double($0.startAnchor.x * 2 - 1) }, depth: depth, room: room)
            let scene = ActivityProjection(activity: activity, size: size, progress: p, camera: current)
            TimelineView(.animation(paused: began == nil)) { frame in
                let wave = min(1, (elapsed + (began.map { max(0, frame.date.timeIntervalSince($0)) } ?? 0)) / activityRevealDuration)
                Canvas { context, _ in draw(scene, in: context, wave: wave) }
            }
            .contentShape(.rect)
            .gesture(SpatialTapGesture().onEnded { _ = pick($0.location, scene: scene) })
            .highPriorityGesture(SpatialTapGesture(count: 2).onEnded { if !pick($0.location, scene: scene) { reset() } }, isEnabled: depth)
            .highPriorityGesture(DragGesture(minimumDistance: 8)
                .updating($drag) { value, state, _ in if ready { state = value.translation } }
                .onEnded { if ready, pinch == nil { camera = camera.moved($0.translation, magnification: 1, anchor: nil, depth: depth, room: room) } },
                isEnabled: depth || camera.zoom > 1)
            .simultaneousGesture(MagnifyGesture()
                .updating($pinch) { value, state, _ in if ready { state = value } }
                .onEnded {
                    if ready { camera = camera.moved(.zero, magnification: Double($0.magnification), anchor: Double($0.startAnchor.x * 2 - 1), depth: depth, room: room) }
                })
        }
        .frame(height: 112)
        .clipped()
        .accessibilityHidden(true)
    }

    private func draw(_ scene: ActivityProjection, in context: GraphicsContext, wave: Double) {
        let colors = (0...4).map(activityTint)
        var cells = context
        cells.clip(to: Path(scene.plot))
        for face in scene.faces {
            let day = activity.days[face.index]
            guard day.inRange, face.bounds.intersects(scene.plot) else { continue }
            let start = 0.72 * Double(activity.weeks - 1 - face.index / 7) / Double(max(1, activity.weeks - 1))
                + Double(face.index % 3) * 0.018
            let t = min(1, max(0, (wave - start) / 0.24))
            guard t > 0 else { continue }
            let eased = 1 - (1 - t) * (1 - t) * (1 - t)
            let band = min(4, Int(ceil(day.level * 4)))
            let path = face.path(flat: p < 0.001, scale: 0.65 + 0.35 * eased)
            var cell = cells
            cell.opacity = eased * (day.tracked ? 1 : 0.26)
            cell.fill(path, with: .color(colors[band]))
            if face.shade > 0 { cell.fill(path, with: .color(.black.opacity(face.shade))) }
            if selected == day.date {
                cell.stroke(path, with: .color(Theme.apricot), lineWidth: min(1.25, scene.scale * 0.22))
            } else if day.sen < 0 && face.top {
                cell.fill(path, with: .color(Theme.muted.opacity(0.32)))
            }
        }

        if p < 0.32 {
            var labels = context
            labels.opacity = 1 - p / 0.32
            var previous = -100.0
            for month in activity.months {
                let x = scene.origin.x + Double(month.week) * scene.scale
                guard x >= 22, x + 20 < scene.viewport.width, x - previous >= 18 else { continue }
                labels.draw(Text(month.label).font(.system(size: 8, weight: .medium)).foregroundStyle(Theme.muted),
                            at: CGPoint(x: x, y: scene.origin.y - 4), anchor: .bottomLeading)
                previous = x
            }
            for (row, text) in [(0, "Mon"), (2, "Wed"), (4, "Fri")] {
                labels.draw(Text(text).font(.system(size: 7)).foregroundStyle(Theme.muted),
                            at: CGPoint(x: 3, y: scene.origin.y + (Double(row) + 0.5) * scene.scale), anchor: .leading)
            }
        }
    }

    @discardableResult private func pick(_ point: CGPoint, scene: ActivityProjection) -> Bool {
        guard ready else { return true }
        guard scene.plot.contains(point) else { return false }
        let index: Int?
        if depth { index = scene.faces.reversed().first { activity.days[$0.index].inRange && $0.path().contains(point) }?.index }
        else {
            guard scene.scale > 0 else { return false }
            let x = Int(floor((point.x - scene.origin.x) / scene.scale))
            let y = Int(floor((point.y - scene.origin.y) / scene.scale))
            index = (0..<activity.weeks).contains(x) && (0..<7).contains(y) ? x * 7 + y : nil
        }
        guard let index, activity.days[index].inRange else { return false }
        select(activity.days[index].date)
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
        let bounds: CGRect

        init(index: Int, points: [CGPoint], shade: Double) {
            self.index = index; self.points = points; self.shade = shade
            let left = points.map(\.x).min()!, top = points.map(\.y).min()!
            bounds = CGRect(x: left, y: top, width: points.map(\.x).max()! - left, height: points.map(\.y).max()! - top)
        }

        func path(flat: Bool = false, scale: Double = 1) -> Path {
            if flat {
                let b = bounds, inset = (1 - scale) / 2
                return Path(roundedRect: b.insetBy(dx: b.width * inset, dy: b.height * inset), cornerRadius: min(1.5, b.width * 0.18))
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

    private static func flatScale(_ size: CGSize, _ weeks: Int) -> Double {
        max(0, min(12, (size.width - 26) / Double(weeks), (size.height - 22) / 7))
    }

    static func panRoom(size: CGSize, weeks: Int, zoom: Double) -> Double {
        max(0, (min(flatScale(size, weeks) * zoom, (size.height - 22) / 7) * Double(weeks) - size.width + 26) / 2)
    }

    init(activity: SpendingActivity, size: CGSize, progress p: Double, camera: ActivityCamera) {
        viewport = CGRect(origin: .zero, size: size)
        plot = CGRect(x: 22 * (1 - p), y: 17 * (1 - p),
                      width: max(0, size.width - 26 * (1 - p)), height: max(0, size.height - 22 * (1 - p)))
        let halfWeeks = Double(activity.weeks) / 2, halfRows = 3.5
        let cy = cos(camera.yaw * p), sy = sin(camera.yaw * p), cp = cos(camera.pitch * p), sp = sin(camera.pitch * p)
        let rise = min(1, max(0, (p - 0.10) / 0.90))
        let height = 5.2 * rise * rise * (3 - 2 * rise)
        let distance = 88.0
        func raw(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
            let v = x * sy + y * cy
            let factor = 1 / (1 - (v * sp + z * cp) * p / distance)
            return CGPoint(x: (x * cy - y * sy) * factor, y: (v * cp - z * sp) * factor)
        }
        let corners = [-halfWeeks, halfWeeks].flatMap { x in [-halfRows, halfRows].flatMap { y in [raw(x, y, 0), raw(x, y, height)] } }
        let left = corners.map(\.x).min()!, right = corners.map(\.x).max()!
        let top = corners.map(\.y).min()!, bottom = corners.map(\.y).max()!
        let width = size.width - (26 - 16 * p), room = size.height - (22 - 10 * p)
        let fit = max(0, min((1 - p) * Self.flatScale(size, activity.weeks) + p * 12, width / (right - left), room / (bottom - top)))
        let zoomed = fit * camera.zoom
        scale = zoomed - max(0, zoomed - room / 7) * max(0, 1 - 4 * p)
        let scale = self.scale
        let pan = max(0, (scale * (right - left) - width) / 2) * camera.focus
        let centerX = size.width / 2 + 9 * (1 - p) - pan
        let centerY = size.height / 2 + 6 * (1 - p)
        origin = CGPoint(x: centerX - halfWeeks * scale, y: centerY - halfRows * scale)
        func project(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
            let q = raw(x, y, z)
            return CGPoint(x: centerX + (q.x - (left + right) / 2) * scale, y: centerY + (q.y - (top + bottom) / 2) * scale)
        }

        let eyeX = distance * sy * sp / max(0.001, p), eyeY = distance * cy * sp / max(0.001, p)
        func distanceToCell(_ index: Int) -> Double {
            let dx = Double(index / 7) + 0.5 - halfWeeks - eyeX, dy = Double(index % 7) - 3 - eyeY
            return dx * dx + dy * dy
        }
        let order = p < 0.001 ? Array(activity.days.indices) : activity.days.indices.sorted { distanceToCell($0) > distanceToCell($1) }
        var faces: [Face] = []
        for i in order where activity.days[i].inRange {
            let x = Double(i / 7) + 0.5 - halfWeeks, y = Double(i % 7) - 3, edge = 0.43
            let corners = [(x - edge, y - edge), (x + edge, y - edge), (x + edge, y + edge), (x - edge, y + edge)]
            let z = height * activity.days[i].level
            let roof = corners.map { project($0.0, $0.1, z) }
            if z > 0 {
                let floor = corners.map { project($0.0, $0.1, 0) }
                for a in 0..<4 {
                    let b = (a + 1) % 4
                    let u = floor[a], v = floor[b], w = roof[b]
                    if (v.x - u.x) * (w.y - u.y) - (v.y - u.y) * (w.x - u.x) > 0 {
                        faces.append(Face(index: i, points: [u, v, w, roof[a]], shade: a.isMultiple(of: 2) ? 0.16 : 0.29))
                    }
                }
            }
            faces.append(Face(index: i, points: roof, shade: 0))
        }
        self.faces = faces
    }
}
