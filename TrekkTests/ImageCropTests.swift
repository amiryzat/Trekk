import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import Trekk

struct ImageCropTests {
    @Test func itStartsAsTheBiggestSquareInTheMiddle() {
        #expect(ImageCrop().pixels(width: 900, height: 300) == (300, 0, 300))
        #expect(ImageCrop().pixels(width: 300, height: 900) == (0, 300, 300))
        #expect(ImageCrop().pixels(width: 256, height: 256) == (0, 0, 256))
    }

    @Test func theSquareIsAlwaysFull() {
        for (width, height) in [(900, 300), (300, 900), (500, 500), (4000, 3), (1, 1), (3, 5000)] {
            for zoom in [-1, 0, 0.5, 1, 1.7, 3, 1000] {
                for (x, y) in [(-5.0, 0.5), (0, 0), (0.3, 0.9), (1, 1), (7, -7)] {
                    let crop = ImageCrop(zoom: zoom, x: x, y: y)
                    let part = crop.pixels(width: width, height: height)
                    #expect(part.side >= 1 && part.x >= 0 && part.y >= 0 && part.x + part.side <= width && part.y + part.side <= height)
                    let near = crop.clamped(width: width, height: height)
                    #expect(near.zoom >= 1 && near.zoom <= ImageCrop.maxZoom(width: width, height: height))
                    #expect(near.clamped(width: width, height: height) == near)
                }
            }
        }
        #expect(ImageCrop(zoom: 2, x: 0, y: 1).pixels(width: 400, height: 200) == (0, 100, 100))
    }

    @Test func whatIsUnderTheFingersStaysThere() {
        let before = ImageCrop(zoom: 1.5, x: 0.5, y: 0.5)
        let after = before.zoomed(by: 2, right: 0.25, down: -0.4, width: 1000, height: 600)
        func under(_ crop: ImageCrop) -> (Double, Double) {
            let span = crop.span(width: 1000, height: 600)
            return (crop.x + 0.25 * span.x, crop.y - 0.4 * span.y)
        }
        #expect(after.zoom == 3)
        #expect(abs(under(before).0 - under(after).0) < 1e-9 && abs(under(before).1 - under(after).1) < 1e-9)
        // Zooming out again ends on the whole square, also from a corner.
        #expect(ImageCrop(zoom: 3, x: 0.9, y: 0.9).zoomed(by: 0.01, width: 500, height: 500) == ImageCrop())
    }

    @Test func bigPicturesZoomFurther() {
        #expect(ImageCrop.maxZoom(width: 2048, height: 3000) == 8)
        #expect(ImageCrop.maxZoom(width: 256, height: 256) == 4)
    }

    /// Two by one, red on the left and clear on the right.
    private func file(width: Int, height: Int, orientation: Int = 1) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        let data = NSMutableData()
        let png = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(png, context.makeImage()!, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        #expect(CGImageDestinationFinalize(png))
        return data as Data
    }

    /// Red and alpha at a place in the picture, from its top left corner.
    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> (red: UInt8, alpha: UInt8) {
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(try #require(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))), in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (bytes[0], bytes[3])
    }

    @Test func aLogoKeepsItsTransparencyAndIsNeverEnlarged() throws {
        let logo = try #require(CropPicture(try file(width: 1200, height: 600))?.data(for: .logo).flatMap(CropPicture.init)).image
        #expect(logo.width == 512 && logo.height == 512)
        #expect(try pixel(logo, 20, 256) == (255, 255) && pixel(logo, 490, 256) == (0, 0))
        let tiny = try #require(CropPicture(try file(width: 80, height: 40))?.data(for: .logo).flatMap(CropPicture.init)).image
        #expect(tiny.width == 40 && tiny.height == 40)
    }

    @Test func aTurnedPhotoStandsUpright() throws {
        // Orientation 6: shown turned to the right, so what was on the left is on top.
        let picture = try #require(CropPicture(try file(width: 400, height: 200, orientation: 6)))
        #expect(picture.image.width == 200 && picture.image.height == 400)
        #expect(try pixel(picture.image, 100, 20).alpha == 255 && pixel(picture.image, 100, 380).alpha == 0)
    }

    @Test func bigPhotosAreReadSmaller() throws {
        let photo = try #require(CropPicture(try file(width: 6000, height: 4000))).image
        #expect(photo.width == 2048)
        // A very wide one keeps enough of its short side.
        #expect(try #require(CropPicture(try file(width: 6000, height: 1500))).image.height == 1024)
        #expect(CropPicture(Data("not a picture".utf8)) == nil)
    }
}
