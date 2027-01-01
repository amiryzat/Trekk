import CoreImage.CIFilterBuiltins
import SwiftUI
import Vision

/// Finds the QR in a picture, such as a bank's screenshot or a poster. It stays on the phone. Android's is in QrCode.kt.
enum QRReader {
    struct Found: Equatable, Sendable {
        let text: String
        let color: Int
    }

    /// The largest one, or nil without any.
    static func read(_ image: CGImage) -> Found? {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try? VNImageRequestHandler(cgImage: image).perform([request])
        func size(_ code: VNBarcodeObservation) -> CGFloat { code.boundingBox.width * code.boundingBox.height }
        guard let code = (request.results ?? []).filter({ $0.payloadStringValue?.isEmpty == false }).max(by: { size($0) < size($1) }),
              let text = code.payloadStringValue, QRCode(text) != nil else { return nil }
        return Found(text: text, color: color(of: code, in: image))
    }

    /// From the middle of the squares in three corners. In a turned picture one of those corners has none, so the middle value counts.
    private static func color(of code: VNBarcodeObservation, in image: CGImage) -> Int {
        let corners = [code.topLeft, code.topRight, code.bottomRight, code.bottomLeft]
        let samples = [0, 1, 3].compactMap { index -> (Int, Int, Int)? in
            let (from, next, far, last) = (corners[index], corners[(index + 1) % 4], corners[(index + 2) % 4], corners[(index + 3) % 4])
            // That far from both edges it is the dark middle in every size a bank uses.
            let u = 0.085, v = 0.085
            func place(_ part: KeyPath<CGPoint, CGFloat>) -> CGFloat {
                from[keyPath: part] * (1 - u) * (1 - v) + next[keyPath: part] * u * (1 - v) + far[keyPath: part] * u * v + last[keyPath: part] * (1 - u) * v
            }
            let point = CGPoint(x: place(\.x) * CGFloat(image.width), y: (1 - place(\.y)) * CGFloat(image.height))
            var pixel = [UInt8](repeating: 0, count: 4)
            guard let part = image.cropping(to: CGRect(x: point.x - 1, y: point.y - 1, width: 3, height: 3).integral),
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            context.interpolationQuality = .medium
            context.draw(part, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
        }
        guard !samples.isEmpty else { return 0 }
        let middle = samples.sorted { $0.0 + $0.1 + $0.2 < $1.0 + $1.1 + $1.2 }[samples.count / 2]
        return PaymentQR.color(red: middle.0, green: middle.1, blue: middle.2)
    }
}

/// A QR's squares as one shape, with soft corners where a square has no neighbour.
struct QRCode: Shape {
    private let dark: [[Bool]]

    /// Nil when it is too long for a QR.
    init?(_ text: String) {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage, let image = CIContext().createCGImage(output, from: output.extent),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let all = (0..<image.height).map { y in (0..<image.width).map { pixels[y * image.width + $0] < 128 } }
        // Without the white edge.
        let used = all.indices.filter { all[$0].contains(true) }
        guard let first = used.first, let last = used.last, last - first >= 20 else { return nil }
        dark = all[first...last].map { Array($0[first...last]) }
    }

    func path(in rect: CGRect) -> Path {
        let count = dark.count, size = min(rect.width, rect.height) / CGFloat(count)
        func isDark(_ x: Int, _ y: Int) -> Bool { dark.indices.contains(y) && dark.indices.contains(x) && dark[y][x] }
        var path = Path()
        for y in 0..<count {
            for x in 0..<count where dark[y][x] {
                let left = isDark(x - 1, y), right = isDark(x + 1, y), up = isDark(x, y - 1), down = isDark(x, y + 1)
                let place = CGRect(x: rect.minX + CGFloat(x) * size, y: rect.minY + CGFloat(y) * size, width: size, height: size)
                func round(_ a: Bool, _ b: Bool) -> CGFloat { a || b ? 0 : size / 2 }
                path.addRoundedRect(in: place, cornerRadii: RectangleCornerRadii(topLeading: round(left, up), bottomLeading: round(left, down),
                                                                                bottomTrailing: round(right, down), topTrailing: round(right, up)), style: .circular)
                // Into the neighbours, or a hair of white shows between two squares.
                if right { path.addRect(place.offsetBy(dx: size / 2, dy: 0)) }
                if down { path.addRect(place.offsetBy(dx: 0, dy: size / 2)) }
            }
        }
        return path
    }
}
