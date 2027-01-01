import SwiftUI

/// What was typed into a form that isn't saved yet, kept on this phone in case iOS ends Trekk while the user looks something
/// up in another app. It belongs to the person who is signed in, and goes when the form closes: saved, cancelled or pulled down.
final class FormDraft {
    static let prefix = "trekk.formDraft."
    /// Where every form keeps its own, for when a person's data is erased.
    static let prefixes = [prefix, LoanFormDraft.prefix, "trekk.split.draft."]

    private let key: String
    private let version: String
    private let defaults: UserDefaults
    private var ended = false

    /// `record` is what the form changes. When it has changed in the meantime, such as a bill that was paid or an edit on
    /// another phone, what was typed no longer counts: saving it would undo that.
    init(_ form: String, _ id: String? = nil, of record: Any? = nil, in defaults: UserDefaults) {
        key = "\(Self.prefix)\(form).\(id ?? "new")"
        version = record.map { UUID(stable: String(describing: $0)).uuidString } ?? ""
        self.defaults = defaults
    }

    private var fields: [String: Data] {
        guard let kept = defaults.dictionary(forKey: key), kept["version"] as? String == version else { return [:] }
        return kept["fields"] as? [String: Data] ?? [:]
    }

    /// In an array, because JSON has no way to write a lone nothing.
    func value<Value: Decodable>(_ name: String) -> Value? {
        fields[name].flatMap { try? JSONDecoder().decode([Value].self, from: $0) }?.first
    }

    func keep<Value: Encodable>(_ value: Value, _ name: String) {
        guard !ended, let data = try? JSONEncoder().encode([value]) else { return }
        defaults.set(["version": version, "fields": fields.merging([name: data]) { $1 }], forKey: key)
    }

    func clear() {
        guard !ended else { return }
        ended = true
        defaults.removeObject(forKey: key)
    }
}

/// A `@State` of a form that is also written to its draft whenever it changes. Without a draft it is only a `@State`.
@MainActor @propertyWrapper struct Kept<Value: Codable & Equatable>: @MainActor DynamicProperty {
    @State private var value: Value
    private let name: String
    @State private var draft: FormDraft?

    init(_ start: Value, _ name: String, _ draft: FormDraft?) {
        _value = State(initialValue: draft?.value(name) ?? start)
        self.name = name
        _draft = State(initialValue: draft)
    }

    var wrappedValue: Value {
        get { value }
        nonmutating set {
            guard newValue != value else { return }
            value = newValue
            draft?.keep(newValue, name)
        }
    }

    var projectedValue: Binding<Value> { Binding(get: { wrappedValue }, set: { wrappedValue = $0 }) }
}

extension View {
    /// Goes on the outermost view of the form: a page pushed inside it must not end the draft.
    func ends(_ draft: FormDraft?) -> some View { onDisappear { draft?.clear() } }
}

extension DismissAction {
    func discarding(_ draft: FormDraft?) {
        draft?.clear()
        self()
    }
}
