package com.yeshandev.kinematv.data

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** What the app keeps encrypted: only its pass to the paired computer, which holds every service key. */
enum class Secret(val key: String) {
    /** From pairing with the viewer's own folder server; never typed. */
    FolderToken("folder_token"),
}

/**
 * Tokens encrypted with an AES-GCM key held in the Android Keystore; only the
 * ciphertext is in app storage, and it is excluded from backups.
 */
class SecretStore(context: Context) {
    private val prefs = context.getSharedPreferences("secrets", Context.MODE_PRIVATE)
    private val alias = "kinema-tv-secrets"

    // Each Keystore decrypt is a call to the system's keystore service. Some screens ask
    // dozens of times whether a provider has its token, so the values are kept once read.
    private val known = HashMap<Secret, String?>()

    private var secretKey: SecretKey? = null

    private fun key(): SecretKey = secretKey ?: makeKey().also { secretKey = it }

    private fun makeKey(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getEntry(alias, null) as? KeyStore.SecretKeyEntry)?.let { return it.secretKey }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return generator.generateKey()
    }

    @Synchronized
    fun get(secret: Secret): String? = if (secret in known) known[secret] else read(secret).also { known[secret] = it }

    private fun read(secret: Secret): String? {
        val stored = prefs.getString(secret.key, null) ?: return null
        return try {
            val bytes = Base64.decode(stored, Base64.NO_WRAP)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, 12))
            String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.UTF_8)
        } catch (e: Exception) {
            // The key was lost (e.g. app data restored elsewhere): treat as not set.
            null
        }
    }

    /** Reads every secret once, so screens never wait on the Keystore. Call off the main thread. */
    fun warm() = Secret.entries.forEach(::get)

    /**
     * Earlier versions kept service keys here. They belong on the computer's admin page now, so
     * what is left on this device is deleted. Nothing is sent anywhere.
     */
    fun forgetServiceKeys() {
        val old = prefs.all.keys.filter { it in OLD }
        if (old.isNotEmpty()) prefs.edit().apply { old.forEach(::remove) }.apply()
    }

    fun has(secret: Secret): Boolean = !get(secret).isNullOrBlank()

    @Synchronized
    fun set(secret: Secret, value: String?) {
        val trimmed = value?.trim().orEmpty()
        known[secret] = trimmed.ifEmpty { null }
        if (trimmed.isEmpty()) {
            prefs.edit().remove(secret.key).apply()
            return
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val sealed = cipher.iv + cipher.doFinal(trimmed.toByteArray(Charsets.UTF_8))
        prefs.edit().putString(secret.key, Base64.encodeToString(sealed, Base64.NO_WRAP)).apply()
    }

    private companion object {
        val OLD = setOf("tmdb", "real_debrid", "all_debrid", "torbox", "opensubtitles_key", "opensubtitles_user", "opensubtitles_password")
    }
}
