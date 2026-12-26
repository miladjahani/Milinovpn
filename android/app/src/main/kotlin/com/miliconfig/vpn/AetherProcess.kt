package com.miliconfig.vpn

import android.content.Context
import android.util.Log
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.TimeUnit

/**
 * Runs the bundled native `libaether.so` (Rust + quiche MASQUE/WARP/Gool/MiM engine)
 * as an isolated child process inside Android's `nativeLibraryDir`, persisting WARP
 * credentials under `filesDir/aether-data` and exposing a local SOCKS5 endpoint.
 */
object AetherProcess {
    private const val TAG = "MiliAether"
    private const val STARTUP_TIMEOUT_MS = 45_000L

    @Volatile
    private var proc: Process? = null

    @Volatile
    private var readerThread: Thread? = null

    @Volatile
    var onExit: ((String) -> Unit)? = null

    @Volatile
    private var stopping = false

    private val stateLock = Any()

    fun binaryFile(context: Context): File =
        File(context.applicationInfo.nativeLibraryDir, "libaether.so")

    fun isAvailable(context: Context): Boolean = binaryFile(context).let { it.isFile && it.canExecute() }

    /**
     * Starts `libaether.so` with [args] and blocks until `127.0.0.1:[socksPort]`
     * accepts TCP connections, or throws on startup error/timeout.
     */
    fun start(context: Context, socksPort: Int, args: List<String>) {
        stop()
        synchronized(stateLock) {
            stopping = false
        }

        val bin = binaryFile(context)
        if (!bin.isFile) {
            throw IllegalStateException(
                "Aether core binary (libaether.so) is not bundled in this APK."
            )
        }

        val dataDir = File(context.filesDir, "aether-data").apply { mkdirs() }
        val cmd = mutableListOf(bin.absolutePath).apply { addAll(args) }
        Log.i(TAG, "Starting Aether: ${args.joinToString(" ")}")
        CoreLog.append(context, CoreLog.XRAY, "[Aether] Starting: ${args.joinToString(" ")}")
        CoreManager.setDetail("Aether · Starting…")

        val pb = ProcessBuilder(cmd)
            .directory(dataDir)
            .redirectErrorStream(true)
        pb.environment()["HOME"] = dataDir.absolutePath
        pb.environment()["XDG_CONFIG_HOME"] = dataDir.absolutePath
        pb.environment()["XDG_DATA_HOME"] = dataDir.absolutePath
        pb.environment()["RUST_LOG"] = "info"

        val started = pb.start()
        synchronized(stateLock) {
            if (stopping) {
                started.destroyForcibly()
                throw IllegalStateException("Aether startup cancelled")
            }
            proc = started
        }

        val lastLines = ArrayDeque<String>(8)
        val t = Thread({
            try {
                BufferedReader(InputStreamReader(started.inputStream)).use { br ->
                    var line: String?
                    while (br.readLine().also { line = it } != null) {
                        val text = line?.trim().orEmpty()
                        if (text.isEmpty()) continue
                        Log.d(TAG, text)
                        CoreLog.append(context, CoreLog.XRAY, "[Aether] $text")
                        synchronized(lastLines) {
                            if (lastLines.size >= 8) lastLines.removeFirst()
                            lastLines.addLast(text)
                        }
                        when {
                            text.contains("listening", ignoreCase = true) ||
                                text.contains("socks5", ignoreCase = true) ->
                                CoreManager.setDetail("Aether · Ready")
                            text.contains("scan", ignoreCase = true) ||
                                text.contains("probing", ignoreCase = true) ->
                                CoreManager.setDetail("Aether · Scanning clean endpoints…")
                            text.contains("masque", ignoreCase = true) ||
                                text.contains("handshake", ignoreCase = true) ->
                                CoreManager.setDetail("Aether · Handshaking…")
                            text.contains("register", ignoreCase = true) ->
                                CoreManager.setDetail("Aether · Registering WARP identity…")
                        }
                    }
                }
            } catch (_: Exception) {
                // Stream closed on stop().
            } finally {
                val exitCode = runCatching { started.waitFor() }.getOrDefault(-1)
                if (!stopping && proc === started) {
                    val tail = synchronized(lastLines) { lastLines.lastOrNull() }
                    val msg = tail ?: "Aether exited unexpectedly (code $exitCode)"
                    Log.w(TAG, msg)
                    onExit?.invoke(msg)
                }
            }
        }, "aether-log-reader").apply { isDaemon = true }
        readerThread = t
        t.start()

        val deadline = System.currentTimeMillis() + STARTUP_TIMEOUT_MS
        while (System.currentTimeMillis() < deadline) {
            if (stopping) throw IllegalStateException("Aether startup cancelled")
            if (!started.isAlive) {
                val tail = synchronized(lastLines) { lastLines.joinToString(" | ") }
                throw IllegalStateException(
                    if (tail.isNotEmpty()) "Aether failed: $tail"
                    else "Aether exited early (code ${started.exitValue()})"
                )
            }
            if (isPortOpen(socksPort)) {
                Log.i(TAG, "Aether SOCKS5 listening on 127.0.0.1:$socksPort")
                CoreManager.setDetail(null)
                return
            }
            Thread.sleep(250)
        }
        stop()
        throw IllegalStateException("Aether timed out waiting for 127.0.0.1:$socksPort")
    }

    fun stop() {
        val p: Process?
        val t: Thread?
        synchronized(stateLock) {
            stopping = true
            p = proc
            proc = null
            t = readerThread
            readerThread = null
        }
        if (p != null) {
            try {
                p.destroy()
                if (!p.waitFor(600, TimeUnit.MILLISECONDS)) {
                    p.destroyForcibly()
                }
            } catch (_: Exception) {
            }
        }
        t?.interrupt()
    }

    private fun isPortOpen(port: Int): Boolean {
        return try {
            Socket().use { s ->
                s.connect(InetSocketAddress("127.0.0.1", port), 200)
                true
            }
        } catch (_: Exception) {
            false
        }
    }
}
