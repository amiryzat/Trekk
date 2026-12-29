package com.amiryzat.trekk.domain

// How an account's card looks: its logo, colours and icon. The ids are stored and synced, and are the same on iPhone
// (CardStyle.swift), so never rename one. The picture of a logo is the drawable `logo_<id>`.

/** [glow]: the card's glow while the user hasn't chosen a design. */
data class BankLogo(val id: String, val name: String, val kind: Kind, val glow: Int) {
    enum class Kind(val label: String) { BANK("Bank"), EWALLET("E-Wallet"), SAVING("Savings") }

    /** The provider whose alerts belong to this logo, for a new account. */
    val provider get() = Provider.entries.find { it.logoId == id }

    companion object {
        val all = listOf(
            BankLogo("maybank", "Maybank", Kind.BANK, 0xF2B632),
            BankLogo("cimb", "CIMB", Kind.BANK, 0xD8232A),
            BankLogo("publicbank", "Public Bank", Kind.BANK, 0xD7263D),
            BankLogo("rhb", "RHB", Kind.BANK, 0x1B75BC),
            BankLogo("hongleong", "Hong Leong Bank", Kind.BANK, 0x2563C9),
            BankLogo("ambank", "AmBank", Kind.BANK, 0xE4343B),
            BankLogo("bankislam", "Bank Islam", Kind.BANK, 0xF0205F),
            BankLogo("bankrakyat", "Bank Rakyat", Kind.BANK, 0x2A78C8),
            BankLogo("muamalat", "Bank Muamalat", Kind.BANK, 0xF28C28),
            BankLogo("bsn", "BSN", Kind.BANK, 0x1FA3A0),
            BankLogo("agrobank", "Agrobank", Kind.BANK, 0xE0262D),
            BankLogo("affin", "Affin Bank", Kind.BANK, 0x2B7BD6),
            BankLogo("alliance", "Alliance Bank", Kind.BANK, 0x2F6FC4),
            BankLogo("mbsb", "MBSB Bank", Kind.BANK, 0x1E88D0),
            BankLogo("alrajhi", "Al Rajhi Bank", Kind.BANK, 0x4B4BE0),
            BankLogo("uob", "UOB", Kind.BANK, 0x2D5FC0),
            BankLogo("ocbc", "OCBC", Kind.BANK, 0xE3322B),
            BankLogo("hsbc", "HSBC", Kind.BANK, 0xDB2B2B),
            BankLogo("stanchart", "Standard Chartered", Kind.BANK, 0x2FB457),
            BankLogo("ryt", "Ryt Bank", Kind.BANK, 0x4AA3E8),
            BankLogo("gxbank", "GXBank", Kind.BANK, 0x8A4DE8),
            BankLogo("aeon", "AEON Bank", Kind.BANK, 0xF032B8),
            BankLogo("boostbank", "Boost Bank", Kind.BANK, 0xF0243F),
            BankLogo("kafdigital", "KAF Digital Bank", Kind.BANK, 0xE07A32),
            BankLogo("tng", "Touch 'n Go", Kind.EWALLET, 0x2B7BE0),
            BankLogo("mae", "MAE", Kind.EWALLET, 0xFFD91A),
            BankLogo("boost", "Boost", Kind.EWALLET, 0xF0243F),
            BankLogo("grab", "GrabPay", Kind.EWALLET, 0x1DB954),
            BankLogo("shopeepay", "ShopeePay", Kind.EWALLET, 0xEE5A2D),
            BankLogo("bigpay", "BigPay", Kind.EWALLET, 0x2FA8E0),
            BankLogo("setel", "Setel", Kind.EWALLET, 0x1FA8FF),
            BankLogo("spay", "S Pay Global", Kind.EWALLET, 0xFF7F1A),
            BankLogo("merchantrade", "Merchantrade", Kind.EWALLET, 0xE0403A),
            BankLogo("aeonwallet", "AEON Wallet", Kind.EWALLET, 0xB0308F),
            BankLogo("wise", "Wise", Kind.EWALLET, 0x8FD66B),
            BankLogo("tabunghaji", "Tabung Haji", Kind.SAVING, 0x8BC540),
            BankLogo("asnb", "ASNB", Kind.SAVING, 0x3A5CF0),
            BankLogo("epf", "EPF", Kind.SAVING, 0xD83A3A),
            BankLogo("stashaway", "StashAway", Kind.SAVING, 0x2F7FE0),
            BankLogo("versa", "Versa", Kind.SAVING, 0x2A8CB0),
            BankLogo("wahed", "Wahed", Kind.SAVING, 0xF2C52E),
        )

        fun find(id: String?) = all.find { it.id == id }
    }
}

/** [glow]: the colour in the bottom right corner; null has none. [isLight]: a light card, with dark text. */
data class CardDesign(val id: String, val name: String, val glow: Int?, val isLight: Boolean = false) {
    companion object {
        val all = listOf(
            CardDesign("obsidian", "Obsidian", null),
            CardDesign("midnight", "Midnight", 0x2F6BFF),
            CardDesign("sky", "Sky", 0x4AA3E8),
            CardDesign("emerald", "Emerald", 0x18B07B),
            CardDesign("amethyst", "Amethyst", 0x8A4DE8),
            CardDesign("orchid", "Orchid", 0xF04A9A),
            CardDesign("rosegold", "Rose Gold", 0xE79AA6),
            CardDesign("crimson", "Crimson", 0xE0353F),
            CardDesign("sunset", "Sunset", 0xF9732E),
            CardDesign("gold", "Gold", 0xD9A833),
            CardDesign("silver", "Silver", 0xB8BEC8),
            CardDesign("glacier", "Glacier", null, isLight = true),
        )

        fun find(id: String?) = all.find { it.id == id }
    }
}

data class CardIcon(val id: String, val name: String) {
    companion object {
        val all = listOf(CardIcon("card", "Card"), CardIcon("bank", "Bank"), CardIcon("cash", "Cash"), CardIcon("wallet", "Wallet"), CardIcon("savings", "Savings"), CardIcon("work", "Work"), CardIcon("family", "Family"), CardIcon("phone", "Phone"), CardIcon("paylater", "PayLater"))

        fun find(id: String?) = all.find { it.id == id }
    }
}

/** The logo a card gets by itself. */
val Provider.logoId get() = when (this) {
    Provider.MAYBANK -> "maybank"
    Provider.GXBANK -> "gxbank"
    Provider.RYT -> "ryt"
    Provider.TNG -> "tng"
    Provider.BANK_ISLAM -> "bankislam"
    Provider.AEON -> "aeon"
    Provider.CASH, Provider.CREDIT_CARD, Provider.PAYLATER, Provider.OTHER -> null
}

val Provider.iconId get() = when (this) {
    Provider.CASH -> "cash"
    Provider.CREDIT_CARD -> "card"
    Provider.PAYLATER -> "paylater"
    else -> "bank"
}

/** What a card shows, from the user's choices or else from the provider. [kind] stands under the account's name. */
data class CardStyle(val logo: BankLogo?, val icon: CardIcon, val design: CardDesign, val kind: String, val payLaterAccountId: String? = null) {
    companion object {
        /** Stored in `logo` when the user wants the plain icon although the provider has a logo. */
        const val NO_LOGO = "none"

        fun of(provider: Provider, extra: AccountExtra, accountId: String? = null): CardStyle {
            // A logo from a newer version than this one falls back to the provider's.
            val logo = if (extra.logo == NO_LOGO) null else BankLogo.find(extra.logo) ?: BankLogo.find(provider.logoId)
            return CardStyle(logo, CardIcon.find(extra.icon) ?: CardIcon.find(provider.iconId)!!,
                CardDesign.find(extra.design) ?: logo?.let { CardDesign("", "Automatic", it.glow) } ?: CardDesign.all[0],
                when (provider) {
                    Provider.CASH, Provider.CREDIT_CARD, Provider.PAYLATER -> provider.label
                    else -> (logo ?: BankLogo.find(provider.logoId))?.kind?.label ?: "Account"
                }, accountId.takeIf { provider == Provider.PAYLATER && extra.logo == null && extra.icon == null })
        }
    }
}

val Account.style get() = CardStyle.of(provider, extra, id)
