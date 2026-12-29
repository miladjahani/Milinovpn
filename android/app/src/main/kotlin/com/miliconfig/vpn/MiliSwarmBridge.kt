package com.miliconfig.vpn

import java.lang.reflect.Method

/**
 * Reflection bridge to the native Go MiLi-Swarm engine (`miliswarm.aar`, package `mobile.Mobile`).
 *
 * Using reflection lets milinovpn compile cleanly even when `android/app/libs/miliswarm.aar`
 * has not been dropped in yet, while automatically activating the real Go engine as soon as
 * the AAR is present.
 */
object MiliSwarmBridge {
    private const val CLASS_NAME = "mobile.Mobile"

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

    fun isAvailable(): Boolean = mobileClass != null

    fun start(uri: String, listenAddr: String, aiSocks: String = ""): Boolean {
        val m = method("start", String::class.java, String::class.java, String::class.java)
            ?: throw IllegalStateException("MiLi-Swarm engine (miliswarm.aar) is not bundled in this build.")
        m.invoke(null, uri, listenAddr, aiSocks)
        return true
    }

    fun stop() {
        method("stop")?.invoke(null)
    }

    fun isRunning(): Boolean {
        val m = method("isRunning") ?: return false
        return (m.invoke(null) as? Boolean) ?: false
    }

    fun parseUri(raw: String): String {
        val m = method("parseURI", String::class.java)
            ?: throw IllegalStateException("MiLi-Swarm engine (miliswarm.aar) is not bundled in this build.")
        return (m.invoke(null, raw) as? String) ?: ""
    }
}
