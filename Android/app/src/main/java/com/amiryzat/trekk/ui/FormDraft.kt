package com.amiryzat.trekk.ui

import android.content.SharedPreferences
import android.util.Base64
import androidx.compose.runtime.*
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.core.content.edit
import com.amiryzat.trekk.domain.stableId
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.ObjectInputStream
import java.io.ObjectOutputStream

/**
 * Port of FormDraft.swift. What was typed into a form that isn't saved yet, kept on this phone in case Android ends Trekk while the user looks
 * something up in another app. It is in the settings of the person who is signed in, and goes when the page closes ([Ui.close]).
 * [record] is what the form changes. When it has changed in the meantime, what was typed no longer counts: saving it would undo that.
 */
class FormDraft(private val prefs: SharedPreferences, form: String, id: String? = null, record: Any? = null) {
    private val key = "$PREFIX$form.${id ?: "new"}"
    private val version = record?.let { stableId(it.toString()) }.orEmpty()
    private val fields = HashMap<String, Any?>()
    private var ended = false

    init {
        // Written by another version of Trekk: start fresh.
        val kept = runCatching { ObjectInputStream(ByteArrayInputStream(Base64.decode(prefs.getString(key, null)!!, Base64.NO_WRAP))).use { it.readObject() } as Map<*, *> }.getOrNull()
        if (kept != null && kept[VERSION] == version && isFresh(kept[AT] as? Long)) for ((name, value) in kept) if (name != VERSION && name != AT) fields[name as String] = value
    }

    operator fun contains(name: String) = name in fields
    operator fun get(name: String) = fields[name]

    fun write(name: String, value: Any?) {
        if (ended) return
        fields[name] = value
        val bytes = ByteArrayOutputStream()
        ObjectOutputStream(bytes).use { it.writeObject(HashMap(fields).apply { put(VERSION, version); put(AT, System.currentTimeMillis()) }) }
        prefs.edit { putString(key, Base64.encodeToString(bytes.toByteArray(), Base64.NO_WRAP)) }
    }

    fun clear() {
        if (ended) return
        ended = true
        prefs.edit { remove(key) }
    }

    companion object {
        private const val PREFIX = "trekk.formDraft."
        private const val VERSION = "\u0000version"
        private const val AT = "\u0000at"
        /** Long enough to look something up in another app. What is older was given up, and would only be in the way in a new form. */
        fun isFresh(at: Long?) = at != null && kotlin.math.abs(System.currentTimeMillis() - at) < 3_600_000
        /** Where every form keeps its own, for when a person's data is erased. */
        val prefixes = listOf(PREFIX, "trekk.loanFormDraft.", "trekk.billForm.")
    }
}

/** The draft of the form on this page, which ends with the page. */
@Composable
fun rememberDraft(form: String, id: String? = null, record: Any? = null): FormDraft {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    return remember { FormDraft(ui.settings, form, id, record).also { draft -> screen?.endDraft = draft::clear } }
}

/** A remembered state that is also written to the draft whenever it changes. Without a draft it is only remembered. What it holds must be Serializable. */
@Composable
fun <T> FormDraft?.keep(name: String, start: () -> T): MutableState<T> = remember { Kept(this, name, start) }

@Composable
fun <T> FormDraft?.keepList(name: String, start: () -> List<T>): SnapshotStateList<T> {
    @Suppress("UNCHECKED_CAST")
    val list = remember { (if (this != null && name in this) this[name] as List<T> else start()).toMutableStateList() }
    val now = list.toList()
    val first = remember { now }
    LaunchedEffect(now) { if (now != first || this@keepList != null && name in this@keepList) this@keepList?.write(name, ArrayList(now)) }
    return list
}

private class Kept<T>(private val draft: FormDraft?, private val name: String, start: () -> T) : MutableState<T> {
    @Suppress("UNCHECKED_CAST")
    private val state = mutableStateOf(if (draft != null && name in draft) draft[name] as T else start())
    override var value: T
        get() = state.value
        set(value) { if (value != state.value) { state.value = value; draft?.write(name, value) } }
    override fun component1() = value
    override fun component2(): (T) -> Unit = { value = it }
}
