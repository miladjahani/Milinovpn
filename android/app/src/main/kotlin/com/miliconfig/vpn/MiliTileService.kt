package com.miliconfig.vpn

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Quick settings tile: toggles the VPN with the last used config. It follows both
 * engines, because the Xray tunnel and the Mihomo tunnel have separate status
 * objects, and only one of them can be active at a time.
 */
class MiliTileService : TileService() {

    private val coreListener = CoreManager.Listener { _, _ -> updateTile() }

    private val mihomoListener = MihomoStatus.Listener { _, _ -> updateTile() }

    override fun onStartListening() {
        MihomoBridge.ensureRegistered(this)
        CoreManager.addListener(coreListener)
        MihomoStatus.addListener(mihomoListener)
        updateTile()
    }

    override fun onStopListening() {
        CoreManager.removeListener(coreListener)
        MihomoStatus.removeListener(mihomoListener)
    }

    /** True when the Mihomo tunnel is the one that must be shown and toggled. */
    private fun mihomoActive(): Boolean =
        MihomoStatus.state != MihomoStatus.State.DISCONNECTED

    override fun onClick() {
        if (mihomoActive()) {
            when (MihomoStatus.state) {
                MihomoStatus.State.CONNECTED,
                MihomoStatus.State.CONNECTING -> MihomoVpnService.stop(this)
                MihomoStatus.State.DISCONNECTING -> Unit
                MihomoStatus.State.DISCONNECTED -> Unit
            }
            return
        }
        when (CoreManager.state) {
            CoreManager.State.CONNECTED, CoreManager.State.CONNECTING -> MiliVpnService.stop(this)
            CoreManager.State.DISCONNECTING -> Unit
            CoreManager.State.DISCONNECTED -> {
                // Permission and first-time setup need the app UI.
                if (VpnService.prepare(this) != null) {
                    openApp()
                    return
                }
                val preferMihomo = try {
                    val prefs = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
                    val devJson = prefs.getString("flutter.device", null) ?: ""
                    devJson.contains("\"engine\":\"mihomo\"") ||
                        devJson.contains("\"engine\":\"concord\"")
                } catch (_: Exception) {
                    false
                }
                if (preferMihomo && MihomoBridge.profileFile(this).isFile) {
                    MihomoBridge.start(this)
                } else if (ConfigStore.hasConfig(this)) {
                    MiliVpnService.start(this)
                } else {
                    openApp()
                }
            }
        }
    }

    private fun updateTile() {
        val tile = qsTile ?: return
        val mihomo = mihomoActive()
        val state = if (mihomo) MihomoStatus.state else CoreManager.state
        tile.state = when {
            mihomo && state == MihomoStatus.State.CONNECTED -> Tile.STATE_ACTIVE
            !mihomo && state == CoreManager.State.CONNECTED -> Tile.STATE_ACTIVE
            else -> Tile.STATE_INACTIVE
        }
        tile.label = "MiliConfig"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = when {
                mihomo -> when (MihomoStatus.state) {
                    MihomoStatus.State.CONNECTED -> "Mihomo connected"
                    MihomoStatus.State.CONNECTING ->
                        if (MihomoStatus.connectedAt > 0) "Reconnecting…" else "Connecting…"
                    MihomoStatus.State.DISCONNECTING -> "Disconnecting…"
                    MihomoStatus.State.DISCONNECTED -> "Off"
                }
                else -> when (CoreManager.state) {
                    CoreManager.State.CONNECTED -> "Connected"
                    CoreManager.State.CONNECTING ->
                        if (CoreManager.connectedAt > 0) "Reconnecting…" else "Connecting…"
                    CoreManager.State.DISCONNECTING -> "Disconnecting…"
                    CoreManager.State.DISCONNECTED -> "Off"
                }
            }
        }
        tile.updateTile()
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun openApp() {
        val intent = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(
                PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE)
            )
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }
}
