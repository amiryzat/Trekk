package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** Synthetic data. The same rules are tested in CardStyleTests.swift. */
class CardStyleTest {
    @Test fun followsTheProviderUntilTheUserChooses() {
        val automatic = CardStyle.of(Provider.RYT, AccountExtra())
        assertEquals("ryt", automatic.logo?.id); assertEquals(automatic.logo?.glow, automatic.design.glow); assertEquals("Bank", automatic.kind)
        assertEquals("E-Wallet", CardStyle.of(Provider.TNG, AccountExtra()).kind)
        val cash = CardStyle.of(Provider.CASH, AccountExtra())
        assertNull(cash.logo); assertEquals(listOf("cash", "obsidian", "Cash"), listOf(cash.icon.id, cash.design.id, cash.kind))
        val chosen = CardStyle.of(Provider.OTHER, AccountExtra(logo = "cimb", design = "glacier", icon = "work"))
        assertEquals(listOf("cimb", "work", "Bank"), listOf(chosen.logo?.id, chosen.icon.id, chosen.kind)); assertTrue(chosen.design.isLight)
        assertNull(CardStyle.of(Provider.RYT, AccountExtra(logo = CardStyle.NO_LOGO)).logo)
        assertEquals("from a newer version", automatic, CardStyle.of(Provider.RYT, AccountExtra(logo = "future", design = "future", icon = "future")))
    }

    @Test fun everyLogoHasAPicture() {
        assertEquals(BankLogo.all.size, BankLogo.all.map { it.id }.toSet().size)
        for (logo in BankLogo.all) assertNotNull(logo.id, runCatching { R.drawable::class.java.getField("logo_${logo.id}") }.getOrNull())
        for (p in Provider.entries) if (p.logoId != null) assertEquals(p, BankLogo.find(p.logoId)?.provider)
    }
}
