import Foundation
import SwiftData

/// What a payment's merchant or person is called: the user's own name for it, else what `SmartName` makes of the detected one.
/// Rows follow by themselves (`tidyNames`) until the user names one. The same rules as Android's `NamesRepository.kt`; change both.
extension Repository {
    func learnedNames() throws -> [LearnedName] { try items(LearnedName.self) }

    func displayName(for detected: String) throws -> String {
        let id = LearnedName.id(for: detected)
        return try learnedNames().first { $0.id == id }?.name ?? SmartName.display(detected)
    }

    /// The name of a payment that a bank, Apple Pay or a file named.
    func named(_ detected: String?, _ extra: TransactionExtra? = nil) throws -> (merchant: String?, extra: TransactionExtra) {
        var extra = extra ?? TransactionExtra()
        guard let detected = clean(detected) else { return (nil, extra) }
        extra.detected = detected
        return (try displayName(for: detected), extra)
    }

    /// Two halves became one transfer, which carries the name of the outgoing one.
    func takeName(of t: Transaction, for model: TransactionModel) throws {
        var details = model.details
        details.detected = t.detectedName
        details.renamed = t.extra.renamed
        model.merchant = t.extra.renamed == true ? t.merchant : try t.detectedName.map(displayName)
        model.extraData = details.stored
    }

    /// The name the user gives a row. For a detected one Trekk remembers it for the next payments too, unless it isn't `learning`.
    /// Doesn't save. True when `tidyNames` has other rows to rename afterwards.
    @discardableResult
    func rename(_ model: TransactionModel, to name: String?, learning: Bool = true) throws -> Bool {
        let name = clean(name)
        guard name != model.merchant else { return false }
        model.merchant = name
        var details = model.details
        defer { model.extraData = details.stored }
        guard let detected = details.detected else {
            if [.notification, .wallet, .csv].contains(TransactionSource(rawValue: model.sourceRaw)) { details.renamed = true }
            return false
        }
        details.renamed = true
        guard learning, let name else { return false }
        if name == SmartName.display(detected) { details.renamed = nil }
        return try learn(name, for: detected)
    }

    /// From the list of learned names.
    func changeLearnedName(_ learned: LearnedName, to name: String) throws {
        guard let name = clean(name) else { throw RepositoryError.invalidName(.empty) }
        _ = try learn(name, for: learned.original)
        try commit()
        try tidyNames()
    }

    /// Rows that followed these get Trekk's own name again. Those the user named stay.
    func forgetLearnedNames(_ ids: Set<UUID>) throws {
        for model in try context.fetch(FetchDescriptor<ItemModel>()) where ids.contains(model.id) { context.delete(model) }
        try commit()
        try tidyNames()
    }

    private func learn(_ name: String, for detected: String) throws -> Bool {
        let id = LearnedName.id(for: detected)
        let old = try learnedNames().first { $0.id == id }
        guard old?.name != name else { return false }
        if name == SmartName.display(detected) {
            guard old != nil else { return false }
            for model in try context.fetch(FetchDescriptor<ItemModel>(predicate: #Predicate { $0.id == id })) { context.delete(model) }
            return true
        }
        try put(LearnedName(id: id, original: detected, name: name))
        // Rows the user gave the old name themselves move along: it is the same name, changed.
        if let old {
            for model in try allTransactionModels() where model.merchant == old.name {
                guard model.details.renamed == true, let theirs = model.details.detected, LearnedName.id(for: theirs) == id else { continue }
                model.merchant = name
                model.updatedAt = now()
            }
        }
        return true
    }

    /// Gives every detected row that the user hasn't named the name it should have now. Every phone works this out for itself,
    /// so it is saved without an upload and without counting as an edit.
    func tidyNames() throws {
        guard !context.hasChanges else { return }
        let learned = Dictionary(try learnedNames().map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        var names: [String: String] = [:]
        let models = try allTransactionModels()
        // Rows from before Trekk kept the detected name (build 137). Unless it is surely the bank's text, it is the user's.
        func isAutomatic(_ model: TransactionModel) -> Bool { [.notification, .wallet].contains(TransactionSource(rawValue: model.sourceRaw)) }
        func isUntouched(_ model: TransactionModel) -> Bool { isAutomatic(model) && (model.updatedAt == model.createdAt || model.categoryIsAutomatic == true) }
        let older = models.filter { $0.merchant != nil && $0.sourceRaw != TransactionSource.manual.rawValue }.filter { $0.details.detected == nil && $0.details.renamed != true }
        let surely = Set(older.filter(isUntouched).compactMap(\.merchant))
        for model in older {
            guard let merchant = model.merchant, isUntouched(model) || SmartName.looksDetected(merchant) || (isAutomatic(model) && surely.contains(merchant)) else { continue }
            var details = model.details
            details.detected = merchant
            model.extraData = details.stored
        }
        for model in models where model.extraData != nil {
            let details = model.details
            guard details.renamed != true, let detected = details.detected else { continue }
            let name = names[detected] ?? learned[LearnedName.id(for: detected)] ?? SmartName.display(detected)
            names[detected] = name
            if model.merchant != name { model.merchant = name }
        }
        guard context.hasChanges else { return }
        do { try context.save() } catch { context.rollback(); throw error }
    }
}
