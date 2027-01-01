import CoreImage
import Vision

/// The item of a picture alone on white, framed like a product photo. It stays on the phone. Android's is ItemCutout.kt.
enum ItemCutout {
    /// Nil when no item stands out, and where Vision can't run, such as the simulator.
    static func onWhite(_ image: CGImage) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil, let found = request.results?.first, !found.allInstances.isEmpty,
              let buffer = try? found.generateMaskedImage(ofInstances: found.allInstances, from: handler, croppedToInstancesExtent: true) else { return nil }
        let masked = CIImage(cvPixelBuffer: buffer)
        guard let item = CIContext().createCGImage(masked, from: masked.extent), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let long = Double(max(item.width, item.height))
        let side = min(2048, Int((long / ImageCrop.itemShare).rounded()))
        let scale = Double(side) * ImageCrop.itemShare / long
        let width = Double(item.width) * scale, height = Double(item.height) * scale
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.interpolationQuality = .high
        context.draw(item, in: CGRect(x: (Double(side) - width) / 2, y: (Double(side) - height) / 2, width: width, height: height))
        return context.makeImage()
    }
}
