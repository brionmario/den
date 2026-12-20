package com.yeshandev.kinematv.data

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.net.toUri
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import okhttp3.Request
import java.io.File
import java.io.IOException
import java.security.MessageDigest

/** A Filora release on GitHub with an APK for this device (TV or phone). */
data class AppRelease(
    val version: String,
    /** The release notes as paragraphs and bullet points, without Markdown. */
    val notes: List<String>,
    val apkUrl: String,
    val size: Long,
    /** Lower-case hex, as GitHub lists it for the asset; null when it lists none. */
    val sha256: String?,
)

/** What checking for updates found. */
sealed interface UpdateCheck {
    data object Idle : UpdateCheck
    data object Checking : UpdateCheck
    data class UpToDate(val latest: String) : UpdateCheck
    data class Available(val release: AppRelease) : UpdateCheck
    data class Failed(val message: String) : UpdateCheck
}

/** Reading GitHub's answer and comparing versions; no Android, so tests can run it. */
object Releases {
    const val LATEST_URL = "https://api.github.com/repos/PasinduYeshan/filora/releases/latest"
    /** The TV app's APK; the phone app's is [PHONE_APK_NAME]. */
    const val APK_NAME = "filora.apk"
    const val PHONE_APK_NAME = "filora-phone.apk"

    /** The latest release, or null when it has no APK called [apkName] attached. */
    fun parse(element: JsonElement, apkName: String = APK_NAME): AppRelease? {
        val o = element as? JsonObject ?: return null
        val tag = o.string("tag_name") ?: return null
        val asset = o["assets"]?.let { runCatching { it.jsonArray }.getOrNull() }
            ?.mapNotNull { it as? JsonObject }
            ?.firstOrNull { it.string("name") == apkName }
            ?: return null
        val url = asset.string("browser_download_url")?.takeIf { it.startsWith("https://") } ?: return null
        val sha = asset.string("digest")
            ?.takeIf { it.startsWith("sha256:") }
            ?.removePrefix("sha256:")
            ?.lowercase()
            ?.takeIf { it.length == 64 && it.all { c -> c in '0'..'9' || c in 'a'..'f' } }
        return AppRelease(
            version = tag.removePrefix("v"),
            notes = notes(o.string("body").orEmpty(), o.string("name")),
            apkUrl = url,
            size = (asset["size"] as? kotlinx.serialization.json.JsonPrimitive)?.longOrNull ?: 0L,
            sha256 = sha,
        )
    }

    /**
     * Release notes as plain paragraphs. A "- " line becomes a "• " point; bold,
     * italics, code marks and links keep only their words. The first line goes when it only
     * repeats the release's name ("Filora 2.0.0"), and the install steps at the end
     * ("Requires Android TV…", the signing certificate) go too: the app is already installed.
     */
    fun notes(body: String, name: String?): List<String> {
        val lines = body.lines().map { it.trim() }
            .filter { it.isNotEmpty() && !it.startsWith("Requires ") && !it.startsWith("Signing certificate") }
            .toMutableList()
        val first = lines.firstOrNull()
        if (first != null && (first.startsWith("#") || (name != null && name.endsWith(first)) || first.matches(Regex("""Filora [\d.]+""")))) {
            lines.removeAt(0)
        }
        return lines.map { line ->
            val point = line.startsWith("- ") || line.startsWith("* ")
            val text = line
                .removePrefix("- ").removePrefix("* ")
                .trimStart('#', ' ')
                .replace(Regex("""\[([^\]]*)]\([^)]*\)"""), "$1")
                .replace("**", "")
                .replace(Regex("""(?<![\w*])\*(\S(?:[^*]*\S)?)\*(?![\w*])"""), "$1")
                .replace("`", "")
            if (point) "• $text" else text
        }
    }

    /** Dotted versions compared number by number; anything after a "-" is ignored. */
    fun compare(a: String, b: String): Int {
        fun parts(v: String) = v.removePrefix("v").substringBefore('-').split('.').map { it.toIntOrNull() ?: 0 }
        val x = parts(a)
        val y = parts(b)
        for (i in 0 until maxOf(x.size, y.size)) {
            val c = (x.getOrElse(i) { 0 }).compareTo(y.getOrElse(i) { 0 })
            if (c != 0) return c
        }
        return 0
    }

    fun isNewer(candidate: String, current: String) = compare(candidate, current) > 0

    private fun JsonObject.string(key: String): String? = (this[key] as? kotlinx.serialization.json.JsonPrimitive)?.contentOrNull
}

/**
 * Checks GitHub Releases for a newer Filora, only when asked from Settings › About,
 * downloads its APK and hands it to Android's installer. Android installs it over
 * this copy only when it is signed with the same key, so library, keys and settings stay.
 */
class Updater(
    private val context: Context,
    /** This copy's versionName and versionCode. */
    private val versionName: String,
    private val versionCode: Long,
    /** The release asset this app updates from: [Releases.APK_NAME] or [Releases.PHONE_APK_NAME]. */
    private val apkName: String,
    /** What Filora runs on, for messages: "TV" or "phone". */
    val device: String,
    private val latestUrl: String = Releases.LATEST_URL,
) {
    private val _check = MutableStateFlow<UpdateCheck>(UpdateCheck.Idle)
    val check: StateFlow<UpdateCheck> = _check.asStateFlow()

    /** Why Android's installer refused, until the next try; [CANCELLED] when you said no. */
    private val _installError = MutableStateFlow<String?>(null)
    val installError: StateFlow<String?> = _installError.asStateFlow()

    /**
     * A copy built from source and signed with a development key can't take the
     * releases, which are signed with Filora's release key.
     */
    val sourceBuild: Boolean by lazy { ownSigners().none { it == RELEASE_CERT_SHA256 } }

    private val dir get() = File(context.cacheDir, "updates")

    /** Checks run here, so leaving About doesn't stop one halfway. */
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    /** Starts a check unless one is running. */
    fun startCheck() {
        if (_check.value == UpdateCheck.Checking) return
        scope.launch { check() }
    }

    private suspend fun check() {
        _check.value = UpdateCheck.Checking
        _check.value = try {
            val release = latest()
            when {
                release == null -> UpdateCheck.Failed("The latest release has no app for ${device}s. Try again later.")
                Releases.isNewer(release.version, versionName) -> UpdateCheck.Available(release)
                else -> UpdateCheck.UpToDate(release.version)
            }
        } catch (e: ProviderException) {
            UpdateCheck.Failed(e.message ?: "Couldn't check for updates.")
        }
    }

    private suspend fun latest(): AppRelease? {
        val request = Request.Builder()
            .url(latestUrl)
            .header("Accept", "application/vnd.github+json")
            .build()
        val reply = Http.execute(request, SERVICE, maxBytes = 1L * 1024 * 1024)
        when (reply.code) {
            in 200..299 -> {}
            // Without a token GitHub allows 60 requests an hour from one address.
            403, 429 -> throw ProviderException.RateLimited(SERVICE)
            404 -> throw ProviderException.Service(SERVICE, "no release found")
            else -> throw ProviderException.Service(SERVICE, "error ${reply.code}")
        }
        val element = withContext(Dispatchers.Default) {
            try {
                json.parseToJsonElement(reply.body)
            } catch (e: Exception) {
                throw ProviderException.Malformed(SERVICE)
            }
        }
        return Releases.parse(element, apkName)
    }

    /**
     * Downloads the release's APK into the cache, checks it against GitHub's SHA-256 and
     * makes sure it is a newer Filora signed like this one. [onProgress] gets bytes so far.
     */
    suspend fun download(release: AppRelease, onProgress: (Long) -> Unit): File = withContext(Dispatchers.IO) {
        dir.deleteRecursively()
        dir.mkdirs()
        val file = File(dir, "filora-${release.version.filter { it.isLetterOrDigit() || it == '.' }}.apk")
        val response = try {
            Http.media.newCall(Request.Builder().url(release.apkUrl).build()).execute()
        } catch (e: IOException) {
            throw ProviderException.Network()
        }
        response.use {
            if (!it.isSuccessful) throw ProviderException.Service(SERVICE, "error ${it.code}")
            val limit = if (release.size > 0) release.size else MAX_APK_BYTES
            if (limit > MAX_APK_BYTES) throw ProviderException.TooLarge(SERVICE)
            val digest = MessageDigest.getInstance("SHA-256")
            var total = 0L
            try {
                it.body.byteStream().use { input ->
                    file.outputStream().use { out ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            currentCoroutineContext().ensureActive()
                            val n = input.read(buffer)
                            if (n < 0) break
                            total += n
                            if (total > limit) throw ProviderException.TooLarge(SERVICE)
                            digest.update(buffer, 0, n)
                            out.write(buffer, 0, n)
                            onProgress(total)
                        }
                    }
                }
            } catch (e: IOException) {
                file.delete()
                throw ProviderException.Network()
            } catch (e: Throwable) {
                file.delete()
                throw e
            }
            val sha = digest.digest().joinToString("") { b -> "%02x".format(b) }
            if (release.sha256 != null && sha != release.sha256) {
                file.delete()
                throw ProviderException.Service(SERVICE, "the download didn't match its checksum. Try again.")
            }
        }
        checkApk(file)
        file
    }

    /** The downloaded APK is Filora, newer than this copy and signed with the same key. */
    private fun checkApk(file: File) {
        fun fail(reason: String): Nothing {
            file.delete()
            throw ProviderException.Service(SERVICE, reason)
        }
        val info = context.packageManager.archiveInfo(file.path)
        if (info == null || info.packageName != context.packageName) fail("the download isn't Filora.")
        if (info.longVersion() <= versionCode) fail("the download isn't newer than this copy.")
        val signers = info.signerDigests()
        if (signers.isEmpty() || signers.toSet() != ownSigners().toSet()) fail("the download isn't signed like this copy.")
    }

    /** Whether Android lets Filora install apps; it asks once (Android 8 and later). */
    fun canInstall(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || context.packageManager.canRequestPackageInstalls()

    /** Android's "Install unknown apps" setting for Filora; before Android 8, its security settings. */
    fun permissionIntent(): Intent =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, "package:${context.packageName}".toUri())
        } else {
            Intent(android.provider.Settings.ACTION_SECURITY_SETTINGS)
        }

    /**
     * Hands the APK to Android's installer, which asks whether to update Filora. The
     * answer comes to [UpdateResultReceiver]; on success Android ends this copy.
     */
    suspend fun install(file: File) = withContext(Dispatchers.IO) {
        _installError.value = null
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(context.packageName)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED)
            }
        }
        val id = installer.createSession(params)
        try {
            installer.openSession(id).use { session ->
                file.inputStream().use { input ->
                    session.openWrite("filora.apk", 0, file.length()).use { out ->
                        input.copyTo(out)
                        session.fsync(out)
                    }
                }
                // Mutable so the installer can add its result; explicit, so only Filora's own
                // receiver gets it.
                val intent = Intent(context, UpdateResultReceiver::class.java).setPackage(context.packageName)
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
                val pending = PendingIntent.getBroadcast(context, id, intent, flags)
                session.commit(pending.intentSender)
            }
        } catch (e: Exception) {
            runCatching { installer.abandonSession(id) }
            throw ProviderException.Service("Android", "couldn't start the update.")
        }
    }

    internal fun installFailed(message: String) {
        _installError.value = message
    }

    private fun ownSigners(): List<String> {
        val pm = context.packageManager
        val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            pm.getPackageInfo(context.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageInfo(context.packageName, PackageManager.GET_SIGNATURES)
        }
        return info.signerDigests()
    }

    companion object {
        /** [installError] when you chose Cancel in Android's question. */
        const val CANCELLED = "cancelled"
        private const val SERVICE = "GitHub"
        private const val MAX_APK_BYTES = 200L * 1024 * 1024
        /** SHA-256 of the certificate Filora's releases are signed with. */
        const val RELEASE_CERT_SHA256 = "827c16392a1913c143cbf1d04a272aca959c4fe6caff8d6df60db3031e3f3c77"
    }
}

private fun PackageManager.archiveInfo(path: String): PackageInfo? =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        // Android 9 reads a file's certificates only when the older flag is set too.
        @Suppress("DEPRECATION")
        getPackageArchiveInfo(path, PackageManager.GET_SIGNING_CERTIFICATES or PackageManager.GET_SIGNATURES)
    } else {
        @Suppress("DEPRECATION")
        getPackageArchiveInfo(path, PackageManager.GET_SIGNATURES)
    }

private fun PackageInfo.longVersion(): Long =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) longVersionCode else @Suppress("DEPRECATION") versionCode.toLong()

private fun PackageInfo.signerDigests(): List<String> {
    val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        // With key rotation the history runs from the first key to the current one, last.
        signingInfo?.let { if (it.hasMultipleSigners()) it.apkContentsSigners.toList() else listOfNotNull(it.signingCertificateHistory.lastOrNull()) }
    } else {
        @Suppress("DEPRECATION")
        signatures?.toList()
    }.orEmpty()
    return signatures.map { s -> MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).joinToString("") { "%02x".format(it) } }
}

/** The app holding the [Updater], so [UpdateResultReceiver] can reach it. */
interface UpdaterHost {
    val updater: Updater
}

/** Android's installer reports here: it needs the viewer's OK, or it failed. */
class UpdateResultReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext as? UpdaterHost ?: return
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirm == null) {
                    app.updater.installFailed("Android didn't ask to confirm the update. Try again.")
                    return
                }
                confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                runCatching { context.startActivity(confirm) }
                    .onFailure { app.updater.installFailed("Android couldn't show the update. Try again.") }
            }
            PackageInstaller.STATUS_SUCCESS -> Unit
            PackageInstaller.STATUS_FAILURE_ABORTED -> app.updater.installFailed(Updater.CANCELLED)
            PackageInstaller.STATUS_FAILURE_CONFLICT,
            PackageInstaller.STATUS_FAILURE_INCOMPATIBLE,
            -> app.updater.installFailed("This ${app.updater.device}'s Filora is signed with another key, so the update can't replace it.")
            PackageInstaller.STATUS_FAILURE_STORAGE -> app.updater.installFailed("The ${app.updater.device} is out of space for the update.")
            else -> app.updater.installFailed("Android couldn't install the update.")
        }
    }
}
