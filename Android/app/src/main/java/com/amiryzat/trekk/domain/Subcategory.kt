package com.amiryzat.trekk.domain

// Port of Subcategory.swift; change both.
//
// A payment always keeps its main category in `categoryId`, and the subcategory beside it. So every total, budget and
// chart of a category includes its subcategories, once, without knowing about them.

/**
 * A finer kind inside one category, such as Fuel in Transport. It is stored in that category ([CategoryExtra.subs]). No [symbol] follows
 * the name. [archived]: removed by the user, so no longer offered, but the entries that have it still show it.
 */
data class Subcategory(val id: String, val name: String, val symbol: String? = null, val archived: Boolean? = null) : java.io.Serializable {
    val isOffered get() = archived != true
    fun symbol(category: Category) = symbol ?: CategoryRules.detailSymbol(name) ?: category.symbol

    companion object {
        /** The same on every phone for the same name in the same category. */
        fun id(key: String, category: String) = stableId("subcategory|${category.uppercase()}|$key")
    }
}

/** Something that can carry a subcategory next to its category. */
interface Subcategorised {
    /** The subcategory's name, so that the entry stays readable without its category, and in older app versions. */
    val detail: String?
    /** Null on entries from before 0.14.0: [detail] says which one it is. */
    val subcategoryId: String?
}

/** What the user chose: a category, or one of its subcategories. */
data class CategoryPick(val categoryId: String? = null, override val subcategoryId: String? = null, override val detail: String? = null) : Subcategorised, java.io.Serializable {
    constructor(category: Category, one: Subcategory? = null) : this(category.id, one?.id, one?.name)
    companion object {
        /** Nothing without a category. */
        fun of(category: String?, entry: Subcategorised?) = if (category == null) CategoryPick() else CategoryPick(category, entry?.subcategoryId, entry?.detail)
    }
}

/** Nothing without a category. */
fun TransactionExtra.with(pick: CategoryPick?) = pick?.takeIf { it.categoryId != null }.let { copy(detail = it?.detail, subcategoryId = it?.subcategoryId) }
fun RecurringExtra.with(pick: CategoryPick?) = pick?.takeIf { it.categoryId != null }.let { copy(detail = it?.detail, subcategoryId = it?.subcategoryId) }
fun SubscriptionExtra.with(pick: CategoryPick?) = pick?.takeIf { it.categoryId != null }.let { copy(detail = it?.detail, subcategoryId = it?.subcategoryId) }
/** The category with its subcategory, or neither. */
fun Transaction.with(pick: CategoryPick?) = copy(categoryId = pick?.categoryId, extra = extra.with(pick))
val Transaction.pick get() = CategoryPick.of(categoryId, extra)

fun CategoryExtra.keep(all: List<Subcategory>) =
    copy(subs = all.ifEmpty { null }, details = all.filter { it.isOffered }.map { it.name }.ifEmpty { null }, starters = CategoryRules.starterVersion)

/** Those of this category itself, without the ones that came with a newer Trekk. */
val Category.ownSubcategories: List<Subcategory> get() = joined(stored)

private val Category.stored: List<Subcategory>
    get() = extra.subs ?: extra.details.orEmpty().distinctBy(CategoryRules::normalized).map { Subcategory(Subcategory.id(CategoryRules.normalized(it), id), it) }

/**
 * All of them, the removed ones too, in the user's order. The ones a newer Trekk brings are added while reading and only
 * stored with the user's next change, so updating writes nothing and two phones can't add them twice.
 */
internal val Category.workedOut: List<Subcategory>
    get() {
        val all = stored
        if (all.none { it.isOffered }) return joined(all)
        val had = extra.starters ?: 0
        val category = CategoryRules.categoryKey(name)
        val new = (if (had < 1) CategoryRules.newDetails[category].orEmpty() else emptyList()) + (if (had < 4) CategoryRules.laterDetails[category].orEmpty() else emptyList())
        return new.fold(all) { list, name ->
            val key = CategoryRules.normalized(name)
            if (list.any { CategoryRules.normalized(it.name) == key }) list else list + Subcategory(freeId(key, list), name)
        }.let(::joined)
    }

/**
 * With those that became one ([CategoryRules.merged]) in the place of the first. The old ones are put away like removed ones, so
 * what the user adds again later stays. One whose old ones were all removed doesn't come.
 */
private fun Category.joined(stored: List<Subcategory>): List<Subcategory> {
    val all = stored.toMutableList()
    if ((extra.starters ?: 0) < 3) for ((old, new) in CategoryRules.renamed[CategoryRules.categoryKey(name)].orEmpty()) {
        if (all.none { CategoryRules.normalized(it.name) == CategoryRules.normalized(new) }) all.replaceAll { if (CategoryRules.normalized(it.name) == old) it.copy(name = new) else it }
    }
    val merged = CategoryRules.merged[CategoryRules.categoryKey(name)]
    if ((extra.starters ?: 0) >= 2 || merged == null) return all
    val keys = all.mapTo(mutableListOf()) { CategoryRules.normalized(it.name) }
    for ((name, old) in merged) {
        val found = keys.indices.filter { keys[it] in old }
        if (found.none { all[it].isOffered }) continue
        for (index in found) all[index] = all[index].copy(archived = true)
        val key = CategoryRules.normalized(name)
        val index = keys.indexOf(key)
        if (index >= 0) all[index] = all[index].copy(archived = null) else {
            all.add(found[0], Subcategory(freeId(key, all), name))
            keys.add(found[0], key)
        }
    }
    val dropped = CategoryRules.dropped[CategoryRules.categoryKey(name)].orEmpty()
    for (index in keys.indices) if (keys[index] in dropped) all[index] = all[index].copy(archived = true)
    return all
}

/** The ones to choose from. */
val Category.choices get() = subcategories.filter { it.isOffered }

/** An old name can still belong to one that was renamed. */
private fun Category.freeId(key: String, all: List<Subcategory>): String {
    var free = Subcategory.id(key, id)
    while (all.any { it.id == free }) free = stableId(free.uppercase())
    return free
}

/**
 * The subcategory of an entry in this category: by its id, else by its name. One that became part of another is that one, and
 * one that isn't here any more is still named.
 */
fun Category.subcategory(entry: Subcategorised?): Subcategory? {
    val all = subcategories
    val one = subcategory(entry, all)
    if (one == null || one.isOffered) return one
    val key = CategoryRules.normalized(CategoryRules.mergedName(one.name, CategoryRules.categoryKey(name)) ?: return one)
    return all.find { it.isOffered && CategoryRules.normalized(it.name) == key } ?: one
}

private fun Category.subcategory(entry: Subcategorised?, all: List<Subcategory>): Subcategory? {
    val name = entry?.detail.orEmpty().trim()
    if (entry == null || (entry.subcategoryId == null && name.isEmpty())) return null
    fun named(name: String) = CategoryRules.normalized(name).let { key -> all.filter { CategoryRules.normalized(it.name) == key }.minByOrNull { !it.isOffered } }
    all.find { it.id == entry.subcategoryId }?.let { return if (it.isOffered) it else named(it.name) }
    if (name.isEmpty()) return null
    val old = Subcategory.id(CategoryRules.normalized(name), id)
    return named(name) ?: all.find { it.id == old } ?: Subcategory(entry.subcategoryId ?: old, name, archived = true)
}

/** The name and icon of what was chosen: the subcategory, or the category itself. */
fun Category.label(entry: Subcategorised?) = subcategory(entry)?.name ?: name
fun Category.symbol(entry: Subcategorised?) = subcategory(entry)?.symbol(this) ?: symbol

/** A line of the category's page. No [id]: it is new. */
data class SubcategoryLine(val id: String?, val name: String, val symbol: String? = null) : java.io.Serializable

/**
 * What the editor's lines make of them. A line without an id is new, or brings back a removed one of that name. What is
 * left out is put away, not forgotten.
 */
fun Category.subcategories(lines: List<SubcategoryLine>): List<Subcategory> {
    val old = subcategories
    val result = mutableListOf<Subcategory>()
    val names = mutableSetOf<String>()
    val taken = lines.mapNotNullTo(mutableSetOf()) { it.id }
    for (line in lines) {
        val name = line.name.trim()
        val key = CategoryRules.normalized(name)
        if (name.isEmpty() || !names.add(key)) continue
        val before = if (line.id == null) old.find { it.id !in taken && CategoryRules.normalized(it.name) == key } else null
        val id = line.id ?: before?.id ?: freeId(key, old + result)
        taken += id
        result += Subcategory(id, name, line.symbol ?: before?.symbol)
    }
    return result + old.filter { one -> result.none { it.id == one.id } }.map { it.copy(archived = true) }
}

/** With the subcategories of a category this one takes the place of, without those it already has. */
fun Category.takeIn(old: Category): Category {
    val all = old.subcategories.fold(subcategories) { all, one ->
        val key = CategoryRules.normalized(CategoryRules.mergedName(one.name, CategoryRules.categoryKey(name)) ?: one.name)
        val same = all.find { CategoryRules.normalized(it.name) == key }
        if (same == null) all + one else if (one.isOffered && !same.isOffered) all.map { if (it.id == same.id) it.copy(archived = null) else it } else all
    }
    return copy(extra = extra.keep(all))
}

/** Where an entry of that category belongs here. */
fun Category.pick(entry: Subcategorised?, old: Category, home: String?): CategoryPick {
    val one = old.subcategory(entry)
    val key = CategoryRules.normalized((if (one == null) home else CategoryRules.mergedName(one.name, CategoryRules.categoryKey(name)) ?: one.name) ?: return CategoryPick(this))
    return CategoryPick(this, subcategories.find { CategoryRules.normalized(it.name) == key } ?: one)
}

/** By the name a rule or a file uses. One of the categories that Life & Entertainment took the place of is found in there. */
fun List<Category>.pick(name: String, detail: String = ""): CategoryPick? {
    val key = CategoryRules.categoryKey(name)
    fun main(key: String) = filter { CategoryRules.categoryKey(it.name) == key }.minWithOrNull(CategoryRules.preferred)
    main(key)?.let { return CategoryPick(it, it.subcategory(CategoryPick(detail = detail.ifEmpty { null }))) }
    if (key !in CategoryRules.grouped) return null
    val life = main(CategoryRules.categoryKey(CategoryRules.life)) ?: return null
    val one = life.subcategory(CategoryPick(detail = detail.ifEmpty { CategoryRules.grouped[key] }))
    return CategoryPick(life, one.takeIf { detail.isNotEmpty() || it?.isOffered != false })
}

/** [pick], with the subcategory that the first of [texts] points to, if the user still has it. */
fun List<Category>.pick(name: String, texts: List<String?>): CategoryPick? = pick(name)?.let { detailed(it, name, texts) }

fun List<Category>.detailed(pick: CategoryPick, name: String, texts: List<String?>): CategoryPick {
    val detail = texts.firstNotNullOfOrNull { CategoryRules.detailName(it, name) } ?: return pick
    val category = find { it.id == pick.categoryId } ?: return pick
    val one = category.subcategories.find { it.isOffered && CategoryRules.normalized(it.name) == CategoryRules.normalized(detail) } ?: return pick
    return CategoryPick(category, one)
}
