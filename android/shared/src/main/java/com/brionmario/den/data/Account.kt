package com.brionmario.den.data

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient
import java.io.File

/**
 * One profile's account on the computer, as it last told of it: what the owner lets it keep and show, and what
 * a private one shows once its password was typed. The rules are those of web/lib/den.tsx, Account.swift and
 * `Accounts` in server/den_admin.py. A null [dir] keeps it in memory only.
 */
class Account(dir: File?) {
    /** What the owner lets this profile do. */
    @Serializable
    data class Rules(val history: Boolean = true, val share: Boolean = true, val searches: Boolean = true, val private: Boolean = false)

    /** What a private profile shows once its password was typed. */
    @Serializable
    data class Showing(val history: Boolean = true, val downloads: Boolean = true, val searches: Boolean = true)

    @Serializable
    data class State(
        val rules: Rules = Rules(),
        val chosen: Showing = Showing(),
        /** What the password opened. In memory only, so it is asked for again when the app starts. */
        @Transient val token: String? = null,
        /** The computer lets this open account have TMDB's adult titles. Never kept, as [token]. */
        @Transient val adult: Boolean = false,
    ) {
        /** A private profile's password was typed, and it hasn't been closed since. */
        val open: Boolean get() = rules.private && token != null
        /** A private profile keeps everything as usual, and shows none of it until then. */
        val showing: Showing get() = if (!rules.private) Showing() else if (open) chosen else NOTHING
        /** What was watched is kept and shows, so it can be marked too. */
        val marks: Boolean get() = rules.history && showing.history

        // Not the token, wherever a state is printed.
        override fun toString() = "State(rules=$rules, chosen=$chosen, open=$open)"
    }

    private val file = dir?.let { File(it, "account.json") }
    private val _state = MutableStateFlow(file?.takeIf { it.exists() }?.let { f -> runCatching { json.decodeFromString(State.serializer(), f.readText()) }.getOrNull() } ?: State())
    val state: StateFlow<State> = _state.asStateFlow()

    @Synchronized
    private fun update(change: (State) -> State) {
        val old = _state.value
        val next = change(old)
        _state.value = next
        if (file != null && (next.rules != old.rules || next.chosen != old.chosen)) replace(file, json.encodeToString(State.serializer(), next))
    }

    /** What the computer says now. The last answer holds until the next. */
    fun follow(rules: Rules) = update { if (rules.private) it.copy(rules = rules) else it.copy(rules = rules, token = null, adult = false) }

    fun unlocked(token: String) = update { it.copy(token = token, adult = false) }
    fun locked() = update { it.copy(token = null, adult = false) }
    fun show(change: (Showing) -> Showing) = update { it.copy(chosen = change(it.chosen)) }
    fun allow(adult: Boolean) = update { it.copy(adult = adult && it.open) }
}

private val NOTHING = Account.Showing(history = false, downloads = false, searches = false)

/** Writes [text] beside [file], then moves it over, so a stop midway leaves the old one. */
internal fun replace(file: File, text: String) {
    runCatching {
        file.parentFile?.mkdirs()
        val fresh = File(file.path + ".new")
        fresh.writeText(text)
        if (!fresh.renameTo(file)) fresh.delete()
    }
}
