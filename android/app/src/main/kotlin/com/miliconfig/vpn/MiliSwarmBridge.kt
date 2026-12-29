package com.miliconfig.vpn

import android.content.Context
import android.net.Uri
import android.util.Log
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.lang.reflect.Method
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.TimeUnit

/**
 * Native bridge to the MiLi-Swarm 0-RTT Go engine.
 *
 * Runs the bundled standalone PIE binary `libmiliswarm.so` from Android's `nativeLibraryDir`
 * (avoiding gomobile `libgojni.so` / `go.Seq` collisions with `xray.aar`), pre-resolves domain
 * hosts via Android's native DNS so Go never stalls on a missing `/etc/resolv.conf`, and falls
 * back to `mobile.Mobile` reflection if `miliswarm.aar` is present.
 */
object MiliSwarmBridge {
    private const val TAG = "MiliSwarm"
    private const val CLASS_NAME = "mobile.Mobile"
    private const val STARTUP_TIMEOUT_MS = 12_000L

    @Volatile
    private var proc: Process? = null

    @Volatile
    private var readerThread: Thread? = null

    @Volatile
    private var lastLine: String = ""

    private val stateLock = Any()

    private val mobileClass: Class<*>? by lazy {
        try {
            Class.forName(CLASS_NAME)
        } catch (_: Throwable) {
            null
        }
    }

    private fun method(name: String, vararg params: Class<*>): Method? =
        try {
            mobileClass?.getMethod(name, *params)
        } catch (_: Throwable) {
            null
        }

    fun binaryFile(context: Context): File =
        File(context.applicationInfo.nativeLibraryDir, "libmiliswarm.so")

    fun isAvailable(context: Context): Boolean =
        binaryFile(context).let { it.isFile && it.canExecute() } || mobileClass != null

    fun start(context: Context, uri: String, listenAddr: String, aiSocks: String = ""): Boolean {
        val bin = binaryFile(context)
        if (bin.isFile && bin.canExecute()) {
            startBinary(context, bin, uri, listenAddr, aiSocks)
            return true
        }
        val m = method("start", String::class.java, String::class.java, String::class.java)
            ?: throw IllegalStateException("MiLi-Swarm engine (libmiliswarm.so) is not bundled in this build.")
        m.invoke(null, uri, listenAddr, aiSocks)
        return true
    }

    private fun resolveUriForAndroid(raw: String): String {
        return try {
            val parsed = Uri.parse(raw)
            val rawHost = parsed.host?.trim().orEmpty()
            if (rawHost.isEmpty()) return raw
            val rawPort = if (parsed.port > 0) parsed.port else 443
            val user = parsed.encodedUserInfo ?: ""
            val sni = parsed.getQueryParameter("sni")?.trim().orEmpty()

            var effectiveHost = rawHost
            var effectivePort = rawPort
            val edges = mutableListOf<String>()
            parsed.getQueryParameter("edge")
                ?.split(',')
                ?.map { it.trim() }
                ?.filter { it.isNotEmpty() }
                ?.let { edges.addAll(it) }

            // Auto-repair legacy IP-in-host links by moving IP:port into edge= and restoring domain host
            if (isIpLiteral(rawHost) && sni.isNotEmpty() && !isIpLiteral(sni)) {
                val legacyEdge = formatHostPort(rawHost, rawPort)
                if (!edges.contains(legacyEdge)) {
                    edges.add(0, legacyEdge)
                }
                effectiveHost = sni
                effectivePort = 443
            }

            // Pre-resolve domain edges (or effectiveHost when edge= is empty) via Android DNS
            val resolvedEdges = mutableListOf<String>()
            if (edges.isEmpty()) {
                if (!isIpLiteral(effectiveHost)) {
                    val ip = resolveHostToIp(effectiveHost)
                    if (ip != null) {
                        resolvedEdges.add(formatHostPort(ip, effectivePort))
                    }
                }
            } else {
                for (entry in edges) {
                    val (eHost, ePort) = splitEdgeHostPort(entry, effectivePort)
                    if (eHost.isEmpty()) continue
                    if (isIpLiteral(eHost)) {
                        resolvedEdges.add(formatHostPort(eHost, ePort))
                    } else {
                        val ip = resolveHostToIp(eHost)
                        resolvedEdges.add(formatHostPort(ip ?: eHost, ePort))
                    }
                }
            }

            val qp = LinkedHashMap<String, String>()
            for (name in parsed.queryParameterNames) {
                val v = parsed.getQueryParameter(name) ?: continue
                if (name == "edge") continue
                qp[name] = v
            }
            if (resolvedEdges.isNotEmpty()) {
                qp["edge"] = resolvedEdges.distinct().joinToString(",")
            }

            val encodedQuery = qp.entries.joinToString("&") { (k, v) ->
                "${Uri.encode(k)}=${Uri.encode(v)}"
            }
            val hostSpec = if (effectiveHost.contains(':') && !effectiveHost.startsWith('[')) {
                "[$effectiveHost]"
            } else {
                effectiveHost
            }
            val frag = parsed.encodedFragment?.let { "#$it" } ?: ""
            "mili://$user@$hostSpec:443?$encodedQuery$frag"
        } catch (_: Throwable) {
            raw
        }
    }

    private fun resolveHostToIp(host: String): String? =
        try {
            val addrs = InetAddress.getAllByName(host)
            val chosen = addrs.firstOrNull { it is Inet4Address } ?: addrs.firstOrNull()
            chosen?.hostAddress
        } catch (_: Throwable) {
            null
        }

    private fun formatHostPort(host: String, port: Int): String {
        val clean = host.removePrefix("[").removeSuffix("]")
        return if (clean.contains(':')) "[$clean]:$port" else "$clean:$port"
    }

    private fun splitEdgeHostPort(entry: String, defaultPort: Int): Pair<String, Int> {
        val t = entry.trim()
        if (t.startsWith('[')) {
            val end = t.indexOf(']')
            if (end > 1) {
                val h = t.substring(1, end)
                val rest = t.substring(end + 1)
                val p = if (rest.startsWith(':')) rest.substring(1).toIntOrNull() ?: defaultPort else defaultPort
                return h to p
            }
        }
        val firstColon = t.indexOf(':')
        val lastColon = t.lastIndexOf(':')
        if (firstColon > 0 && firstColon == lastColon) {
            val h = t.substring(0, lastColon).trim()
            val p = t.substring(lastColon + 1).trim().toIntOrNull() ?: defaultPort
            return h to p
        }
        return t to defaultPort
    }

    private fun isIpLiteral(host: String): Boolean {
        val h = host.removePrefix("[").removeSuffix("]")
        if (h.contains(':')) return true
        val parts = h.split('.')
        return parts.size == 4 && parts.all { it.toIntOrNull() in 0..255 }
    }

    private fun startBinary(
        context: Context,
        bin: File,
        uri: String,
        listenAddr: String,
        aiSocks: String,
    ) {
        stop()
        val effectiveUri = resolveUriForAndroid(uri)
        val dataDir = File(context.filesDir, "miliswarm-data").apply { mkdirs() }
        val cmd = mutableListOf(
            bin.absolutePath,
            "-uri", effectiveUri,
            "-listen", listenAddr,
        )
        if (aiSocks.isNotBlank()) {
            cmd.add("-ai-socks")
            cmd.add(aiSocks)
        }

        Log.i(TAG, "Starting libmiliswarm.so on $listenAddr")
        CoreLog.append(context, CoreLog.XRAY, "[Swarm] Starting native engine on $listenAddr")

        val pb = ProcessBuilder(cmd)
            .directory(dataDir)
            .redirectErrorStream(true)
        pb.environment()["HOME"] = dataDir.absolutePath
        pb.environment()["SSL_CERT_DIR"] = "/system/etc/security/cacerts"

        lastLine = ""
        val started = pb.start()
        synchronized(stateLock) {
            proc = started
        }

        val reader = Thread {
            try {
                BufferedReader(InputStreamReader(started.inputStream)).use { br ->
                    var line: String?
                    while (br.readLine().also { line = it } != null) {
                        val trimmed = line?.trim().orEmpty()
                        if (trimmed.isNotEmpty()) {
                            lastLine = trimmed
                            Log.d(TAG, trimmed)
                            CoreLog.append(context, CoreLog.XRAY, "[Swarm] $trimmed")
                        }
                    }
                }
            } catch (_: Throwable) {
            }
        }.apply {
            isDaemon = true
            name = "miliswarm-log"
            start()
        }
        readerThread = reader

        val (host, port) = parseHostPort(listenAddr)
        val deadline = System.currentTimeMillis() + STARTUP_TIMEOUT_MS
        while (System.currentTimeMillis() < deadline) {
            if (!started.isAlive) {
                val detail = if (lastLine.isNotEmpty()) ": $lastLine" else ""
                throw IllegalStateException("MiLi-Swarm exited unexpectedly (code ${started.exitValue()})$detail")
            }
            if (isPortOpen(host, port)) {
                CoreLog.append(context, CoreLog.XRAY, "[Swarm] Ready on $host:$port")
                return
            }
            Thread.sleep(100)
        }
        stop()
        throw IllegalStateException("MiLi-Swarm timed out waiting for $host:$port")
    }

    private fun parseHostPort(addr: String): Pair<String, Int> {
        val idx = addr.lastIndexOf(':')
        if (idx <= 0 || idx >= addr.length - 1) return "127.0.0.1" to 1828
        val host = addr.substring(0, idx).ifBlank { "127.0.0.1" }
        val port = addr.substring(idx + 1).toIntOrNull() ?: 1828
        return host to port
    }

    private fun isPortOpen(host: String, port: Int): Boolean =
        try {
            Socket().use { s ->
                s.connect(InetSocketAddress(host, port), 150)
                true
            }
        } catch (_: Throwable) {
            false
        }

    fun stop() {
        val p: Process?
        synchronized(stateLock) {
            p = proc
            proc = null
        }
        if (p != null) {
            try {
                p.destroy()
                if (!p.waitFor(500, TimeUnit.MILLISECONDS)) {
                    p.destroyForcibly()
                }
            } catch (_: Throwable) {
                try {
                    p.destroyForcibly()
                } catch (_: Throwable) {
                }
            }
        }
        try {
            method("stop")?.invoke(null)
        } catch (_: Throwable) {
        }
    }

    fun isRunning(): Boolean {
        if (proc?.isAlive == true) return true
        val m = method("isRunning") ?: return false
        return try {
            (m.invoke(null) as? Boolean) ?: false
        } catch (_: Throwable) {
            false
        }
    }

    fun parseUri(raw: String): String {
        val m = method("parseURI", String::class.java) ?: return raw
        return (m.invoke(null, raw) as? String) ?: raw
    }
}
