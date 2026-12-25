package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** The same cases as UsernameTests on the iPhone. All data is synthetic. */
class UsernameTest {
    @Test fun theRuleIsTheServersRule() {
        for (good in listOf("abc", "Amir_99", "a.b", "...", "twenty_characters_ok")) assertNull(good, Username.problem(good))
        for (bad in listOf("", "ab", "has space", "a@b", "ámir", "zzz😀", "twenty_one_characters", "line\nbreak", "one-two")) assertNotNull(bad, Username.problem(bad))
        assertEquals("synthetic.name", Username.suggestion("synthetic.name+shop@example.com"))
        assertEquals("averylongsyntheticad", Username.suggestion("a-very-long-synthetic-address@example.com"))
        for (none in listOf("ab@example.com", "", null)) assertEquals("", Username.suggestion(none))
    }

    @Test fun homeUsesTheUsernameFirst() {
        assertEquals("synthetic_1", DisplayName.of("synthetic_1", "Synthetic", "s@example.com"))
        assertEquals("Synthetic", DisplayName.of(" ", "Synthetic", "s@example.com"))
        assertEquals("Synthetic Name", DisplayName.of(null, null, "synthetic.name99+x@example.com"))
        assertNull(DisplayName.of(null, "", ""))
    }
}
