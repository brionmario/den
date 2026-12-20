package com.yeshandev.kinematv.data

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.io.File
import java.util.UUID

/** The animal that stands for a profile. */
enum class Avatar { Bear, Cat, Hare, Dog, Fox, Owl, Panda, Frog, Chick, Mouse }

/** Someone who watches on this device, with a watchlist, history, searches and theme of their own. */
@Serializable
data class Profile(
    val id: String,
    val name: String,
    /** Kept by name: one this version doesn't know falls back, rather than losing the profile. */
    @SerialName("avatar") private val avatarName: String = Avatar.Bear.name,
    @SerialName("theme") private val themeName: String = AppTheme.Dusk.name,
) {
    constructor(id: String, name: String, avatar: Avatar, theme: AppTheme) : this(id, name, avatar.name, theme.name)

    val avatar: Avatar get() = Avatar.entries.find { it.name == avatarName } ?: Avatar.Bear
    val theme: AppTheme get() = AppTheme.entries.find { it.name == themeName } ?: AppTheme.Dusk

    fun with(name: String = this.name, avatar: Avatar = this.avatar, theme: AppTheme = this.theme) = Profile(id, name, avatar, theme)
}

@Serializable
data class ProfilesData(val profiles: List<Profile>, val currentId: String) {
    val current: Profile get() = profiles.firstOrNull { it.id == currentId } ?: profiles.first()
}

/**
 * The profiles on this device and the one in use. The first one's files are where the app
 * always kept them, so nothing moves for someone who never adds another; each later one
 * has a folder of its own.
 */
class ProfileStore(private val dir: File) {
    private val file = File(dir, "profiles.json")
    private val _state = MutableStateFlow(load())
    val state: StateFlow<ProfilesData> = _state.asStateFlow()

    private fun load(): ProfilesData =
        runCatching { json.decodeFromString(ProfilesData.serializer(), file.readText()) }.getOrNull()?.takeIf { it.profiles.isNotEmpty() }
            ?: ProfilesData(listOf(Profile(FIRST_ID, "Me", Avatar.Bear, AppTheme.Dusk)), FIRST_ID)

    /** Where a profile's library is kept. */
    fun folder(id: String): File = if (id == FIRST_ID) dir else File(File(dir, "profiles"), id)

    fun select(id: String) = change { if (it.profiles.any { p -> p.id == id }) it.copy(currentId = id) else it }

    /** Adds a profile, or saves the changes to one with the same ID. A name left empty isn't saved. */
    fun save(profile: Profile) {
        val p = profile.with(name = profile.name.trim().take(NAME_LIMIT))
        if (p.name.isEmpty()) return
        change { s -> s.copy(profiles = if (s.profiles.any { it.id == p.id }) s.profiles.map { if (it.id == p.id) p else it } else s.profiles + p) }
    }

    /** Whether [id] can be removed: the first one, and the one in use, stay. */
    fun removable(id: String) = id != FIRST_ID && id != _state.value.currentId && _state.value.profiles.any { it.id == id }

    /** Removes a profile with its watchlist and history; false when it has to stay. */
    fun remove(id: String): Boolean {
        if (!removable(id)) return false
        change { s -> s.copy(profiles = s.profiles.filterNot { it.id == id }) }
        folder(id).deleteRecursively()
        return true
    }

    /** A new profile to fill in, with an animal and a theme nobody has yet. */
    fun draft(): Profile {
        val used = _state.value.profiles
        return Profile(
            UUID.randomUUID().toString(), "",
            Avatar.entries.firstOrNull { a -> used.none { it.avatar == a } } ?: Avatar.Bear,
            AppTheme.entries.firstOrNull { t -> used.none { it.theme == t } } ?: AppTheme.Dusk,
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
        const val NAME_LIMIT = 20
    }
}
