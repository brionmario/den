package com.yeshandev.kinematv.data

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** The last few searches that led somewhere, newest first. Kept on this device only. [name] is the file, one for each profile. */
class RecentSearches(context: Context, name: String = FILE) {
    private val prefs = context.getSharedPreferences(name, Context.MODE_PRIVATE)
    private val _state = MutableStateFlow(read())
    val state: StateFlow<List<String>> = _state.asStateFlow()

    private fun read(): List<String> =
        prefs.getString("queries", null)?.split('\n')?.filter { it.isNotBlank() }?.take(MAX).orEmpty()

    fun add(query: String) {
        val q = query.trim().replace('\n', ' ').take(200)
        if (q.length < 2) return
        save(remember(_state.value, q))
    }

    fun clear() = save(emptyList())

    private fun save(list: List<String>) {
        prefs.edit().putString("queries", list.joinToString("\n")).apply()
        _state.value = list
    }

    companion object {
        const val FILE = "recent_searches"
        const val MAX = 8

        /** [query] moved to the front, a different-case copy dropped, at most [MAX]. */
        fun remember(list: List<String>, query: String): List<String> =
            (listOf(query) + list.filterNot { it.equals(query, ignoreCase = true) }).take(MAX)
    }
}
