package com.brionmario.den.model

/**
 * The title Home shows large: the newest in the folder that wasn't watched, or the newest when all were. With nothing
 * in the folder, the first of [listed] that is out. Null when there is none.
 */
fun featured(own: List<TitleRef>, listed: List<TitleRef>, watched: (TitleRef) -> Boolean, today: String): TitleRef? =
    own.firstOrNull { !watched(it) } ?: own.firstOrNull() ?: listed.firstOrNull { !Release.notOutYet(it, today) }
