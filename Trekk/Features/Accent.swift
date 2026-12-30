import SwiftUI
import Synchronization

// Same OKLCH tones as Accent.kt. Reduce chroma at the sRGB boundary, never clip a channel to change hue.
struct Accent: Sendable {
    static let presets = [("Trekk Orange", -1), ("Ocean Blue", 250), ("Sage Green", 145),
                          ("Lavender", 300), ("Rose", 10), ("Teal", 185), ("Amber", 85)]
    let choice: String
    let hue: Int
    let ink, soft, mark, icon, action, selected, onSelected, wash, trendFill: Color

    init(_ raw: String) {
        let custom = raw.hasPrefix("hue:") ? Int(raw.dropFirst(4)) : nil
        let preset = Self.presets.first { $0.0 == raw }
        hue = preset?.1 ?? custom.flatMap { (0..<360).contains($0) ? $0 : nil } ?? -1
        choice = preset?.0 ?? (hue < 0 ? Self.presets[0].0 : "hue:\(hue)")
        let angle = Double(hue) * .pi / 180
        let x = cos(angle), y = sin(angle), original = hue < 0
        func tone(_ light: Double, _ chroma: Double, _ fallback: UInt32) -> UInt32 {
            if original { return fallback }
            func cube(_ v: Double) -> Double { v * v * v }
            func byte(_ v: Double) -> UInt32 {
                UInt32(((v <= 0.0031308 ? 12.92*v : 1.055*pow(v, 1/2.4)-0.055) * 255).rounded())
            }
            for i in (0...24).reversed() {
                let c = chroma * Double(i) / 24
                let a = c*x, b = c*y
                let l = cube(light + 0.3963377774*a + 0.2158037573*b)
                let m = cube(light - 0.1055613458*a - 0.0638541728*b)
                let s = cube(light - 0.0894841775*a - 1.291485548*b)
                let r = 4.0767416621*l - 3.3077115913*m + 0.2309699292*s
                let g = -1.2684380046*l + 2.6097574011*m - 0.3413193965*s
                let blue = -0.0041960863*l - 0.7034186147*m + 1.707614701*s
                if min(r,g,blue) >= 0 && max(r,g,blue) <= 1 {
                    return byte(r) << 16 | byte(g) << 8 | byte(blue)
                }
            }
            return fallback
        }
        let text = tone(0.46, 0.16, 0xAA401B), night = tone(0.79, 0.14, 0xF2935F)
        let bright = tone(0.85, 0.11, 0xF5B185), deep = tone(0.37, 0.135, 0x852E13)
        let chart = tone(0.588, 0.17, 0xCF5828)
        ink = Theme.adaptive(light: text, dark: night, strong: (deep, bright))
        soft = Theme.adaptive(light: text, dark: bright, strong: (deep, bright))
        mark = Theme.adaptive(light: chart, dark: night, strong: (original ? chart : text, original ? night : bright))
        icon = Theme.adaptive(light: chart, dark: bright)
        action = Theme.adaptive(light: tone(0.815, 0.115, 0xF4AB80), dark: tone(0.83, 0.105, 0xF4B28A))
        // A deeper fill identifies the selection when Increase Contrast is enabled.
        let darkSelection = tone(0.92, 0.035, 0xF0E2D9)
        selected = Theme.adaptive(light: tone(0.80, 0.095, 0xF2B697), dark: darkSelection,
                                  strong: (tone(0.50, 0.12, 0xA24423), darkSelection))
        onSelected = Theme.adaptive(light: 0x171717, dark: 0x171717, strong: (0xFFFFFF, 0x171717))
        wash = Theme.adaptive(light: chart, dark: night, lightAlpha: 0.06, darkAlpha: 0.14)
        trendFill = Color(hex: tone(0.74, 0.13, 0xEF8450))
    }
}

// Theme is also read from drawing callbacks. Publish immutable snapshots without replacing the navigation tree.
@Observable final class AccentPreference: Sendable {
    static let shared = AccentPreference()
    private let key = "trekk.accent"
    private let storage: Mutex<Accent>
    private init() { storage = Mutex(Accent(UserDefaults.standard.string(forKey: key) ?? "")) }
    var current: Accent {
        access(keyPath: \.current)
        return storage.withLock { $0 }
    }
    @MainActor func apply(_ value: Accent) {
        guard current.choice != value.choice else { return }
        withMutation(keyPath: \.current) { storage.withLock { $0 = value } }
        UserDefaults.standard.set(value.choice, forKey: key)
    }
}

extension Accent {
    fileprivate static let options = presets.map { Accent($0.0) }
    var hueName: String { choice.hasPrefix("hue:") ? "Custom colour" : choice }
}

struct AccentPage: View {
    @Environment(\.colorScheme) private var scheme
    @State private var alternate = false
    @State private var draft: Double?
    private let preference = AccentPreference.shared

    var body: some View {
        let saved = preference.current
        let hue = draft ?? Double(saved.hue < 0 ? 48 : saved.hue)
        let sample = draft.map { Accent("hue:\(Int($0))") } ?? saved
        let dark = (scheme == .dark) != alternate
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    Button { alternate.toggle() } label: {
                        Label(dark ? "Preview light mode" : "Preview dark mode", systemImage: dark ? "sun.max" : "moon")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(sample.ink).frame(minHeight: 44)
                    }
                    ProgressView(value: 0.65).tint(sample.mark).accessibilityHidden(true)
                    Button { preference.apply(Accent.options[0]) } label: {
                        Text("Reset to default").besideButton(Theme.onAction, fill: sample.action)
                    }.buttonStyle(.press)
                }.padding(16).card(radius: 22).environment(\.colorScheme, dark ? .dark : .light)

                VStack(spacing: 0) {
                    ForEach(Accent.options, id: \.choice) { option in
                        Button { preference.apply(option) } label: {
                            row(option, selected: sample.choice == option.choice)
                        }.buttonStyle(.press)
                            .accessibilityAddTraits(sample.choice == option.choice ? .isSelected : [])
                    }
                    row(sample, selected: sample.choice.hasPrefix("hue:"), custom: true)
                    Slider(value: Binding(get: { hue }, set: { draft = $0 }), in: 0...359, step: 1) { editing in
                        if !editing, let draft {
                            preference.apply(Accent("hue:\(Int(draft))"))
                            self.draft = nil
                        }
                    }.tint(sample.mark).accessibilityLabel("Custom colour").accessibilityValue("\(Int(hue)) degrees")
                        .accessibilityAdjustableAction { direction in
                            let step = direction == .increment ? 1 : -1
                            preference.apply(Accent("hue:\(min(359, max(0, Int(hue) + step)))"))
                        }
                }.padding(14).card(radius: 22)
            }.padding(20)
        }.background(Theme.canvas).navigationTitle("Accent colour").navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ option: Accent, selected: Bool, custom: Bool = false) -> some View {
        HStack(spacing: 12) {
            Circle().fill(option.mark).frame(width: 24, height: 24)
            Text(custom ? "Custom colour" : option.hueName).foregroundStyle(Theme.text)
            Spacer()
            if selected { Image(systemName: "checkmark").foregroundStyle(option.ink).accessibilityHidden(true) }
        }.frame(minHeight: 48).contentShape(Rectangle())
    }
}
