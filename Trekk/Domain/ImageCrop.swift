import Foundation

/// Which square of a picture is kept, as parts of the picture, so it means the same on every screen and at every size.
/// Ported to Kotlin under the same name. Widths and heights are the picture's own pixels.
struct ImageCrop: Equatable {
    /// 1 when the picture just fills the square.
    var zoom = 1.0
    /// What is in the middle of the square: 0 is the picture's left or top edge, 1 its right or bottom one.
    var x = 0.5, y = 0.5

    /// How much of the white square a cut-out item's longer side takes.
    static let itemShare = 0.86

    /// Four times, and further in a big picture, until the square covers only the 256 pixels a logo has.
    static func maxZoom(width: Int, height: Int) -> Double { max(4, Double(min(width, height)) / 256) }

    /// How much of the picture's width and height the square covers.
    func span(width: Int, height: Int) -> (x: Double, y: Double) {
        let side = Double(max(1, min(width, height))) / zoom
        return (side / Double(max(1, width)), side / Double(max(1, height)))
    }

    /// The nearest one that leaves no part of the square empty.
    func clamped(width: Int, height: Int) -> ImageCrop {
        var crop = ImageCrop(zoom: min(max(zoom, 1), Self.maxZoom(width: width, height: height)))
        let span = crop.span(width: width, height: height)
        crop.x = min(max(x, span.x / 2), 1 - span.x / 2)
        crop.y = min(max(y, span.y / 2), 1 - span.y / 2)
        return crop
    }

    /// Zooms so that what is under the fingers stays there, unless an edge is in the way. `right` and `down` are where that
    /// is, from the middle of the square and in sides of it.
    func zoomed(by factor: Double, right: Double = 0, down: Double = 0, width: Int, height: Int) -> ImageCrop {
        var crop = ImageCrop(zoom: min(max(zoom * factor, 1), Self.maxZoom(width: width, height: height)))
        let old = span(width: width, height: height), new = crop.span(width: width, height: height)
        crop.x = x + right * (old.x - new.x)
        crop.y = y + down * (old.y - new.y)
        return crop.clamped(width: width, height: height)
    }

    /// The square in whole pixels, always inside the picture.
    func pixels(width: Int, height: Int) -> (x: Int, y: Int, side: Int) {
        let crop = clamped(width: width, height: height), short = min(width, height)
        let side = min(max(1, Int((Double(short) / crop.zoom).rounded())), short)
        func start(_ middle: Double, _ length: Int) -> Int {
            min(max(0, Int((middle * Double(length) - Double(side) / 2).rounded())), length - side)
        }
        return (start(crop.x, width), start(crop.y, height), side)
    }
}
