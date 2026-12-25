package com.amiryzat.trekk

import android.content.Context
import android.net.Uri
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import com.amiryzat.trekk.domain.Username
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import java.time.OffsetDateTime
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

data class Session(val access: String, val refresh: String, val expiresAt: Long, val userId: String,
    /** Empty for an account made with a username. */
    val email: String,
    /** The name on the Google account. Null in a login kept by 0.9.15 or older, until its next refresh. */
    val name: String? = null)

sealed class CloudError(message: String) : Exception(message) {
    class Offline : CloudError("Can't reach the server. Trekk keeps working and syncs when you're back online.")
    class SignedOut : CloudError("Your login expired. Log in again to keep syncing.")
    class NotSetUp : CloudError("Google login isn't switched on for Trekk yet.")
    class NoBrowser : CloudError("Install a web browser to log in.")
    class LoginFailed : CloudError("That login didn't go through. Try again.")
    class Rejected(val status: Int, val code: String? = null) : CloudError(when (code) {
        "invalid_credentials" -> "Wrong username, email or password. No password yet? Use Google."
        "email_provider_disabled" -> "Password login isn't switched on for Trekk yet."
        "weak_password" -> "That password is too easy to guess. Try a longer one."
        "same_password" -> "That's already your password. Choose a different one."
        "reauthentication_needed" -> "Sign out, sign in again, then set the password."
        "username_taken" -> "That username is taken. Choose another one."
        "username_invalid" -> "Use 3 to 20 letters, numbers, dots or underscores."
        "too_many_tries" -> "Too many tries. Wait 15 minutes, or continue with Google."
        else -> "The server couldn't save that. Trekk will try again."
    })
}

/** Supabase over plain HTTPS: login and table access. Both constants are public by design; row level security guards the data. */
class Cloud(private val keep: (Session?) -> Unit, @Volatile var session: Session?) {
    companion object {
        const val url = "https://rnfbwkezotwdwdqletms.supabase.co"
        private const val key = "sb_publishable_z2OGiR42T0kwqVLYQFukHg_MI4GZovu"
        const val redirect = "com.amiryzat.trekk://auth/callback"
        private const val page = 500

        fun verifier() = encode(ByteArray(32).also(SecureRandom()::nextBytes))
        fun challenge(verifier: String) = encode(MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray()))
        private fun encode(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP)
        fun loginPage(verifier: String): Uri = Uri.parse("$url/auth/v1/authorize?" + query("provider" to "google", "redirect_to" to redirect,
            "code_challenge" to challenge(verifier), "code_challenge_method" to "s256", "prompt" to "select_account"))
        private fun query(vararg parts: Pair<String, String>) = parts.joinToString("&") { "${it.first}=${URLEncoder.encode(it.second, "UTF-8")}" }
    }

    fun use(new: Session?) { session = new; keep(new) }

    /** Whether a way to log in ("google", "email") is switched on in Supabase. */
    fun isOn(provider: String) = JSONObject(send("GET", "auth/v1/settings")).getJSONObject("external").optBoolean(provider)

    /** Setting a first password adds an "email" identity next to Google's. */
    /** The server says nothing about this for a Google login, so [setPassword] leaves a mark. */
    fun hasPassword(): Boolean {
        val user = JSONObject(authorized("GET", "auth/v1/user"))
        val all = user.optJSONArray("identities") ?: JSONArray()
        return user.optJSONObject("user_metadata")?.optBoolean("has_password") == true || (0 until all.length()).any { all.getJSONObject(it).optString("provider") == "email" }
    }

    fun setPassword(password: String) { authorized("PUT", "auth/v1/user", JSONObject().put("password", password).put("data", JSONObject().put("has_password", true)).toString()) }

    fun token(grant: String, body: JSONObject) = session(send("POST", "auth/v1/token?grant_type=$grant", body.toString()))

    /** "login" or "signup". Supabase only knows emails, so its function `username` does this. Answers like [token]. */
    fun usernameSession(action: String, username: String, password: String) =
        session(send("POST", "functions/v1/username", JSONObject().put("action", action).put("username", username).put("password", password).toString()))

    /** The login's reserved username. */
    fun username(): String? = JSONArray(authorized("GET", "rest/v1/usernames?select=username")).optJSONObject(0)?.getString("username")

    /** Reserves it, in place of the one before. */
    fun claim(username: String) {
        try { authorized("POST", "rest/v1/usernames?on_conflict=user_id", JSONObject().put("username", username).toString(), "resolution=merge-duplicates,return=minimal") }
        catch (e: CloudError.Rejected) { throw if (e.status == 409) CloudError.Rejected(409, "username_taken") else e }
    }

    private fun session(answer: String): Session {
        val reply = JSONObject(answer)
        val user = reply.getJSONObject("user")
        return Session(reply.getString("access_token"), reply.getString("refresh_token"),
            System.currentTimeMillis() + reply.getLong("expires_in") * 1000, user.getString("id"), user.optString("email").let { if (it.endsWith(Username.noEmail)) "" else it },
            user.optJSONObject("user_metadata")?.run { optString("full_name").ifEmpty { optString("name") } }?.ifEmpty { null })
    }

    fun logOut() {
        val old = session ?: return
        use(null)
        try { send("POST", "auth/v1/logout?scope=local", token = old.access) } catch (_: CloudError) {}
    }

    fun deleteAccount() { authorized("POST", "rest/v1/rpc/delete_my_account", "{}"); use(null) }

    /** Every row changed since [cursor], oldest first. */
    fun rows(table: String, cursor: String?): JSONArray {
        val result = JSONArray()
        // A row saved by a slower request can get an earlier time than one already seen, so look back a minute.
        var filter = cursor?.let { "(updated_at.gte.\"${OffsetDateTime.parse(it).minusSeconds(60).toInstant()}\")" }
        while (true) {
            val parts = listOfNotNull("select" to "*", "order" to "updated_at.asc,id.asc", "limit" to "$page", filter?.let { "or" to it })
            val rows = JSONArray(authorized("GET", "rest/v1/$table?" + query(*parts.toTypedArray())))
            for (i in 0 until rows.length()) result.put(rows.get(i))
            if (rows.length() < page) return result
            val last = rows.getJSONObject(rows.length() - 1)
            val at = last.getString("updated_at")
            filter = "(updated_at.gt.\"$at\",and(updated_at.eq.\"$at\",id.gt.${last.getString("id")}))"
        }
    }

    fun save(table: String, rows: List<JSONObject>) {
        authorized("POST", "rest/v1/$table?on_conflict=user_id,id", JSONArray(rows).toString(), "resolution=merge-duplicates,return=minimal")
    }

    fun markDeleted(table: String, rows: List<JSONObject>) {
        for (row in rows) {
            val body = JSONObject().put("edited_at", row.get("edited_at")).put("mutation_id", row.get("mutation_id")).put("deleted_at", row.get("edited_at"))
            authorized("PATCH", "rest/v1/$table?id=eq.${row.getString("id")}", body.toString(), "return=minimal")
        }
    }

    /** Runs on one thread, so a refresh token, which works once, is never used twice. */
    private fun authorized(method: String, path: String, body: String? = null, prefer: String? = null): String {
        var current = session ?: throw CloudError.SignedOut()
        if (current.expiresAt - System.currentTimeMillis() < 60_000) current = refresh(current)
        return try { send(method, path, body, current.access, prefer) } catch (e: CloudError.Rejected) {
            if (e.status != 401) throw e
            send(method, path, body, refresh(current).access, prefer)
        }
    }

    private fun refresh(old: Session): Session = try {
        token("refresh_token", JSONObject().put("refresh_token", old.refresh)).also(::use)
    } catch (e: CloudError.Rejected) {
        if (e.status in 400..403) { use(null); throw CloudError.SignedOut() }
        throw e
    }

    private fun send(method: String, path: String, body: String? = null, token: String? = null, prefer: String? = null): String {
        val http = URL("$url/$path").openConnection() as HttpURLConnection
        try {
            http.requestMethod = method
            http.connectTimeout = 20_000
            http.readTimeout = 20_000
            http.setRequestProperty("apikey", key)
            http.setRequestProperty("Content-Type", "application/json")
            if (token != null) http.setRequestProperty("Authorization", "Bearer $token")
            if (prefer != null) http.setRequestProperty("Prefer", prefer)
            if (body != null) { http.doOutput = true; http.outputStream.use { it.write(body.toByteArray()) } }
            else if (method == "POST") { http.doOutput = true; http.setFixedLengthStreamingMode(0); http.outputStream.close() }
            val status = http.responseCode
            if (status in 200..299) return http.inputStream.use { it.readBytes().decodeToString() }
            // 5xx and 429 are the server's trouble (or a paused project), not this data's.
            throw if (status >= 500 || status == 429 || status == 408) CloudError.Offline()
                else CloudError.Rejected(status, try { JSONObject(http.errorStream.use { it.readBytes().decodeToString() }).optString("error_code") } catch (_: Exception) { null })
        } catch (_: IOException) { throw CloudError.Offline() } finally { http.disconnect() }
    }
}

/** The login, encrypted with a key that never leaves the phone's secure hardware. */
class SessionVault(context: Context) {
    private val prefs = context.getSharedPreferences("session", Context.MODE_PRIVATE)
    private val name = "trekk.session"

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(name, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(name, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        }.generateKey()
    }

    fun save(field: String, text: String?) {
        if (text == null) return prefs.edit().remove(field).apply()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key()) }
        prefs.edit().putString(field, Base64.encodeToString(cipher.iv + cipher.doFinal(text.toByteArray()), Base64.NO_WRAP)).commit()
    }

    fun load(field: String): String? = try {
        prefs.getString(field, null)?.let { Base64.decode(it, Base64.NO_WRAP) }?.let { all ->
            val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, all, 0, 12)) }
            cipher.doFinal(all, 12, all.size - 12).decodeToString()
        }
    } catch (_: java.security.GeneralSecurityException) { null } // key lost: log in again

    fun saveSession(s: Session?) = save("login", s?.let {
        JSONObject().put("a", it.access).put("r", it.refresh).put("e", it.expiresAt).put("u", it.userId).put("m", it.email).putOpt("n", it.name).toString() })
    fun loadSession(): Session? = load("login")?.let(::JSONObject)?.let { Session(it.getString("a"), it.getString("r"), it.getLong("e"), it.getString("u"), it.getString("m"), it.optString("n").ifEmpty { null }) }
}

/** Fetch, apply, tidy, upload. The phone's own database stays the one the app reads, so a failure only means "later". */
class Sync private constructor(private val app: Context) {
    companion object {
        @Volatile private var instance: Sync? = null
        /** Signed out on purpose. The data and what waits to be uploaded stay, behind the login page, until the same person signs in
         *  again or someone chooses to remove them. An expired login doesn't set this: Trekk keeps working then. */
        fun isSignedOut(context: Context) = context.getSharedPreferences("trekk", Context.MODE_PRIVATE).getBoolean("trekk.signedOut", false)
        fun get(context: Context): Sync = instance ?: synchronized(this) { instance ?: Sync(context.applicationContext).also { instance = it } }
    }

    data class State(val email: String? = null, val name: String? = null, val busy: Boolean = false, val error: String? = null, val lastSynced: Long? = null,
        /** Records the server refused. They stay on this phone. */
        val refused: Int = 0,
        /** Someone else's login on a phone that holds data, waiting for the user's choice. */
        val switching: Session? = null, val unsaved: Int = 0, val asking: Asking? = null, val signedOut: Boolean = false) {
        /** What to call the login on screen. An account made with a username has no email. */
        val account get() = email?.ifEmpty { "Signed in with your username" }
    }

    /** The login has no username yet, or the one on this phone is someone else's. */
    data class Asking(val taken: String?)

    val state = MutableStateFlow(State(signedOut = isSignedOut(app)))
    private val store = Store.get(app)
    private val data = SyncStore(store)
    private val vault = SessionVault(app)
    val cloud = Cloud(vault::saveSession, null)
    private val worker = Executors.newSingleThreadScheduledExecutor()
    private val calls = worker.asCoroutineDispatcher()
    private var waiting: ScheduledFuture<*>? = null
    private var stuck = setOf<Pair<String, String>>()
    /** The login whose username was compared with this phone's since Trekk started. */
    private var usernameChecked: String? = null

    init {
        worker.execute {
            cloud.session = vault.loadSession()?.takeIf { it.userId == data.userId && !isSignedOut(app) }
            state.update { it.copy(email = cloud.session?.email, name = cloud.session?.name, lastSynced = data.lastSynced.takeIf { _ -> !isSignedOut(app) }, unsaved = data.waiting) }
        }
        store.onQueued = ::schedule
    }

    /** Shortly after a change, so several in a row go up together. */
    @Synchronized fun schedule() {
        waiting?.cancel(false)
        waiting = worker.schedule({ if (data.waiting > 0) run() }, 1, TimeUnit.SECONDS)
    }

    fun now() = worker.execute(::run)

    /** The other half of a transfer may be on another phone that is still uploading it. */
    fun again() { worker.schedule(::run, 30, TimeUnit.SECONDS) }

    // MARK: Account

    /** Opens nothing itself: returns the page to show, or reports why not. */
    fun startLogin(open: (Uri) -> Unit) = task {
        if (!cloud.isOn("google")) throw CloudError.NotSetUp()
        val verifier = Cloud.verifier()
        vault.save("verifier", verifier) // survives Trekk being closed while the browser is open
        open(Cloud.loginPage(verifier))
    }

    fun finishLogin(callback: Uri) {
        val code = callback.getQueryParameter("code") ?: return
        task {
            val verifier = vault.load("verifier") ?: return@task
            vault.save("verifier", null)
            val session = try { cloud.token("pkce", JSONObject().put("auth_code", code).put("code_verifier", verifier)) } catch (_: CloudError.Rejected) { throw CloudError.LoginFailed() }
            accept(session)
        }
    }

    // MARK: Password

    /** On the worker like everything else that uses the login. Null when it went through, otherwise what to tell the user. */
    private suspend fun <T> ask(block: () -> T): Result<T> = withContext(calls) { runCatching(block).onFailure { if (it is CloudError.SignedOut) fail(it) } }

    /** Null when the server can't be reached. */
    suspend fun passwordIsOn() = ask { cloud.isOn("email") }.getOrNull()
    suspend fun hasPassword() = ask { cloud.hasPassword() }
    suspend fun setPassword(password: String): String? = ask { cloud.setPassword(password) }.exceptionOrNull()?.let { (it as? CloudError)?.message ?: "Couldn't change the password. Please try again." }
    /** With a username or an email. Usernames never have an "@". */
    fun logIn(name: String, password: String) = task {
        accept(if ('@' in name) cloud.token("password", JSONObject().put("email", name.trim()).put("password", password)) else cloud.usernameSession("login", name.trim(), password))
    }

    /** A new account without Google. The caller has checked the name and the password. */
    fun signUp(username: String, password: String) = task { accept(cloud.usernameSession("signup", username, password)) }

    // MARK: Username

    /** Null when it was saved, otherwise what to tell the user. Logged in, the name is reserved before this phone shows it. */
    suspend fun saveUsername(typed: String): String? {
        val name = typed.trim()
        return ask {
            val loggedIn = cloud.session != null
            if (loggedIn || name.isNotEmpty()) Username.problem(name)?.let { return@ask it }
            if (loggedIn) cloud.claim(name)
            store.write { saveProfile(name, book.profile?.picture) }
            null
        }.getOrElse { if (it is CloudError.Offline) "Can't reach the server, so your username didn't change. Try again." else (it as? CloudError)?.message ?: "Couldn't save. Please try again." }
    }

    fun asked() = state.update { it.copy(asking = null) }

    /** Once per start and login: the reserved name is the one this phone shows. A name typed before logging in is
     *  reserved now, if it's still free. Without any, Trekk asks once. */
    private fun checkUsername() {
        val user = data.userId
        if (usernameChecked == user) return
        val shown = store.book().profile?.username
        try {
            val reserved = cloud.username()
            if (reserved != null) { if (reserved != shown) store.write { saveProfile(reserved, book.profile?.picture) } }
            else if (shown != null && Username.problem(shown) == null) cloud.claim(shown)
            else if (data.usernameAsked != user) { data.usernameAsked = user; state.update { it.copy(asking = Asking(null)) } }
        } catch (_: CloudError.Offline) { return } // tried again after the next sync
        catch (e: CloudError.Rejected) {
            if (e.code != "username_taken") return
            store.write { saveProfile(null, book.profile?.picture) }
            state.update { it.copy(asking = Asking(shown)) }
        }
        usernameChecked = user
    }

    /** Same person, or a phone never linked: continue. Anyone else replaces the data here, and is asked first only when changes would be lost. */
    fun accept(session: Session) {
        val linked = data.userId
        // The account was deleted and made again by the same person: everything goes up afresh.
        val samePerson = session.email.isNotEmpty() && data.email.equals(session.email, ignoreCase = true)
        if (linked != null && linked != session.userId && !samePerson) {
            if (!switchTo(session, onlyIfBackedUp = true)) state.update { it.copy(switching = session, unsaved = data.waiting) }
            return
        }
        if (linked != session.userId) data.link(session.userId, session.email)
        begin(session)
        sync()
    }

    private fun begin(session: Session) {
        cloud.use(session)
        stuck = emptySet()
        setSignedOut(false)
        state.update { it.copy(email = session.email, name = session.name, refused = 0, switching = null) }
    }

    fun cancelSwitch() = state.update { it.copy(switching = null) }

    /** Replaces the other person's data on this phone with the new login's. They keep their cloud copy. */
    fun confirmSwitch(session: Session) {
        cancelSwitch()
        task { switchTo(session) }
    }

    private fun switchTo(session: Session, onlyIfBackedUp: Boolean = false): Boolean {
        if (!erase(onlyIfBackedUp)) return false
        data.link(session.userId, session.email)
        begin(session)
        sync()
        data.restoreStarterCategories()
        return true
    }

    /** Signs out once everything is in the account. Returns how many changes couldn't be backed up: nobody is signed out then,
     *  unless they want to [anyway]. Those stay on this phone and go up at the next login. */
    suspend fun signOut(anyway: Boolean = false): Int = withContext(calls) {
        state.update { it.copy(busy = true) }
        try {
            if (!anyway) {
                if (data.waiting > 0) try { sync() } catch (e: Exception) { fail(e) }
                data.waiting.let { if (it > 0) return@withContext it }
            }
            logOut()
            0
        } finally { state.update { it.copy(busy = false) } }
    }

    /** On [worker] only. */
    private fun logOut() {
        setSignedOut(true) // first, so Trekk stays closed even if it is stopped right here
        usernameChecked = null
        state.update { it.copy(email = null, name = null, error = null, asking = null, lastSynced = null, unsaved = data.waiting) }
        app.getSystemService(android.app.NotificationManager::class.java).cancelAll()
        cloud.logOut()
    }

    /** The widget shows no amounts while signed out. */
    private fun setSignedOut(value: Boolean) {
        if (value == isSignedOut(app)) return
        app.getSharedPreferences("trekk", Context.MODE_PRIVATE).edit().putBoolean("trekk.signedOut", value).commit()
        state.update { it.copy(signedOut = value) }
        SpendingWidget.update(app)
    }

    /** Goes on without an account on a phone where someone signed out. Their data leaves this phone; the cloud copy stays. */
    fun startWithoutAccount(done: () -> Unit) = task {
        erase()
        data.restoreStarterCategories()
        setSignedOut(false)
        state.update { it.copy(unsaved = 0) }
        app.mainExecutor.execute(done)
    }

    private fun erase(onlyIfBackedUp: Boolean = false): Boolean {
        if (!data.eraseForSwitch(onlyIfBackedUp)) return false
        // Forms that were left open hold amounts and names too.
        app.getSharedPreferences("trekk", Context.MODE_PRIVATE).run { edit().apply { all.keys.filter { it.startsWith("trekk.loanFormDraft.") }.forEach(::remove) }.commit() }
        return true
    }

    fun deleteAccount() = task {
        cloud.deleteAccount()
        data.unlink()
        usernameChecked = null
        state.update { it.copy(email = null, name = null, lastSynced = null, asking = null) }
    }

    private fun task(block: () -> Unit) = worker.execute {
        state.update { it.copy(busy = true, error = null) }
        try { block() } catch (e: Exception) { fail(e) } finally { state.update { it.copy(busy = false) } }
    }

    // MARK: Sync

    private fun run() {
        if (cloud.session == null) { runCatching { store.write { saveDueGoals() } }; return } // tried again in a minute
        state.update { it.copy(busy = true) }
        try { sync() } catch (e: Exception) { fail(e) } finally { state.update { it.copy(busy = false) } }
    }

    private fun fail(e: Exception) {
        if (e !is CloudError) android.util.Log.e("Trekk", "Sync failed: ${e.javaClass.simpleName}") // never the data
        state.update { it.copy(error = (e as? CloudError)?.message ?: "Couldn't sync. Trekk will try again.",
            email = if (e is CloudError.SignedOut) null else it.email, name = if (e is CloudError.SignedOut) null else it.name) }
    }

    /** Only called on [worker], and nothing else changes the login, so one run never mixes two accounts. */
    fun sync() {
        val before = store.book()
        var keepUsed = false
        while (true) {
            val remote = linkedMapOf<String, JSONArray>()
            // Children first, so what a row refers to is never older than the row.
            for (kind in Kinds.all.reversed()) remote[kind.table] = cloud.rows(kind.table, data.cursor(kind.table))
            if (data.apply(remote, keepUsed)) break
            keepUsed = true
        }
        Notices.refresh(app, before, store.book())
        // Here and not before: a copy of the goal from before the other phone's change would win over it.
        store.write { saveDueGoals() }
        for (batch in data.outgoing(stuck)) for (part in batch.split(200)) upload(part)
        val now = System.currentTimeMillis()
        data.finished(now)
        data.restoreApps()
        state.update { it.copy(name = cloud.session?.name, lastSynced = now, error = null, refused = stuck.size) }
        checkUsername()
    }

    /** One bad record must not hold up the rest, so a refused batch is retried one by one. */
    private fun upload(batch: SyncStore.Batch) {
        try {
            if (batch.rows.isNotEmpty()) cloud.save(batch.table, batch.rows)
            if (batch.deletions.isNotEmpty()) cloud.markDeleted(batch.table, batch.deletions)
            data.uploaded(batch)
        } catch (e: CloudError.Rejected) {
            if (batch.size == 1) stuck = stuck + batch.keys else batch.split(1).forEach(::upload)
        }
    }
}
