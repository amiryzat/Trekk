package com.amiryzat.trekk.domain

/** What Home calls the user. Ported from the iPhone app. */
object DisplayName {
    /** The login's own name, then the username from Profile, then one made from the email. Null when there is none. */
    fun of(account: String?, username: String?, email: String?): String? =
        listOf(account, username).firstNotNullOfOrNull { it?.trim()?.ifEmpty { null } } ?: email?.let(::fromEmail)

    /** "amir.test+shop99@example.com" is "Amir Test". */
    fun fromEmail(email: String): String? {
        val local = email.takeWhile { it != '@' && it != '+' }
        val words = local.split(Regex("[^\\p{L}]+")).filter { it.isNotEmpty() }
        return words.joinToString(" ") { word -> word.replaceFirstChar { it.uppercase() } }.ifEmpty { local }.ifEmpty { null }
    }
}
