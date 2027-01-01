package com.miliconfig.vpn

import android.content.Context
import android.net.Uri
import android.util.Log
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.lang.reflect.Method
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URL
import java.security.SecureRandom
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.net.ssl.SNIHostName
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory
import org.json.JSONObject

/**
 * Native bridge to the MiLi-Swarm 0-RTT Go engine.
 *
 * Runs the bundled standalone PIE binary `libmiliswarm.so` from Android's `nativeLibraryDir`
 * (avoiding gomobile `libgojni.so` / `go.Seq` collisions with `xray.aar`), keeps the Worker
 * domain for both `@host` and `sni`, and probes Cloudflare CDN Anycast IPs from Aether's
 * `CDN_ANYCAST_POOL` in parallel (real TLS handshake, 1.8s budget) so carrier-blackholed
 * default `workers.dev` A-records fail over automatically to clean Cloudflare edge IPs.
 */
object MiliSwarmBridge {
    private const val TAG = "MiliSwarm"
    private const val CLASS_NAME = "mobile.Mobile"
    private const val STARTUP_TIMEOUT_MS = 12_000L
    private const val EDGE_PROBE_TIMEOUT_MS = 1_800

    /**
     * Cloudflare CDN Anycast clean-edge pool from CluvexStudio/Aether (`CDN_ANYCAST_POOL` &
     * `API_FRONT_ADDRESSES`). These are HTTPS CDN edge ranges serving Workers/Pages (distinct
     * from WARP-only `162.159.192.0/24..199.0/24`).
     */
    private val AETHER_CDN_SEEDS = listOf(
        "104.18.0.6",
        "104.24.4.6",
        "104.16.132.229",
        "104.17.148.22",
        "104.18.42.175",
        "104.19.152.10",
        "104.20.157.5",
        "172.64.155.10",
        "172.65.150.10",
        "188.114.98.0",
        "188.114.99.0",
        "188.114.96.0",
        "188.114.97.0",
    )

    private val AETHER_CDN_PREFIXES = listOf(
        "104.16", "104.17", "104.18", "104.19", "104.20",
        "104.22", "104.24", "104.25", "104.26", "104.27",
        "172.64", "172.65", "172.66",
    )

    private val rng = SecureRandom()

    @Volatile
    private var proc: Process? = null

    @Volatile
    private var readerThread: Thread? = null

    @Volatile
    private var lastLine: String = ""

    private val stateLock = Any()

    @Volatile
    private var stopping = false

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

    private fun probeTlsEdge(ip: String, port: Int, sniHost: String): Long? {
        val startNs = System.nanoTime()
        var rawSocket: Socket? = null
        var sslSocket: SSLSocket? = null
        return try {
            rawSocket = Socket().apply {
                connect(InetSocketAddress(ip, port), EDGE_PROBE_TIMEOUT_MS)
                soTimeout = EDGE_PROBE_TIMEOUT_MS
            }
            val factory = SSLSocketFactory.getDefault() as SSLSocketFactory
            sslSocket = (factory.createSocket(rawSocket, sniHost, port, true) as SSLSocket).apply {
                soTimeout = EDGE_PROBE_TIMEOUT_MS
                val params = sslParameters
                if (!isIpLiteral(sniHost)) {
                    params.serverNames = listOf(SNIHostName(sniHost))
                }
                sslParameters = params
                startHandshake()
            }
            // Real HTTP-over-TLS liveness probe: on MCI (Hamrah-e-Aval), some Cloudflare Anycast
            // ranges complete bare TLS handshake but silently drop all post-TLS HTTP/WS frames.
            val req = "HEAD / HTTP/1.1\r\nHost: $sniHost\r\nConnection: close\r\n\r\n"
            val out = sslSocket.outputStream
            out.write(req.toByteArray(Charsets.US_ASCII))
            out.flush()
            val reader = BufferedReader(InputStreamReader(sslSocket.inputStream, Charsets.US_ASCII))
            val statusLine = reader.readLine() ?: return null
            if (!statusLine.startsWith("HTTP/")) return null
            val rttMs = (System.nanoTime() - startNs) / 1_000_000L
            rttMs.coerceAtLeast(1L)
        } catch (_: Throwable) {
            null
        } finally {
            try {
                sslSocket?.close()
            } catch (_: Throwable) {
            }
            try {
                rawSocket?.close()
            } catch (_: Throwable) {
            }
        }
    }

    private fun buildCandidateEdges(
        effectiveHost: String,
        targetPort: Int,
        existingEdges: List<String>,
        resolvedHostIps: List<String>,
    ): List<Pair<String, Int>> {
        val out = LinkedHashMap<String, Pair<String, Int>>()
        fun add(ip: String, port: Int) {
            val clean = ip.removePrefix("[").removeSuffix("]").trim()
            if (clean.isEmpty() || isPoisonedOrPrivateIp(clean)) return
            out.putIfAbsent("$clean:$port", clean to port)
        }

        // 1. Any explicit edge IPs from the URI.
        for (raw in existingEdges) {
            val (h, p) = splitEdgeHostPort(raw, targetPort)
            if (isIpLiteral(h)) add(h, p)
        }

        // 2. Worker domain's resolved DNS A-record(s).
        for (ip in resolvedHostIps) {
            add(ip, targetPort)
        }

        // 3. Aether CDN_ANYCAST_POOL seeds + 3 fresh random IPs from the pool prefixes.
        for (seed in AETHER_CDN_SEEDS) {
            add(seed, targetPort)
        }
        repeat(3) {
            val prefix = AETHER_CDN_PREFIXES[rng.nextInt(AETHER_CDN_PREFIXES.size)]
            val o3 = 1 + rng.nextInt(250)
            val o4 = 1 + rng.nextInt(250)
            add("$prefix.$o3.$o4", targetPort)
        }
        return out.values.toList()
    }

    private fun selectCleanEdges(
        context: Context,
        effectiveHost: String,
        sniHost: String,
        targetPort: Int,
        existingEdges: List<String>,
    ): List<String> {
        val resolvedHostIps = if (!isIpLiteral(effectiveHost)) resolveHostToIps(effectiveHost) else emptyList()
        val candidates = buildCandidateEdges(effectiveHost, targetPort, existingEdges, resolvedHostIps)
        if (candidates.isEmpty()) return emptyList()

        // Fallback priority when unfragmented HEAD / probe times out (e.g. MCI strict DPI):
        // keep user/resolved workers.dev IPs FIRST (matching working desktop behavior),
        // then append Aether CDN seeds as backup edges.
        fun buildDpiFallback(): List<String> {
            val out = LinkedHashSet<String>()
            for (raw in existingEdges) {
                val (h, p) = splitEdgeHostPort(raw, targetPort)
                if (isIpLiteral(h) && !isPoisonedOrPrivateIp(h)) out.add(formatHostPort(h, p))
            }
            for (ip in resolvedHostIps) {
                out.add(formatHostPort(ip, targetPort))
            }
            for (seed in AETHER_CDN_SEEDS.take(3)) {
                out.add(formatHostPort(seed, targetPort))
            }
            return out.take(5)
        }

        val pool = Executors.newFixedThreadPool(minOf(10, candidates.size))
        return try {
            val tasks = candidates.map { (ip, port) ->
                Callable {
                    val rtt = probeTlsEdge(ip, port, sniHost)
                    if (rtt != null) Triple(ip, port, rtt) else null
                }
            }
            val futures = pool.invokeAll(tasks, (EDGE_PROBE_TIMEOUT_MS + 400).toLong(), TimeUnit.MILLISECONDS)
            val winners = futures.mapNotNull { f ->
                try {
                    if (f.isDone && !f.isCancelled) f.get() else null
                } catch (_: Throwable) {
                    null
                }
            }.sortedBy { it.third }

            if (winners.isNotEmpty()) {
                val top = winners.take(4)
                val summary = top.joinToString(", ") { "${it.first}:${it.second}(${it.third}ms)" }
                Log.i(TAG, "Clean TLS edges selected: $summary")
                CoreLog.append(context, CoreLog.XRAY, "[Swarm] Clean CDN edges: $summary")
                top.map { formatHostPort(it.first, it.second) }
            } else {
                val fallback = buildDpiFallback()
                CoreLog.append(
                    context,
                    CoreLog.XRAY,
                    "[Swarm] DPI fallback (host DNS first, frag=1): ${fallback.joinToString(",")}",
                )
                fallback
            }
        } catch (_: Throwable) {
            buildDpiFallback()
        } finally {
            pool.shutdownNow()
        }
    }

    private fun resolveUriForAndroid(context: Context, raw: String): String {
        return try {
            val parsed = Uri.parse(raw)
            val rawHost = parsed.host?.trim().orEmpty()
            if (rawHost.isEmpty()) return raw
            val user = parsed.encodedUserInfo ?: ""
            val sniParam = parsed.getQueryParameter("sni")?.trim().orEmpty()
            val targetPort = if (parsed.port in 1..65535) parsed.port else 443

            val effectiveHost = if (isIpLiteral(rawHost) && sniParam.isNotEmpty() && !isIpLiteral(sniParam)) {
                sniParam
            } else {
                rawHost
            }
            val effectiveSni = if (sniParam.isNotEmpty() && !isIpLiteral(sniParam)) sniParam else effectiveHost

            val existingEdges = parsed.getQueryParameter("edge")
                ?.split(',')
                ?.map { it.trim() }
                ?.filter { it.isNotEmpty() }
                ?: emptyList()

            val secParam = parsed.getQueryParameter("security")?.trim()?.lowercase().orEmpty()
            val isNonTls = secParam == "none" || targetPort in setOf(80, 8080, 8880, 2052, 2082, 2086, 2095)
            val resolvedEdges = if (isNonTls) {
                if (existingEdges.isNotEmpty()) existingEdges else AETHER_CDN_SEEDS.take(3).map { formatHostPort(it, targetPort) }
            } else {
                selectCleanEdges(context, effectiveHost, effectiveSni, targetPort, existingEdges)
            }

            val qp = LinkedHashMap<String, String>()
            for (name in parsed.queryParameterNames) {
                val v = parsed.getQueryParameter(name) ?: continue
                if (name == "edge" || name == "sni") continue
                qp[name] = v
            }
            if (!isNonTls) {
                qp["sni"] = effectiveSni
                if (qp["mode"].isNullOrBlank()) qp["mode"] = "auto"
                val explicitFrag = qp["frag"]?.trim().orEmpty()
                qp["frag"] = if (explicitFrag == "0" || explicitFrag.equals("false", ignoreCase = true)) "0" else "1"
            } else {
                qp["security"] = "none"
                qp["frag"] = "0"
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
            "mili://$user@$hostSpec:$targetPort?$encodedQuery$frag"
        } catch (_: Throwable) {
            raw
        }
    }

    private fun isPoisonedOrPrivateIp(ip: String): Boolean {
        val h = ip.removePrefix("[").removeSuffix("]").trim()
        if (h.startsWith("10.") || h.startsWith("127.") || h.startsWith("0.") ||
            h.startsWith("192.168.") || h.startsWith("169.254.") || h == "::1"
        ) return true
        if (h.startsWith("172.")) {
            val second = h.split('.').getOrNull(1)?.toIntOrNull() ?: return false
            if (second in 16..31) return true
        }
        return false
    }

    private fun resolveViaDoh(host: String): List<String> =
        try {
            val url = URL("https://1.1.1.1/dns-query?name=${Uri.encode(host)}&type=A")
            val conn = (url.openConnection() as HttpURLConnection).apply {
                connectTimeout = 2500
                readTimeout = 2500
                setRequestProperty("Accept", "application/dns-json")
            }
            try {
                val found = mutableListOf<String>()
                if (conn.responseCode == 200) {
                    val body = conn.inputStream.bufferedReader().use { it.readText() }
                    val answers = JSONObject(body).optJSONArray("Answer")
                    if (answers != null) {
                        for (i in 0 until answers.length()) {
                            val obj = answers.optJSONObject(i) ?: continue
                            if (obj.optInt("type") == 1) {
                                val data = obj.optString("data").trim()
                                if (data.isNotEmpty() && !isPoisonedOrPrivateIp(data)) {
                                    found.add(data)
                                }
                            }
                        }
                    }
                }
                found
            } finally {
                conn.disconnect()
            }
        } catch (_: Throwable) {
            emptyList()
        }

    private fun resolveHostToIps(host: String): List<String> {
        val found = mutableListOf<String>()
        try {
            val addrs = InetAddress.getAllByName(host)
            addrs
                .filterIsInstance<Inet4Address>()
                .mapNotNull { it.hostAddress }
                .filter { !isPoisonedOrPrivateIp(it) }
                .forEach { found.add(it) }
        } catch (_: Throwable) {
        }
        if (found.isNotEmpty()) return found.distinct()
        return resolveViaDoh(host)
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
        synchronized(stateLock) {
            stopping = false
        }
        val effectiveUri = resolveUriForAndroid(context, uri)
        if (stopping) {
            throw IllegalStateException("MiLi-Swarm start cancelled")
        }
        val dataDir = File(context.filesDir, "miliswarm-data").apply { mkdirs() }
        val cmd = mutableListOf(
            bin.absolutePath,
            "-uri", effectiveUri,
            "-listen", listenAddr,
            "-bypass-ir=false",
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
        var aborted = false
        synchronized(stateLock) {
            if (stopping) {
                aborted = true
            } else {
                proc = started
            }
        }
        if (aborted) {
            runCatching { started.destroyForcibly() }
            throw IllegalStateException("MiLi-Swarm start cancelled")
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
            stopping = true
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
