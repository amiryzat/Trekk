package com.amiryzat.trekk

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.view.accessibility.AccessibilityNodeInfo
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test

/** The sign-in page as the user sees it, read and tapped through Android's accessibility tree. */
class LoginPagesTest : PretendPhone() {
    private val phone = InstrumentationRegistry.getInstrumentation()
    private var app: Activity? = null

    private fun nodes(): List<AccessibilityNodeInfo> {
        phone.uiAutomation.clearCache() // or it answers with what was there before
        val all = mutableListOf<AccessibilityNodeInfo>()
        fun add(node: AccessibilityNodeInfo?) { node ?: return; if (node.isVisibleToUser) all += node; for (i in 0 until node.childCount) add(node.getChild(i)) }
        for (window in phone.uiAutomation.windows) if (window.root?.packageName == context.packageName) add(window.root)
        return all
    }
    private fun AccessibilityNodeInfo.says(words: String) = text?.toString() == words || contentDescription?.toString() == words
    private fun find(words: String) = nodes().firstOrNull { it.says(words) }
    private fun sees(words: String): AccessibilityNodeInfo {
        repeat(100) { find(words)?.let { return it }; Thread.sleep(100) }
        throw AssertionError("“$words” isn't on screen. There is: ${nodes().mapNotNull { it.text ?: it.contentDescription }}")
    }
    /** Waits for one that can be tapped: while pages slide, the old one is there too. */
    private fun tap(words: String) {
        repeat(100) {
            for (found in nodes()) if (found.says(words)) {
                var node: AccessibilityNodeInfo? = found
                while (node != null && !node.isClickable) node = node.parent
                if (node?.isEnabled == true && node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return Thread.sleep(900)
            }
            Thread.sleep(100)
        }
        throw AssertionError("“$words” can't be tapped. There is: ${nodes().mapNotNull { it.text ?: it.contentDescription }}")
    }
    private fun type(field: String, words: String) {
        var node = sees(field)
        while (!node.isEditable) node = node.parent
        assertTrue(node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply { putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, words) })); Thread.sleep(200)
    }
    /** A new activity decides again what to show, from what was saved. */
    private fun open() { close(); app = phone.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)); Thread.sleep(1000) }
    private fun close() { app?.let { phone.runOnMainSync { it.finish() }; phone.waitForIdleSync() }; app = null }
    private fun atHome() = find("Transactions") != null && find("Goals") != null
    private fun back() { phone.uiAutomation.performGlobalAction(android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK); Thread.sleep(900) }

    /** As on the day Trekk was installed. */
    @Before fun installed() {
        phone.uiAutomation.serviceInfo = phone.uiAutomation.serviceInfo.apply { flags = flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS }
        phone.uiAutomation.grantRuntimePermission(context.packageName, "android.permission.POST_NOTIFICATIONS")
    }
    @After fun leave() = close()

    private val signUp = "Don't have an account? Sign up"
    private val newPassword = "Password"
    private val email = "Create Account"
    private fun choosePassword(words: String = password) { sees("Create a password"); sees("Step 2 of 3"); type(newPassword, words); type("Confirm password", words); tap("Continue") }

    @Test fun oneFirstPageAndNoWayAround() {
        server.emailCodes = false; sync.checkOptions(); settle(); server.add("used@example.com", password, "taken_name")
        open(); for (words in listOf("Trekk", "Email or username", "Password", "Forgot password?", "Sign In", "Sign in with Google", signUp)) sees(words); assertFalse(atHome())
        tap(signUp); sees(email); sees("Step 1 of 3"); type("Email", "used@example.com"); tap("Continue"); sees("That email already has a Trekk account. Sign in with it instead.")
        type("Email", "free@example.com"); tap("Continue"); choosePassword("seven77"); sees("Use at least 8 characters."); tap("Back"); sees("free@example.com")
        tap("Already have an account? Sign in"); sees("Forgot password?"); type("Email or username", "nobody@example.com"); type("Password", "not the password"); tap("Sign In")
        sees("Wrong username, email or password. No password yet? Use Google."); assertNull(state.email)
        tap("Forgot password?"); sees("Forgot your password?"); sees("nobody@example.com")
        tap("Back"); tap(signUp); sees("nobody@example.com"); tap("Back"); assertFalse(atHome()); sees("Sign in with Google"); open(); assertFalse("not after a restart either", atHome())
        assertTrue(state.needsSignIn)
    }

    @Test fun aNewAccountOpensHomeAlsoWhenItsFirstSyncFails() {
        server.emailCodes = false; sync.checkOptions(); settle(); server.add("used@example.com", password, "taken_name"); open()
        tap(signUp); type("Email", "some.one@example.com"); tap("Continue"); choosePassword()
        sees("Choose a username"); sees("Step 3 of 3"); sees("some.one"); assertEquals(1, server.users.size)
        // Back and forth keeps what was typed.
        tap("Back"); sees("Create a password"); tap("Back"); sees("some.one@example.com"); tap("Continue"); sees("Create a password"); tap("Continue"); type("Username", "taken_name"); tap("Sign Up"); sees("That username is taken. Choose another one.")
        server.offline = true; type("Username", "someone_new"); tap("Sign Up"); sees("Can't reach the server. Check your connection."); server.offline = false
        server.broken = "rest/v1/items"; tap("Sign Up"); sees("Transactions")
        assertTrue(atHome()); assertEquals("someone_new" to "some.one@example.com", server.users.last().run { username to typed }); assertTrue(state.linked && !state.needsSignIn)
        close(); signOut(); server.broken = "rest/v1/items"; open()
        sees("Welcome back"); type("Email or username", "Some.One@example.com"); type("Password", password); tap("Sign In")
        sees("Continue, sync later"); assertFalse("a login waits for its data", atHome()); server.broken = null; tap("Try Again"); sees("Transactions")
    }

    @Test fun aCodeOnItsWaySurvivesARestart() {
        open(); tap(signUp); type("Email", "coded@example.com"); tap("Continue"); sees("Check your inbox"); sees("Step 1 of 3")
        open(); sees("Check your inbox"); sees("Enter the 6-digit code sent to\ncoded@example.com"); assertFalse(atHome())
        type("Code", PretendServer.code); choosePassword(); sees("Choose a username"); sees("coded"); assertFalse(atHome()); assertNull(state.email)
        type("Username", "coded_one"); tap("Sign Up"); sees("Transactions")
        assertEquals("coded@example.com", state.email); assertEquals("coded_one", shown); close(); signOut(); assertEquals("coded@example.com", logIn("coded_one").email)
    }

    /** The password is never kept, so a new activity asks for it again. */
    @Test fun aRestartBeforeTheUsernameAsksForThePasswordAgain() {
        server.emailCodes = false; sync.checkOptions(); settle(); open(); tap(signUp); type("Email", "some.one@example.com"); tap("Continue"); choosePassword(); sees("Choose a username")
        phone.runOnMainSync { app!!.recreate() }; Thread.sleep(1500); choosePassword(); sees("Choose a username"); sees("some.one"); tap("Sign Up"); sees("Transactions")
        assertEquals("some.one@example.com", server.users.single().typed)
    }

    /** An expired login leaves Trekk open. */
    @Test fun anExpiredLoginGetsToThePagesAndBack() {
        val user = server.add("a@example.com", password, "person_a"); logIn("a@example.com"); spend(1); expire(user); assertFalse(state.needsSignIn)
        open(); assertTrue(atHome()); tap("More"); tap("person_a"); sees("Your login expired. Sign in again to keep syncing.")
        tap("Sign In"); sees("Forgot password?"); tap("Not now"); assertTrue(state.linked)
        close(); send("coded@example.com"); open(); sees("Check your inbox"); assertFalse(atHome())
        tap("Back"); tap("Back"); tap("Not now"); sees("Transactions"); open(); assertTrue(atHome())
    }

    @Test fun aNameIsAskedForBeforeHomeAndAfterARestart() {
        server.add("other@example.com", password, "taken_name")
        val user = server.add("nameless@example.com", null, null, "google")
        open(); sync.startLogin("google") {}; comeBack("?code=${user.id}")
        sees("Choose a username"); assertFalse(atHome()); assertNull(find("Not now"))
        open(); sees("Choose a username"); back(); assertFalse(atHome())
        open(); type("Username", "taken_name"); tap("Continue"); sees("That username is taken. Choose another one."); sees("Not now")
        type("Username", "free_name"); tap("Continue"); sees("Transactions"); assertEquals("free_name", user.username)
    }

    @Test fun theTypedEmailIsVerifiedInProfile() {
        server.emailCodes = false; sync.checkOptions(); settle()
        sync.signUp("typed_one", password, "Typed.One@example.com"); settle(); val mine = data.userId; spend(1); settle()
        open(); tap("More"); tap("typed_one"); sees("Typed.One@example.com\nNot verified")
        tap("Verify Email"); sees("Trekk can't send emails yet."); assertFalse("POST auth/v1/otp" in server.asked)
        // As soon as the owner has set up the mail service, without a restart.
        server.emailCodes = true; tap("Verify Email"); sees("Check your inbox"); sees("Enter the 6-digit code sent to\nTyped.One@example.com")
        type("Code", "000000"); sees("That code is wrong or has expired."); assertEquals("", state.email)
        tap("Back"); sees("Typed.One@example.com\nNot verified"); tap("Verify Email"); sees("Check your inbox"); assertEquals("the first code still works", 1, server.asked.count { it == "POST auth/v1/otp" })
        type("Code", PretendServer.code); sees("typed.one@example.com · Verified"); assertNull(find("Verify Email"))
        assertEquals("typed.one@example.com" to null, state.email to state.typedEmail); assertEquals(mine, data.userId); assertEquals(1, server.users.size); assertEquals(listOf(1L), amounts)
    }

    /** Both buttons at the end of Profile ask first, and Cancel changes nothing. A question lies in front, so [tap] finds its button first. */
    @Test fun profileSignsOutAndDeletes() {
        server.add("a@example.com", password, "person_a"); logIn("a@example.com"); spend(1); settle()
        open(); tap("More"); tap("person_a"); sees("a@example.com · Verified"); sees("Change Password")
        tap("Sign Out"); sees("Sign out of Trekk?"); tap("Cancel"); tap("Delete Account"); sees("Delete your account and cloud data?"); tap("Cancel")
        assertEquals("a@example.com", state.email); assertEquals(1, server.users.size)
        tap("Sign Out"); sees("Sign out of Trekk?"); tap("Sign Out"); sees("Forgot password?"); assertFalse(atHome()); assertEquals(1, server.users.size)
        type("Email or username", "person_a"); type("Password", password); tap("Sign In"); sees("Transactions"); settle(); assertEquals(listOf(1L), amounts)
        tap("More"); tap("person_a"); tap("Delete Account"); tap("Delete"); sees("Forgot password?"); assertFalse(atHome()); assertTrue(server.users.isEmpty())
    }

    /** Until 0.10.0 Trekk could be used without an account. */
    @Test fun whatWasRecordedWithoutAnAccountIsOffered() {
        server.add("a@example.com", password, "person_a"); spend(1); open(); sees("Forgot password?"); assertFalse(atHome())
        type("Email or username", "person_a"); type("Password", password); tap("Sign In")
        sees("Add the data on this phone?"); sees("You recorded 1 payment before signing in. They can be copied to your account and backed up online, or stay on this phone, separate from your account.")
        back(); sees("Add the data on this phone?"); tap("Add to My Account"); sees("Spending Trend"); settle(); assertEquals(listOf(1L), amounts)
    }

    @Test fun theLinkInAResetEmailOpensItsPage() {
        val user = server.add("forgot@example.com", "the old password", "forgot_one")
        send("forgot@example.com", recovering = true); open(); assertFalse(atHome())
        comeBack(server.link(user)); sees("New password"); type(newPassword, password); type("Confirm password", password); tap("Save Password")
        sees("Password changed."); sees("forgot@example.com"); type("Password", password); tap("Sign In"); sees("Transactions"); assertEquals("forgot@example.com", state.email)
    }
}
