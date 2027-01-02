import ImageIO
import PhotosUI
import SwiftUI

/// Where a cropped picture ends up: its shape, what is behind it, and the file that is stored and synced.
enum CropUse: Equatable {
    case logo, profile
    /// Behind a shared QR. The whole picture is kept, with where it is framed.
    case backdrop(aspect: Double)

    var aspect: Double { if case .backdrop(let aspect) = self { aspect } else { 1 } }
    var isBackdrop: Bool { if case .backdrop = self { true } else { false } }

    /// Pixels. A smaller picture isn't enlarged.
    var side: Int { self == .logo ? 512 : 320 }
    /// As large as in the form and on the Profile page.
    var size: CGFloat { self == .logo ? 52 : 80 }
    var shape: AnyShape { self == .logo ? AnyShape(.rect(cornerRadius: 12)) : AnyShape(.circle) }
    /// Seen through transparent parts. A JPEG has none, so there they become white.
    var backdrop: Color { self == .logo ? Theme.badgeFill : .white }
}

/// A picture that is being cropped, or was.
struct CropPicture: Identifiable, Sendable {
    let id = UUID()
    /// Upright, and small enough to move smoothly.
    let image: CGImage
    /// The item alone on white, when one stands out. Never for the profile picture.
    var cutout: CGImage?
    /// Whether `crop` and `result` are of the cut-out, and whether the user wants that one.
    var isCutout = false, wantsCutout = true
    var crop = ImageCrop()
    /// The file made of it.
    var result: Data?

    init?(_ data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              min(width, height) > 0,
              // A big photo is never decoded whole. A very long one may be longer, or its short side would be too coarse.
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: min(4096, max(2048, 1024 * max(width, height) / min(width, height))),
              ] as CFDictionary) else { return nil }
        self.image = image
    }

    func extracted(for use: CropUse) -> CropPicture {
        var picture = self
        if use == .logo { picture.cutout = ItemCutout.onWhite(image) }
        return picture
    }

    func shown(cutout wanted: Bool) -> CGImage { wanted ? cutout ?? image : image }

    /// The square as a small new file, so nothing from the original (such as its location) is kept.
    func data(for use: CropUse) -> Data? {
        // Only where it is framed changes: the whole picture is the file, made once.
        if use.isBackdrop { return result ?? whole(atMost: 2048) }
        let image = shown(cutout: isCutout)
        let part = crop.pixels(width: image.width, height: image.height), side = min(use.side, part.side)
        let alpha: CGImageAlphaInfo = use == .logo ? .premultipliedLast : .noneSkipLast
        guard let square = image.cropping(to: CGRect(x: part.x, y: part.y, width: part.side, height: part.side)),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: alpha.rawValue) else { return nil }
        let whole = CGRect(x: 0, y: 0, width: side, height: side)
        if use == .profile { context.setFillColor(gray: 1, alpha: 1); context.fill(whole) }
        context.interpolationQuality = .high
        context.draw(square, in: whole)
        let picture = context.makeImage().map { UIImage(cgImage: $0) }
        // A photo is several times smaller as a JPEG. Only a see-through logo needs a PNG.
        if use == .logo, Self.isSeeThrough(context) { return picture?.pngData() }
        return picture?.jpegData(compressionQuality: use == .logo ? 0.85 : 0.8)
    }

    private func whole(atMost side: CGFloat) -> Data {
        let scale = min(1, side / CGFloat(max(image.width, image.height)))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { _ in
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// Of a context with its alpha last.
    private static func isSeeThrough(_ context: CGContext) -> Bool {
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return true }
        return (0..<context.height).contains { y in (0..<context.width).contains { x in bytes[y * context.bytesPerRow + x * 4 + 3] < 255 } }
    }
}

/// Chooses, crops and readjusts the one picture of a page. The page keeps it as a `@State` and has `.crops`.
@MainActor @Observable final class PictureChooser {
    /// Changed only while nothing is open.
    var use: CropUse
    fileprivate var photo: PhotosPickerItem?
    /// Opens the photo library.
    var isPicking = false
    fileprivate(set) var isLoading = false
    fileprivate var open: CropPicture?
    fileprivate var failed = false
    /// The picture that was cropped last, whole, until the page closes. It is never stored.
    @ObservationIgnored fileprivate(set) var last: CropPicture?
    @ObservationIgnored fileprivate weak var page: UIView?

    init(_ use: CropUse) { self.use = use }

    /// Opens the crop page again: with the whole picture if it was chosen on this page, else with what was stored of it.
    func adjust(_ stored: Data, crop: ImageCrop? = nil) {
        if crop == nil, let last, last.result == stored { return open = last }
        guard !isLoading else { return }
        isLoading = true
        let use = use
        Task {
            var picture = await Task.detached { CropPicture(stored)?.extracted(for: use) }.value
            picture?.result = stored
            if let crop { picture?.crop = crop }
            while isCovered, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
            isLoading = false
            open = picture
            failed = picture == nil
        }
    }

    fileprivate func load() async {
        guard let photo else { isLoading = false; return }
        isLoading = true
        let data = try? await photo.loadTransferable(type: Data.self)
        let use = use
        let picture = await Task.detached { data.flatMap { CropPicture($0)?.extracted(for: use) } }.value
        // iOS drops a page that is opened while the photo picker is still closing.
        while isCovered, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
        guard !Task.isCancelled else { return }
        open = picture
        failed = picture == nil
        self.photo = nil  // so that the same photo can be chosen again
    }

    /// Whether something still lies over the page.
    private var isCovered: Bool {
        sequence(first: page as UIResponder?, next: { $0?.next }).lazy.compactMap { $0 as? UIViewController }.first?.presentedViewController != nil
    }
}

extension View {
    /// The crop page of `chooser`. On the form itself, never on a row: iOS builds rows anew when Trekk comes back from
    /// another app, and the page would close.
    func crops(_ chooser: PictureChooser, onDone: @escaping (Data) -> Void) -> some View {
        modifier(Crops(chooser: chooser, onDone: onDone))
    }
}

/// What a picture is changed with: a tap chooses one, or opens a menu when there is one.
struct PictureButton<Label: View>: View {
    let chooser: PictureChooser
    let picture: Data?
    let remove: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        if let picture {
            Menu {
                Button("Choose Another", glyph: "photo") { chooser.isPicking = true }
                Button("Adjust", glyph: "crop") { chooser.adjust(picture) }
                Button("Remove", glyph: "trash", role: .destructive, action: remove)
            } label: { label }
                .menuStyle(.button)
                .buttonStyle(.press)
        } else {
            Button { chooser.isPicking = true } label: { label }.buttonStyle(.press)
        }
    }
}

/// The logo beside a name in a form, to tap.
struct LogoButton: View {
    let chooser: PictureChooser
    @Binding var logo: Data?

    var body: some View {
        PictureButton(chooser: chooser, picture: logo, remove: { logo = nil }) {
            SubscriptionLogo(data: logo, empty: "photo")
                .overlay { if chooser.isLoading { LoadingDots() } }
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 12))
                .overlay(alignment: .bottomTrailing) {
                    TrekkGlyph(logo == nil ? "plus" : "pencil", size: 13)
                        .foregroundStyle(Theme.onAction)
                        .frame(width: 20, height: 20)
                        .background(Theme.actionFill, in: .circle)
                        .overlay(Circle().stroke(Theme.card, lineWidth: 2))
                        .offset(x: 5, y: 5)
                }
                .padding(.trailing, 5)
        }
        .accessibilityLabel(logo == nil ? "Add logo" : "Edit logo")
    }
}

private struct Crops: ViewModifier {
    @Bindable var chooser: PictureChooser
    let onDone: (Data) -> Void

    func body(content: Content) -> some View {
        content
            .background { PageView(chooser: chooser) }
            .photosPicker(isPresented: $chooser.isPicking, selection: $chooser.photo, matching: .images)
            .task(id: chooser.photo) { await chooser.load() }
            .fullScreenCover(item: $chooser.open) { picture in
                ImageCropper(picture: picture, use: chooser.use) { cropped, data in
                    chooser.last = cropped
                    onDone(data)
                }
            }
            .alert("Couldn't load image", isPresented: $chooser.failed) {
                Button("OK", role: .cancel) {}
            } message: { Text("Try another photo.") }
    }

    /// An empty view that knows which page it is on.
    private struct PageView: UIViewRepresentable {
        let chooser: PictureChooser

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            chooser.page = view
            return view
        }

        func updateUIView(_ view: UIView, context: Context) {}
    }
}

/// The crop as it moves. Only the preview reads it, so nothing else is built again for every frame.
@MainActor @Observable private final class LiveCrop {
    var crop: ImageCrop
    init(_ crop: ImageCrop) { self.crop = crop }
}

/// The square of a picture that is kept: moved and zoomed with the fingers, with a preview of what it becomes.
struct ImageCropper: View {
    let picture: CropPicture
    let use: CropUse
    let onDone: (CropPicture, Data) -> Void
    @State private var live: LiveCrop
    @State private var isCutout: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height

    init(picture: CropPicture, use: CropUse, onDone: @escaping (CropPicture, Data) -> Void) {
        self.picture = picture
        self.use = use
        self.onDone = onDone
        let cutout = picture.wantsCutout && picture.cutout != nil
        _isCutout = State(initialValue: cutout)
        var crop = cutout == picture.isCutout ? picture.crop : ImageCrop()
        crop.aspect = use.aspect
        _live = State(initialValue: LiveCrop(crop))
    }

    var body: some View {
        // Beside each other when the phone lies on its side.
        let layout = height == .compact ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        NavigationStack {
            layout {
                CropArea(image: picture.shown(cutout: isCutout), live: live)
                    .id(isCutout)
                    .background { frame { context, square, _ in context.fill(Path(square), with: .color(use.backdrop)) } }
                    .overlay {
                        frame { context, square, size in
                            var outside = Path(CGRect(origin: .zero, size: size))
                            outside.addRect(square)
                            context.fill(outside, with: .color(Theme.canvas.opacity(0.75)), style: FillStyle(eoFill: true))
                            context.stroke(Path(square.insetBy(dx: -0.75, dy: -0.75)), with: .color(Theme.text), lineWidth: 1.5)
                        }
                    }
                // The frame itself shows what a background keeps.
                if !use.isBackdrop { VStack(spacing: 20) {
                    CropPreview(image: picture.shown(cutout: isCutout), use: use, live: live)
                    if picture.cutout != nil {
                        Toggle("White background", isOn: Binding { isCutout } set: {
                            // The two pictures are framed differently.
                            live.crop = $0 == picture.isCutout ? picture.crop : ImageCrop()
                            isCutout = $0
                        })
                        .font(Theme.font(.body)).tint(Theme.controlAccent).frame(maxWidth: 260)
                    }
                }
                .padding(28) }
            }
            .background { Theme.canvas.ignoresSafeArea() }
            .navigationTitle("Crop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: done) }
            }
        }
    }

    private func frame(_ draw: @escaping (GraphicsContext, CGRect, CGSize) -> Void) -> some View {
        Canvas { context, size in draw(context, CropScroll.kept(in: size, aspect: use.aspect), size) }
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func done() {
        // An untouched picture keeps its file, instead of being compressed once more.
        if picture.result == nil || isCutout != picture.isCutout || live.crop != picture.crop {
            var cropped = picture
            cropped.isCutout = isCutout
            cropped.wantsCutout = isCutout
            cropped.crop = live.crop
            cropped.result = cropped.data(for: use)
            if let data = cropped.result { onDone(cropped, data) }
        }
        dismiss()
    }
}

private struct CropPreview: View {
    let image: CGImage
    let use: CropUse
    let live: LiveCrop

    var body: some View {
        let scale = use.size * live.crop.zoom / CGFloat(min(image.width, image.height))
        let width = CGFloat(image.width) * scale, height = CGFloat(image.height) * scale
        use.backdrop
            .overlay {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
                    .frame(width: width, height: height)
                    .offset(x: (0.5 - live.crop.x) * width, y: (0.5 - live.crop.y) * height)
            }
            .frame(width: use.size, height: use.size)
            .clipShape(use.shape)
            .accessibilityHidden(true)
    }
}

private struct CropArea: UIViewRepresentable {
    let image: CGImage
    let live: LiveCrop

    func makeUIView(context: Context) -> CropScroll { CropScroll(image, live) }
    func updateUIView(_ view: CropScroll, context: Context) {}
}

/// A scroll view, because it already pinches and drags at once, gives softly past the edges and springs back. Its insets are
/// the room around the square, so the picture stops at the square's edges. Its zoom is the crop's.
private final class CropScroll: UIScrollView, UIScrollViewDelegate {
    private let live: LiveCrop
    private let picture: UIImageView
    private let width: Int, height: Int
    private var laidOut = CGSize.zero
    /// While Trekk itself moves the picture, only where it ends counts.
    private var isPlacing = false

    init(_ image: CGImage, _ live: LiveCrop) {
        self.live = live
        width = image.width
        height = image.height
        picture = UIImageView(image: UIImage(cgImage: image))
        super.init(frame: .zero)
        picture.layer.minificationFilter = .trilinear  // no shimmer while a big photo is shown small
        addSubview(picture)
        delegate = self
        maximumZoomScale = ImageCrop.maxZoom(width: width, height: height)
        contentInsetAdjustmentBehavior = .never
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        decelerationRate = .fast
        let moves = !UIAccessibility.isReduceMotionEnabled
        bounces = moves
        bouncesZoom = moves
        alwaysBounceHorizontal = moves
        alwaysBounceVertical = moves
        let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice))
        twice.numberOfTapsRequired = 2
        addGestureRecognizer(twice)
        isAccessibilityElement = true
        accessibilityIdentifier = "crop-area"
        accessibilityLabel = "Picture"
        accessibilityTraits = .adjustable
    }

    required init?(coder: NSCoder) { nil }

    /// Where the part that is kept lies.
    static func kept(in size: CGSize, aspect: CGFloat) -> CGRect {
        let width = max(1, min(size.width - 40, (size.height - 40) * aspect)), height = width / aspect
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    private var square: CGRect { Self.kept(in: bounds.size, aspect: live.crop.aspect) }

    override func layoutSubviews() {
        super.layoutSubviews()
        // This runs for every step of a drag, but the page has a new size only at first and when the phone is turned.
        guard bounds.size != laidOut, bounds.width > 0, bounds.height > 0 else { return }
        laidOut = bounds.size
        isPlacing = true
        let scale = square.height / min(CGFloat(height), CGFloat(width) / live.crop.aspect)
        zoomScale = 1
        picture.frame = CGRect(x: 0, y: 0, width: CGFloat(width) * scale, height: CGFloat(height) * scale)
        contentSize = picture.frame.size
        contentInset = UIEdgeInsets(top: square.minY, left: square.minX, bottom: square.minY, right: square.minX)
        show(live.crop)
        isPlacing = false
    }

    private func show(_ crop: ImageCrop) {
        zoomScale = crop.zoom
        contentOffset = CGPoint(x: crop.x * contentSize.width - square.midX, y: crop.y * contentSize.height - square.midY)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { follow() }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { follow() }

    private func follow() {
        guard !isPlacing, contentSize.width > 0, contentSize.height > 0 else { return }
        let crop = ImageCrop(zoom: zoomScale, x: (contentOffset.x + square.midX) / contentSize.width, y: (contentOffset.y + square.midY) / contentSize.height,
                             aspect: live.crop.aspect)
            .clamped(width: width, height: height)
        if crop != live.crop { live.crop = crop }
    }

    @objc private func tappedTwice(_ tap: UITapGestureRecognizer) {
        guard live.crop.zoom < 1.01 else { return zoom(by: 1 / live.crop.zoom) }
        let point = tap.location(in: self)  // counted from the picture's corner, not the page's
        zoom(by: 2.5, right: (point.x - contentOffset.x - square.midX) / square.width, down: (point.y - contentOffset.y - square.midY) / square.height)
    }

    private func zoom(by factor: Double, right: Double = 0, down: Double = 0) {
        let crop = live.crop.zoomed(by: factor, right: right, down: down, width: width, height: height)
        let moves = !UIAccessibility.isReduceMotionEnabled
        isPlacing = true
        if moves { UIView.animate(springDuration: 0.4, bounce: 0) { show(crop) } } else { show(crop) }
        isPlacing = false
        withAnimation(moves ? .spring(duration: 0.4, bounce: 0) : nil) { live.crop = crop }
    }

    override var accessibilityValue: String? {
        get { "\(Int((live.crop.zoom * 100).rounded())) percent" }
        set {}
    }
    override func accessibilityIncrement() { zoom(by: 1.25) }
    override func accessibilityDecrement() { zoom(by: 0.8) }
}
