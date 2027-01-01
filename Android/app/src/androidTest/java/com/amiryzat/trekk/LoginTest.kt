package com.amiryzat.trekk

import android.net.Uri
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Signing in by code, recovery, and changing the login. */
class LoginTest : PretendPhone() {
    @Test fun someoneNewSignsUpWithACode() {
        assertEquals(LoginOptions(emailCodes = true, linking = true), state.options)
        assertNull(send(" New.Person@Example.com "))
        assertEquals("kept as typed, sent in lower case", "New.Person@Example.com" to false, sync.sentCode!!.let { it.email to it.recovering })
        assertEquals("Too many emails for now. Try again in a while.", send("new.person@example.com"))
        assertEquals("That code is wrong or has expired.", verify("New.Person@Example.com", "000000"))
        assertNotNull(sync.sentCode)

        // Right, but kept nowhere until the username is chosen: nobody is signed in and nothing goes up.
        assertNull(verify("New.Person@Example.com"))
        assertNotNull(sync.unfinished); assertNull(state.email); assertNull(sync.cloud.session); assertNull(sync.sentCode)
        assertNull(SessionVault(context).loadSession()); assertNull(data.userId)
        val user = server.user("new.person@example.com")
        assertEquals(0, user.transactions)

        // Closed here: a new code to the same address leads back to it.
        sync.dropUnfinished(); settle(); server.aMinuteLater()
        assertNull(send("new.person@example.com")); assertNull(verify("new.person@example.com")); assertNotNull(sync.unfinished)

        server.add("other@example.com", username = "taken_name")
        assertEquals(false, run { sync.isFree("Taken_Name") }); assertEquals(true, run { sync.isFree("new.person") })
        assertEquals("That username is taken. Choose another one.", run { sync.finish("Taken_Name", password) })
        assertNull(state.email)
        // Stopped halfway: the name is kept, and the same password again is no mistake.
        server.next["auth/v1/user"] = 503 to ""
        assertNotNull(run { sync.finish("new.person", password) }); assertNull(state.email)
        user.password = password
        assertNull(run { sync.finish("new.person", password) })
        val state = state
        assertEquals("new.person@example.com", state.email); assertNull(state.error); assertNull(state.asking); assertNull(sync.unfinished)
        assertEquals("new.person", shown); assertEquals(user.id, data.userId); assertTrue(state.registered)
    }

    /** No code goes out to an address that has an account, and the reason says how that one signs in. */
    @Test fun signUpStopsAtAnAddressThatHasAnAccount() {
        server.add("known@example.com", password, "known_one"); server.add("google@example.com", null, "google_one", "google")
        assertEquals(CloudError.explain("email_exists"), send("Known@example.com")); assertEquals(CloudError.explain("google_email"), send("google@example.com"))
        assertFalse("POST auth/v1/otp" in server.asked); assertNull(sync.sentCode)
        for (name in listOf("google@example.com", "google_one")) { sync.logIn(name, password); assertEquals(CloudError.explain("google_no_password"), settle().error) }
        assertNull(state.email)
    }

    /** The account was made after the code went out. The code must not open it. */
    @Test fun aSignUpCodeNeverOpensAnAccount() {
        for ((address, provider) in listOf("first@example.com" to "google", "second@example.com" to "email")) {
            assertNull(send(address)); val user = server.user(address)
            if (provider == "google") user.providers += provider else { user.username = "named_one"; user.marked = true }
            assertEquals(CloudError.explain(if (provider == "google") "google_email" else "email_exists"), verify(address))
            assertNull(sync.unfinished); assertNull(state.email); assertNull(sync.sentCode); assertEquals("POST auth/v1/logout", server.asked.last())
        }
    }

    /** Someone who only ever used Google gets a first password by email, and keeps Google. */
    @Test fun aGoogleAccountGetsAPasswordByEmail() {
        val user = server.add("google@example.com", null, "google_one", "google")
        assertNull(send("google@example.com", recovering = true)); assertNull(verify("google@example.com", recovering = true)); assertFalse(sync.unfinished!!.hasPassword)
        chooseNewPassword(user); assertTrue("google" in user.providers); assertEquals(user.id, data.userId)
    }

    /** Google doesn't give one. The question stays, also after a restart, until there is a name or "Not now". */
    @Test fun aLoginWithoutAUsernameIsAskedForOne() {
        server.add("other@example.com", password, "taken_name")
        fun google(user: PretendServer.User) { sync.startLogin("google") {}; comeBack("?code=${user.id}") }
        val user = server.add("nameless@example.com", null, null, "google")
        google(user)
        assertEquals(Sync.Asking(null), state.asking); assertTrue(state.needsSignIn); assertEquals("", data.askingUsername)
        assertEquals("That username is taken. Choose another one.", run { sync.saveUsername("Taken_Name") }); assertNotNull(state.asking)
        assertNull(run { sync.saveUsername("now_named") }); assertFalse(state.needsSignIn); assertNull(data.askingUsername); assertEquals("now_named", user.username)

        // The name on this phone belongs to someone else.
        newPhone(); assertNull(run { sync.saveUsername("taken_name") })
        google(server.add("second@example.com", null, null, "google"))
        assertEquals("taken_name", state.asking?.taken); assertEquals("taken_name", data.askingUsername); assertNull(shown)
        sync.askNoMore(); settle(); assertFalse(state.needsSignIn)
        signOut(); google(server.user("second@example.com")); assertNull("answered already", state.asking)
    }

    @Test fun aForgottenPasswordIsReplacedByCode() {
        val user = server.add("forgot@example.com", "the old password", "forgot_one")
        assertEquals("No Trekk account has this email.", send("nobody@example.com", recovering = true)); assertNull("nothing to wait for", sync.sentCode)
        server.add("made@username.trekk.invalid", "the old password", "typed_one").typed = "typed@example.com"
        assertEquals("This email isn't verified, so it can't reset the password.", send("typed@example.com", recovering = true)); assertNull(sync.sentCode)
        assertNull(send("forgot@example.com", recovering = true)); assertTrue(sync.sentCode!!.recovering)
        assertNull(verify("forgot@example.com", recovering = true))
        chooseNewPassword(user)
    }

    private fun chooseNewPassword(user: PretendServer.User) {
        assertNotNull("not signed in before the new password", sync.unfinished); assertNull(state.email)
        assertNull(run { sync.resetPassword(password) })
        assertEquals(password, user.password); assertNull(sync.unfinished); assertNull("the new password signs in, not the email", state.email)
        assertEquals("POST auth/v1/logout", server.asked.last()); assertNull(SessionVault(context).loadSession())
        assertEquals(user.email, logIn(user.email).email)
    }

    @Test fun aForgottenPasswordIsReplacedByLink() {
        val user = server.add("forgot@example.com", "the old password", "forgot_one")
        comeBack(server.link(user)); assertNull("nobody asked for it", state.reset); assertNull(state.error)
        assertNull(send("Forgot@example.com", recovering = true))
        comeBack(server.link(user))
        assertEquals(Sync.Reset("Forgot@example.com"), state.reset); assertNull(sync.sentCode)
        chooseNewPassword(user)
        sync.closeReset()

        val expired = "That link has expired or was already used. Send a new one."
        comeBack(server.link(user)); assertNull("used, and nothing is waiting any more", state.reset)
        server.aMinuteLater(); send("forgot@example.com", recovering = true)
        comeBack("?error=access_denied&error_code=otp_expired"); assertEquals(expired, state.reset?.problem); assertNull(sync.unfinished)
        comeBack(server.link(user)); assertNull("that was an older email's link, and this is the newest", state.reset?.problem); assertNotNull(sync.unfinished)
        // Another phone's link, or a second email that made the first one useless.
        server.add("other@example.com", "the old password", "other_one")
        sync.closeReset(); server.aMinuteLater(); assertNull(send("other@example.com", recovering = true)); comeBack(server.link(user)); assertEquals(expired, state.reset?.problem)
    }

    /** The one who is signed in stays signed in, and Google's answer isn't taken for the link. */
    @Test fun aResetLeavesOtherLoginsAlone() {
        val user = server.add("forgot@example.com", "the old password", "forgot_one")
        server.add("here@example.com", password, "here_one"); logIn("here@example.com")
        send("forgot@example.com", recovering = true); comeBack(server.link(user))
        assertEquals("here@example.com", state.email); assertNull(run { sync.resetPassword(password) }); assertEquals(password, user.password)
        assertEquals("here@example.com", state.email); assertNotNull(sync.cloud.session); assertEquals("here_one", shown)
        sync.closeReset(); signOut(); server.aMinuteLater()

        send("forgot@example.com", recovering = true)
        sync.startLogin("google") {}; comeBack("?code=${server.add("g@example.com", null, "g_one", "google").id}")
        assertEquals("g@example.com", state.email); assertNull(state.reset)
        signOut(); server.aMinuteLater(); send("forgot@example.com", recovering = true)
        sync.startLogin("google") {}; comeBack(server.link(user)) // the browser was left, and the email opened
        assertNull(state.reset?.problem); assertEquals("forgot@example.com", state.reset?.email)
    }

    /** The address is free again after a change. Whoever registers it is someone else, although this phone knew the address. */
    @Test fun anOldAddressIsNobodysData() {
        val user = server.add("first@example.com", password, "first_one")
        sync.logIn("first@example.com", password); settle()
        spend(100); sync.now(); settle()
        assertEquals(1, user.transactions)
        // Changed on another phone. This one only learns it from a refreshed login.
        user.email = "moved@example.com"; server.expireTokens()
        sync.now()
        assertEquals("moved@example.com", settle().email); assertEquals("moved@example.com", data.email)

        val stranger = server.add("first@example.com", password, "second_one")
        server.offline = true; spend(200); signOut(); server.offline = false
        assertEquals("first@example.com", logIn("first@example.com").email); assertEquals("second_one", shown)
        assertTrue(amounts.isEmpty() && store.book().accounts.isEmpty())
        assertEquals(0, stranger.transactions); assertTrue(stranger.tables["accounts"].isNullOrEmpty()); assertEquals(1, user.transactions)
        logIn("moved@example.com"); assertEquals(listOf(100L, 200L), amounts); assertEquals(2, user.transactions)
    }

    /** What sign-up is while no email can be sent. */
    @Test fun anEmailAndAUsernameMakeAnAccount() {
        server.add("used@example.com", password, "someone")
        val taken = "This email already has an account. Sign in instead."
        assertEquals(taken, run { sync.checkIsFree(" Used@example.com ") }); assertNull(run { sync.checkIsFree("mine@example.com") })
        sync.signUp("mine_one", password, "used@example.com"); assertEquals(taken, settle().error); assertNull(state.email)
        sync.signUp("mine_one", password, " Mine@example.com "); settle()
        assertNull(state.error); assertEquals("mine_one", shown); assertTrue(state.registered && !state.needsSignIn)
        assertEquals("not proven", "" to "Mine@example.com", state.email to state.typedEmail); assertEquals("Mine@example.com", state.account); assertEquals("", data.email)
        assertEquals("Mine@example.com", SessionVault(context).loadSession()!!.typedEmail)
        val mine = data.userId
        for (name in listOf("mine_one", "MINE@example.com ")) { signOut(); assertTrue(state.needsSignIn); assertEquals("", logIn(name).email); assertEquals(mine, data.userId) }
        // Its owner comes with Google: another account, and each password opens its own.
        val owner = server.add("mine@example.com", "the owner's words", "owner_one", "google"); signOut()
        sync.logIn("mine@example.com", "the owner's words"); settle(); assertEquals(owner.id, data.userId); assertEquals("mine@example.com", state.account)
        // Proven by a code later, it is the login's own.
        signOut(); server.users -= owner; logIn("mine_one"); assertNull(run { sync.changeEmail("Mine@example.com") }); assertNull(run { sync.addEmail("Mine@example.com", PretendServer.code) })
        assertEquals("mine@example.com" to null, state.email to state.typedEmail); assertEquals(mine, data.userId)
    }

    @Test fun aUsernameAccountGetsAnEmail() {
        val user = server.add("abc@username.trekk.invalid", password, "only_name")
        server.add("used@example.com", password, "someone")
        sync.logIn("only_name", password); assertEquals("", settle().email)
        assertNull(run { sync.changeEmail("used@example.com") })
        assertEquals("This email already has an account. Sign in instead.", run { sync.addEmail("used@example.com", PretendServer.code) }); assertEquals("", state.email)
        assertNull(run { sync.changeEmail("Mine@example.com") })
        assertEquals("That code is wrong or has expired.", run { sync.addEmail("Mine@example.com", "000000") })
        assertNull(run { sync.addEmail("Mine@example.com", PretendServer.code) })
        assertEquals("mine@example.com", state.email); assertEquals("mine@example.com", data.email)
        assertEquals("the same account", user.id, data.userId); assertEquals(user.id, SessionVault(context).loadSession()!!.userId)
        assertEquals(2, server.users.size); assertEquals("only_name", shown)
    }

    @Test fun anEmailChangesOnlyWithBothCodes() {
        val user = server.add("old@example.com", password, "mover")
        sync.logIn("old@example.com", password); settle()
        assertNull(run { sync.changeEmail("new@example.com") })
        assertEquals(false, run { sync.confirmEmailChange(PretendServer.code, "new@example.com") }.getOrThrow())
        assertEquals("old@example.com", state.email)
        assertEquals("That code is wrong or has expired.", run { sync.confirmEmailChange("000000", "old@example.com") }.exceptionOrNull()?.message)
        assertEquals(true, run { sync.confirmEmailChange(PretendServer.code, "old@example.com") }.getOrThrow())
        assertEquals("new@example.com", state.email); assertEquals("new@example.com", data.email); assertEquals(user.id, data.userId)
    }

    @Test fun googleIsConnectedAndDisconnected() {
        val user = server.add("abc@username.trekk.invalid", password, "connector")
        sync.logIn("connector", password); settle()
        fun connect() { var page: Uri? = null; sync.startConnecting("google") { page = it }; settle(); page?.let(sync::finishLogin); settle() }
        connect()
        assertNull(state.error); assertEquals("google.synthetic@example.com", state.email); assertEquals(user.id, data.userId)
        assertTrue(run { sync.loginInfo() }.getOrThrow().run { has("google") && has("email") && hasPassword })
        assertNull(run { sync.disconnect("google") }); assertEquals(setOf("email"), user.providers)

        // The address of that Google account belongs to someone else, who never connected Google.
        user.email = "own@example.com"
        val other = server.add("google.synthetic@example.com", password, "someone_else")
        connect()
        assertEquals("That account is already connected to another Trekk account. Sign in with it instead.", state.error)
        assertEquals(setOf("email"), user.providers); assertEquals("own@example.com", user.email)
        server.users -= other
        connect(); assertNull(state.error); assertEquals("own@example.com", user.email); assertTrue("google" in user.providers)
        assertNull(run { sync.disconnect("google") })

        server.add("g@example.com", null, "owns_google", "google")
        connect()
        assertEquals("That account is already connected to another Trekk account. Sign in with it instead.", state.error)
        assertEquals(user.id, data.userId); assertEquals(setOf("email"), user.providers)
        server.linking = false
        connect(); assertEquals("Connecting accounts isn't switched on yet.", state.error)
    }

    @Test fun theLastWayInStays() {
        val user = server.add("g@example.com", null, "google_only", "google")
        sync.startLogin("google") {}; comeBack("?code=${user.id}")
        assertEquals("g@example.com", state.email)
        assertEquals("That's your only way to sign in.", run { sync.disconnect("google") }); assertEquals(setOf("google"), user.providers)
        // With a password, the email login is made first.
        assertNull(run { sync.setPassword(password) })
        assertNull(run { sync.disconnect("google") }); assertEquals(setOf("email"), user.providers)
        assertTrue(server.asked.indexOfLast { it == "POST functions/v1/account" } in 0 until server.asked.indexOfLast { it.startsWith("DELETE") })
    }

    /** A code account has an "email" identity and a password nobody knows. */
    @Test fun onlyTheMarkMeansAPassword() {
        assertFalse(LoginInfo(listOf(LoginInfo.Identity("1", "google"), LoginInfo.Identity("2", "email")), false).canDisconnect("google", emailCodes = false))
        assertTrue(LoginInfo(listOf(LoginInfo.Identity("1", "google"), LoginInfo.Identity("2", "email")), false).canDisconnect("google", emailCodes = true))
        assertTrue(LoginInfo(listOf(LoginInfo.Identity("1", "google"), LoginInfo.Identity("2", "apple")), false).canDisconnect("google", emailCodes = false))
        server.add("coded@example.com", username = "coded")
        send("coded@example.com"); verify("coded@example.com")
        assertEquals(false, run { sync.loginInfo() }.getOrThrow().hasPassword)
        assertNull(run { sync.setPassword(password) }); assertEquals(true, run { sync.loginInfo() }.getOrThrow().hasPassword)
    }

    @Test fun theBrowserSaysWhatWentWrong() {
        for ((answer, text) in mapOf("?error=access_denied" to null, "" to null, "?error=server_error&error_code=unexpected_failure" to "Google couldn't sign you in. Try again.", "#error=server_error" to "Google couldn't sign you in. Try again.",
            "#error=server_error&error_code=identity_already_exists" to "That account is already connected to another Trekk account. Sign in with it instead.")) {
            sync.startLogin("google") {}; comeBack(answer)
            assertEquals(answer, text, state.error); assertNull(state.email)
        }
        // Nobody asked for a login: another app can't sign anyone in, or show an error.
        val user = server.add("x@example.com", null, "uninvited", "google")
        sync.now(); comeBack("?code=${user.id}"); assertNull(state.email)
        sync.startLogin("google") {}; comeBack("?error=access_denied"); comeBack("?error=server_error"); assertNull(state.error)
    }

    @Test fun aLimitSaysWhatItIs() {
        fun answer(status: Int, body: String): String? { server.next["auth/v1/otp"] = status to body; return send("limit@example.com") }
        assertEquals("Too many tries. Wait a few minutes.", answer(429, """{"error_code":"over_request_rate_limit"}"""))
        for (unexplained in listOf("", "{}", """{"error_code":"something_new"}""")) assertTrue(answer(429, unexplained)!!.startsWith("Can't reach the server."))
        assertTrue(answer(503, """{"error_code":"otp_expired"}""")!!.startsWith("Can't reach the server."))
        assertEquals("Trekk can't send emails yet.", answer(400, """{"error_code":"email_address_not_authorized"}"""))
        // While refreshing a login it is not the user's doing, and nobody is signed out.
        server.add("steady@example.com", password, "steady"); sync.logIn("steady@example.com", password); settle()
        server.expireTokens(); server.next["auth/v1/token"] = 429 to """{"error_code":"over_request_rate_limit"}"""
        sync.now(); assertTrue(settle().error!!.startsWith("Can't reach the server.")); assertEquals("steady@example.com", state.email)
        sync.now(); assertNull(settle().error)
    }

    /** Not a test: `-e hold 600` keeps the pretend server up, so the pages can be opened by hand and photographed. */
    @Test fun hold() {
        val seconds = InstrumentationRegistry.getArguments().getString("hold")?.toLong()
        assumeTrue("needs -e hold seconds", seconds != null)
        newPhone(); spend(1)
        // `-e off yes`: as the real server is now.
        if (InstrumentationRegistry.getArguments().getString("off") == "yes") { server.emailCodes = false; server.linking = false }
        server.add("known@example.com", password, "known_one", "email", "google")
        server.add("abc@username.trekk.invalid", password, "only_name")
        server.add("nameless@example.com", null, null, "google")
        sync.checkOptions(); settle()
        val end = System.currentTimeMillis() + seconds!! * 1000
        while (System.currentTimeMillis() < end) { Thread.sleep(500); server.aMinuteLater() }
    }
}
