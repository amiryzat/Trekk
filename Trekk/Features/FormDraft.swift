import SwiftUI

/// What was typed into a form that isn't saved yet, kept on this phone in case iOS ends Trekk while the user looks something
/// up in another app. It belongs to the person who is signed in, and goes when the form closes: saved, cancelled or pulled down.
@MainActor final class FormDraft {
    nonisolated static let prefix = "trekk.formDraft."
    /// Where every form keeps its own, for when a person's data is erased.
    nonisolated static let prefixes = [prefix, LoanFormDraft.prefix, "trekk.split.draft."]

    /// How often a form was closed since Trekk started. One that was open before that can't write its draft any more, however
    /// late its last change arrives, and whichever copy of it iOS still holds.
    private static var closings: [String: Int] = [:]
    private static func place(_ key: String, _ defaults: UserDefaults) -> String { "\(ObjectIdentifier(defaults).hashValue) \(key)" }
    static func turn(_ key: String, _ defaults: UserDefaults) -> Int { closings[place(key, defaults), default: 0] }
    static func close(_ key: String, _ defaults: UserDefaults) {
        closings[place(key, defaults), default: 0] += 1
        defaults.removeObject(forKey: key)
    }

    /// Long enough to look something up in another app. What is older was given up, and would only be in the way in a new form.
    nonisolated static func isFresh(_ kept: [String: Any]) -> Bool {
        (kept["at"] as? Date).map { abs($0.timeIntervalSinceNow) < 3600 } ?? false
    }

    private let key: String
    private let version: String
    private let defaults: UserDefaults
    private let turn: Int
    /// What is stored belongs to this form: recent when it opened, or written by it.
    private var isOurs = false

    /// `record` is what the form changes. When it has changed in the meantime, such as a bill that was paid or an edit on
    /// another phone, what was typed no longer counts: saving it would undo that.
    init(_ form: String, _ id: String? = nil, of record: Any? = nil, in defaults: UserDefaults) {
        key = "\(Self.prefix)\(form).\(id ?? "new")"
        version = record.map { UUID(stable: String(describing: $0)).uuidString } ?? ""
        self.defaults = defaults
        turn = Self.turn(key, defaults)
        isOurs = defaults.dictionary(forKey: key).map(Self.isFresh) ?? false
    }

    private var isOpen: Bool { turn == Self.turn(key, defaults) }

    private var fields: [String: Data] {
        guard isOurs, let kept = defaults.dictionary(forKey: key), kept["version"] as? String == version else { return [:] }
        return kept["fields"] as? [String: Data] ?? [:]
    }

    /// In an array, because JSON has no way to write a lone nothing.
    func value<Value: Decodable>(_ name: String) -> Value? {
        fields[name].flatMap { try? JSONDecoder().decode([Value].self, from: $0) }?.first
    }

    func keep<Value: Encodable>(_ value: Value, _ name: String) {
        guard isOpen, let data = try? JSONEncoder().encode([value]) else { return }
        defaults.set(["version": version, "at": Date.now, "fields": fields.merging([name: data]) { $1 }], forKey: key)
        isOurs = true
    }

    func clear() {
        if isOpen { Self.close(key, defaults) }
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
    @MainActor func discarding(_ draft: FormDraft?) {
        draft?.clear()
        self()
    }
}
