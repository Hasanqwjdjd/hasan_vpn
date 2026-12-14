package com.hasan.hasan_vpn

import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.RemoteException
import org.amnezia.awg.backend.AbstractBackend
import org.amnezia.awg.backend.GoBackend
import org.amnezia.awg.backend.Tunnel
import org.amnezia.awg.backend.TunnelActionHandler
import org.amnezia.awg.config.Config
import java.io.ByteArrayInputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * تونل AmneziaWG در پردازهٔ جدا (`:awg`).
 *
 * چرا جدا: AmneziaWG (libam-go) و Xray (libgojni) هر دو یک runtime گو دارند؛
 * دو تا در یک پردازه، پردازه را می‌کشند. پس این سرویس و VpnService خود
 * کتابخانه (`AbstractBackend$VpnService`) در پردازهٔ `:awg` می‌مانند و پردازهٔ
 * اصلی هیچ‌وقت libam-go را لود نمی‌کند.
 *
 * کتابخانه: com.zaneschepke:amneziawg-android:2.1.13 (Apache-2.0).
 */
class AmneziaService : Service() {

    companion object {
        private const val TAG = "AmneziaService"
        const val MSG_START = 1
        const val MSG_STOP = 2
        const val MSG_STATS = 3
        const val MSG_REPLY = 100

        const val KEY_CONFIG = "config"
        const val KEY_OK = "ok"
        const val KEY_ERROR = "error"
        const val KEY_UP = "up"
        const val KEY_RX = "rx"
        const val KEY_TX = "tx"
        const val KEY_HANDSHAKE = "hs"

        private const val START_TIMEOUT_MS = 25_000L
        private const val STOP_TIMEOUT_MS = 5_000L
        private const val REPLY_TIMEOUT_MS = 6_000L

        fun start(context: Context, config: String): Map<String, Any?> =
            send(context, MSG_START, config, START_TIMEOUT_MS)

        fun stop(context: Context): Map<String, Any?> =
            send(context, MSG_STOP, null, STOP_TIMEOUT_MS)

        fun status(context: Context): Map<String, Any?> =
            send(context, MSG_STATS, null, REPLY_TIMEOUT_MS)

        /**
         * یک پیام به سرویس می‌فرستد و منتظر جواب می‌ماند. بستن اتصال همیشه انجام
         * می‌شود؛ اگر سرویس جواب ندهد، خطا برمی‌گردد نه استثنا.
         */
        private fun send(
            context: Context,
            what: Int,
            config: String?,
            timeoutMs: Long,
        ): Map<String, Any?> {
            val app = context.applicationContext
            val latch = CountDownLatch(1)
            var reply: Bundle? = null
            val incoming = Messenger(Handler(Looper.getMainLooper()) { msg ->
                reply = msg.data
                latch.countDown()
                true
            })
            val connection = object : ServiceConnection {
                override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
                    try {
                        val msg = Message.obtain(null, what).apply {
                            replyTo = incoming
                            config?.let { data = Bundle().apply { putString(KEY_CONFIG, it) } }
                        }
                        Messenger(service).send(msg)
                    } catch (_: RemoteException) {
                        latch.countDown()
                    }
                }

                override fun onServiceDisconnected(name: ComponentName?) {
                    latch.countDown()
                }
            }

            val bound = try {
                app.bindService(
                    Intent(app, AmneziaService::class.java),
                    connection,
                    Context.BIND_AUTO_CREATE,
                )
            } catch (error: Exception) {
                return mapOf(KEY_OK to false, KEY_ERROR to (error.message ?: "bind failed"))
            }
            if (!bound) {
                return mapOf(KEY_OK to false, KEY_ERROR to "service is not available")
            }

            val answered = try {
                latch.await(timeoutMs, TimeUnit.MILLISECONDS)
            } catch (_: InterruptedException) {
                false
            }
            try {
                app.unbindService(connection)
            } catch (_: Exception) {
            }

            val data = reply
            if (!answered || data == null) {
                return mapOf(KEY_OK to false, KEY_ERROR to "no answer from :awg")
            }
            val out = LinkedHashMap<String, Any?>()
            out[KEY_OK] = data.getBoolean(KEY_OK, false)
            data.getString(KEY_ERROR)?.let { out[KEY_ERROR] = it }
            out[KEY_UP] = data.getBoolean(KEY_UP, false)
            out[KEY_RX] = data.getLong(KEY_RX, 0L)
            out[KEY_TX] = data.getLong(KEY_TX, 0L)
            out[KEY_HANDSHAKE] = data.getLong(KEY_HANDSHAKE, 0L)
            return out
        }
    }

    private val actions = object : TunnelActionHandler {
        override fun runPreUp(scripts: MutableCollection<String>) {}
        override fun runPostUp(scripts: MutableCollection<String>) {}
        override fun runPreDown(scripts: MutableCollection<String>) {}
        override fun runPostDown(scripts: MutableCollection<String>) {}
    }

    // باید برای UP و DOWN همین نمونه باشد: GoBackend تونل را با هویت می‌شناسد.
    private var backend: GoBackend? = null
    private var tunnel: Tunnel? = null

    // فراخوانی native بلاک می‌کند؛ هیچ‌وقت روی رشتهٔ اصلی نه.
    private val worker = HandlerThread("awg-host").apply { start() }
    private val messenger = Messenger(Handler(worker.looper) { msg -> handle(msg); true })

    override fun onBind(intent: Intent?): IBinder = messenger.binder

    override fun onDestroy() {
        runCatching { down() }
        worker.quitSafely()
        super.onDestroy()
    }

    private fun handle(msg: Message) {
        val reply = Bundle()
        when (msg.what) {
            MSG_START -> {
                val cfg = msg.data?.getString(KEY_CONFIG)
                val error = if (cfg.isNullOrEmpty()) "no config" else up(cfg)
                reply.putBoolean(KEY_OK, error == null)
                error?.let { reply.putString(KEY_ERROR, it) }
            }
            MSG_STOP -> {
                down()
                reply.putBoolean(KEY_OK, true)
            }
            MSG_STATS -> stats(reply)
            else -> return
        }
        runCatching { msg.replyTo?.send(Message.obtain(null, MSG_REPLY).apply { data = reply }) }
    }

    /** null یعنی موفق؛ در غیر این صورت دلیل خطا (هرگز خود کانفیگ: کلید خصوصی دارد). */
    private fun up(config: String): String? {
        down()
        return try {
            val b = GoBackend(applicationContext, actions)
            val t = object : Tunnel {
                override fun getName() = "amneziawg0"
                override fun onStateChange(state: Tunnel.State) {}
                override fun isIpv4ResolutionPreferred(): Boolean = true
            }
            backend = b
            tunnel = t
            val parsed = Config.parse(ByteArrayInputStream(config.toByteArray()))
            b.setState(t, Tunnel.State.UP, parsed)
            if (b.getState(t) == Tunnel.State.UP) null else {
                down()
                "tunnel did not come up"
            }
        } catch (e: Exception) {
            down()
            e.javaClass.simpleName + (e.message?.let { ": " + it.take(120) } ?: "")
        }
    }

    /**
     * قطع، و توقف VpnService خود کتابخانه: کتابخانه هیچ‌جا stopSelf صدا
     * نمی‌زند و سرویس یتیم، اتصال بعدی را خراب می‌کند.
     */
    private fun down() {
        val b = backend
        val t = tunnel
        backend = null
        tunnel = null
        if (b != null && t != null) {
            runCatching { b.setState(t, Tunnel.State.DOWN, null) }
        }
        runCatching { stopService(Intent(this, AbstractBackend.VpnService::class.java)) }
    }

    private fun stats(out: Bundle) {
        val b = backend
        val t = tunnel
        if (b == null || t == null) {
            out.putBoolean(KEY_UP, false)
            return
        }
        runCatching {
            val s = b.getStatistics(t)
            var handshake = 0L
            s.peers().forEach { key ->
                s.peer(key)?.let { p -> handshake = maxOf(handshake, p.latestHandshakeEpochMillis()) }
            }
            out.putBoolean(KEY_UP, b.getState(t) == Tunnel.State.UP)
            out.putLong(KEY_RX, s.totalRx())
            out.putLong(KEY_TX, s.totalTx())
            out.putLong(KEY_HANDSHAKE, handshake)
        }.onFailure { out.putBoolean(KEY_UP, false) }
    }
}
