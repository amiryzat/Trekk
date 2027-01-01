import Foundation

/// A bank's QR as Trekk keeps it: what it says and its colour, never the picture. It is drawn anew from that, so it is sharp at any
/// size, whatever surrounded it in the picture. Ported to Kotlin, which also has to work out the squares (iOS does that itself).
enum PaymentQR {
    /// The name inside a payment QR (EMVCo, which DuitNow QR follows: two digits of tag, two of length, then the value; 59 is the name).
    /// Nil for any other QR.
    static func name(in text: String) -> String? {
        var rest = text[...]
        guard rest.hasPrefix("0002") else { return nil }
        while rest.count >= 4 {
            let tag = rest.prefix(2)
            guard let length = Int(rest.dropFirst(2).prefix(2)), length >= 0, rest.count >= 4 + length else { return nil }
            let value = rest.dropFirst(4).prefix(length)
            if tag == "59" {
                let name = value.trimmingCharacters(in: .whitespaces)
                return name.isEmpty ? nil : name
            }
            rest = rest.dropFirst(4 + length)
        }
        return nil
    }

    /// The picture's own colour while it can be scanned on white, else black.
    static func color(red: Int, green: Int, blue: Int) -> Int {
        func light(_ part: Int) -> Double { pow(Double(part) / 255, 2.2) }
        let luminance = 0.2126 * light(red) + 0.7152 * light(green) + 0.0722 * light(blue)
        return 1.05 / (luminance + 0.05) >= 3 ? red << 16 | green << 8 | blue : 0
    }
}
