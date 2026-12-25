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
        var node = sees(field) // the name of a field is a child of it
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
        firstStart()
    }
    @After fun leave() = close()

    @Test fun createAccountOpensRegistrationAndOnlyTheGuestLinkOpensHome() {
        server.emailCodes = false; sync.checkOptions(); settle()
        open(); sees("Continue with Google"); sees("Log In"); assertFalse(atHome())
        tap("Create Account"); sees("Create account"); sees("Username"); sees("Repeat password"); assertFalse(atHome())
        type("Username", "someone_new"); type("Password", "too short"); type("Repeat password", "too short"); tap("Create Account")
        assertFalse(atHome()); assertNull(state.email); assertTrue(state.needsSignIn)
        tap("Log in instead"); sees("Welcome back"); tap("Create account"); sees("Repeat password"); tap("Log in instead")
        type("Username or email", "nobody"); type("Password", "not the password"); tap("Log In"); assertFalse(atHome()); assertNull(state.email)
        tap("Forgot password?"); sees("Forgot your password?"); assertFalse(atHome())
        back(); back(); back(); assertFalse(atHome()); open(); assertFalse("not after a restart either", atHome())
        tap("Continue without an account"); sees("Transactions"); assertTrue(atHome() && state.asGuest)
        open(); assertTrue("chosen once", atHome())
    }

    @Test fun aNewAccountOpensHomeAlsoWhenItsFirstSyncFails() {
        server.emailCodes = false; sync.checkOptions(); settle(); open()
        tap("Create Account"); type("Username", "someone_new"); type("Password", password); type("Repeat password", password)
        server.broken = "rest/v1/items"; tap("Create Account"); sees("Transactions")
        assertTrue(atHome()); assertEquals("someone_new", server.users.single().username); assertTrue(state.linked && !state.needsSignIn)
        close(); signOut(); server.broken = "rest/v1/items"; open()
        tap("Log In"); type("Username or email", "someone_new"); type("Password", password); tap("Log In")
        sees("Continue, sync later"); assertFalse("a login waits for its data", atHome()); server.broken = null; tap("Try Again"); sees("Transactions")
    }

    @Test fun aCodeOnItsWaySurvivesARestart() {
        open(); tap("Create Account"); sees("What's your email?"); type("Email", "coded@example.com"); tap("Continue"); sees("Enter the code")
        open(); sees("Enter the code"); sees("We sent it to coded@example.com."); assertFalse(atHome())
        type("6-digit code", PretendServer.code); sees("Almost done"); assertNull(find("Skip for now")); assertFalse(atHome()); assertNull(state.email)
        type("Username", "coded_one"); type("Password", password); type("Repeat password", password); tap("Create Account"); sees("Transactions")
        assertEquals("coded@example.com", state.email); assertEquals("coded_one", shown)
    }

    @Test fun aGuestsCodeAlsoOpensItsPageUntilTheyLeaveIt() {
        asGuest(); send("coded@example.com"); open(); sees("Enter the code"); assertFalse(atHome())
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

    @Test fun aGuestIsAskedAboutTheirDataAndProfileOpensThePages() {
        server.add("a@example.com", password, "person_a"); asGuest(); spend(1); open()
        tap("More"); sees("Guest"); sees("Not backed up. Create an account"); tap("Guest"); sees("You're using Trekk as a guest. Your data is only on this phone.")
        tap("Create Account"); sees("What's your email?"); tap("Log in instead"); tap("Back"); tap("Not now"); assertFalse(state.linked)
        tap("Log In"); sees("Welcome back"); type("Username or email", "person_a"); type("Password", password); tap("Log In")
        assertTrue("signing in leads Home", nodes().none { it.says("Profile") && it.isHeading }); sees("Add the data on this phone?"); sees("You recorded 1 payment before signing in. They can be copied to your account and backed up online, or stay on this phone, separate from your account.")
        back(); sees("Add the data on this phone?"); tap("Add to My Account"); sees("Spending Trend"); settle(); assertEquals(listOf(1L), amounts)
    }

    @Test fun theLinkInAResetEmailOpensItsPage() {
        val user = server.add("forgot@example.com", "the old password", "forgot_one")
        asGuest(); send("forgot@example.com", recovering = true); open(); assertTrue(atHome())
        comeBack(server.link(user)); sees("New password"); type("Password", password); type("Repeat password", password); tap("Save Password")
        sees("Password changed. Log in with the new one."); sees("forgot@example.com"); type("Password", password); tap("Log In"); sees("Transactions"); assertEquals("forgot@example.com", state.email)
    }
}
