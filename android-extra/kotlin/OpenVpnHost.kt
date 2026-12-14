package com.hasan.hasan_vpn

import android.content.Context
import com.tim.basevpn.state.ConnectionState
import com.tim.openvpn.OpenVPNConfigParser
import com.tim.openvpn.configuration.OpenVPNConfig
import com.tim.openvpn.connection.OpenVPNConnection
import com.tim.openvpn.service.OpenVPNService

/**
 * هستهٔ OpenVPN 3 روی کتابخانهٔ `io.github.tim06:openvpn`.
 *
 * سرویس خود کتابخانه در پردازهٔ `:openvpn` اجرا می‌شود (Manifest خود AAR) و
 * متن کامل کانفیگ به آن داده می‌شود؛ پس هر پروفایلی که هسته قبول کند کار می‌کند.
 *
 * محدودیت: پروفایل با نام کاربری و رمز کار نمی‌کند. کتابخانه جای وارد کردن
 * رمز ندارد.
 */
object OpenVpnHost {

    private val lock = Any()

    @Volatile
    private var state: String = "IDLE"

    @Volatile
    private var lastError: String? = null

    private var connection: OpenVPNConnection? = null

    fun start(context: Context, configText: String): Map<String, Any?> = synchronized(lock) {
        lastError = null
        val app = context.applicationContext
        return try {
            val parsed = OpenVPNConfigParser.parse(configText)
            if (parsed.host.isNullOrEmpty() || parsed.port == null) {
                throw IllegalArgumentException("No remote host:port in the config")
            }
            // متن کامل می‌رود، نه قطعه‌های ساخته‌شده: هسته همهٔ خط‌ها را می‌خواهد.
            val config = OpenVPNConfig(
                name = parsed.host,
                host = parsed.host,
                port = parsed.port,
                type = parsed.type,
                cipher = parsed.cipher,
                auth = parsed.auth,
                ca = parsed.ca,
                key = parsed.key,
                cert = parsed.cert,
                tlsCrypt = parsed.tlsCrypt,
                configuration = configText,
            )

            close()
            state = "CONNECTING"

            // اول سرویس با کانفیگ بالا می‌آید، بعد به آن وصل می‌شویم تا وضعیت
            // و فرمان قطع را داشته باشیم.
            OpenVPNService.startService(app, config)

            val conn = OpenVPNConnection(app) { newState: ConnectionState ->
                state = newState.name
            }
            connection = conn
            conn.bindService(false)

            mapOf("ok" to true, "state" to state)
        } catch (error: Exception) {
            lastError = error.message ?: error.javaClass.simpleName
            state = "DISCONNECTED"
            mapOf(
                "ok" to false,
                "state" to state,
                "error" to (error.javaClass.simpleName + ": " + lastError),
            )
        }
    }

    fun stop(context: Context): Map<String, Any?> = synchronized(lock) {
        close()
        state = "DISCONNECTED"
        mapOf("ok" to true, "state" to state)
    }

    fun status(): Map<String, Any?> = mapOf(
        "ok" to true,
        "state" to state,
        "up" to (state == "CONNECTED"),
        "error" to lastError,
    )

    /** وضعیت و قطع، بدون گرفتن قفل دوباره. */
    private fun close() {
        val conn = connection
        connection = null
        if (conn == null) return
        runCatching { conn.stop() }
        runCatching { conn.stopServiceIfNeed() }
        runCatching { conn.clear() }
    }
}
