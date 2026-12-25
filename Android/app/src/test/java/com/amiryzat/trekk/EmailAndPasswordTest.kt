package com.amiryzat.trekk

import com.amiryzat.trekk.domain.EmailAddress
import com.amiryzat.trekk.domain.PasswordRules
import org.junit.Assert.*
import org.junit.Test

/** The same cases as on the iPhone. All data is synthetic. */
class EmailAndPasswordTest {
    @Test fun onlyWhatIsClearlyNotAnAddressIsRefused() {
        for (good in listOf("a@example.com", " A.b+shop@Example.co.uk\n", "a@b@example.com", "x@company.my", "é@exämple.com", "a@example.museum", "a".repeat(64) + "@example.com"))
            assertTrue(good, EmailAddress.isValid(good))
        for (bad in listOf("", "@", "a", "a@", "@example.com", "a@example", "a@example.", "a@.com", "a@exa..mple.com", "a b@example.com", "a@exam ple.com", "a\u0000@example.com",
            "a@example.c", "a@example.c0m", "a".repeat(65) + "@example.com", "a@" + "b".repeat(250) + ".com")) assertFalse(bad, EmailAddress.isValid(bad))
        assertEquals("A@Example.com", EmailAddress.clean(" A@Example.com ")); assertEquals("a@example.com", EmailAddress.key(" A@Example.com "))
    }

    @Test fun oneSlipInACommonDomainIsOffered() {
        for ((typed, meant) in mapOf("gmial.com" to "gmail.com", "gmal.com" to "gmail.com", "gmaill.com" to "gmail.com", "gmail.co" to "gmail.com", "gmail.con" to "gmail.com",
            "yaho.com" to "yahoo.com", "hotmial.com" to "hotmail.com", "outlok.com" to "outlook.com", "GMIAL.com" to "gmail.com")) assertEquals("Synthetic+a@$meant", EmailAddress.suggestion(" Synthetic+a@$typed"))
        for (fine in listOf("mail.com", "ymail.com", "me.com", "company.my", "gmail.com", "Gmail.com", "", "gm")) assertNull(fine, EmailAddress.suggestion("a@$fine"))
        for (none in listOf("", "gmial.com", "@gmial.com")) assertNull(none, EmailAddress.suggestion(none))
    }

    @Test fun newPasswordsHaveEightCharactersAndAreNotObvious() {
        fun problem(password: String, again: String = password) = PasswordRules.problem(password, again, "Synthetic.Person", "synthetic.shopper@example.com")
        for (good in listOf("zz-pass8", "four random words", " spaces stay put ", "correct horse battery", "é".repeat(7) + "synthetic", "😀🍎🚗🌧📎🎲🧦🪁🐙🌵🎷🧊🛶🪴🔑")) assertNull(good, problem(good))
        val short = "Use at least 8 characters."
        for (bad in listOf("", "a", "seven77", "😀".repeat(7))) assertEquals(bad, short, problem(bad))
        assertEquals("That password is too long. Use at most 72 characters.", problem("é".repeat(18) + "synthetic words that go on".repeat(2)))
        for (easy in listOf("password", "Password1", "12345678", "87654321", "qwertyui", "abcabcab", "aaaaaaaa", "aaaaaaaaaaaaaaa", "123456789012345", "098765432109876", "abcdefghijklmno", "onmlkjihgfedcba", "qwertyuiopasdfg", "passwordpassword", "Synthetic.Person", "synthetic.personsynthetic.person",
            "synthetic.shopper", "Synthetic.Shopper@example.com")) assertEquals(easy, "That password is too easy to guess.", problem(easy))
        assertEquals("The passwords aren't the same.", problem("four random words", "four random word"))
        assertEquals(15, PasswordRules.length("é".repeat(7) + "12345678"))
    }
}
