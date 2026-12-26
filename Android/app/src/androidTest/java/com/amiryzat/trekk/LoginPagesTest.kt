package com.amiryzat.trekk

import org.junit.Assert.*
import org.junit.Test

/** The sign-in page as the user sees it. */
class LoginPagesTest : PretendScreen() {
    private fun atHome() = find("Statistics") != null && find("Goals") != null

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
        server.broken = "rest/v1/items"; tap("Sign Up"); sees("Statistics")
        assertTrue(atHome()); assertEquals("someone_new" to "some.one@example.com", server.users.last().run { username to typed }); assertTrue(state.linked && !state.needsSignIn)
        close(); signOut(); server.broken = "rest/v1/items"; open()
        sees("Welcome back"); type("Email or username", "Some.One@example.com"); type("Password", password); tap("Sign In")
        sees("Continue, sync later"); assertFalse("a login waits for its data", atHome()); server.broken = null; tap("Try Again"); sees("Statistics")
    }

    @Test fun aCodeOnItsWaySurvivesARestart() {
        open(); tap(signUp); type("Email", "coded@example.com"); tap("Continue"); sees("Check your inbox"); sees("Step 1 of 3")
        open(); sees("Check your inbox"); sees("Enter the 6-digit code sent to\ncoded@example.com"); assertFalse(atHome())
        type("Code", PretendServer.code); choosePassword(); sees("Choose a username"); sees("coded"); assertFalse(atHome()); assertNull(state.email)
        type("Username", "coded_one"); tap("Sign Up"); sees("Statistics")
        assertEquals("coded@example.com", state.email); assertEquals("coded_one", shown); close(); signOut(); assertEquals("coded@example.com", logIn("coded_one").email)
    }

    /** The password is never kept, so a new activity asks for it again. */
    @Test fun aRestartBeforeTheUsernameAsksForThePasswordAgain() {
        server.emailCodes = false; sync.checkOptions(); settle(); open(); tap(signUp); type("Email", "some.one@example.com"); tap("Continue"); choosePassword(); sees("Choose a username")
        phone.runOnMainSync { app!!.recreate() }; Thread.sleep(1500); choosePassword(); sees("Choose a username"); sees("some.one"); tap("Sign Up"); sees("Statistics")
        assertEquals("some.one@example.com", server.users.single().typed)
    }

    /** An expired login leaves Trekk open. */
    @Test fun anExpiredLoginGetsToThePagesAndBack() {
        val user = server.add("a@example.com", password, "person_a"); logIn("a@example.com"); spend(1); expire(user); assertFalse(state.needsSignIn)
        open(); assertTrue(atHome()); tap("More"); tap("person_a"); sees("Your login expired. Sign in again to keep syncing.")
        tap("Sign In"); sees("Forgot password?"); tap("Not now"); assertTrue(state.linked)
        close(); send("coded@example.com"); open(); sees("Check your inbox"); assertFalse(atHome())
        tap("Back"); tap("Back"); tap("Not now"); sees("Statistics"); open(); assertTrue(atHome())
    }

    @Test fun aNameIsAskedForBeforeHomeAndAfterARestart() {
        server.add("other@example.com", password, "taken_name")
        val user = server.add("nameless@example.com", null, null, "google")
        open(); sync.startLogin("google") {}; comeBack("?code=${user.id}")
        sees("Choose a username"); assertFalse(atHome()); assertNull(find("Not now"))
        open(); sees("Choose a username"); back(); assertFalse(atHome())
        open(); type("Username", "taken_name"); tap("Continue"); sees("That username is taken. Choose another one."); sees("Not now")
        type("Username", "free_name"); tap("Continue"); sees("Statistics"); assertEquals("free_name", user.username)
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
        type("Email or username", "person_a"); type("Password", password); tap("Sign In"); sees("Statistics"); settle(); assertEquals(listOf(1L), amounts)
        tap("More"); tap("person_a"); tap("Delete Account"); tap("Delete"); sees("Forgot password?"); assertFalse(atHome()); assertTrue(server.users.isEmpty())
    }

    /** Until 0.10.0 Trekk could be used without an account. */
    @Test fun whatWasRecordedWithoutAnAccountIsOffered() {
        server.add("a@example.com", password, "person_a"); spend(1); open(); sees("Forgot password?"); assertFalse(atHome())
        type("Email or username", "person_a"); type("Password", password); tap("Sign In")
        sees("Add the data on this phone?"); sees("You recorded 1 payment before signing in. They can be copied to your account and backed up online, or stay on this phone, separate from your account.")
        back(); sees("Add the data on this phone?"); tap("Add to My Account"); sees("Spent this week"); settle(); assertEquals(listOf(1L), amounts)
    }

    @Test fun theLinkInAResetEmailOpensItsPage() {
        val user = server.add("forgot@example.com", "the old password", "forgot_one")
        send("forgot@example.com", recovering = true); open(); assertFalse(atHome())
        comeBack(server.link(user)); sees("New password"); type(newPassword, password); type("Confirm password", password); tap("Save Password")
        sees("Password changed."); sees("forgot@example.com"); type("Password", password); tap("Sign In"); sees("Statistics"); assertEquals("forgot@example.com", state.email)
    }
}
