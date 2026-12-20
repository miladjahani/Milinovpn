package com.miliconfig.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import io.github.oviron.libmihomo.TunInterface
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * The fifth tab's own VPN tunnel. It is deliberately separate from MiliVpnService and Xray:
 * its state, profile and lifecycle do not touch CoreManager. Android allows only one active
 * VPN, so starting this one asks the main tunnel to stop first.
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
            if (MihomoStatus.state == MihomoStatus.State.DISCONNECTED && !MihomoCore.isTunRunning()) return
            // Never block the Main UI thread with native Go/TUN teardown; release asynchronously.
            stopBgExecutor.execute {
                try {
                    ExitProcess.stop()
                } catch (_: Exception) {
                }
                try {
                    MihomoCore.forceStop()
                } catch (_: Exception) {
                }
            }
            try {
                context.startService(
                    Intent(context, MihomoVpnService::class.java).setAction(ACTION_STOP),
                )
            } catch (e: RuntimeException) {
                Log.w(TAG, "Mihomo stop service failed; stopping the core asynchronously", e)
                stopBgExecutor.execute {
                    try {
                        MihomoCore.forceStop()
                    } catch (_: Exception) {
                    }
                    MihomoStatus.setState(MihomoStatus.State.DISCONNECTED)
                }
            }
        }
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val stopExecutor = Executors.newSingleThreadExecutor()
    @Volatile
    private var tun: ParcelFileDescriptor? = null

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

    @Volatile
    private var stopRequested = false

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
            // Run stop on its own executor so it never queues behind a slow startVpn()/setup().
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

    private fun startVpn() {
        MihomoStatus.setState(MihomoStatus.State.CONNECTING)
        try {
            // A leftover TUN from the previous session must be gone before a new one starts.
            MihomoCore.stopTun()
            tun?.close()
            tun = null
            if (stopRequested) {
                stopVpn()
                return
            }
            // Android has a single TUN slot. Stop the Xray tunnel before asking for this one.
            if (CoreManager.state != CoreManager.State.DISCONNECTED) {
                MiliVpnService.stop(this)
                val deadline = System.currentTimeMillis() + 5_000
                while (CoreManager.state != CoreManager.State.DISCONNECTED &&
                    System.currentTimeMillis() < deadline
                ) {
                    Thread.sleep(100)
                }
                if (CoreManager.state != CoreManager.State.DISCONNECTED) {
                    Log.w(TAG, "Main VPN did not stop in time; forcing clean core teardown")
                    try {
                        if (CoreManager.controller.isRunning) CoreManager.controller.stop()
                    } catch (_: Exception) {
                    }
                    CoreManager.setState(CoreManager.State.DISCONNECTED)
                    Thread.sleep(200)
                }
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
            builder.addAddress(TUN_IPV6, 126).addRoute("::", 0)
            try {
                builder.addDisallowedApplication(packageName)
            } catch (_: Exception) {
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                builder.setMetered(false)
            }
            builder.setConfigureIntent(openAppIntent())

            val descriptor = builder.establish()
                ?: throw IllegalStateException("VPN permission was not granted")
            tun = descriptor
            val rawFd = descriptor.detachFd()
            // The native core owns the detached fd from here; clearing this prevents a
            // second close when the service stops.
            tun = null
            val tunError = MihomoCore.startTun(this, rawFd, tunCallback)
            if (tunError.isNotEmpty()) {
                fail(tunError)
                return
            }
            if (stopRequested) {
                stopVpn()
                return
            }
            when (currentExit) {
                "psiphon" -> PsiphonExit.start(this, currentExitRegion, false, currentPsiphonConfig)
                "tor" -> TorExit.start(this, currentExitRegion, false, null, emptyList())
            }
            if (stopRequested) {
                stopVpn()
                return
            }
            val remark = when (currentExit) {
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
        MihomoCore.stopTun()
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
