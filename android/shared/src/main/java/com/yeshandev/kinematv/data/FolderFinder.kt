package com.yeshandev.kinematv.data

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import java.net.Inet4Address
import java.net.InetAddress
import kotlin.coroutines.resume

/** Finds folder servers on this network, for the setup page and for a computer whose address changed. */
class FolderFinder(context: Context) {
    data class Found(
        /** The server's own ID, the same wherever it is. */
        val id: String,
        val name: String,
        val host: String,
        val port: Int,
    )

    private val nsd = context.applicationContext.getSystemService(Context.NSD_SERVICE) as? NsdManager

    /** The servers there now, as they come and go. Looks only while it is collected. */
    fun found(): Flow<List<Found>> = callbackFlow {
        val nsd = nsd
        if (nsd == null) {
            awaitClose()
            return@callbackFlow
        }
        val known = LinkedHashMap<String, Found>()
        // One at a time: older Androids refuse a second lookup while one runs.
        val queue = Channel<NsdServiceInfo>(Channel.UNLIMITED)
        launch {
            for (service in queue) {
                val at = withTimeoutOrNull(5_000) { resolve(nsd, service) } ?: continue
                synchronized(known) { known[service.serviceName] = at }
                trySend(synchronized(known) { known.values.distinctBy { it.id }.sortedBy { it.name } })
            }
        }
        val listener = object : NsdManager.DiscoveryListener {
            override fun onServiceFound(info: NsdServiceInfo) { queue.trySend(info) }
            override fun onServiceLost(info: NsdServiceInfo) {
                trySend(synchronized(known) { known.remove(info.serviceName); known.values.distinctBy { it.id }.sortedBy { it.name } })
            }
            override fun onStartDiscoveryFailed(type: String, code: Int) = Unit
            override fun onStopDiscoveryFailed(type: String, code: Int) = Unit
            override fun onDiscoveryStarted(type: String) = Unit
            override fun onDiscoveryStopped(type: String) = Unit
        }
        runCatching { nsd.discoverServices(TYPE, NsdManager.PROTOCOL_DNS_SD, listener) }
        awaitClose {
            queue.close()
            runCatching { nsd.stopServiceDiscovery(listener) }
        }
    }

    /** Where the server with this ID is now, looking for a few seconds. */
    suspend fun locate(id: String): Pair<String, Int>? = withTimeoutOrNull(5_000) {
        found().mapNotNull { list -> list.firstOrNull { it.id == id } }.firstOrNull()?.let { it.host to it.port }
    }

    @Suppress("DEPRECATION") // The call that replaces it needs Android 14.
    private suspend fun resolve(nsd: NsdManager, service: NsdServiceInfo): Found? = suspendCancellableCoroutine { next ->
        nsd.resolveService(service, object : NsdManager.ResolveListener {
            override fun onResolveFailed(info: NsdServiceInfo, code: Int) { if (next.isActive) next.resume(null) }
            override fun onServiceResolved(info: NsdServiceInfo) {
                val addresses: List<InetAddress> = if (Build.VERSION.SDK_INT >= 34) info.hostAddresses else listOfNotNull(info.host)
                val host = (addresses.firstOrNull { it is Inet4Address } ?: addresses.firstOrNull())?.hostAddress?.substringBefore('%')
                val id = info.attributes["id"]?.decodeToString() ?: info.serviceName
                if (next.isActive) next.resume(host?.let { Found(id, info.serviceName, it, info.port) })
            }
        })
    }

    private companion object {
        const val TYPE = "_filora._tcp"
    }
}
