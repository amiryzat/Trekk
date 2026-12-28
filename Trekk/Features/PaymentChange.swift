import SwiftData
import SwiftUI

// How lists, totals and charts change when a payment is added, edited or deleted: all at once, in one movement, and only
// when they can be seen. Android does it in `Layer` (Ui.kt) and `gliding` (Moving.kt).

/// Holds what the pages show from the moment a payment is saved until the form in front of them is gone. The payment itself is
/// saved at once. It used to arrive behind the form, so the chart and the list had moved before anybody could see them.
@MainActor @Observable final class PaymentChange {
    static let shared = PaymentChange()
    private(set) var isHeld = false
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Called just before each save (`Repository.willSave`), so no form has to think of it.
    func willSave(_ context: ModelContext) {
        guard (context.insertedModelsArray + context.changedModelsArray + context.deletedModelsArray).contains(where: { $0 is TransactionModel }) else { return }
        isHeld = true
        task?.cancel()
        task = Task {
            let form = Self.form
            // Without a form the next frame is enough: by then SwiftData has reported all its changes. A form needs a moment to start closing.
            for step in 0..<90 {
                guard (try? await Task.sleep(for: .milliseconds(16))) != nil else { return }
                guard let form, !Self.isGone(form), step < 4 || form.isBeingDismissed else { break }
            }
            Self.show { isHeld = false }
        }
    }

    /// Everything that follows from it moves together.
    static func show(_ change: () -> Void) {
        var movement = SwiftUI.Transaction(animation: UIAccessibility.isReduceMotionEnabled ? nil : .snappy(duration: 0.5))
        movement.isPaymentChange = true
        withTransaction(movement, change)
    }

    /// The sheet in front, if there is one. A question over it doesn't count.
    private static var form: UIViewController? {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        var front = window?.rootViewController
        while let next = front?.presentedViewController, !(next is UIAlertController) { front = next }
        return front === window?.rootViewController ? nil : front
    }

    /// Down far enough to see the page behind it.
    private static func isGone(_ form: UIViewController) -> Bool {
        guard let window = form.viewIfLoaded?.window else { return true }
        guard form.isBeingDismissed, let layer = form.view.layer.presentation(), let screen = window.layer.presentation() else { return false }
        return layer.convert(layer.bounds.origin, to: screen).y > screen.bounds.height * 0.92
    }
}

extension EnvironmentValues {
    /// Nil on a page that is open. On the others a number that changes when they may work out their figures again.
    @Entry var tabRest: Int?
}

/// What a page shows. One behind another tab or page keeps its figures until a change has come to rest: every tab that was opened
/// once used to be built again in the very frames in which a deleted payment should glide away.
@MainActor final class Resting<Value> {
    private var last: (rest: Int?, value: Value)?
    private let change: PaymentChange

    init(_ change: PaymentChange = .shared) { self.change = change }

    func value(_ rest: Int?, _ make: () -> Value) -> Value {
        if change.isHeld, let last { return last.value }
        if let rest, let last, last.rest == nil || last.rest == rest {
            self.last?.rest = rest
            return last.value
        }
        let value = make()
        last = (rest, value)
        return value
    }
}

/// The payments as plain values, read from the database again only when one has changed. Reading a thousand of them took longer than
/// everything else a page does, and it happened at every drawing: a tap on a filter waited for it, and its movement began with a jerk.
@MainActor @Observable final class PaymentValues {
    @ObservationIgnored private var models: [TransactionModel] = []
    @ObservationIgnored private var values: [Transaction]?
    /// Nothing but this tells a page that a payment has changed: the page doesn't read the models itself when the values are still good.
    private var changes = 0

    func of(_ models: [TransactionModel]) -> [Transaction] {
        _ = changes
        if let values, models.count == self.models.count, zip(models, self.models).allSatisfy({ $0 === $1 }) { return values }
        let values = withObservationTracking { models.map(\.value) } onChange: { [weak self] in
            // Called just before the change, so the values are read later, when a page asks.
            if Thread.isMainThread { MainActor.assumeIsolated { self?.forget() } } else { Task { @MainActor in self?.forget() } }
        }
        self.models = models
        self.values = values
        return values
    }

    private func forget() {
        values = nil
        changes += 1
    }
}

/// The payments, as the page may show them now. Every page takes them from here, never from a `@Query` of its own.
@MainActor @propertyWrapper struct Payments: @MainActor DynamicProperty {
    @Query private var models: [TransactionModel]
    @Environment(\.tabRest) private var rest
    @State private var resting = Resting<[Transaction]>()
    @State private var values = PaymentValues()

    init() {}
    init(_ query: Query<TransactionModel, [TransactionModel]>) { _models = query }

    var wrappedValue: [Transaction] { resting.value(rest) { values.of(models) } }
}

private struct PaymentChangeKey: TransactionKey { static let defaultValue = false }

extension SwiftUI.Transaction {
    var isPaymentChange: Bool {
        get { self[PaymentChangeKey.self] }
        set { self[PaymentChangeKey.self] = newValue }
    }
}

extension View {
    /// A chart that glides when payments change, and is there at once for another filter or period.
    /// The group keeps its place moving with the card around it, or the chart is ahead of its own mask and words and looks cut off.
    func glidesWithPayments() -> some View { transaction { if !$0.isPaymentChange { $0.animation = nil } }.geometryGroup() }
}

/// The figures of a drawn chart, halfway between the old and the new ones. What is missing counts as nothing.
struct Figures<Key: Hashable & Sendable>: VectorArithmetic {
    var values: [Key: Double] = [:]

    subscript(_ key: Key) -> Double { values[key] ?? 0 }

    static var zero: Self { Self() }
    static func + (a: Self, b: Self) -> Self { Self(values: a.values.merging(b.values, uniquingKeysWith: +)) }
    static func - (a: Self, b: Self) -> Self { Self(values: a.values.merging(b.values.mapValues { -$0 }, uniquingKeysWith: +)) }
    static func == (a: Self, b: Self) -> Bool { a.values == b.values }
    mutating func scale(by factor: Double) { values = values.mapValues { $0 * factor } }
    var magnitudeSquared: Double { values.values.reduce(0) { $0 + $1 * $1 } }
}
