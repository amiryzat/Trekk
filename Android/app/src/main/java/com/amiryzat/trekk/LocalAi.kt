package com.amiryzat.trekk

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.Base64
import com.amiryzat.trekk.domain.ProductName
import com.amiryzat.trekk.domain.*
import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.ImagePart
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.generateContentRequest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout

/**
 * Gemini Nano, the model Android runs on the phone itself (AICore). It reads what the parsers and the shop list can't:
 * the category of a shop nobody has sorted yet, and alerts in a wording Trekk doesn't know. Nothing is sent anywhere.
 * Android only lets it run while Trekk is on screen and limits how often, so it works in small batches, newest first.
 */
object LocalAi {
    enum class Status { CHECKING, UNAVAILABLE, DOWNLOADABLE, DOWNLOADING, READY }

    val status = MutableStateFlow(Status.CHECKING)
    private val model by lazy { Generation.getClient() }
    private val turn = Mutex()
    private var restUntil = 0L
    private const val batch = 8
    private const val restMs = 5 * 60_000L

    suspend fun check() {
        status.value = try {
            when (model.checkStatus()) {
                FeatureStatus.AVAILABLE -> Status.READY
                FeatureStatus.DOWNLOADABLE -> Status.DOWNLOADABLE
                FeatureStatus.DOWNLOADING -> Status.DOWNLOADING
                else -> Status.UNAVAILABLE
            }
        } catch (_: GenAiException) { Status.UNAVAILABLE }
    }

    /** Fetches the model through Android, which shares it between apps. */
    suspend fun download() {
        status.value = Status.DOWNLOADING
        try { model.download().collect { if (it is DownloadStatus.DownloadFailed) throw it.e } } catch (_: GenAiException) {}
        check()
    }

    private suspend fun ask(prompt: String, max: Int, picture: Bitmap? = null): String = withTimeout(30_000) {
        model.generateContent(
            if (picture == null) generateContentRequest(TextPart(prompt)) { temperature = 0f; topK = 1; seed = 1; maxOutputTokens = max }
            else generateContentRequest(ImagePart(picture), TextPart(prompt)) { temperature = 0f; topK = 1; seed = 1; maxOutputTokens = max })
    }.candidates.firstOrNull()?.text.orEmpty()

    /** One optional, bounded request, with the same foreground quota as categorisation. */
    suspend fun receipt(prompt: String): String? {
        if (prompt.length > 4000 || !turn.tryLock()) return null
        try {
            if (System.currentTimeMillis() < restUntil) return null
            check()
            if (status.value != Status.READY) return null
            return ask(prompt, 256)
        } catch (e: GenAiException) {
            restUntil = System.currentTimeMillis() + maxOf(restMs, e.retryDelay?.toMillis() ?: 0)
        } catch (_: TimeoutCancellationException) {
            restUntil = System.currentTimeMillis() + restMs
        } finally { turn.unlock() }
        return null
    }

    /** The category of something bought, from its picture and its name. The model says what it is; where Trekk's own words know
     *  that, they decide, and give the subcategory too. Nil when it can't tell. */
    suspend fun category(name: String, picture: String?, categories: List<Category>, shop: String = ""): CategoryPick? {
        val image = picture?.let { Base64.decode(it, Base64.DEFAULT) }?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
        if ((image == null && name.isBlank() && shop.isBlank()) || !turn.tryLock()) return null
        try {
            if (System.currentTimeMillis() < restUntil) return null
            check()
            if (status.value != Status.READY) return null
            val choices = CategoryRules.spendingChoices(categories)
            val (what, said) = AiReading.item(ask(AiReading.itemPrompt(name, choices, shop), 32, image), choices.map { it.name }) ?: return null
            return (CategoryRules.categoryName(what) ?: said)?.let { categories.pick(it, listOf(what, name, shop)) }
        } catch (e: GenAiException) {
            restUntil = System.currentTimeMillis() + maxOf(restMs, e.retryDelay?.toMillis() ?: 0)
        } catch (_: TimeoutCancellationException) {
            restUntil = System.currentTimeMillis() + restMs
        } finally { turn.unlock() }
        return null
    }

    /** A few words of a shop listing's title that say what was bought. Null when the model can't be used or adds words. */
    suspend fun productName(title: String): String? =
        if (ProductName.short(title).split(' ').size <= 3) null else receipt(ProductName.prompt(title))?.let { ProductName.accepted(it, title) }

    /** Rewords figures Trekk worked out. Null when the model is busy or its wording can't be trusted. */
    suspend fun explain(facts: List<String>): String? = turn.withLock {
        try { AiReading.explanation(ask(AiReading.explainPrompt(facts), 200), facts) }
        catch (_: GenAiException) { null } catch (_: TimeoutCancellationException) { null }
    }

    /** Sorts and reads what is waiting. Safe to call after every change: with nothing waiting it does nothing. */
    suspend fun run(context: Context, store: Store) = turn.withLock {
        if (System.currentTimeMillis() < restUntil) return@withLock
        val prefs = store.settings
        // ponytail: ids the model has answered for. Only rows it couldn't place stay relevant, so this stays small.
        val tried = prefs.getStringSet("trekk.aiTried2", null).orEmpty().toMutableSet()
        val book = store.book()
        val jobs = (book.unsorted().filter { !CategoryRules.looksLikePersonName(book.usualName(it)) } + book.unread())
            .filter { it.id !in tried }.sortedByDescending { it.occurredAt }.take(batch)
        if (jobs.isEmpty()) return@withLock
        if (status.value != Status.READY) check()
        if (status.value != Status.READY) return@withLock
        val choices = CategoryRules.spendingChoices(book.categories)
        for (t in jobs) {
            try {
                if (t.status == com.amiryzat.trekk.domain.Status.NEEDS_REVIEW) {
                    val read = AiReading.alert(ask(AiReading.alertPrompt(t.rawText!!), 48), t.rawText)
                    if (read != null) save(store) { fillReview(t.id, read) }
                } else {
                    val shop = book.displayName(t.detectedName!!)
                    val name = AiReading.category(ask(AiReading.categoryPrompt(shop, choices), 24), shop, choices.map { it.name })
                    choices.find { it.name == name }?.let { found -> save(store) { sortLogged(t.id, CategoryPick(found)) } }
                }
            } catch (e: GenAiException) {
                // Busy, over Android's limit or no longer on screen: later. Anything else is about this text.
                if (e.errorCode in setOf(GenAiException.ErrorCode.REQUEST_PROCESSING_ERROR, GenAiException.ErrorCode.RESPONSE_PROCESSING_ERROR,
                        GenAiException.ErrorCode.RESPONSE_GENERATION_ERROR, GenAiException.ErrorCode.REQUEST_TOO_LARGE, GenAiException.ErrorCode.REQUEST_TOO_SMALL)) Unit
                else { restUntil = System.currentTimeMillis() + maxOf(restMs, e.retryDelay?.toMillis() ?: 0); return@withLock }
            } catch (_: TimeoutCancellationException) { restUntil = System.currentTimeMillis() + restMs; return@withLock }
            tried += t.id
            prefs.edit().putStringSet("trekk.aiTried2", tried.toSet()).apply()
        }
    }

    /** The user's own name for a person's stall can say more than the bank's. */
    private fun Book.usualName(t: Transaction) = t.detectedName?.let { name -> displayName(name).takeIf { it != SmartName.display(name) } ?: name }

    private suspend fun save(store: Store, block: Edit.() -> Unit) = withContext(Dispatchers.IO) { store.write { block() } }
}
