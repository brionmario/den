package com.brionmario.den.data

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.io.File
import java.util.UUID

/** The animal that stands for a profile, in colours of its own whatever the profile's accent. */
enum class Avatar(val colors: AvatarColors) {
    Bear(AvatarColors(0xF26A4B, 0xB8301F, 0xFFD9A0, 0x4A1C0C, 0xF2B070)),
    Cat(AvatarColors(0x8B6CFF, 0x5A35DB, 0xFFC27A, 0x2A1608, 0xE0863A)),
    Hare(AvatarColors(0xF0609A, 0xBE2C66, 0xFFF1F5, 0x4A1230, 0xF5B8CE)),
    Dog(AvatarColors(0x2E9BE0, 0x125AA0, 0xFFE2B8, 0x2B1A10, 0x9A5B34)),
    Fox(AvatarColors(0x1FB592, 0x075E52, 0xFFC08A, 0x3A1608, 0xD9601A)),
    Owl(AvatarColors(0x3F56C4, 0x1C286F, 0xE8BC82, 0x1E1430, 0xFFC93C)),
    Panda(AvatarColors(0x7CC93F, 0x2E7D1E, 0xFFFFFF, 0x1C1F24, 0xD8DCE2)),
    Frog(AvatarColors(0xFFE066, 0xF5A814, 0x237030, 0x0E2A12, 0x154F1D)),
    Chick(AvatarColors(0x1FA3B8, 0x0A5F73, 0xFFE04D, 0x3A2A05, 0xFF8A1F)),
    Mouse(AvatarColors(0xE07BFF, 0x9A28BD, 0xEDEFF7, 0x2A2440, 0xFF9EBB)),
}

/** An animal's colours as 0xRRGGBB: its disc from corner to corner, fur, eyes and shade. The web version has the same (Avatar.tsx). */
data class AvatarColors(val top: Int, val bottom: Int, val fur: Int, val dark: Int, val shade: Int)

/** Someone who watches, with a watchlist, history, searches and accent colour of their own. */
@Serializable
data class Profile(
    val id: String,
    val name: String,
    /** Kept by name: one this version doesn't know falls back, rather than losing the profile. */
    @SerialName("avatar") private val avatarName: String = Avatar.Bear.name,
    /** Saved and sent as "theme", its name from before the two were apart, so older versions of the apps still read it. */
    @SerialName("theme") private val accentName: String = Accent.Ink.name,
) {
    constructor(id: String, name: String, avatar: Avatar, accent: Accent) : this(id, name, avatar.name, accent.name)

    val avatar: Avatar get() = Avatar.entries.find { it.name == avatarName } ?: Avatar.Bear
    val accent: Accent get() = Accent.entries.find { it.name == accentName } ?: Accent.Ink
    val colors: ThemeColors get() = AppTheme.Default.colors(accent)

    fun with(name: String = this.name, avatar: Avatar = this.avatar, accent: Accent = this.accent) = Profile(id, name, avatar, accent)
}

@Serializable
data class ProfilesData(
    val profiles: List<Profile>,
    val currentId: String,
    /** The computer whose list this is; null while it is only this device's own. */
    val computer: String? = null,
    /** Changed here and not sent yet, oldest first. */
    val unsent: List<Unsent> = emptyList(),
) {
    /** A profile that was added or changed, or the ID of one that was removed. */
    @Serializable
    data class Unsent(val id: String, val profile: Profile? = null)

    /** Until this list is a computer's, all of it is sent when it joins one. */
    internal fun noting(one: Unsent) = if (computer == null) this else copy(unsent = unsent.filter { it.id != one.id } + one)

    val current: Profile get() = profiles.firstOrNull { it.id == currentId } ?: profiles.first()
}

/**
 * The profiles and the one in use. The computer keeps the list for every device; this is what it
 * last said, and what was changed here since. Without a computer it is this device's own. The
 * Guest's files are where the app always kept them; each other profile has a folder of its own.
 */
class ProfileStore(private val dir: File) {
    private val file = File(dir, "profiles.json")
    private val _state = MutableStateFlow(load())
    val state: StateFlow<ProfilesData> = _state.asStateFlow()

    private fun load(): ProfilesData =
        runCatching { json.decodeFromString(ProfilesData.serializer(), file.readText()) }.getOrNull()?.takeIf { it.profiles.isNotEmpty() }
            // The first one was called that before.
            ?.let { s -> s.copy(profiles = s.profiles.map { if (it.id == FIRST_ID && it.name == "Me") it.with(name = GUEST) else it }) }
            ?: ProfilesData(listOf(FIRST), FIRST_ID)

    /** Where a profile's library is kept. */
    fun folder(id: String): File = if (id == FIRST_ID) dir else File(File(dir, "profiles"), id)

    fun select(id: String) = change { if (it.profiles.any { p -> p.id == id }) it.copy(currentId = id) else it }

    /** Adds a profile, or saves the changes to one with the same ID. A name left empty isn't saved. */
    fun save(profile: Profile) {
        val p = profile.with(name = profile.name.trim().take(NAME_LIMIT))
        if (p.name.isEmpty()) return
        change { s -> s.copy(profiles = if (s.profiles.any { it.id == p.id }) s.profiles.map { if (it.id == p.id) p else it } else s.profiles + p).noting(ProfilesData.Unsent(p.id, p)) }
    }

    /** Whether [id] can be removed: the Guest, and the one in use, stay. */
    fun removable(id: String) = id != FIRST_ID && id != _state.value.currentId && _state.value.profiles.any { it.id == id }

    /** Removes a profile with its watchlist and history; false when it has to stay. */
    fun remove(id: String): Boolean {
        if (!removable(id)) return false
        change { s -> s.copy(profiles = s.profiles.filterNot { it.id == id }).noting(ProfilesData.Unsent(id)) }
        folder(id).deleteRecursively()
        return true
    }

    /** The computer heard of it, unless it was changed again meanwhile. */
    fun sent(one: ProfilesData.Unsent) = change { it.copy(unsent = it.unsent - one) }

    /**
     * The computer's list takes the place of this one. What was changed here and not sent stays. Gives those that
     * were removed on another device. The Guest is in use when the one that was is among them.
     */
    fun adopt(everyone: Everyone): List<String> {
        if (everyone.profiles.isEmpty()) return emptyList()
        val old = _state.value
        val changed = old.unsent.associate { it.id to it.profile }
        val next = everyone.profiles.mapNotNull { if (it.id in changed) changed[it.id] else it } +
            old.unsent.mapNotNull { u -> u.profile?.takeIf { p -> everyone.profiles.none { it.id == p.id } } }
        change { s -> s.copy(profiles = next, currentId = s.currentId.takeIf { id -> next.any { it.id == id } } ?: FIRST_ID) }
        return old.profiles.map { it.id }.filter { id -> next.none { it.id == id } }
    }

    /** This device's own profiles have become the computer's: [ids] says which each one is. One without is gone from the list. */
    fun become(ids: Map<String, String>, computer: String) = change { s ->
        val next = s.profiles.mapNotNull { p -> ids[p.id]?.let { Profile(it, p.name, p.avatar, p.accent) } }.distinctBy { it.id }
        ProfilesData(if (next.any { it.id == FIRST_ID }) next else listOf(FIRST) + next, ids[s.currentId] ?: FIRST_ID, computer)
    }

    /** A new profile to fill in, with an animal nobody has yet, in Ink. */
    fun draft(): Profile {
        val used = _state.value.profiles
        return Profile(
            UUID.randomUUID().toString(), "",
            Avatar.entries.firstOrNull { a -> used.none { it.avatar == a } } ?: Avatar.Bear,
            Accent.Ink,
        )
    }

    @Synchronized
    private fun change(transform: (ProfilesData) -> ProfilesData) {
        val next = transform(_state.value)
        if (next == _state.value) return
        _state.value = next
        // Written beside the file, then moved over it, so a write cut short leaves the old one whole.
        runCatching {
            dir.mkdirs()
            val part = File(dir, "profiles.json.part")
            part.writeText(json.encodeToString(ProfilesData.serializer(), next))
            check(part.renameTo(file))
        }
    }

    companion object {
        const val FIRST_ID = "main"
        const val GUEST = "Guest"
        private val FIRST = Profile(FIRST_ID, GUEST, Avatar.Bear, Accent.Ink)
        const val NAME_LIMIT = 20
    }
}
