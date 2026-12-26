package com.miliconfig.vpn

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.os.Build
import android.os.IBinder
import android.os.Parcel
import android.util.Log
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Main-process IPC bridge to [MihomoVpnService] running in its isolated `:mihomo` process.
 *
 * CRITICAL: This object NEVER references [MihomoCore] or `io.github.oviron.libmihomo.*`,
 * guaranteeing that `libmihomo.so` and `libgojni.so` (Xray) are NEVER loaded into the same
 * Android process — eliminating the Android 10–16 single `TLS_SLOT_APP` native SIGSEGV crash.
 */
object MihomoBridge {
    private const val TAG = "MihomoBridge"
    const val DESCRIPTOR = "com.miliconfig.vpn.IMihomoControl"
    const val ACTION_BIND_CONTROL = "com.miliconfig.vpn.MIHOMO_CONTROL"
    const val ACTION_STATE_BROADCAST = "com.miliconfig.vpn.MIHOMO_STATE"

    const val TX_SETUP = IBinder.FIRST_CALL_TRANSACTION + 0
    const val TX_PROXIES = IBinder.FIRST_CALL_TRANSACTION + 1
    const val TX_TEST_GROUPS = IBinder.FIRST_CALL_TRANSACTION + 2
    const val TX_TEST_DELAY = IBinder.FIRST_CALL_TRANSACTION + 3
    const val TX_SELECT = IBinder.FIRST_CALL_TRANSACTION + 4
    const val TX_REFRESH_PROVIDER = IBinder.FIRST_CALL_TRANSACTION + 5
    const val TX_TRAFFIC = IBinder.FIRST_CALL_TRANSACTION + 6
    const val TX_TOTAL_TRAFFIC = IBinder.FIRST_CALL_TRANSACTION + 7
    const val TX_STATUS = IBinder.FIRST_CALL_TRANSACTION + 8
    const val TX_FORCE_STOP = IBinder.FIRST_CALL_TRANSACTION + 9

    private val lock = Any()

    @Volatile
    private var binder: IBinder? = null

    @Volatile
    private var bindingLatch: CountDownLatch? = null

    @Volatile
    private var receiverRegistered = false

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
            synchronized(lock) {
                binder = service
                bindingLatch?.countDown()
                bindingLatch = null
            }
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            synchronized(lock) {
                binder = null
            }
            if (MihomoStatus.state != MihomoStatus.State.DISCONNECTED) {
                MihomoStatus.setState(MihomoStatus.State.DISCONNECTED)
            }
        }

        override fun onBindingDied(name: ComponentName?) {
            synchronized(lock) {
                binder = null
            }
            if (MihomoStatus.state != MihomoStatus.State.DISCONNECTED) {
                MihomoStatus.setState(MihomoStatus.State.DISCONNECTED)
            }
        }
    }

    private val stateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != ACTION_STATE_BROADCAST) return
            val stateName = intent.getStringExtra("state") ?: "DISCONNECTED"
            val state = try {
                MihomoStatus.State.valueOf(stateName)
            } catch (_: Exception) {
                MihomoStatus.State.DISCONNECTED
            }
            val error = intent.getStringExtra("error")?.takeIf { it.isNotEmpty() }
            val remark = intent.getStringExtra("remark")?.takeIf { it.isNotEmpty() }
            MihomoStatus.setState(state, error, remark)
        }
    }

    fun ensureRegistered(context: Context) {
        if (receiverRegistered) return
        synchronized(lock) {
            if (receiverRegistered) return
            val appCtx = context.applicationContext
            val filter = IntentFilter(ACTION_STATE_BROADCAST)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                appCtx.registerReceiver(stateReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("UnspecifiedRegisterReceiverFlag")
                appCtx.registerReceiver(stateReceiver, filter)
            }
            receiverRegistered = true
        }
    }

    fun profileFile(context: Context): File {
        val dir = File(context.filesDir, "mihomo").apply {
            mkdirs()
            File(this, "providers").mkdirs()
        }
        return File(dir, "config.yaml")
    }

    private fun obtainBinder(context: Context): IBinder {
        ensureRegistered(context)
        val current = binder
        if (current != null && current.isBinderAlive) return current

        val latch: CountDownLatch
        synchronized(lock) {
            val existing = binder
            if (existing != null && existing.isBinderAlive) return existing
            val pending = bindingLatch
            if (pending != null) {
                latch = pending
            } else {
                latch = CountDownLatch(1)
                bindingLatch = latch
                val intent = Intent(context.applicationContext, MihomoVpnService::class.java)
                    .setAction(ACTION_BIND_CONTROL)
                val ok = context.applicationContext.bindService(
                    intent,
                    connection,
                    Context.BIND_AUTO_CREATE,
                )
                if (!ok) {
                    bindingLatch = null
                    throw IllegalStateException("Could not bind to Mihomo service process")
                }
            }
        }
        if (!latch.await(8, TimeUnit.SECONDS)) {
            synchronized(lock) { bindingLatch = null }
            throw IllegalStateException("Timed out connecting to Mihomo service process")
        }
        return binder ?: throw IllegalStateException("Mihomo service process unavailable")
    }

    private fun transact(
        context: Context,
        code: Int,
        writeArgs: (Parcel) -> Unit = {},
        readReply: (Parcel) -> Any? = { null },
    ): Any? {
        val remote = obtainBinder(context)
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        try {
            data.writeInterfaceToken(DESCRIPTOR)
            writeArgs(data)
            if (!remote.transact(code, data, reply, 0)) {
                throw IllegalStateException("Mihomo IPC call failed ($code)")
            }
            val ok = reply.readInt() == 1
            if (!ok) {
                val err = reply.readString() ?: "Mihomo remote error"
                throw IllegalStateException(err)
            }
            return readReply(reply)
        } finally {
            data.recycle()
            reply.recycle()
        }
    }

    fun setup(context: Context, config: String): String {
        // Persist YAML directly from main process too so profileFile() is immediately valid.
        profileFile(context).writeText(config)
        return transact(
            context,
            TX_SETUP,
            writeArgs = { it.writeString(config) },
            readReply = { it.readString() ?: "" },
        ) as String
    }

    fun start(
        context: Context,
        engineLabel: String = "Mihomo",
        exit: String? = null,
        exitRegion: String = "",
        psiphonConfig: String? = null,
    ) {
        ensureRegistered(context)
        MihomoVpnService.start(
            context,
            engineLabel = engineLabel,
            exit = exit,
            exitRegion = exitRegion,
            psiphonConfig = psiphonConfig,
        )
    }

    fun stop(context: Context) {
        ensureRegistered(context)
        val current = binder
        if (current != null && current.isBinderAlive) {
            try {
                transact(context, TX_FORCE_STOP)
            } catch (e: Exception) {
                Log.w(TAG, "Remote forceStop failed, falling back to Intent stop", e)
            }
        }
        try {
            context.startService(
                Intent(context, MihomoVpnService::class.java)
                    .setAction("com.miliconfig.vpn.MIHOMO_STOP"),
            )
        } catch (e: RuntimeException) {
            Log.w(TAG, "Stop intent failed", e)
        }
        // Only force DISCONNECTED locally if no remote binder is alive to broadcast teardown.
        if ((current == null || !current.isBinderAlive) &&
            MihomoStatus.state != MihomoStatus.State.DISCONNECTED
        ) {
            MihomoStatus.setState(MihomoStatus.State.DISCONNECTED)
        }
    }

    fun proxies(context: Context): String =
        transact(context, TX_PROXIES, readReply = { it.readString() ?: "" }) as String

    fun testGroups(context: Context, groups: List<String>, url: String, timeoutMs: Int): String =
        transact(
            context,
            TX_TEST_GROUPS,
            writeArgs = {
                it.writeStringList(groups)
                it.writeString(url)
                it.writeInt(timeoutMs)
            },
            readReply = { it.readString() ?: "" },
        ) as String

    fun testDelay(context: Context, name: String, url: String, timeoutMs: Int): Int =
        transact(
            context,
            TX_TEST_DELAY,
            writeArgs = {
                it.writeString(name)
                it.writeString(url)
                it.writeInt(timeoutMs)
            },
            readReply = { it.readInt() },
        ) as Int

    fun select(context: Context, group: String, name: String) {
        transact(
            context,
            TX_SELECT,
            writeArgs = {
                it.writeString(group)
                it.writeString(name)
            },
        )
    }

    fun refreshProvider(context: Context, name: String) {
        transact(
            context,
            TX_REFRESH_PROVIDER,
            writeArgs = { it.writeString(name) },
        )
    }

    fun traffic(context: Context): String = try {
        if (MihomoStatus.state != MihomoStatus.State.CONNECTED) {
            """{"up":0,"down":0}"""
        } else {
            transact(context, TX_TRAFFIC, readReply = { it.readString() ?: """{"up":0,"down":0}""" }) as String
        }
    } catch (_: Exception) {
        """{"up":0,"down":0}"""
    }

    fun totalTraffic(context: Context): String = try {
        if (MihomoStatus.state != MihomoStatus.State.CONNECTED) {
            """{"up":0,"down":0}"""
        } else {
            transact(context, TX_TOTAL_TRAFFIC, readReply = { it.readString() ?: """{"up":0,"down":0}""" }) as String
        }
    } catch (_: Exception) {
        """{"up":0,"down":0}"""
    }
}
