package com.amiryzat.trekk

import android.content.Context
import android.net.Uri
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import com.amiryzat.trekk.domain.EmailAddress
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
    val name: String? = null,
    /** The address typed at sign-up, while nobody has proven whose it is. It signs in and is shown, nothing more. */
    val typedEmail: String? = null,
    /** As it was at this login, and not stored. Only for someone who forgot their password, to say whether they create one or change it. */
    val hasPassword: Boolean = false)

sealed class CloudError(message: String) : Exception(message) {
    class Offline : CloudError("Can't reach the server. Trekk keeps working and syncs when you're back online.")
    class SignedOut : CloudError("Your login expired. Sign in again to keep syncing.")
    class NotSetUp : CloudError("Google login isn't switched on for Trekk yet.")
    class NoBrowser : CloudError("Install a web browser to log in.")
    class LoginFailed : CloudError("That login didn't go through. Try again.")
    class BrowserFailed : CloudError("Google couldn't sign you in. Try again.")
    class Rejected(val status: Int, val code: String? = null) : CloudError(explain(code) ?: "The server couldn't save that. Trekk will try again.")

    companion object {
        /** What the login server means by its `error_code`. Null for one Trekk doesn't know. */
        fun explain(code: String?) = when (code) {
            "invalid_credentials" -> "Wrong username, email or password."
            "email_provider_disabled" -> "Password login isn't switched on for Trekk yet."
            "weak_password" -> "That password is too easy to guess. Choose another one."
            "same_password" -> "That's already your password. Choose a different one."
            "reauthentication_needed" -> "Sign out, sign in again, then set the password."
            "username_taken" -> "That username is taken. Choose another one."
            "username_invalid" -> "Use 3 to 20 letters, numbers, dots or underscores."
            "too_many_tries" -> "Too many tries. Wait 15 minutes, or sign in with Google."
            "otp_expired" -> "That code is wrong or has expired."
            "over_email_send_rate_limit" -> "Too many emails for now. Try again in a while."
            "over_request_rate_limit" -> "Too many tries. Wait a few minutes."
            "email_address_invalid" -> "That email address doesn't work. Check it."
            "email_address_not_authorized" -> "Trekk can't send emails yet."
            "email_exists" -> "This email already has an account. Sign in instead."
            // The account signs in with Google and has no password yet. The server says "google" beside another answer.
            "google_email" -> "This email already has an account that signs in with Google. Continue with Google instead."
            "google_no_password" -> "This account signs in with Google and has no password yet. Continue with Google, or create one with Forgot password."
            "reset_unverified" -> "This email isn't verified, so it can't reset the password."
            "reset_unknown" -> "No Trekk account has this email."
            "identity_already_exists" -> "That account is already connected to another Trekk account. Sign in with it instead."
            "single_identity_not_deletable" -> "That's your only way to sign in."
            "manual_linking_disabled" -> "Connecting accounts isn't switched on yet."
            else -> null
        }
    }
}

/** What people can sign in with. Everything here stays off until it is switched on at the server. */
data class LoginOptions(val emailCodes: Boolean = false, val linking: Boolean = false, val apple: Boolean = false)

/** The login as the server knows it. */
data class LoginInfo(val identities: List<Identity>,
    /** The server doesn't say when a Google login also has a password, so `setPassword` leaves a mark. */
    val hasPassword: Boolean) {
    data class Identity(val id: String, val provider: String)

    fun has(provider: String) = identities.any { it.provider == provider }

    /** Never the last way in. Codes only count while they can be sent. */
    fun canDisconnect(provider: String, emailCodes: Boolean) =
        has(provider) && (hasPassword || emailCodes && has("email") || identities.any { it.provider != provider && it.provider != "email" })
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
        fun loginPage(provider: String, verifier: String): Uri = Uri.parse("$url/auth/v1/authorize?" + browserQuery(provider, verifier))
        private fun browserQuery(provider: String, verifier: String) = query("provider" to provider, "redirect_to" to redirect,
            "code_challenge" to challenge(verifier), "code_challenge_method" to "s256") + if (provider == "google") "&prompt=select_account" else ""
        private fun query(vararg parts: Pair<String, String>) = parts.joinToString("&") { "${it.first}=${URLEncoder.encode(it.second, "UTF-8")}" }
    }

    fun use(new: Session?) { session = new; keep(new) }

    /** The ways to log in that are switched on in Supabase: "google", "apple", and "email" for passwords and codes. */
    fun providers(): JSONObject = JSONObject(send("GET", "auth/v1/settings")).getJSONObject("external")
    fun isOn(provider: String) = providers().optBoolean(provider)

    /** What the owner switched on in the table `login_options`. Readable without a login. Apple comes from [providers]. */
    fun options(): LoginOptions = JSONArray(send("GET", "rest/v1/login_options?select=email_codes,linking")).optJSONObject(0)
        .let { LoginOptions(it?.optBoolean("email_codes") == true, it?.optBoolean("linking") == true) }

    fun info(login: Session? = null): LoginInfo {
        val user = JSONObject(authorized("GET", "auth/v1/user", login = login))
        val all = user.optJSONArray("identities") ?: JSONArray()
        return LoginInfo((0 until all.length()).map { all.getJSONObject(it) }.map { LoginInfo.Identity(it.optString("identity_id"), it.getString("provider")) },
            user.optJSONObject("user_metadata")?.opt("has_password") == true)
    }

    /** The server also ends the logins on the user's other phones. [login] is one that isn't in use yet. */
    fun setPassword(password: String, login: Session? = null) {
        authorized("PUT", "auth/v1/user", JSONObject().put("password", password).put("data", JSONObject().put("has_password", true)).toString(), login = login)
    }

    /** The server answers the same whether or not the address has an account. Makes one for a new address. */
    fun sendCode(email: String) { send("POST", "auth/v1/otp", JSONObject().put("email", email).put("create_user", true).toString()) }

    /** Supabase says nothing when no email goes out, so Trekk's own function is asked first. Throws the reason.
     *  Mails a code and a link back into Trekk, which only works with this [verifier]. Never makes an account. */
    fun sendReset(email: String, verifier: String) {
        send("POST", "functions/v1/username", JSONObject().put("action", "reset").put("email", email).toString())
        send("POST", "auth/v1/recover?" + query("redirect_to" to redirect), JSONObject().put("email", email).put("code_challenge", challenge(verifier)).put("code_challenge_method", "s256").toString())
    }

    fun verify(code: String, email: String, recovering: Boolean = false) = session(verify(if (recovering) "recovery" else "email", code, email))
    private fun verify(type: String, code: String, email: String) = send("POST", "auth/v1/verify", JSONObject().put("type", type).put("email", email).put("token", code).toString())

    /** Sends one code to the old address and one to the new one. */
    fun changeEmail(email: String) { authorized("PUT", "auth/v1/user", JSONObject().put("email", email).toString()) }

    /** Null after the first of the two codes. */
    fun verifyChange(code: String, email: String): Session? = verify("email_change", code, email).let { if (JSONObject(it).has("access_token")) session(it) else null }

    /** Supabase's function `account`, for what its own calls can't do. See supabase/functions/account. */
    fun account(action: String, proof: Session? = null) { authorized("POST", "functions/v1/account", JSONObject().put("action", action).putOpt("proof", proof?.access).toString()) }

    /** The page that adds a Google or Apple account to the login in use. */
    fun connectPage(provider: String, verifier: String): Uri =
        Uri.parse(JSONObject(authorized("GET", "auth/v1/user/identities/authorize?" + browserQuery(provider, verifier) + "&skip_http_redirect=true")).getString("url"))

    fun disconnect(identity: LoginInfo.Identity) { authorized("DELETE", "auth/v1/user/identities/${identity.id}") }

    /** Fetches the login again, for example after its address changed. */
    fun renew() { refresh(session ?: throw CloudError.SignedOut()) }

    fun token(grant: String, body: JSONObject) = session(send("POST", "auth/v1/token?grant_type=$grant", body.toString()))

    /** "login", with a username or an email, or "signup". Supabase only knows proven emails, so its function `username` does
     *  this. Answers like [token]. */
    fun usernameSession(action: String, username: String, password: String, email: String? = null) =
        session(send("POST", "functions/v1/username", JSONObject().put("action", action).put("username", username).put("password", password).putOpt("email", email).toString()))

    /** Throws when this address already has an account, and says how that one signs in. */
    fun checkIsFree(email: String) {
        val answer = JSONObject(send("POST", "functions/v1/username", JSONObject().put("action", "email").put("email", email).toString()))
        if (!answer.getBoolean("free")) throw CloudError.Rejected(400, if (answer.optBoolean("google")) "google_email" else "email_exists")
    }

    /** The login's reserved username. */
    fun username(login: Session? = null): String? = JSONArray(authorized("GET", "rest/v1/usernames?select=username", login = login)).optJSONObject(0)?.getString("username")

    /** Null when the server won't say. Saving the name decides. */
    fun isFree(username: String, login: Session?): Boolean? = authorized("POST", "rest/v1/rpc/username_is_free", JSONObject().put("name", username).toString(), login = login).trim().toBooleanStrictOrNull()

    /** Reserves it, in place of the one before. */
    fun claim(username: String, login: Session? = null) {
        try { authorized("POST", "rest/v1/usernames?on_conflict=user_id", JSONObject().put("username", username).toString(), "resolution=merge-duplicates,return=minimal", login) }
        catch (e: CloudError.Rejected) { throw if (e.status == 409) CloudError.Rejected(409, "username_taken") else e }
    }

    private fun session(answer: String): Session {
        val reply = JSONObject(answer)
        val user = reply.getJSONObject("user")
        val email = user.optString("email")
        val proven = !email.endsWith(Username.noEmail)
        return Session(reply.getString("access_token"), reply.getString("refresh_token"),
            System.currentTimeMillis() + reply.getLong("expires_in") * 1000, user.getString("id"), if (proven) email else "",
            user.optJSONObject("user_metadata")?.run { optString("full_name").ifEmpty { optString("name") } }?.ifEmpty { null },
            if (proven) null else user.optJSONObject("user_metadata")?.optString("typed_email")?.ifEmpty { null },
            user.optJSONObject("user_metadata")?.opt("has_password") == true)
    }

    fun logOut() {
        val old = session ?: return
        use(null)
        end(old)
    }

    /** On this phone only. Without a connection it runs out by itself. */
    fun end(login: Session) { try { send("POST", "auth/v1/logout?scope=local", token = login.access) } catch (_: CloudError) {} }

    fun deleteAccount() { authorized("POST", "rest/v1/rpc/delete_my_account", "{}"); use(null) }

    /** Every row changed since [cursor], oldest first. */
    /** [photoSeen]: leave out the QR's photo unless it changed after that. It is large, and the look back would fetch it every minute. */
    fun rows(table: String, cursor: String?, photoSeen: String? = null): JSONArray {
        val result = JSONArray()
        // A row saved by a slower request can get an earlier time than one already seen, so look back a minute.
        var filter = cursor?.let { "(updated_at.gte.\"${OffsetDateTime.parse(it).minusSeconds(60).toInstant()}\")" }
        while (true) {
            val parts = listOfNotNull("select" to "*", "order" to "updated_at.asc,id.asc", "limit" to "$page", filter?.let { "or" to it },
                photoSeen?.let { "and" to "(or(kind.neq.qrPhoto,updated_at.gt.\"$it\"))" })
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

    /** Runs on one thread, so a refresh token, which works once, is never used twice.
     *  [login] is a fresh one that isn't kept yet, such as before someone new has chosen a username. */
    private fun authorized(method: String, path: String, body: String? = null, prefer: String? = null, login: Session? = null): String {
        if (login != null) return send(method, path, body, login.access, prefer)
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
        throw if (e.status == 429) CloudError.Offline() else e // not the user's doing: sync just tries again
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
            // 5xx and an unexplained 429 are the server's trouble (or a paused project), not this data's.
            if (status >= 500 || status == 408) throw CloudError.Offline()
            val code = try { JSONObject(http.errorStream.use { it.readBytes().decodeToString() }).run { optString("error_code").let { if (it == "invalid_credentials" && optBoolean("google")) "google_no_password" else it } } } catch (_: Exception) { null }
            throw if (status == 429 && CloudError.explain(code) == null) CloudError.Offline() else CloudError.Rejected(status, code)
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
        JSONObject().put("a", it.access).put("r", it.refresh).put("e", it.expiresAt).put("u", it.userId).put("m", it.email).putOpt("n", it.name).putOpt("t", it.typedEmail).toString() })
    fun loadSession(): Session? = load("login")?.let(::JSONObject)?.let { Session(it.getString("a"), it.getString("r"), it.getLong("e"), it.getString("u"), it.getString("m"), it.optString("n").ifEmpty { null }, it.optString("t").ifEmpty { null }) }
}

/** Fetch, apply, tidy, upload. The phone's own database stays the one the app reads, so a failure only means "later". */
class Sync private constructor(private val app: Context) {
    companion object {
        @Volatile private var instance: Sync? = null
        /** Signed out on purpose. The data and what waits to be uploaded stay, behind the login page, until the same person signs in
         *  again. An expired login doesn't set this: Trekk keeps working then. */
        fun isSignedOut(context: Context) = context.getSharedPreferences("trekk", Context.MODE_PRIVATE).getBoolean("trekk.signedOut", false)
        fun get(context: Context): Sync = instance ?: synchronized(this) { instance ?: Sync(context.applicationContext).also { instance = it } }
    }

    data class State(val email: String? = null, val name: String? = null, /** See [Session.typedEmail]. */ val typedEmail: String? = null, val busy: Boolean = false, val error: String? = null, val lastSynced: Long? = null,
        /** Records the server refused. They stay on this phone. */
        val refused: Int = 0,
        /** Changes that wait to be uploaded. */
        val unsaved: Int = 0, val asking: Asking? = null, val signedOut: Boolean = false,
        /** The open space belongs to an account, also while its login has expired. */
        val linked: Boolean = false,
        /** The login was made just now, so there is nothing to wait for. */
        val registered: Boolean = false,
        /** The server's last answer, also while offline. [passwords] is null until it has answered. */
        val options: LoginOptions = LoginOptions(), val passwords: Boolean? = null,
        /** Goes up when the browser came back from connecting an account. */
        val connected: Int = 0,
        /** What this phone still holds from before anyone signed in. */
        val guest: Guest? = null,
        /** The user just signed in on top of that and hasn't said yet whether it comes along. */
        val offering: Boolean = false,
        /** Someone opened the link in a reset email. */
        val reset: Reset? = null) {
        /** Trekk is closed: signed out, nobody here yet, or a login without a username. An expired login leaves it open. */
        val needsSignIn get() = signedOut || !linked || asking != null
        /** What to call the login on screen. */
        val account get() = email?.ifEmpty { typedEmail ?: "Signed in with your username" }
    }

    /** The records of space [id], with this many payments. */
    data class Guest(val id: String, val payments: Int)

    /** [problem] says why the link didn't work. Without one, a new password can be chosen. */
    data class Reset(val email: String, val problem: String? = null)

    /** The login has no username yet, or the one on this phone is someone else's. */
    data class Asking(val taken: String?)

    private val prefs = app.getSharedPreferences("trekk", Context.MODE_PRIVATE)
    val state = MutableStateFlow(SyncStore(Store.get(app)).let { State(signedOut = isSignedOut(app), linked = it.userId != null,
        asking = it.askingUsername?.takeIf { _ -> it.userId != null && !isSignedOut(app) }?.let { taken -> Asking(taken.ifEmpty { null }) }, options = LoginOptions(prefs.getBoolean("trekk.login.emailCodes", false), prefs.getBoolean("trekk.login.linking", false), prefs.getBoolean("trekk.login.apple", false))) })
    /** The open space. It only changes on [worker], where everything here runs, so a pass always ends in the space it began in
     *  and a request never goes out with the login of whoever came after. */
    private val store get() = Store.get(app)
    private val data get() = SyncStore(store)
    private val vault = SessionVault(app)
    val cloud = Cloud(::keep, null)
    private val worker = Executors.newSingleThreadScheduledExecutor()
    private val calls = worker.asCoroutineDispatcher()
    private var waiting: ScheduledFuture<*>? = null
    private var stuck = setOf<Pair<String, String>>()
    /** The login whose username was compared with this phone's since Trekk started. */
    private var usernameChecked: String? = null

    init {
        worker.execute {
            cloud.session = vault.loadSession()?.takeIf { it.userId == data.userId && !isSignedOut(app) }
            state.update { it.copy(email = cloud.session?.email, name = cloud.session?.name, typedEmail = cloud.session?.typedEmail, asking = it.asking.takeIf { cloud.session != null }, lastSynced = data.lastSynced.takeIf { _ -> !isSignedOut(app) }, unsaved = data.waiting) }
            store.onQueued = ::schedule
            findGuest()
        }
    }

    /** Shortly after a change, so several in a row go up together. */
    @Synchronized fun schedule() {
        waiting?.cancel(false)
        waiting = worker.schedule({ if (data.waiting > 0) run() }, 1, TimeUnit.SECONDS)
    }

    fun now() = worker.execute(::run)

    /** One pass, waited for: a reminder must know what the other phone says. A slow network isn't waited out. */
    fun nowAndWait() { runCatching { worker.submit(Runnable { run() }).get(8, TimeUnit.SECONDS) } }

    /** The other half of a transfer may be on another phone that is still uploading it. */
    fun again() { worker.schedule(::run, 30, TimeUnit.SECONDS) }

    /** Every new or refreshed login passes here. Its address can change on another phone. [accept] compares it, so it must
     *  never be an old one that someone else can register by now. */
    private fun keep(session: Session?) {
        vault.saveSession(session)
        if (session == null || session.userId != data.userId) return
        data.email = session.email
        state.update { if (it.email == null) it else it.copy(email = session.email, name = session.name, typedEmail = session.typedEmail) }
    }

    // MARK: Account

    fun checkOptions() = worker.execute {
        runCatching { cloud.providers() }.onSuccess { on ->
            prefs.edit().putBoolean("trekk.login.apple", on.optBoolean("apple")).apply()
            state.update { it.copy(passwords = on.optBoolean("email"), options = it.options.copy(apple = on.optBoolean("apple"))) }
        }
        runCatching { cloud.options() }.onSuccess { new ->
            prefs.edit().putBoolean("trekk.login.emailCodes", new.emailCodes).putBoolean("trekk.login.linking", new.linking).apply()
            state.update { it.copy(options = new.copy(apple = it.options.apple)) }
        }
    }

    /** Opens nothing itself: returns the page to show, or reports why not. */
    fun startLogin(provider: String, open: (Uri) -> Unit) = task {
        if (!cloud.isOn(provider)) throw CloudError.NotSetUp()
        val verifier = Cloud.verifier()
        open(Cloud.loginPage(provider, verifier).also { remember(verifier, null) })
    }

    /** Adds a Google or Apple account to this login. Comes back through [finishLogin] too. */
    fun startConnecting(provider: String, open: (Uri) -> Unit) = task {
        val verifier = Cloud.verifier()
        open(cloud.connectPage(provider, verifier).also { remember(verifier, provider) })
    }

    /** Survives Trekk being closed while the browser is open. */
    private fun remember(verifier: String?, connecting: String?) { vault.save("verifier", verifier); vault.save("connecting", connecting) }

    fun finishLogin(callback: Uri) = task {
        val verifier = vault.load("verifier")
        val connecting = vault.load("connecting")
        // Supabase puts what went wrong in the query, after the "#", or in both.
        val parts = listOfNotNull(callback, callback.fragment?.let { Uri.parse("?${callback.encodedFragment}") })
        fun value(name: String) = parts.firstNotNullOfOrNull { it.getQueryParameter(name) }
        val code = value("code")
        val reason = value("error_code") ?: value("error")
        val resetting = sentCode?.recovering == true && vault.load("reset") != null
        // The same address serves the browser and the link in a reset email. Without either waiting, nobody asked for this.
        if (resetting && (verifier == null || reason == "otp_expired")) return@task finishReset(code, reason)
        if (verifier == null) return@task
        remember(null, null)
        if (code == null) {
            if (reason == null || reason == "access_denied") return@task // cancelled
            throw if (CloudError.explain(reason) != null) CloudError.Rejected(400, reason) else CloudError.BrowserFailed()
        }
        val session = try { cloud.token("pkce", JSONObject().put("auth_code", code).put("code_verifier", verifier)) } catch (_: CloudError.Rejected) {
            // The browser was left without an answer, and this is the link in the email after all.
            if (resetting) return@task finishReset(code, null)
            throw CloudError.LoginFailed()
        }
        if (connecting == null) return@task accept(session)
        if (session.userId != data.userId || cloud.session == null) throw CloudError.BrowserFailed()
        cloud.use(session)
        try { if (connecting == "google") { cloud.account("adopt_google"); if (session.email.isEmpty()) cloud.renew() } } // also refuses an address that is someone else's
        finally { state.update { it.copy(connected = it.connected + 1) } }
    }

    /** The link in a reset email. Whoever is signed in stays signed in. */
    private fun finishReset(code: String?, reason: String?) {
        val email = sentCode?.email ?: return
        val verifier = vault.load("reset") ?: return
        if (code == null && reason == null) return
        val problem = try {
            if (code == null) throw CloudError.Rejected(400, reason)
            unfinished = cloud.token("pkce", JSONObject().put("auth_code", code).put("code_verifier", verifier))
            forgetCode()
            null
        } catch (e: CloudError.Offline) { e.message }
        // It may be the link of an earlier email, so the newest one must still work.
        catch (_: CloudError.Rejected) { "That link has expired or was already used. Send a new one." }
        state.update { it.copy(reset = Reset(email, problem)) }
    }

    /** The reset pages were left. */
    fun closeReset() = state.update { it.copy(reset = null) }

    // MARK: Password

    /** On the worker like everything else that uses the login. Null when it went through, otherwise what to tell the user. */
    private suspend fun <T> ask(block: () -> T): Result<T> = withContext(calls) { runCatching(block).onFailure { if (it is CloudError.SignedOut) fail(it) } }

    private suspend fun problem(block: () -> Unit) = ask(block).exceptionOrNull()?.let(::words)
    private fun words(e: Throwable) = (e as? CloudError)?.message ?: "Something went wrong. Please try again."

    suspend fun setPassword(password: String): String? = problem { cloud.setPassword(password) }
    /** With a username or an email. */
    fun logIn(name: String, password: String) = task { accept(cloud.usernameSession("login", name.trim(), password)) }

    /** A new account without Google, while no codes can be sent. The caller has checked everything. The email signs in from now
     *  on, but isn't proven: only a code makes it the login's own address ([addEmail]). */
    fun signUp(username: String, password: String, email: String) = task { accept(cloud.usernameSession("signup", username, password, EmailAddress.clean(email)), new = true) }

    /** Null when an account can still be made with it. */
    suspend fun checkIsFree(email: String) = problem { cloud.checkIsFree(EmailAddress.clean(email)) }

    // MARK: Codes by email

    /** Where a code or a reset email went, so coming back from the mail app opens that page: ten minutes for a code, an hour
     *  for a reset. Never the code. */
    data class SentCode(val email: String, val recovering: Boolean, val at: Long)
    val sentCode: SentCode? get() = prefs.getString("trekk.login.sent", null)?.let(::JSONObject)?.let { SentCode(it.getString("email"), it.getBoolean("recovering"), it.getLong("at")) }
        ?.takeIf { System.currentTimeMillis() - it.at in 0..if (it.recovering) 3_600_000 else 600_000 }
    /** Someone is making an account and still has to type the code. */
    val registering get() = sentCode?.recovering == false && state.value.run { email == null && options.emailCodes }
    fun forgetCode() { prefs.edit().remove("trekk.login.sent").apply(); vault.save("reset", null) }

    /** A login that is kept nowhere yet: someone new who still chooses a username, or someone who forgot their password. */
    @Volatile var unfinished: Session? = null
        private set
    /** Left before the last step. */
    fun dropUnfinished() { val login = unfinished ?: return; unfinished = null; worker.execute { cloud.end(login) } }

    /** Null when it was sent. Supabase's code for a new account would also open one that exists, so that is asked first. */
    suspend fun sendCode(email: String, recovering: Boolean) = problem {
        if (recovering) {
            val verifier = Cloud.verifier()
            cloud.sendReset(EmailAddress.key(email), verifier)
            remember(null, null) // a Google login that was left in the browser doesn't wait for this link
            vault.save("reset", verifier)
        } else { cloud.checkIsFree(EmailAddress.clean(email)); cloud.sendCode(EmailAddress.key(email)) }
        prefs.edit().putString("trekk.login.sent", JSONObject().put("email", EmailAddress.clean(email)).put("recovering", recovering).put("at", System.currentTimeMillis()).toString()).apply()
    }

    /** Null when the code was right. Then the login is [unfinished]. Signing up never opens an account that exists: the address
     *  was checked before the code went out, but the account can have been made meanwhile. */
    suspend fun verify(code: String, email: String, recovering: Boolean) = problem {
        val session = cloud.verify(code, EmailAddress.key(email), recovering)
        forgetCode()
        if (!recovering) {
            // Someone who left sign-up after the code is still new. The server's `trekk_email_taken` asks the same.
            val named = cloud.username(session) != null
            val info = cloud.info(session)
            if (named || info.hasPassword || info.identities.any { it.provider != "email" }) {
                cloud.end(session)
                throw CloudError.Rejected(400, if (info.has("google") && !info.hasPassword) "google_email" else "email_exists")
            }
        }
        unfinished = session
    }

    /** Signs the [unfinished] login in, after setting what was chosen. */
    suspend fun finish(username: String, password: String) = problem {
        val login = unfinished ?: throw CloudError.LoginFailed()
        cloud.claim(username, login)
        setPassword(password, login)
        task { accept(login, new = true) }
    }

    /** After a recovery code. Nobody is signed in by it: the new password does that. */
    suspend fun resetPassword(password: String) = problem {
        val login = unfinished ?: throw CloudError.LoginFailed()
        setPassword(password, login)
        cloud.end(login)
        unfinished = null
    }

    /** A second try after something else failed sends the same password again. */
    private fun setPassword(password: String, login: Session) {
        try { cloud.setPassword(password, login) } catch (e: CloudError.Rejected) { if (e.code != "same_password") throw e }
    }

    // MARK: Profile: the login

    suspend fun loginInfo() = ask { cloud.info() }

    /** Codes go to the old and the new address. Without an old one, the new address signs in by itself for a moment, and
     *  that proves whose it is ([addEmail]). */
    suspend fun changeEmail(new: String) = problem { EmailAddress.key(new).let { if (cloud.session?.email?.isEmpty() == true) cloud.sendCode(it) else cloud.changeEmail(it) } }

    suspend fun addEmail(new: String, code: String) = problem {
        val proof = cloud.verify(code, EmailAddress.key(new))
        cloud.account("adopt_email", proof)
        cloud.renew()
    }

    /** When the address typed at sign-up got its code, while that still works, or 0. Never the code. Kept with the login it was
     *  for: after Delete Account the next one can get the same settings. */
    val verifyCodeSentAt get() = store.settings.getString("trekk.verify.sent", null)?.split(' ')?.takeIf { it[0] == data.userId }?.get(1)?.toLong()
        ?.takeIf { System.currentTimeMillis() - it in 0..600_000 } ?: 0

    /** Coming back from the mail app only opens the page again: the code that was sent still works. */
    suspend fun startVerifying() = if (verifyCodeSentAt > 0) null else sendVerifyCode()

    suspend fun sendVerifyCode() = problem {
        val address = cloud.session?.typedEmail ?: return@problem
        // Asked now, so it works as soon as the owner has set up the mail service. Without it, a mail wouldn't have a code.
        if (!cloud.options().emailCodes) throw CloudError.Rejected(400, "email_address_not_authorized")
        cloud.sendCode(EmailAddress.key(address))
        store.settings.edit().putString("trekk.verify.sent", "${data.userId} ${System.currentTimeMillis()}").apply()
    }

    suspend fun verifyEmail(code: String): String? {
        val space = store
        return addEmail(state.value.typedEmail ?: return null, code).also { if (it == null) space.settings.edit().remove("trekk.verify.sent").apply() }
    }

    /** False while the other of the two codes is still missing. */
    suspend fun confirmEmailChange(code: String, address: String): Result<Boolean> = ask {
        val session = cloud.verifyChange(code, EmailAddress.key(address)) ?: return@ask false
        if (session.userId != data.userId || cloud.session == null) throw CloudError.LoginFailed()
        cloud.use(session)
        true
    }

    suspend fun disconnect(provider: String) = problem {
        val info = cloud.info() // as it is now, not as the page showed it
        if (!info.canDisconnect(provider, state.value.options.emailCodes)) throw CloudError.Rejected(400, "single_identity_not_deletable")
        if (!info.has("email") && info.hasPassword) cloud.account("keep_password")
        cloud.disconnect(info.identities.first { it.provider == provider })
        cloud.renew()
    }

    // MARK: Username

    /** Null when the server won't say. It only tells someone with a login; for anyone else, signing up decides. */
    suspend fun isFree(username: String): Boolean? = ask { if (cloud.session == null && unfinished == null) null else cloud.isFree(username, unfinished) }.getOrNull()

    /** Null when it was saved, otherwise what to tell the user. Logged in, the name is reserved before this phone shows it. */
    suspend fun saveUsername(typed: String): String? {
        val name = typed.trim()
        return ask {
            val loggedIn = cloud.session != null
            if (loggedIn || name.isNotEmpty()) Username.problem(name)?.let { return@ask it }
            if (loggedIn) cloud.claim(name)
            store.write { saveProfile(name, book.profile?.picture) }
            ask(false)
            null
        }.getOrElse { if (it is CloudError.Offline) "Can't reach the server, so your username didn't change. Try again." else (it as? CloudError)?.message ?: "Couldn't save. Please try again." }
    }

    /** Remembered, so the question is still there after a restart. */
    private fun ask(on: Boolean, taken: String? = null) {
        data.askingUsername = if (on) taken.orEmpty() else null
        state.update { it.copy(asking = if (on) Asking(taken) else null) }
    }

    /** "Not now", which is only offered when choosing a name didn't work. */
    fun askNoMore() = worker.execute { data.usernameAsked = data.userId; ask(false) }

    /** Once per start and login: the reserved name is the one this phone shows. A name typed before logging in is
     *  reserved now, if it's still free. Without any, Trekk asks for one. */
    private fun checkUsername() {
        val user = data.userId
        if (usernameChecked == user) return
        val shown = store.book().profile?.username
        try {
            val reserved = cloud.username()
            if (reserved != null) { if (reserved != shown) store.write { saveProfile(reserved, book.profile?.picture) }; ask(false) }
            else if (shown != null && Username.problem(shown) == null) { cloud.claim(shown); ask(false) }
            else if (data.usernameAsked != user) ask(true, data.askingUsername?.ifEmpty { null })
        } catch (_: CloudError.Offline) { return } // tried again after the next sync
        catch (e: CloudError.Rejected) {
            if (e.code != "username_taken") return
            store.write { saveProfile(null, book.profile?.picture) }
            ask(true, shown)
        }
        usernameChecked = user
    }

    /** Opens this person's own space. Whoever's was open before stays as it is, with what still waits to be uploaded. */
    fun accept(session: Session, new: Boolean = false) {
        val before = store
        val known = Store.all(app).associateWith { SyncStore(it) }.entries
        val mine = known.find { it.value.userId == session.userId }
            // The account was deleted and made again by whoever uses this phone right now: everything goes up afresh.
            // Only then: an address that was given up can be someone else's by now.
            ?: known.find { it.key === before && !isSignedOut(app) && it.value.userId != null && session.email.isNotEmpty() && it.value.email.equals(session.email, ignoreCase = true) }
        val next = mine?.key ?: before.takeIf { data.isNew } ?: Store.create(app)
        val owner = SyncStore(next)
        if (owner.userId != session.userId) {
            owner.link(session.userId, session.email)
            known.firstNotNullOfOrNull { it.value.setAside(session.userId) }?.let { owner.setAside(session.userId, it) }
        } else owner.email = session.email
        val offers = data.isGuest && next !== before
        if (offers && next !in known.map { it.key }) owner.holdStarterCategories()
        // Saved before that space opens. Stopped in between, Trekk still shows what it showed before, and that login isn't used for it.
        cloud.use(session)
        openSpace(next)
        begin(session, new)
        state.update { it.copy(offering = offers) }
        sync()
    }

    /** On [worker] only. */
    private fun openSpace(space: Store) {
        space.onQueued = ::schedule
        if (space !== store) Store.open(app, space)
        state.update { it.copy(lastSynced = null, unsaved = data.waiting, linked = data.userId != null) }
    }

    private fun begin(session: Session, new: Boolean) {
        unfinished = null
        if (sentCode?.recovering == false) forgetCode()
        stuck = emptySet()
        setSignedOut(false)
        state.update { it.copy(email = session.email, name = session.name, typedEmail = session.typedEmail, registered = new, refused = 0, lastSynced = data.lastSynced) }
    }

    // MARK: What was recorded before signing in

    private fun findGuest() {
        val guest = if (cloud.session == null) null else Store.all(app).find { SyncStore(it).isGuest }
        state.update { it.copy(guest = guest?.let { space -> Guest(space.id, space.book().confirmed.size) }) }
    }

    fun keepSeparate() { state.update { it.copy(offering = false) }; worker.execute { data.addStarterCategories() } }

    /** Copies it into the account. Null when that was saved; the upload follows. */
    suspend fun addGuest(): String? = ask {
        val guest = state.value.guest ?: return@ask
        if (cloud.session == null || data.userId == null) throw CloudError.SignedOut()
        val space = Store.space(app, guest.id)
        data.add(space)
        data.addStarterCategories() // only when none were copied
        // Forms that were left open hold amounts and names too.
        space.settings.run { edit().apply { all.keys.filter { key -> com.amiryzat.trekk.ui.FormDraft.prefixes.any(key::startsWith) }.forEach(::remove) }.apply() }
        state.update { it.copy(guest = null, offering = false) }
        schedule()
    }.exceptionOrNull()?.let { "That didn't work. Your data is still on this phone." }

    /** What can't be uploaded now stays queued in this person's space, and goes up when they sign in again. */
    suspend fun signOut() = withContext(calls) {
        state.update { it.copy(busy = true) }
        try {
            if (data.waiting > 0) try { sync() } catch (e: Exception) { fail(e) }
            logOut()
        } finally { state.update { it.copy(busy = false) } }
    }

    /** On [worker] only. */
    private fun logOut() {
        setSignedOut(true) // first, so Trekk stays closed even if it is stopped right here
        usernameChecked = null
        state.update { it.copy(email = null, name = null, error = null, asking = null, lastSynced = null, unsaved = data.waiting, guest = null, offering = false) }
        app.getSystemService(android.app.NotificationManager::class.java).cancelAll()
        cloud.logOut()
    }

    /** The widget shows no amounts while signed out. */
    private fun setSignedOut(value: Boolean) {
        if (value == isSignedOut(app)) return
        prefs.edit().putBoolean("trekk.signedOut", value).commit()
        state.update { it.copy(signedOut = value) }
        SpendingWidget.update(app)
    }

    /** What is on this phone stays, and is offered to whoever signs in next. */
    fun deleteAccount() = task {
        cloud.deleteAccount()
        data.unlink()
        setSignedOut(true)
        usernameChecked = null
        state.update { it.copy(email = null, name = null, lastSynced = null, asking = null, guest = null, linked = false) }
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
            asking = it.asking.takeIf { _ -> e !is CloudError.SignedOut },
            email = if (e is CloudError.SignedOut) null else it.email, name = if (e is CloudError.SignedOut) null else it.name) }
    }

    /** Only called on [worker], and nothing else changes the login or the open space, so one run never mixes two accounts. */
    fun sync() {
        val store = store
        val data = SyncStore(store)
        val before = store.book()
        var keepUsed = false
        while (true) {
            val remote = linkedMapOf<String, JSONArray>()
            // Children first, so what a row refers to is never older than the row.
            for (kind in Kinds.all.reversed()) remote[kind.table] = cloud.rows(kind.table, data.cursor(kind.table), if (kind == Kinds.items) data.cursor("qrPhoto") else null)
            if (data.apply(remote, keepUsed)) break
            keepUsed = true
        }
        Notices.refresh(app, before, store.book())
        // Here and not before: a copy of the goal from before the other phone's change would win over it.
        store.write { saveDueGoals() }
        for (batch in data.outgoing(stuck)) for (part in batch.split(200)) upload(data, part)
        val now = System.currentTimeMillis()
        data.finished(now)
        data.restoreApps()
        if (!state.value.offering) data.addStarterCategories() // Trekk was closed before the question was answered
        state.update { it.copy(name = cloud.session?.name, lastSynced = now, error = null, refused = stuck.size, unsaved = data.waiting) }
        findGuest()
        checkUsername()
    }

    /** One bad record must not hold up the rest, so a refused batch is retried one by one. */
    private fun upload(data: SyncStore, batch: SyncStore.Batch) {
        try {
            if (batch.rows.isNotEmpty()) cloud.save(batch.table, batch.rows)
            if (batch.deletions.isNotEmpty()) cloud.markDeleted(batch.table, batch.deletions)
            data.uploaded(batch)
        } catch (e: CloudError.Rejected) {
            if (batch.size == 1) stuck = stuck + batch.keys else batch.split(1).forEach { upload(data, it) }
        }
    }
}
