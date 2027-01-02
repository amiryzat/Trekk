import Foundation

/// Which part of a picture is kept (a square, unless `aspect` says otherwise), as parts of the picture, so it means the same on every screen and at every size.
/// Ported to Kotlin under the same name. Widths and heights are the picture's own pixels.
struct ImageCrop: Equatable {
    /// 1 when the picture just fills the square.
    var zoom = 1.0
    /// What is in the middle of the square: 0 is the picture's left or top edge, 1 its right or bottom one.
    var x = 0.5, y = 0.5
    /// The kept part's width over its height.
    var aspect = 1.0

    /// How much of the white square a cut-out item's longer side takes.
    static let itemShare = 0.86

    /// Four times, and further in a big picture, until the square covers only 256 pixels.
    static func maxZoom(width: Int, height: Int) -> Double { max(4, Double(min(width, height)) / 256) }

    /// The height of the largest such part of a picture.
    private func tallest(width: Int, height: Int) -> Double { min(Double(max(1, height)), Double(max(1, width)) / aspect) }

    /// How much of the picture's width and height the part covers.
    func span(width: Int, height: Int) -> (x: Double, y: Double) {
        let tall = tallest(width: width, height: height) / zoom
        return (tall * aspect / Double(max(1, width)), tall / Double(max(1, height)))
    }

    /// The nearest one that leaves no part of the square empty.
    func clamped(width: Int, height: Int) -> ImageCrop {
        var crop = ImageCrop(zoom: min(max(zoom, 1), Self.maxZoom(width: width, height: height)), aspect: aspect)
        let span = crop.span(width: width, height: height)
        crop.x = min(max(x, span.x / 2), 1 - span.x / 2)
        crop.y = min(max(y, span.y / 2), 1 - span.y / 2)
        return crop
    }

    /// Zooms so that what is under the fingers stays there, unless an edge is in the way. `right` and `down` are where that
    /// is, from the middle of the square and in sides of it.
    func zoomed(by factor: Double, right: Double = 0, down: Double = 0, width: Int, height: Int) -> ImageCrop {
        var crop = ImageCrop(zoom: min(max(zoom * factor, 1), Self.maxZoom(width: width, height: height)), aspect: aspect)
        let old = span(width: width, height: height), new = crop.span(width: width, height: height)
        crop.x = x + right * (old.x - new.x)
        crop.y = y + down * (old.y - new.y)
        return crop.clamped(width: width, height: height)
    }

    /// The square in whole pixels, always inside the picture.
    func pixels(width: Int, height: Int) -> (x: Int, y: Int, side: Int) {
        let part = part(width: width, height: height)
        return (part.x, part.y, part.height)
    }

    /// The same for a part of any shape.
    func part(width: Int, height: Int) -> (x: Int, y: Int, width: Int, height: Int) {
        let crop = clamped(width: width, height: height), most = tallest(width: width, height: height)
        let tall = min(max(1, Int((most / crop.zoom).rounded())), max(1, Int(most)))
        let wide = min(max(1, Int((Double(tall) * aspect).rounded())), width)
        func start(_ middle: Double, _ length: Int, _ side: Int) -> Int {
            min(max(0, Int((middle * Double(length) - Double(side) / 2).rounded())), length - side)
        }
        return (start(crop.x, width, wide), start(crop.y, height, tall), wide, tall)
    }
}
