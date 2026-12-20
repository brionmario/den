package com.yeshandev.kinematv.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** Why a provider call failed. Messages are safe to show: no URLs, tokens or bodies. */
sealed class ProviderException(message: String) : Exception(message) {
    class Network : ProviderException("Couldn't reach the service. Check the connection and try again.")
    class CredentialRejected(service: String) : ProviderException("$service refused its key. Replace it on your computer's admin page.")
    class RateLimited(service: String) : ProviderException("$service is busy. Try again in a minute.")
    open class Service(service: String, detail: String) : ProviderException("$service: $detail")
    /** The service answered that it has no such thing (404). */
    class NotFound(service: String) : Service(service, "not found")
    class Malformed(service: String) : ProviderException("$service sent a response Filora can't read.")
    class TooLarge(service: String) : ProviderException("$service sent too much data.")
    /** What the paired computer says it couldn't do, such as reach a service or find its key. */
    class Computer(message: String) : ProviderException(message)
    /** The prepared job can't serve this file (any more); prepare again. */
    class FileNotFound(service: String) : ProviderException("$service no longer has this file. Try again.")
}

val json = Json {
    ignoreUnknownKeys = true
    isLenient = false
    explicitNulls = false
}

/**
 * Shared HTTP rules (from kinema's adapters): bounded timeouts, no redirects so
 * a bearer token can never follow one, and a cap on response size.
 */
/**
 * Where catalog answers are kept on disk; set once as the app starts. Its own object, so
 * setting it doesn't build the HTTP clients on the main thread.
 */
object HttpCache {
    @Volatile var dir: java.io.File? = null
    const val MAX_BYTES = 20L * 1024 * 1024
}

object Http {
    val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(8, TimeUnit.SECONDS)
        .callTimeout(20, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .followRedirects(false)
        .followSslRedirects(false)
        // Android is told to allow plain HTTP for the viewer's own folder, so the rule that
        // everything else goes over HTTPS is kept here.
        .addNetworkInterceptor { chain ->
            if (!chain.request().isHttps && chain.connection()?.route()?.socketAddress?.address?.isLoopbackAddress != true) throw IOException("HTTPS only")
            chain.proceed(chain.request())
        }
        .build()

    /**
     * The viewer's own folder server, over plain HTTP: only to an address inside the home
     * network, whatever a name leads to, and never redirected.
     */
    val folder: OkHttpClient by lazy {
        client.newBuilder()
            .connectTimeout(5, TimeUnit.SECONDS)
            .apply { networkInterceptors().clear() }
            .addNetworkInterceptor { chain ->
                if (chain.connection()?.route()?.socketAddress?.address?.let(::onHomeNetwork) != true) throw IOException("Outside the home network")
                chain.proceed(chain.request())
            }
            .build()
    }

    /** [folder] for a video, which takes as long as it takes. */
    val folderMedia: OkHttpClient by lazy { folder.newBuilder().callTimeout(0, TimeUnit.SECONDS).build() }

    /** Private, link-local and loopback addresses. */
    internal fun onHomeNetwork(a: java.net.InetAddress): Boolean =
        a.isLoopbackAddress || a.isLinkLocalAddress || a.isSiteLocalAddress ||
            (a is java.net.Inet6Address && a.address[0].toInt() and 0xFE == 0xFC)

    /** Cinemeta redirects catalogs to a sibling host; only its own HTTPS hosts are allowed. */
    private val cinemetaHosts = setOf("v3-cinemeta.strem.io", "cinemeta-catalogs.strem.io")
    /**
     * Cinemeta's lists and titles are public, need no key and say how long they stay good
     * (a few hours), so they are kept on disk: starting the app again within that time draws
     * Home without downloading it all again. Nothing sent with a key goes through this client.
     */
    val catalog: OkHttpClient by lazy {
        client.newBuilder()
            .connectTimeout(10, TimeUnit.SECONDS)
            .callTimeout(15, TimeUnit.SECONDS)
            .followRedirects(true)
            .followSslRedirects(false)
            .addNetworkInterceptor { chain ->
                val url = chain.request().url
                if (!url.isHttps || url.host !in cinemetaHosts) throw IOException("redirect outside Cinemeta")
                chain.proceed(chain.request())
            }
            .apply { HttpCache.dir?.let { cache(okhttp3.Cache(it, HttpCache.MAX_BYTES)) } }
            .build()
    }

    /** Images and media may redirect to CDNs; they never carry provider tokens. */
    val media: OkHttpClient = client.newBuilder()
        .followRedirects(true)
        .followSslRedirects(true)
        .callTimeout(0, TimeUnit.SECONDS)
        .build()

    class Reply(val code: Int, val body: String)

    suspend fun execute(
        request: Request,
        service: String,
        maxBytes: Long = 4L * 1024 * 1024,
        using: OkHttpClient = client,
    ): Reply =
        withContext(Dispatchers.IO) {
            val response = try {
                using.newCall(request).await()
            } catch (e: IOException) {
                throw ProviderException.Network()
            }
            response.use {
                val source = it.body.source()
                // request() buffers up to maxBytes + 1; true means the body is larger.
                val tooLarge = try {
                    source.request(maxBytes + 1)
                } catch (e: IOException) {
                    throw ProviderException.Network()
                }
                if (tooLarge) throw ProviderException.TooLarge(service)
                Reply(it.code, source.buffer.readUtf8())
            }
        }

    class Bytes(val code: Int, val body: ByteArray)

    /** Like [execute], for a binary or not-yet-decoded body. */
    suspend fun executeBytes(
        request: Request,
        service: String,
        maxBytes: Long,
        using: OkHttpClient = client,
    ): Bytes =
        withContext(Dispatchers.IO) {
            val response = try {
                using.newCall(request).await()
            } catch (e: IOException) {
                throw ProviderException.Network()
            }
            response.use {
                val source = it.body.source()
                val tooLarge = try {
                    source.request(maxBytes + 1)
                } catch (e: IOException) {
                    throw ProviderException.Network()
                }
                if (tooLarge) throw ProviderException.TooLarge(service)
                Bytes(it.code, source.buffer.readByteArray())
            }
        }

    /** The paired computer's own error, when [reply] is that and not the service's. */
    fun fromComputer(reply: Reply): ProviderException? {
        if (reply.code != 409 && reply.code != 502) return null
        val body = runCatching { json.parseToJsonElement(reply.body) }.getOrNull()
        return if (body["from"].text() == "den") body["error"].text()?.let { ProviderException.Computer(it.take(300)) } else null
    }

    suspend fun getJson(
        request: Request,
        service: String,
        maxBytes: Long = 4L * 1024 * 1024,
        using: OkHttpClient = client,
    ): JsonElement {
        val reply = execute(request, service, maxBytes, using)
        fromComputer(reply)?.let { throw it }
        when (reply.code) {
            in 200..299 -> {}
            401, 403 -> throw ProviderException.CredentialRejected(service)
            429 -> throw ProviderException.RateLimited(service)
            404 -> throw ProviderException.NotFound(service)
            else -> throw ProviderException.Service(service, "error ${reply.code}")
        }
        // Off the caller's thread: a catalog page or a source list can be half a megabyte,
        // and screens ask for them from the main thread.
        return withContext(Dispatchers.Default) {
            try {
                json.parseToJsonElement(reply.body)
            } catch (e: Exception) {
                throw ProviderException.Malformed(service)
            }
        }
    }
}

private suspend fun Call.await(): Response = suspendCancellableCoroutine { cont ->
    cont.invokeOnCancellation { cancel() }
    enqueue(object : Callback {
        override fun onResponse(call: Call, response: Response) = cont.resume(response) { _, _, _ -> response.close() }
        override fun onFailure(call: Call, e: IOException) = cont.resumeWithException(e)
    })
}
