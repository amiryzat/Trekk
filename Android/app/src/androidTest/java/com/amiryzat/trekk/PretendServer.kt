package com.amiryzat.trekk

import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLConnection
import java.net.URLStreamHandler

/**
 * A login server and tables in memory, for what is still switched off at the real one. While [on], it answers every https
 * request of the app, so nothing reaches the network and no mail is sent. The app itself knows nothing about it.
 */
object PretendServer {
    const val code = "123456"

    class User(val id: String, var email: String, var password: String? = null, var username: String? = null, val providers: MutableSet<String> = mutableSetOf("email"), var marked: Boolean = password != null) {
        val tables = mutableMapOf<String, MutableMap<String, JSONObject>>()
        var nextEmail: String? = null
        /** Typed at sign-up and never proven. */
        var typed: String? = null
        val confirmed = mutableSetOf<String>()
        val transactions get() = tables["transactions"].orEmpty().size
    }

    @Volatile var on = false
    var emailCodes = true
    var linking = true
    var apple = false
    val users = mutableListOf<User>()
    /** "POST auth/v1/otp" and so on, in order. */
    val asked = mutableListOf<String>()
    /** Answers that take the place of the next ones: path to status and body. */
    val next = mutableMapOf<String, Pair<Int, String>>()
    private val codes = mutableSetOf<String>()
    private val sentAt = mutableMapOf<String, Long>()
    private val expired = mutableSetOf<String>()
    private var count = 0
    /** No connection. */
    @Volatile var offline = false
    /** This path fails until it is null again. */
    @Volatile var broken: String? = null
    /** Requests for this path wait until it is null again. */
    @Volatile var held: String? = null
    /** The challenge each reset email was asked with, by user. Its link brings "reset-<user>", once. */
    private val resets = mutableMapOf<String, String>()
    fun link(user: User) = "?code=reset-${user.id}"

    // Made before the factory is in place, so it keeps Android's own handler for the live tests.
    private val real = URL(Cloud.url)

    fun start() {
        users.clear(); asked.clear(); next.clear(); codes.clear(); sentAt.clear(); expired.clear()
        emailCodes = true; linking = true; apple = false; offline = false; held = null; broken = null; resets.clear()
        if (!installed) { installed = true; URL.setURLStreamHandlerFactory { if (it == "https") Handler else null } }
        on = true
    }
    private var installed = false

    fun add(email: String, password: String? = null, username: String? = null, vararg providers: String = arrayOf("email")) =
        User("user-${++count}", email, password, username, providers.toMutableSet()).also(users::add)
    fun user(email: String) = users.single { it.email == email }
    /** A minute later. */
    fun aMinuteLater() = sentAt.clear()
    /** The next request with a token that is in use is refused, so the app refreshes it. */
    fun expireTokens() { expired += users.map { it.id } }

    private object Handler : URLStreamHandler() {
        override fun openConnection(url: URL): URLConnection = if (on) Connection(url) else URL(real, url.toString()).openConnection()
    }

    private class Connection(url: URL) : HttpURLConnection(url) {
        private val body = ByteArrayOutputStream()
        private val answer by lazy {
            if (offline) throw java.net.UnknownHostException("offline")
            while (held != null && url.path.endsWith(held!!)) Thread.sleep(20)
            synchronized(PretendServer) { reply(method, Uri.parse(url.toString()), getRequestProperty("Authorization")?.removePrefix("Bearer "), body.toString()) }
        }
        /** The plain class refuses PATCH, which Android's own connection allows. */
        override fun setRequestMethod(name: String) { method = name }
        override fun connect() {}
        override fun disconnect() {}
        override fun usingProxy() = false
        override fun getOutputStream() = body
        override fun getResponseCode() = answer.first
        override fun getInputStream() = ByteArrayInputStream(answer.second.toByteArray())
        override fun getErrorStream() = ByteArrayInputStream(answer.second.toByteArray())
    }

    private fun no(code: String, status: Int = 400) = status to JSONObject().put("error_code", code).toString()
    private fun session(user: User) = 200 to JSONObject().put("access_token", "token-${user.id}").put("refresh_token", "again-${user.id}").put("expires_in", 3600)
        .put("user", JSONObject().put("id", user.id).put("email", user.email).put("user_metadata", JSONObject().putOpt("typed_email", user.typed).put("has_password", user.marked))).toString()

    private fun mail(email: String): Pair<Int, String> {
        if (System.currentTimeMillis() - (sentAt[email] ?: 0) < 60_000) return no("over_email_send_rate_limit", 429)
        sentAt[email] = System.currentTimeMillis(); codes += email
        return 200 to "{}"
    }

    private fun reply(method: String, url: Uri, token: String?, sent: String): Pair<Int, String> {
        val path = url.path!!.drop(1)
        asked += "$method $path"
        next.remove(path)?.let { return it }
        if (path == broken) return 503 to ""
        val body = if (sent.startsWith("{")) JSONObject(sent) else JSONObject()
        fun text(name: String) = body.optString(name)
        when (path) {
            "auth/v1/settings" -> return 200 to """{"external":{"google":true,"email":true,"apple":$apple}}"""
            "rest/v1/login_options" -> return 200 to """[{"email_codes":$emailCodes,"linking":$linking}]"""
            "auth/v1/otp" -> return mail(text("email")).also { if (it.first == 200 && users.none { u -> u.email == text("email") }) add(text("email")) }
            "auth/v1/recover" -> {
                if (url.getQueryParameter("redirect_to") != Cloud.redirect || text("code_challenge_method") != "s256") return no("bad_request")
                val user = users.find { it.email == text("email") } ?: return 200 to "{}"
                return mail(user.email).also { if (it.first == 200) resets[user.id] = text("code_challenge") }
            }
            "auth/v1/verify" -> {
                val email = text("email")
                if (text("token") != code || !codes.remove(email)) return no("otp_expired", 403)
                if (text("type") != "email_change") return session(user(email))
                val user = users.single { it.nextEmail != null }
                user.confirmed += email
                if (user.confirmed.size < 2) return 200 to """{"msg":"Confirmation link accepted. Please proceed to confirm link sent to the other email","code":200}"""
                user.email = user.nextEmail!!; user.nextEmail = null; user.confirmed.clear()
                return session(user)
            }
            "auth/v1/token" -> return when (url.getQueryParameter("grant_type")) {
                "refresh_token" -> users.find { "again-${it.id}" == text("refresh_token") }?.let { expired -= it.id; session(it) } ?: no("refresh_token_not_found")
                "password" -> users.firstOrNull { it.email == text("email") && it.password == text("password") }?.let(::session) ?: no("invalid_credentials")
                "pkce" if text("auth_code").startsWith("reset-") -> {
                    val id = text("auth_code").removePrefix("reset-")
                    val made = java.security.MessageDigest.getInstance("SHA-256").digest(text("code_verifier").toByteArray())
                    val right = android.util.Base64.encodeToString(made, android.util.Base64.URL_SAFE or android.util.Base64.NO_WRAP or android.util.Base64.NO_PADDING)
                    if (resets[id] != right) no("bad_code_verifier") else { resets -= id; session(users.first { it.id == id }) }
                }
                else -> session(users.first { it.id == text("auth_code") }) // the browser's code is the user's id here
            }
            "functions/v1/username" -> {
                // Someone who only asked for a code has no account yet.
                fun taken(email: String) = users.any { it.typed.equals(email, true) || it.email.equals(email, true) && (it.username != null || it.marked || "google" in it.providers) }
                fun google(name: String) = users.any { (it.email.equals(name, true) || it.username.equals(name, true)) && "google" in it.providers && !it.marked }
                return when (text("action")) {
                    "email" -> 200 to """{"free":${!taken(text("email"))},"google":${google(text("email"))}}"""
                    "reset" -> if (users.any { it.email.equals(text("email"), true) }) 200 to "{}" else no(if (taken(text("email"))) "reset_unverified" else "reset_unknown")
                    "signup" -> if (users.any { it.username.equals(text("username"), true) }) no("username_taken") else if (body.has("email") && taken(text("email"))) no("email_exists")
                        else session(add("$count@username.trekk.invalid", text("password"), text("username")).apply { typed = text("email").ifEmpty { null } })
                    // A proven address comes before a typed one.
                    else -> users.sortedBy { it.typed.equals(text("username"), true) }.firstOrNull { user -> listOf(user.username, user.email, user.typed).any { it.equals(text("username"), true) } && user.password == text("password") }?.let(::session) ?: (400 to """{"error_code":"invalid_credentials","google":${google(text("username"))}}""")
                }
            }
        }
        val user = users.firstOrNull { "token-${it.id}" == token }
        if (user == null || user.id in expired) return 401 to "{}"
        return when {
            path == "auth/v1/logout" -> 204 to ""
            path == "auth/v1/user" && method == "GET" -> 200 to JSONObject().put("email", user.email).put("user_metadata", JSONObject().apply { if (user.marked) put("has_password", true) })
                .put("identities", JSONArray(user.providers.map { JSONObject().put("identity_id", "$it-${user.id}").put("provider", it) })).toString()
            path == "auth/v1/user" -> {
                if (body.has("password")) { if (user.password == text("password")) return no("same_password", 422); user.password = text("password"); user.marked = body.getJSONObject("data").getBoolean("has_password") }
                if (body.has("email")) {
                    if (users.any { it.email == text("email") }) return no("email_exists", 422)
                    user.nextEmail = text("email"); user.confirmed.clear()
                    for (address in listOf(user.email, text("email"))) mail(address).let { if (it.first != 200) return it }
                }
                200 to "{}"
            }
            path == "auth/v1/user/identities/authorize" -> if (!linking) no("manual_linking_disabled", 404) else {
                val taken = users.any { it !== user && url.getQueryParameter("provider")!! in it.providers && it.username == "owns_google" }
                if (!taken) user.providers += url.getQueryParameter("provider")!!
                // Straight back into Trekk, without a browser.
                200 to JSONObject().put("url", "${Cloud.redirect}?" + if (taken) "error=server_error&error_code=identity_already_exists" else "code=${user.id}").toString()
            }
            path.startsWith("auth/v1/user/identities/") -> if (user.providers.size < 2) no("single_identity_not_deletable", 422) else { user.providers -= path.substringAfterLast('/').substringBefore('-'); 200 to "{}" }
            path == "functions/v1/account" -> when (text("action")) {
                "adopt_email" -> {
                    val other = users.first { "token-${it.id}" == text("proof") }
                    if (!user.email.endsWith(".invalid")) no("not_needed") else if (other.username != null || other.marked) no("email_exists")
                    else { users -= other; user.email = other.email; user.typed = null; 200 to """{"email":"${user.email}"}""" }
                }
                "adopt_google" -> if (users.any { it !== user && it.email == "google.synthetic@example.com" }) { user.providers -= "google"; no("identity_already_exists") }
                else { if (user.email.endsWith(".invalid")) user.email = "google.synthetic@example.com"; 200 to """{"email":"${user.email}"}""" }
                else -> if (!user.marked) no("no_password") else { user.providers += "email"; 200 to """{"email":"${user.email}"}""" }
            }
            path == "rest/v1/rpc/username_is_free" -> 200 to "${users.none { it !== user && it.username.equals(text("name"), ignoreCase = true) }}"
            path == "rest/v1/rpc/delete_my_account" -> { users -= user; 204 to "" }
            path == "rest/v1/usernames" && method == "GET" -> 200 to JSONArray(listOfNotNull(user.username).map { JSONObject().put("username", it) }).toString()
            path == "rest/v1/usernames" -> if (users.any { it !== user && it.username.equals(text("username"), ignoreCase = true) }) 409 to "{}" else { user.username = text("username"); 201 to "" }
            else -> table(user, method, path.substringAfterLast('/'), url, sent)
        }
    }

    private fun table(user: User, method: String, name: String, url: Uri, sent: String): Pair<Int, String> {
        val rows = user.tables.getOrPut(name) { mutableMapOf() }
        fun save(id: String, row: JSONObject) {
            val saved = JSONObject((rows[id] ?: JSONObject()).toString())
            row.keys().forEach { saved.put(it, row.get(it)) }
            rows[id] = saved.put("updated_at", "2026-12-25T00:00:00.%06d+00:00".format(++count))
        }
        if (method == "GET") return 200 to JSONArray(rows.values.sortedBy { it.getString("updated_at") }).toString()
        if (method == "POST") JSONArray(sent).let { all -> for (i in 0 until all.length()) save(all.getJSONObject(i).getString("id"), all.getJSONObject(i)) }
        else save(url.getQueryParameter("id")!!.removePrefix("eq."), JSONObject(sent))
        return 201 to ""
    }
}
