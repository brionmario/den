package com.brionmario.den.data

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** The last few searches that led somewhere, newest first. The profile's other devices have them too. [name] is the file, one for each profile. */
class RecentSearches(context: Context, name: String = FILE) {
    private val prefs = context.getSharedPreferences(name, Context.MODE_PRIVATE)
    private val _state = MutableStateFlow(read())
    private var all = _state.value
    private var keep = true
    private var show = true
    val state: StateFlow<List<String>> = _state.asStateFlow()

    /** What the owner lets this profile keep, and whether it shows now. Nothing kept is deleted by it. */
    fun limit(keep: Boolean, show: Boolean) {
        this.keep = keep
        this.show = show
        _state.value = if (keep && show) all else emptyList()
    }

    private fun read(): List<String> =
        prefs.getString("queries", null)?.split('\n')?.filter { it.isNotBlank() }?.take(MAX).orEmpty()

    fun add(query: String) {
        val q = query.trim().replace('\n', ' ').take(200)
        if (q.length < 2 || !keep) return
        save(remember(all, q))
    }

    fun clear() = save(emptyList())

    /** All that is kept, also what doesn't show. */
    internal val everything: List<String> get() = all
    internal fun take(list: List<String>) = save(list)

    private fun save(list: List<String>) {
        prefs.edit().putString("queries", list.joinToString("\n")).apply()
        all = list
        limit(keep, show)
    }

    companion object {
        const val FILE = "recent_searches"
        const val MAX = 8

        /** [query] moved to the front, a different-case copy dropped, at most [MAX]. */
        fun remember(list: List<String>, query: String): List<String> =
            (listOf(query) + list.filterNot { it.equals(query, ignoreCase = true) }).take(MAX)
    }
}
