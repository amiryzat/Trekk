import Foundation

// Ported to Subcategory.kt; change both.
//
// A payment always keeps its main category in `categoryID`, and the subcategory beside it. So every total, budget and
// chart of a category includes its subcategories, once, without knowing about them.

/// A finer kind inside one category, such as Fuel in Transport. It is stored in that category (`CategoryExtra.subs`).
struct Subcategory: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    /// Nil follows the name.
    var symbol: String?
    /// Removed by the user: no longer offered, but the entries that have it still show it.
    var archived: Bool?

    var isOffered: Bool { archived != true }

    /// The same on every phone for the same name in the same category.
    static func id(_ key: String, in category: UUID) -> UUID { UUID(stable: "subcategory|\(category.uuidString)|\(key)") }

    func symbol(in category: Category) -> String { symbol ?? CategoryRules.detailSymbol(for: name) ?? category.displaySymbol }
}

/// Something that can carry a subcategory next to its category.
protocol Subcategorised {
    /// The subcategory's name, so that the entry stays readable without its category, and in older app versions.
    var detail: String? { get set }
    /// Nil on entries from before build 144: `detail` says which one it is.
    var subcategoryID: UUID? { get set }
}

/// What the user chose: a category, or one of its subcategories.
struct CategoryPick: Codable, Hashable, Sendable, Subcategorised {
    var categoryID: UUID?
    var subcategoryID: UUID?
    var detail: String?

    init(main category: UUID? = nil) { categoryID = category }
    init(_ category: UUID?, _ entry: some Subcategorised) {
        guard let category else { return }
        (categoryID, subcategoryID, detail) = (category, entry.subcategoryID, entry.detail)
    }
    init(_ category: Category, _ subcategory: Subcategory? = nil) {
        (categoryID, subcategoryID, detail) = (category.id, subcategory?.id, subcategory?.name)
    }
}

extension Subcategorised {
    /// Nothing without a category.
    mutating func take(_ pick: CategoryPick?) {
        let pick = pick?.categoryID == nil ? nil : pick
        (subcategoryID, detail) = (pick?.subcategoryID, pick?.detail)
    }
}

extension CategoryExtra {
    mutating func keep(_ all: [Subcategory]) {
        subs = all.isEmpty ? nil : all
        let names = all.filter(\.isOffered).map(\.name)
        details = names.isEmpty ? nil : names
        starters = CategoryRules.starterVersion
    }
}

extension Category {
    /// Those of this category itself, without the ones that came with a newer Trekk.
    var ownSubcategories: [Subcategory] { joined(stored) }

    private var stored: [Subcategory] {
        if let subs = extra.subs { return subs }
        var known = Set<String>()
        return (extra.details ?? []).compactMap { name in
            let key = CategoryRules.normalizedName(name)
            return known.insert(key).inserted ? Subcategory(id: Subcategory.id(key, in: id), name: name) : nil
        }
    }

    /// All of them, the removed ones too, in the user's order. The ones a newer Trekk brings are added while reading and only
    /// stored with the user's next change, so updating writes nothing and two phones can't add them twice.
    var subcategories: [Subcategory] {
        var all = stored
        let had = extra.starters ?? 0, category = CategoryRules.categoryKey(name)
        guard all.contains(where: \.isOffered) else { return joined(all) }
        for name in (had < 1 ? CategoryRules.newDetails[category] ?? [] : []) + (had < 4 ? CategoryRules.laterDetails[category] ?? [] : []) {
            let key = CategoryRules.normalizedName(name)
            guard !all.contains(where: { CategoryRules.normalizedName($0.name) == key }) else { continue }
            all.append(Subcategory(id: freeID(key, in: all), name: name))
        }
        return joined(all)
    }

    /// With those that became one (`CategoryRules.merged`) in the place of the first. The old ones are put away like removed ones, so
    /// what the user adds again later stays. One whose old ones were all removed doesn't come.
    private func joined(_ all: [Subcategory]) -> [Subcategory] {
        var all = all
        if extra.starters ?? 0 < 3, let renamed = CategoryRules.renamed[CategoryRules.categoryKey(name)] {
            for index in all.indices {
                guard let new = renamed[CategoryRules.normalizedName(all[index].name)] else { continue }
                let key = CategoryRules.normalizedName(new)
                if !all.contains(where: { CategoryRules.normalizedName($0.name) == key }) { all[index].name = new }
            }
        }
        guard extra.starters ?? 0 < 2, let merged = CategoryRules.merged[CategoryRules.categoryKey(name)] else { return all }
        var keys = all.map { CategoryRules.normalizedName($0.name) }
        for (name, old) in merged {
            let found = keys.indices.filter { old.contains(keys[$0]) }, key = CategoryRules.normalizedName(name)
            guard found.contains(where: { all[$0].isOffered }) else { continue }
            for index in found { all[index].archived = true }
            if let index = keys.firstIndex(of: key) { all[index].archived = nil } else {
                all.insert(Subcategory(id: freeID(key, in: all), name: name), at: found[0])
                keys.insert(key, at: found[0])
            }
        }
        let dropped = CategoryRules.dropped[CategoryRules.categoryKey(name)] ?? []
        for index in keys.indices where dropped.contains(keys[index]) { all[index].archived = true }
        return all
    }

    /// The ones to choose from.
    var choices: [Subcategory] { subcategories.filter(\.isOffered) }

    /// An old name can still belong to one that was renamed.
    private func freeID(_ key: String, in all: [Subcategory]) -> UUID {
        var free = Subcategory.id(key, in: id)
        while all.contains(where: { $0.id == free }) { free = UUID(stable: free.uuidString) }
        return free
    }

    /// The subcategory of an entry in this category: by its id, else by its name. One that became part of another is that one, and
    /// one that isn't here any more is still named.
    func subcategory(of entry: some Subcategorised) -> Subcategory? {
        let all = subcategories
        guard let one = subcategory(of: entry, in: all) else { return nil }
        guard !one.isOffered, let name = CategoryRules.mergedName(of: one.name, in: CategoryRules.categoryKey(name)) else { return one }
        let key = CategoryRules.normalizedName(name)
        return all.first { $0.isOffered && CategoryRules.normalizedName($0.name) == key } ?? one
    }

    private func subcategory(of entry: some Subcategorised, in all: [Subcategory]) -> Subcategory? {
        let name = (entry.detail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard entry.subcategoryID != nil || !name.isEmpty else { return nil }
        func named(_ name: String) -> [Subcategory] {
            let key = CategoryRules.normalizedName(name)
            return all.filter { CategoryRules.normalizedName($0.name) == key }.sorted { $0.isOffered && !$1.isOffered }
        }
        if let id = entry.subcategoryID, let found = all.first(where: { $0.id == id }) {
            return found.isOffered ? found : named(found.name).first
        }
        guard !name.isEmpty else { return nil }
        let old = Subcategory.id(CategoryRules.normalizedName(name), in: id)
        return named(name).first ?? all.first { $0.id == old } ?? Subcategory(id: entry.subcategoryID ?? old, name: name, archived: true)
    }

    /// The name and icon of what was chosen: the subcategory, or the category itself.
    func label(of entry: some Subcategorised) -> String { subcategory(of: entry)?.name ?? name }
    func symbol(of entry: some Subcategorised) -> String { subcategory(of: entry)?.symbol(in: self) ?? displaySymbol }

    /// Takes in the subcategories of a category this one takes the place of, without those it already has.
    mutating func takeIn(_ old: Category) {
        var all = subcategories
        for one in old.subcategories {
            let key = CategoryRules.normalizedName(CategoryRules.mergedName(of: one.name, in: CategoryRules.categoryKey(name)) ?? one.name)
            if let same = all.firstIndex(where: { CategoryRules.normalizedName($0.name) == key }) {
                if one.isOffered, !all[same].isOffered { all[same].archived = nil }
            } else { all.append(one) }
        }
        extra.keep(all)
    }

    /// Where an entry of that category belongs here.
    func pick(_ entry: some Subcategorised, from old: Category, home: String?) -> CategoryPick {
        let one = old.subcategory(of: entry)
        guard let name = one.map({ CategoryRules.mergedName(of: $0.name, in: CategoryRules.categoryKey(self.name)) ?? $0.name }) ?? home else { return CategoryPick(self) }
        let key = CategoryRules.normalizedName(name)
        return CategoryPick(self, subcategories.first { CategoryRules.normalizedName($0.name) == key } ?? one)
    }

    /// What the editor's lines make of them. A line without an id is new, or brings back a removed one of that name. What is
    /// left out is put away, not forgotten.
    func subcategories(from lines: [(id: UUID?, name: String, symbol: String?)]) -> [Subcategory] {
        let old = subcategories
        var result: [Subcategory] = [], names = Set<String>(), taken = Set(lines.compactMap(\.id))
        for line in lines {
            let name = line.name.trimmingCharacters(in: .whitespacesAndNewlines), key = CategoryRules.normalizedName(name)
            guard !name.isEmpty, names.insert(key).inserted else { continue }
            let before = line.id == nil ? old.first { !taken.contains($0.id) && CategoryRules.normalizedName($0.name) == key } : nil
            let id = line.id ?? before?.id ?? freeID(key, in: old + result)
            taken.insert(id)
            result.append(Subcategory(id: id, name: name, symbol: line.symbol ?? before?.symbol))
        }
        return result + old.filter { one in !result.contains { $0.id == one.id } }.map { var one = $0; one.archived = true; return one }
    }
}

extension [Category] {
    /// `pick(named:)`, with the subcategory that the first of `texts` points to, if the user still has it.
    func pick(named name: String, from texts: [String?]) -> CategoryPick? {
        guard let pick = pick(named: name) else { return nil }
        return detailed(pick, named: name, from: texts)
    }

    func detailed(_ pick: CategoryPick, named name: String, from texts: [String?]) -> CategoryPick {
        guard let detail = texts.lazy.compactMap({ CategoryRules.detailName(for: $0, in: name) }).first,
              let category = first(where: { $0.id == pick.categoryID }),
              let one = category.subcategories.first(where: { $0.isOffered && CategoryRules.normalizedName($0.name) == CategoryRules.normalizedName(detail) })
        else { return pick }
        return CategoryPick(category, one)
    }

    /// By the name a rule or a file uses. One of the categories that Life & Entertainment took the place of is found in there.
    func pick(named name: String, detail: String = "") -> CategoryPick? {
        let key = CategoryRules.categoryKey(name)
        func main(_ key: String) -> Category? { filter { CategoryRules.categoryKey($0.name) == key }.min { CategoryRules.prefers($0, over: $1) } }
        var entry = CategoryPick()
        entry.detail = detail.isEmpty ? nil : detail
        if let found = main(key) { return CategoryPick(found, found.subcategory(of: entry)) }
        guard let group = CategoryRules.grouped.first(where: { $0.key == key }), let life = main(CategoryRules.categoryKey(CategoryRules.life)) else { return nil }
        entry.detail = detail.isEmpty ? group.home : detail
        let one = life.subcategory(of: entry)
        return CategoryPick(life, detail.isEmpty && one?.isOffered == false ? nil : one)
    }
}
