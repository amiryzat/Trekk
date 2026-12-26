import SwiftUI

/// The page that asks for the code from an email, without its button.
struct CodePage: View {
    let address: String
    /// Said instead when only a link was sent. There is no code to type then.
    var words: String?
    let problem: String?
    @Binding var code: String
    @Binding var stage: CodeField.Stage
    let onFull: () -> Void
    /// Off while the pill still says Verifying: a mistake is said when the boxes turn red.
    @State private var isOpen = true

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "envelope")
                .font(.system(size: 28))
                .foregroundStyle(Theme.text)
                .frame(width: 72, height: 72)
                .card(radius: 20)
                .padding(.top, 12)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("Check your inbox").font(Theme.font(.title2, weight: .bold)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                (words.map { Text($0) } ?? Text("Enter the 6-digit code sent to\n\(Text(address).foregroundStyle(Theme.text).fontWeight(.medium))"))
                    .font(Theme.font(.body))
                    .foregroundStyle(Theme.muted)
            }
            if words == nil { CodeField(code: $code, stage: $stage, isAnswered: $isOpen, onFull: onFull).padding(.vertical, 8) }
            if let problem, isOpen { Text(problem).font(Theme.font(.subheadline)).foregroundStyle(Theme.error).transition(.opacity) }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }
}

struct ResendLine: View {
    let secondsLeft: Int
    let action: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text("Didn't get it?").foregroundStyle(Theme.text)
            if secondsLeft > 0 {
                Text("Resend in \(WaitingCode.clock(secondsLeft))").foregroundStyle(Theme.muted).monospacedDigit()
            } else {
                Button(action: action) { Text("Resend").fontWeight(.semibold).frame(minHeight: 44).contentShape(.rect) }
                    .buttonStyle(.press)
                    .foregroundStyle(Theme.apricot)
            }
        }
        .font(Theme.font(.subheadline))
        .frame(minHeight: 44)
    }
}

/// Six boxes for a code. A ring moves along as digits rise into them. When the last one is in, the boxes flow together into
/// "Verifying", which turns green, or opens again in red and lets the digits fall out.
/// The real text field lies invisible on top, so pasting, the code offered by iOS and VoiceOver work as in any other.
struct CodeField: View {
    enum Stage { case typing, checking, right, wrong }
    private enum Form { case boxes, wide, drop, pill }

    @Binding var code: String
    @Binding var stage: Stage
    @Binding var isAnswered: Bool
    let onFull: () -> Void
    /// What the boxes show. The code itself is emptied at once after a mistake, these fall out one by one.
    @State private var digits: [Character] = []
    @State private var form = Form.boxes
    @State private var isRed = false
    @State private var isGreen = false
    @State private var playing: [Task<Void, Error>] = []
    @State private var room: CGFloat = 354
    @ScaledMetric private var pillWidth: CGFloat = 156
    @FocusState private var isTyping: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let boxFill = Theme.text.opacity(0.1)
    private let height: CGFloat = 60, inset: CGFloat = 5, gap: CGFloat = 7
    private var box: CGFloat { min(46, (room - 2 * inset - 5 * gap) / 6) }
    private var boxHeight: CGFloat { height - 2 * inset }
    private var isOpen: Bool { form == .boxes || form == .wide }
    private var spread: CGFloat { form == .boxes ? 1 : form == .wide ? 1.08 : 0.2 }
    private var width: CGFloat {
        switch form {
        case .boxes, .wide: 2 * inset + box + 5 * (box + gap) * spread
        case .drop: 88
        case .pill: pillWidth
        }
    }

    var body: some View {
        ZStack {
            Capsule().fill(Theme.card).overlay { Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5) }.frame(width: width, height: height)
            ForEach(0..<6, id: \.self) { number in
                shape(number).fill(isRed ? AnyShapeStyle(Theme.error.opacity(0.16)) : AnyShapeStyle(Self.boxFill))
                    .overlay {
                        if number < digits.count {
                            Text(String(digits[number]))
                                .font(Theme.font(.title3, weight: .semibold))
                                .foregroundStyle(isRed ? Theme.error : Theme.text)
                                .transition(.modifier(active: Sunk(isSunk: true), identity: Sunk(isSunk: false)))
                        }
                    }
                    .frame(width: box, height: boxHeight)
                    .geometryGroup()  // or a digit that is still rising runs ahead of its box
                    .offset(x: place(number))
            }
            .modifier(Faded(isFaded: !isOpen))
            if isTyping, form == .boxes, !isRed, digits.count < 6 { ring }
            pill
            TextField("Code", text: $code, prompt: Text(verbatim: ""))
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .foregroundStyle(.clear)
                .tint(.clear)
                .multilineTextAlignment(.center)
                .focused($isTyping)
                .accessibilityLabel("Code")
                .frame(maxWidth: .infinity, minHeight: height)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .contentShape(.rect)
        .onTapGesture { isTyping = true }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
        .onChange(of: code, initial: true) { _, typed in take(typed) }
        .onChange(of: stage) { _, stage in play(stage) }
        .sensoryFeedback(trigger: stage) { _, stage in stage == .right ? .success : stage == .wrong ? .error : nil }
    }

    /// The outer boxes follow the round ends.
    private func shape(_ number: Int) -> UnevenRoundedRectangle {
        let start = number == 0 ? boxHeight / 2 : 13, end = number == 5 ? boxHeight / 2 : 13
        return UnevenRoundedRectangle(topLeadingRadius: start, bottomLeadingRadius: start, bottomTrailingRadius: end, topTrailingRadius: end)
    }

    private func place(_ number: Int) -> CGFloat { (CGFloat(number) - 2.5) * (box + gap) * spread }

    private var ring: some View {
        shape(digits.count)
            .strokeBorder(Theme.controlAccent, lineWidth: 2)
            .overlay {
                TimelineView(.periodic(from: .now, by: 0.55)) { time in
                    Capsule().fill(Theme.controlAccent).frame(width: 2, height: 20)
                        .opacity(Int(time.date.timeIntervalSinceReferenceDate / 0.55).isMultiple(of: 2) ? 1 : 0)
                }
            }
            .frame(width: box, height: boxHeight)
            .offset(x: place(digits.count))
            .transition(.opacity)
    }

    private var pill: some View {
        HStack(spacing: 8) {
            ZStack {
                if isGreen { Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).transition(.scale(scale: 0.4).combined(with: .opacity)) }
                else if form == .pill { Spinner().transition(.opacity) }
            }
            .frame(width: 16, height: 16)
            HStack(spacing: 0) {
                Text("Verif")
                Text(isGreen ? "ied" : "ying").id(isGreen).transition(.modifier(active: Faded(isFaded: true), identity: Faded(isFaded: false)))
            }
        }
        .font(Theme.font(.headline, weight: .semibold))
        .fixedSize()
        .geometryGroup()
        .foregroundStyle(isGreen ? .white : Theme.text)
        .frame(width: max(0, (form == .pill ? width : 88) - 2 * inset), height: boxHeight)
        .background(isGreen ? Color(hex: 0x168A42) : Self.boxFill, in: .capsule)
        .modifier(Faded(isFaded: form != .pill))
    }

    // MARK: Moving

    private func move(_ animation: Animation, _ change: () -> Void) { withAnimation(reduceMotion ? nil : animation, change) }

    private func take(_ typed: String) {
        let clean = WaitingCode.digits(typed)
        guard clean == typed else { return code = clean }
        if stage == .wrong, !clean.isEmpty { stage = .typing }  // the next try doesn't wait for the last one to be cleared
        guard stage == .typing else { return }
        move(.spring(duration: 0.3, bounce: 0.15)) { digits = Array(clean) }
        if clean.count == WaitingCode.length { onFull() }
    }

    private func play(_ stage: Stage) {
        if stage == .typing {
            playing.forEach { $0.cancel() }
            playing = []
            isAnswered = true
            return move(.smooth(duration: 0.25)) { form = .boxes; isRed = false; isGreen = false; digits = Array(code) }
        }
        // A quick answer waits until the boxes have closed.
        let before = playing.last
        if stage == .checking { isAnswered = false }
        playing.append(Task {
            try await before?.value
            switch stage {
            case .typing: break
            case .checking:
                try await Task.sleep(for: .milliseconds(160))  // the last digit is seen first
                move(.smooth(duration: 0.2)) { form = .drop }
                try await Task.sleep(for: .milliseconds(170))
                move(.spring(duration: 0.35, bounce: 0.25)) { form = .pill }
                try await Task.sleep(for: .milliseconds(450))
            case .right:
                move(.smooth(duration: 0.35)) { isGreen = true }
                AccessibilityNotification.Announcement("Verified").post()
            case .wrong:
                isRed = true
                move(.smooth(duration: 0.14)) { form = .drop }
                try await Task.sleep(for: .milliseconds(120))
                move(.spring(duration: 0.3, bounce: 0.2)) { form = .wide; isAnswered = true }
                try await Task.sleep(for: .milliseconds(420))
                move(.spring(duration: 0.35, bounce: 0.2)) { form = .boxes }
                while !digits.isEmpty {
                    move(.easeIn(duration: 0.18)) { _ = digits.removeLast() }
                    try await Task.sleep(for: .milliseconds(45))
                }
                try await Task.sleep(for: .milliseconds(150))
                move(.smooth(duration: 0.25)) { isRed = false }
            }
        })
    }

    /// Long enough to see it before the page goes on.
    static func show(_ stage: Stage, in binding: Binding<Stage>) async {
        binding.wrappedValue = stage
        try? await Task.sleep(for: .milliseconds(1500))
    }
}

private struct Spinner: View {
    var body: some View {
        TimelineView(.animation) { time in
            Circle().trim(from: 0, to: 0.7).stroke(Theme.text, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) * 400))
        }
        .frame(width: 13, height: 13)
    }
}

private struct Faded: ViewModifier {
    let isFaded: Bool
    func body(content: Content) -> some View { content.blur(radius: isFaded ? 8 : 0).opacity(isFaded ? 0 : 1) }
}

private struct Sunk: ViewModifier {
    let isSunk: Bool
    func body(content: Content) -> some View { content.offset(y: isSunk ? 14 : 0).blur(radius: isSunk ? 4 : 0).opacity(isSunk ? 0 : 1) }
}
