package com.amiryzat.trekk.domain

/** A login's one name, which nobody else can have. The server has the last word: the same rule is in
 *  supabase/migrations and supabase/functions/username. Ported from the iPhone app. */
object Username {
    /** Accounts made with a username have no email, so the login server gets an address that can't exist. Never shown. */
    const val noEmail = "@username.trekk.invalid"

    fun problem(name: String): String? = when {
        !name.all(::isAllowed) -> "Use only letters A to Z, numbers, dots and underscores."
        name.length !in 3..20 -> "Use 3 to 20 letters, numbers, dots or underscores."
        else -> null
    }

    /** Something to start from: "amir.test+shop@example.com" gives "amir.test". Empty when too little is left. */
    fun suggestion(email: String?): String =
        email.orEmpty().takeWhile { it != '@' && it != '+' }.filter(::isAllowed).take(20).let { if (problem(it) == null) it else "" }

    private fun isAllowed(c: Char) = c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c == '.' || c == '_'
}
