import SwiftUI

struct SpendingActivityCard: View {
    let activity: SpendingActivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var month: Date?
    @State private var selected: Date?
    @State private var depth = false
    @State private var camera = ActivityCamera.home

    var body: some View {
        let shown = month ?? activity.defaultMonth
        let days = activity.days(in: shown)
        let chosen = days.first { $0.inPeriod && $0.date == selected }
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack { title.fixedSize(); Spacer(minLength: 8); selector }
                VStack(alignment: .leading, spacing: 8) { title; selector }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(Money.format(activity.total)).font(Theme.font(.title3, weight: .semibold)).foregroundStyle(Theme.text)
                Text("Net spending · \(activity.period.title)").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            HStack {
                arrow("Previous month", "chevron.left", enabled: shown > activity.firstMonth) { changeMonth(shown, by: -1) }
                Text(ReportPeriod.text(shown, "MMMM yyyy")).font(Theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(Theme.text).frame(maxWidth: .infinity)
                arrow("Next month", "chevron.right", enabled: shown < activity.lastMonth) { changeMonth(shown, by: 1) }
            }
            ActivityGraph(days: days, selected: selected, progress: depth ? 1 : 0, interactive: depth, camera: $camera,
                          select: { selected = $0 }, reset: reset)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: depth)
            HStack(spacing: 4) {
                Text("Less")
                ForEach(0...4, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 3).fill(activityTint(level))
                        .background(Theme.raised, in: .rect(cornerRadius: 3)).frame(width: 12, height: 12)
                        .accessibilityHidden(true)
                }
                Text("More")
                Spacer(minLength: 4)
                Button("Reset view", action: reset)
                    .buttonStyle(.press)
                    .foregroundStyle(Theme.apricot)
                    .frame(minHeight: 44)
                    .opacity(depth ? 1 : 0)
                    .allowsHitTesting(depth)
                    .accessibilityHidden(!depth)
            }
            .font(Theme.font(.caption))
            .foregroundStyle(Theme.muted)
            Text("3D heights use a square-root scale.")
                .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            dayDetails(chosen, in: days)
        }
        .padding(16)
        .card(radius: 20)
        .onChange(of: activity.period) { month = nil; selected = nil }
    }

    private var title: some View {
        Text("Spending Activity").font(Theme.font(.headline)).foregroundStyle(Theme.text)
            .accessibilityAddTraits(.isHeader)
    }

    private var selector: some View {
        SegmentedSelector("Activity view", selection: $depth, options: [false, true],
                          symbol: { $0 ? "shippingbox" : "square.grid.2x2" }) { $0 ? "3D" : "2D" }
            .frame(width: 126)
    }

    private func reset() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) { camera = .home }
    }

    private func changeMonth(_ shown: Date, by step: Int) {
        month = activity.month(shown, by: step)
        selected = nil
    }

    private func arrow(_ name: String, _ symbol: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .frame(width: 44, height: 44).contentShape(.rect)
                .foregroundStyle(enabled ? Theme.apricot : Theme.muted.opacity(0.35))
        }
        .buttonStyle(.press)
        .disabled(!enabled)
        .accessibilityLabel(name)
    }

    private func dayDetails(_ day: SpendingActivity.Day?, in days: [SpendingActivity.Day]) -> some View {
        let available = days.filter(\.inPeriod)
        let index = day.flatMap { selected in available.firstIndex { $0.date == selected.date } }
        let detail = day.map {
            let entries = "\($0.count) \($0.count == 1 ? "transaction" : "transactions")"
            return $0.future ? "Future date · \(entries)" : $0.sen < 0 ? "Net refund · \(entries)" : entries
        }
        return HStack(spacing: 2) {
            arrow("Previous day", "chevron.left", enabled: index.map { $0 > 0 } ?? !available.isEmpty) {
                selected = index.map { available[$0 - 1].date } ?? available.last?.date
            }
            VStack(alignment: .leading, spacing: 3) {
                if let day, let detail {
                    Text(ReportPeriod.text(day.date, "EEE d MMM yyyy")).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    Text(Money.format(day.sen)).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(detail).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                } else {
                    Text("Select a day").font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(depth ? "Drag to rotate · Pinch to zoom" : "Dashed outlines mark future days.")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    let next = (index ?? -1) + 1
                    if available.indices.contains(next) { selected = available[next].date }
                case .decrement:
                    let previous = (index ?? available.count) - 1
                    if available.indices.contains(previous) { selected = available[previous].date }
                @unknown default: break
                }
            }
            arrow("Next day", "chevron.right", enabled: index.map { $0 < available.count - 1 } ?? !available.isEmpty) {
                selected = index.map { available[$0 + 1].date } ?? available.first?.date
            }
        }
        .background(Theme.canvas, in: .rect(cornerRadius: 12))
    }
}

private func activityTint(_ band: Int) -> Color {
    band == 0 ? Theme.raised : Theme.controlAccent.opacity([0, 0.28, 0.46, 0.67, 0.9][band])
}

private struct ActivityCamera {
    var yaw: Double
    var pitch: Double
    var zoom: Double
    static let home = Self(yaw: 0.43, pitch: 0.88, zoom: 1)

    func moved(_ drag: CGSize, zoom scale: Double) -> Self {
        let angle = yaw + Double(drag.width) * 0.012
        return Self(yaw: atan2(sin(angle), cos(angle)),
             pitch: min(1.23, max(0.26, pitch + Double(drag.height) * 0.008)),
             zoom: min(1.42, max(0.68, zoom * scale)))
    }
}

/// The same calendar mesh in both modes. Only the camera, extrusion and allocated height animate.
private struct ActivityGraph: View, @MainActor Animatable {
    let days: [SpendingActivity.Day]
    let selected: Date?
    var progress: Double
    let interactive: Bool
    @Binding var camera: ActivityCamera
    let select: (Date) -> Void
    let reset: () -> Void
    @GestureState private var drag = CGSize.zero
    @GestureState private var pinch = 1.0
    @State private var width: CGFloat = 0

    // Presented camera values are separate from the binding so reset can interpolate them.
    private var pose: ActivityCamera
    init(days: [SpendingActivity.Day], selected: Date?, progress: Double, interactive: Bool, camera: Binding<ActivityCamera>,
         select: @escaping (Date) -> Void, reset: @escaping () -> Void) {
        self.days = days; self.selected = selected; self.progress = progress; self.interactive = interactive
        _camera = camera; pose = camera.wrappedValue
        self.select = select; self.reset = reset
    }

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, AnimatablePair<Double, Double>>> {
        get { .init(progress, .init(pose.yaw, .init(pose.pitch, pose.zoom))) }
        set {
            progress = newValue.first
            pose = ActivityCamera(yaw: newValue.second.first, pitch: newValue.second.second.first, zoom: newValue.second.second.second)
        }
    }

    private var p: Double { min(1, max(0, progress)) }
    private var rows: Int { days.count / 7 }
    private var current: ActivityCamera { pose.moved(pinch == 1 ? drag : .zero, zoom: pinch) }
    private var step: CGFloat { min(44, width / 7) }
    private var height: CGFloat { max(1, Double(rows) * step + 76 * p) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], id: \.self) { day in
                    Text(day).font(Theme.font(.caption2)).foregroundStyle(Theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.65).frame(width: step)
                }
            }
            .frame(height: 22 * (1 - p))
            .opacity(1 - p)
            .clipped()
            Canvas { context, size in
                let scene = ActivityProjection(days: days, size: size, progress: p, camera: current)
                for face in scene.faces {
                    let day = days[face.index]
                    let band = min(4, Int(ceil(day.level * 4)))
                    let outline = day.inPeriod && day.future
                    let fill = !day.inPeriod ? Theme.canvas.opacity(0.45) : outline ? Theme.canvas : activityTint(band)
                    let path = face.path
                    if day.inPeriod, !outline, band > 0 { context.fill(path, with: .color(Theme.raised)) }
                    context.fill(path, with: .color(fill))
                    if face.shade > 0 { context.fill(path, with: .color(.black.opacity(face.shade))) }
                    if outline || selected == day.date || day.inPeriod && day.sen < 0 {
                        context.stroke(path, with: .color(selected == day.date ? Theme.text : Theme.muted),
                                       style: StrokeStyle(lineWidth: selected == day.date ? 1.5 : 0.8, dash: outline ? [2, 2] : []))
                    }
                    if day.inPeriod, face.top, p < 0.65, scene.scale >= 18 {
                        let ink = band >= 3 && !outline ? Theme.onAction : day.future ? Theme.muted : Theme.text
                        context.draw(Text("\(day.number)").font(.system(size: min(11, scene.scale * 0.35), weight: .semibold))
                            .foregroundStyle(ink.opacity(max(0, 1 - p / 0.65))), at: face.center)
                    }
                }
            }
            .frame(height: height)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .contentShape(.rect)
            .clipped()
            .gesture(SpatialTapGesture().onEnded { _ = pick($0.location) })
            .highPriorityGesture(SpatialTapGesture(count: 2).onEnded { if !pick($0.location) { reset() } }, isEnabled: interactive)
            .highPriorityGesture(DragGesture(minimumDistance: 8)
                .updating($drag) { value, state, _ in if p > 0.98 { state = value.translation } }
                .onEnded { if p > 0.98, pinch == 1 { camera = camera.moved($0.translation, zoom: 1) } }, isEnabled: interactive)
            .simultaneousGesture(MagnifyGesture()
                .updating($pinch) { value, state, _ in if p > 0.98 { state = value.magnification } }
                .onEnded { if p > 0.98 { camera = camera.moved(.zero, zoom: $0.magnification) } }, isEnabled: interactive)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true) // The day controls below expose the same dates and amounts.
    }

    @discardableResult private func pick(_ point: CGPoint) -> Bool {
        guard p < 0.02 || p > 0.98 else { return true }
        let scene = ActivityProjection(days: days, size: CGSize(width: width, height: height), progress: p, camera: current)
        guard let face = scene.faces.reversed().first(where: { $0.path.contains(point) }), days[face.index].inPeriod else { return false }
        select(days[face.index].date)
        return true
    }
}

/// Perspective projection of a small grid of axis-aligned prisms. Hit testing walks the drawn faces front to back.
private struct ActivityProjection {
    struct Face {
        let index: Int
        let points: [CGPoint]
        let shade: Double
        let top: Bool

        var path: Path {
            Path { path in path.addLines(points); path.closeSubpath() }
        }
        var center: CGPoint {
            CGPoint(x: points.reduce(0) { $0 + $1.x } / 4, y: points.reduce(0) { $0 + $1.y } / 4)
        }
    }

    let faces: [Face]
    let scale: Double

    init(days: [SpendingActivity.Day], size: CGSize, progress p: Double, camera: ActivityCamera) {
        let halfRows = Double(days.count / 7) / 2
        let yaw = camera.yaw * p, pitch = camera.pitch * p
        let cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch)
        let rise = min(1, max(0, (p - 0.10) / 0.90))
        let height = 2.8 * rise * rise * (3 - 2 * rise)
        let distance = 24.0
        func raw(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
            let v = x * sy + y * cy
            let factor = 1 / (1 - (v * sp + z * cp) * p / distance)
            return CGPoint(x: (x * cy - y * sy) * factor, y: (v * cp - z * sp) * factor)
        }

        let bounds = [-3.5, 3.5].flatMap { x in [-halfRows, halfRows].flatMap { y in [raw(x, y, 0), raw(x, y, height)] } }
        let left = bounds.map(\.x).min() ?? 0, right = bounds.map(\.x).max() ?? 0
        let top = bounds.map(\.y).min() ?? 0, bottom = bounds.map(\.y).max() ?? 0
        let step = min(44, size.width / 7)
        let padding = 12 * p
        let zoom = step * (1 + (camera.zoom * 0.86 - 1) * p)
        let scale = max(0, min(zoom, (size.width - padding) / max(1, right - left), (size.height - padding) / max(1, bottom - top)))
        self.scale = scale
        func project(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
            let q = raw(x, y, z)
            return CGPoint(x: size.width / 2 + (q.x - (left + right) / 2) * scale,
                           y: size.height / 2 + (q.y - (top + bottom) / 2) * scale)
        }

        // A ray that crosses two cells approaches the camera on both grid axes. Sort by planar distance, independent of column height.
        let eyeX = distance * sy * sp / max(0.001, p), eyeY = distance * cy * sp / max(0.001, p)
        func distanceToCell(_ index: Int) -> Double {
            let dx = Double(index % 7) - 3 - eyeX, dy = Double(index / 7) + 0.5 - halfRows - eyeY
            return dx * dx + dy * dy
        }
        var faces: [Face] = []
        for i in days.indices.sorted(by: { distanceToCell($0) > distanceToCell($1) }) {
            let x = Double(i % 7) - 3, y = Double(i / 7) + 0.5 - halfRows, edge = 0.43
            let corners = [(x - edge, y - edge), (x + edge, y - edge), (x + edge, y + edge), (x - edge, y + edge)]
            let z = days[i].future ? 0 : height * days[i].level
            let roof = corners.map { project($0.0, $0.1, z) }
            if z > 0 {
                let floor = corners.map { project($0.0, $0.1, 0) }
                for a in 0..<4 {
                    let b = (a + 1) % 4
                    let u = floor[a], v = floor[b], w = roof[b]
                    if (v.x - u.x) * (w.y - u.y) - (v.y - u.y) * (w.x - u.x) > 0 {
                        faces.append(Face(index: i, points: [u, v, w, roof[a]], shade: a.isMultiple(of: 2) ? 0.18 : 0.32, top: false))
                    }
                }
            }
            faces.append(Face(index: i, points: roof, shade: 0, top: true))
        }
        self.faces = faces
    }
}
