package com.miliconfig.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Binder
import android.os.Build
import android.os.IBinder
import android.os.Parcel
import android.os.ParcelFileDescriptor
import android.util.Log
import io.github.oviron.libmihomo.TunInterface
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * Isolated `:mihomo` process VPN service for both Mihomo and Concord (Android compatibility).
 *
 * Runs in `android:process=":mihomo"` so `libmihomo.so` NEVER shares an Android process with
 * `libgojni.so` (Xray). Communicates with the main process exclusively through [MihomoBridge].
 */
class MihomoVpnService : VpnService() {
    companion object {
        private const val TAG = "MihomoVpnService"
        private const val ACTION_START = "com.miliconfig.vpn.MIHOMO_START"
        private const val ACTION_STOP = "com.miliconfig.vpn.MIHOMO_STOP"
        private const val EXTRA_ENGINE_LABEL = "engine_label"
        private const val EXTRA_EXIT = "exit"
        private const val EXTRA_EXIT_REGION = "exit_region"
        private const val EXTRA_PSIPHON_CONFIG = "psiphon_config"
        private const val CHANNEL_ID = "miliconfig-mihomo"
        private const val NOTIFICATION_ID = 42
        private const val TUN_IPV4 = "172.19.0.1"
        private const val TUN_IPV6 = "fdfe:dcba:9876::1"
        private const val EXIT_UPSTREAM_PORT = 10828
        private const val EXIT_SOCKS_PORT = 10829

        private val stopBgExecutor = Executors.newSingleThreadExecutor()

        @Volatile
        private var currentEngineLabel: String = "Mihomo"
        @Volatile
        private var currentExit: String? = null
        @Volatile
        private var currentExitRegion: String = ""
        @Volatile
        private var currentPsiphonConfig: String? = null

        fun start(
            context: Context,
            engineLabel: String = "Mihomo",
            exit: String? = null,
            exitRegion: String = "",
            psiphonConfig: String? = null,
        ) {
            val cleanLabel = engineLabel.trim().ifEmpty { "Mihomo" }
            currentEngineLabel = cleanLabel
            currentExit = exit
            currentExitRegion = exitRegion
            currentPsiphonConfig = psiphonConfig
            val intent = Intent(context, MihomoVpnService::class.java)
                .setAction(ACTION_START)
                .putExtra(EXTRA_ENGINE_LABEL, cleanLabel)
                .putExtra(EXTRA_EXIT, exit ?: "")
                .putExtra(EXTRA_EXIT_REGION, exitRegion)
                .putExtra(EXTRA_PSIPHON_CONFIG, psiphonConfig ?: "")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            try {
                context.startService(
                    Intent(context, MihomoVpnService::class.java).setAction(ACTION_STOP),
                )
            } catch (e: RuntimeException) {
                Log.w(TAG, "Mihomo stop service intent failed", e)
            }
        }
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val stopExecutor = Executors.newSingleThreadExecutor()

    @Volatile
    private var tun: ParcelFileDescriptor? = null

    @Volatile
    private var stopRequested = false

    private val stateBroadcaster = MihomoStatus.Listener { state, error ->
        broadcastState(state, error, MihomoStatus.remark)
    }

    private fun broadcastState(state: MihomoStatus.State, error: String?, remark: String) {
        try {
            val intent = Intent(MihomoBridge.ACTION_STATE_BROADCAST)
                .setPackage(packageName)
                .putExtra("state", state.name)
                .putExtra("error", error ?: "")
                .putExtra("remark", remark)
            sendBroadcast(intent)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to broadcast Mihomo state", e)
        }
    }

    private val controlBinder = object : Binder() {
        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            if (code == INTERFACE_TRANSACTION) {
                reply?.writeString(MihomoBridge.DESCRIPTOR)
                return true
            }
            return try {
                data.enforceInterface(MihomoBridge.DESCRIPTOR)
                when (code) {
                    MihomoBridge.TX_SETUP -> {
                        val config = data.readString()
                        val err = MihomoCore.setup(this@MihomoVpnService, config)
                        reply?.writeInt(1)
                        reply?.writeString(err)
                        true
                    }
                    MihomoBridge.TX_PROXIES -> {
                        val res = MihomoCore.proxies()
                        reply?.writeInt(1)
                        reply?.writeString(res)
                        true
                    }
                    MihomoBridge.TX_TEST_GROUPS -> {
                        val groups = data.createStringArrayList() ?: emptyList()
                        val url = data.readString() ?: "https://www.gstatic.com/generate_204"
                        val timeout = data.readInt()
                        val res = MihomoCore.testGroups(groups, url, timeout)
                        reply?.writeInt(1)
                        reply?.writeString(res)
                        true
                    }
                    MihomoBridge.TX_TEST_DELAY -> {
                        val name = data.readString() ?: ""
                        val url = data.readString() ?: "https://www.gstatic.com/generate_204"
                        val timeout = data.readInt()
                        val delay = MihomoCore.testDelay(name, url, timeout)
                        reply?.writeInt(1)
                        reply?.writeInt(delay)
                        true
                    }
                    MihomoBridge.TX_SELECT -> {
                        val group = data.readString() ?: "MILI"
                        val name = data.readString() ?: ""
                        MihomoCore.select(group, name)
                        reply?.writeInt(1)
                        true
                    }
                    MihomoBridge.TX_REFRESH_PROVIDER -> {
                        val name = data.readString() ?: ""
                        MihomoCore.refreshProvider(name)
                        reply?.writeInt(1)
                        true
                    }
                    MihomoBridge.TX_TRAFFIC -> {
                        val res = MihomoCore.traffic()
                        reply?.writeInt(1)
                        reply?.writeString(res)
                        true
                    }
                    MihomoBridge.TX_TOTAL_TRAFFIC -> {
                        val res = MihomoCore.totalTraffic()
                        reply?.writeInt(1)
                        reply?.writeString(res)
                        true
                    }
                    MihomoBridge.TX_STATUS -> {
                        reply?.writeInt(1)
                        reply?.writeString(MihomoStatus.state.name)
                        reply?.writeString(MihomoStatus.lastError ?: "")
                        reply?.writeLong(MihomoStatus.connectedAt)
                        reply?.writeString(MihomoStatus.remark)
                        true
                    }
                    MihomoBridge.TX_FORCE_STOP -> {
                        stopRequested = true
                        MihomoCore.forceStop()
                        try {
                            stopExecutor.execute { stopVpn() }
                        } catch (_: RejectedExecutionException) {
                            stopBgExecutor.execute { stopVpn() }
                        }
                        reply?.writeInt(1)
                        true
                    }
                    else -> super.onTransact(code, data, reply, flags)
                }
            } catch (e: Exception) {
                reply?.writeInt(0)
                reply?.writeString(e.message ?: e.toString())
                true
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        MihomoStatus.addListener(stateBroadcaster)
    }

    override fun onBind(intent: Intent?): IBinder? {
        if (intent?.action == MihomoBridge.ACTION_BIND_CONTROL) {
            return controlBinder
        }
        return super.onBind(intent)
    }

    /** The core's TUN callbacks must not implement TunInterface on the service itself:
     * VpnService.protect(int) returns a boolean while TunInterface.protect(int) is void,
     * so a single class cannot override both JVM signatures. */
    private val tunCallback = object : TunInterface {
        override fun protect(fd: Int) {
            this@MihomoVpnService.protect(fd)
        }

        override fun resolverProcess(
            protocol: Int,
            source: String,
            target: String,
            uid: Int,
        ): String = ""
    }

    private fun fail(message: String) {
        Log.e(TAG, message)
        ExitProcess.stop()
        MihomoCore.stopTun()
        tun?.close()
        tun = null
        MihomoStatus.setState(MihomoStatus.State.DISCONNECTED, message)
        stopForegroundCompat()
        stopSelf()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopRequested = true
            try {
                stopExecutor.execute { stopVpn() }
            } catch (_: RejectedExecutionException) {
                stopVpn()
            }
            return START_NOT_STICKY
        }
        intent?.getStringExtra(EXTRA_ENGINE_LABEL)
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?.let { currentEngineLabel = it }
        intent?.getStringExtra(EXTRA_EXIT)?.let { currentExit = it.trim().ifEmpty { null } }
        intent?.getStringExtra(EXTRA_EXIT_REGION)?.let { currentExitRegion = it.trim() }
        intent?.getStringExtra(EXTRA_PSIPHON_CONFIG)?.let { currentPsiphonConfig = it.ifEmpty { null } }
        stopRequested = false
        startForegroundCompat(buildNotification(connected = false))
        dispatchToWorker { startVpn() }
        return START_STICKY
    }

    private fun dispatchToWorker(action: () -> Unit) {
        try {
            worker.execute(action)
        } catch (e: RejectedExecutionException) {
            Log.w(TAG, "Mihomo worker rejected an action", e)
        }
    }

    private fun waitForLocalPort(port: Int, timeoutMs: Long): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (!stopRequested && System.currentTimeMillis() < deadline) {
            try {
                Socket().use { sock ->
                    sock.connect(InetSocketAddress("127.0.0.1", port), 350)
                    return true
                }
            } catch (_: Exception) {
                try {
                    Thread.sleep(200)
                } catch (_: InterruptedException) {
                    return false
                }
            }
        }
        return false
    }

    private fun startVpn() {
        MihomoStatus.setState(MihomoStatus.State.CONNECTING, nextRemark = currentEngineLabel)
        try {
            ExitProcess.stop()
            MihomoCore.stopTun()
            tun?.close()
            tun = null
            if (stopRequested) {
                stopVpn()
                return
            }

            val error = if (MihomoCore.isConfigured()) "" else MihomoCore.setup(this)
            if (stopRequested) {
                stopVpn()
                return
            }
            if (error.isNotEmpty()) {
                fail(error)
                return
            }

            val builder = Builder()
                .setSession("MiliConfig $currentEngineLabel")
                .setMtu(1500)
                .addAddress(TUN_IPV4, 30)
                .addRoute("0.0.0.0", 0)
                .addDnsServer("1.1.1.1")
                .addDnsServer("8.8.8.8")
            if (MihomoCore.isIpv6Enabled(this)) {
                builder.addAddress(TUN_IPV6, 126).addRoute("::", 0)
            }
            val options = ConfigStore.loadOptions(this)
            val filteredApps = options.apps.filter { it != packageName }
            if (options.perAppMode == "include" && filteredApps.isNotEmpty()) {
                filteredApps.forEach { pkg ->
                    try {
                        builder.addAllowedApplication(pkg)
                    } catch (_: Exception) {
                    }
                }
            } else {
                try {
                    builder.addDisallowedApplication(packageName)
                } catch (_: Exception) {
                }
                if (options.perAppMode == "exclude") {
                    filteredApps.forEach { pkg ->
                        try {
                            builder.addDisallowedApplication(pkg)
                        } catch (_: Exception) {
                        }
                    }
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                builder.setMetered(false)
            }
            builder.setConfigureIntent(openAppIntent())

            val descriptor = builder.establish()
                ?: throw IllegalStateException("VPN permission was not granted")
            tun = descriptor
            val rawFd = descriptor.detachFd()
            tun = null
            val tunError = MihomoCore.startTun(this, rawFd, tunCallback)
            if (tunError.isNotEmpty()) {
                runCatching { ParcelFileDescriptor.adoptFd(rawFd).close() }
                fail(tunError)
                return
            }
            if (stopRequested) {
                stopVpn()
                return
            }

            val exit = currentExit
            if (exit == "psiphon" || exit == "tor") {
                // Ensure the upstream listener (127.0.0.1:10828) is bound before starting the exit.
                waitForLocalPort(EXIT_UPSTREAM_PORT, 3_500)
                if (stopRequested) {
                    stopVpn()
                    return
                }
                when (exit) {
                    "psiphon" -> PsiphonExit.start(this, currentExitRegion, false, currentPsiphonConfig)
                    "tor" -> TorExit.start(this, currentExitRegion, false, null, emptyList())
                }
                // Wait for the exit SOCKS5 listener (127.0.0.1:10829) so Mihomo never probes a dead port.
                val ready = waitForLocalPort(EXIT_SOCKS_PORT, 22_000)
                if (stopRequested) {
                    stopVpn()
                    return
                }
                if (!ready) {
                    fail("${exit.replaceFirstChar { it.uppercase() }} exit did not become ready in time")
                    return
                }
            }

            val remark = when (exit) {
                "psiphon" -> "$currentEngineLabel · Psiphon"
                "tor" -> "$currentEngineLabel · Tor"
                else -> currentEngineLabel
            }
            MihomoStatus.setState(MihomoStatus.State.CONNECTED, nextRemark = remark)
            startForegroundCompat(buildNotification(connected = true))
        } catch (e: Exception) {
            if (!stopRequested) fail(e.message ?: e.toString())
        }
    }

    private fun stopVpn() {
        MihomoStatus.setState(MihomoStatus.State.DISCONNECTING)
        ExitProcess.stop()
        MihomoCore.forceStop()
        tun?.close()
        tun = null
        MihomoStatus.setState(MihomoStatus.State.DISCONNECTED)
        stopForegroundCompat()
        stopSelf()
    }

    override fun onRevoke() {
        stopRequested = true
        try {
            stopExecutor.execute { stopVpn() }
        } catch (_: RejectedExecutionException) {
            stopBgExecutor.execute { stopVpn() }
        }
    }

    override fun onDestroy() {
        stopRequested = true
        MihomoStatus.removeListener(stateBroadcaster)
        stopBgExecutor.execute {
            try {
                ExitProcess.stop()
            } catch (_: Exception) {
            }
            try {
                MihomoCore.stopTun()
            } catch (_: Exception) {
            }
        }
        tun?.close()
        tun = null
        if (MihomoStatus.state != MihomoStatus.State.DISCONNECTED) {
            MihomoStatus.setState(MihomoStatus.State.DISCONNECTED)
        }
        worker.shutdownNow()
        stopExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun openAppIntent(): PendingIntent {
        val intent = packageManager.getLaunchIntentForPackage(packageName)
            ?: Intent(this, MainActivity::class.java)
        return PendingIntent.getActivity(
            this,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    @Suppress("DEPRECATION")
    private fun buildNotification(connected: Boolean): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Mihomo",
                    NotificationManager.IMPORTANCE_LOW,
                ),
            )
        }
        val stop = PendingIntent.getService(
            this,
            1,
            Intent(this, MihomoVpnService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        return builder
            .setContentTitle("MiliConfig · $currentEngineLabel")
            .setContentText(if (connected) "$currentEngineLabel tunnel is active" else "Connecting…")
            .setSmallIcon(R.drawable.ic_stat_vpn)
            .setContentIntent(openAppIntent())
            .setOngoing(true)
            .addAction(android.R.drawable.ic_media_pause, "Stop", stop)
            .build()
    }

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }
}
