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
            val host = parsed.host?.trim().orEmpty()
            if (host.isEmpty() || isIpLiteral(host)) return raw
            val addrs = InetAddress.getAllByName(host)
            val chosen = addrs.firstOrNull { it is Inet4Address } ?: addrs.firstOrNull() ?: return raw
            val ip = chosen.hostAddress ?: return raw
            val hostSpec = if (ip.contains(':') && !ip.startsWith('[')) "[$ip]" else ip
            val port = if (parsed.port > 0) parsed.port else 443
            val user = parsed.encodedUserInfo ?: ""
            val existingSni = parsed.getQueryParameter("sni")
            val query = parsed.encodedQuery.orEmpty()
            val newQuery = if (existingSni.isNullOrBlank()) {
                if (query.isEmpty()) "sni=${Uri.encode(host)}" else "$query&sni=${Uri.encode(host)}"
            } else {
                query
            }
            val frag = parsed.encodedFragment?.let { "#$it" } ?: ""
            "mili://$user@$hostSpec:$port?$newQuery$frag"
        } catch (_: Throwable) {
            raw
        }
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
