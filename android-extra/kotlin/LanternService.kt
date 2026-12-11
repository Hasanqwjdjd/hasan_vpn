package com.hasan.hasan_vpn

import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.IBinder
import io.lantern.sdk.LanternManager
import org.json.JSONObject
import java.io.File

/**
 * سرویس هستهٔ Lantern (SDK رسمی getlantern/lanternsdk-android v1.0.1).
 *
 * این سرویس در پردازهٔ جدا (`:lantern` در AndroidManifest) اجرا می‌شود.
 * هستهٔ Lantern یک برنامهٔ Go است؛ اگر داخل پردازهٔ رابط کاربری بارگذاری شود،
 * هر خطای بومی آن کل برنامه را می‌بندد («از برنامه پرت می‌شوید بیرون»).
 * با پردازهٔ جدا، فقط خود Lantern متوقف می‌شود.
 *
 * چون وضعیت بین دو پردازه مشترک نیست، همین سرویس وضعیت را در
 * `filesDir/lantern_status.json` می‌نویسد و هر ۵ ثانیه به‌روز می‌کند
 * (heartbeat). پردازهٔ برنامه همان فایل را می‌خواند. اگر heartbeat کهنه
 * شود، یعنی سرویس مرده است و وضعیت «متوقف با خطا» گزارش می‌شود — دیگر
 * «برای همیشه در حال اتصال» پیش نمی‌آید.
 */
class LanternService : Service() {

    companion object {
        private const val TAG = "LanternService"
        private const val EXTRA_PORT = "port"
        private const val EXTRA_APP = "app_name"
        private const val STATUS_FILE = "lantern_status.json"
        private const val HEARTBEAT_MS = 5_000L
        private const val STALE_MS = 20_000L

        private fun statusFile(context: Context) = File(context.filesDir, STATUS_FILE)

        internal fun writeStatus(
            context: Context,
            running: Boolean,
            port: Int,
            error: String?,
        ) {
            try {
                val json = JSONObject()
                json.put("running", running)
                json.put("port", port)
                json.put("error", error ?: JSONObject.NULL)
                json.put("at", System.currentTimeMillis())
                val file = statusFile(context)
                val tmp = File(file.parentFile, "${file.name}.tmp")
                tmp.writeText(json.toString())
                if (!tmp.renameTo(file)) {
                    file.writeText(json.toString())
                    tmp.delete()
                }
            } catch (e: Exception) {
                SafeLog.w(TAG, "status write failed", e)
            }
        }

        fun start(context: Context, port: Int, appName: String): Boolean {
            val intent = Intent(context, LanternService::class.java)
                .putExtra(EXTRA_PORT, port)
                .putExtra(EXTRA_APP, appName)
            return try {
                // وضعیت قبلی را پاک کن تا status() تا شروع واقعی «در حال
                // راه‌اندازی» را از فایل کهنه نخواند.
                writeStatus(context, false, 0, null)
                if (android.os.Build.VERSION.SDK_INT >= 26) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                true
            } catch (e: Exception) {
                SafeLog.e(TAG, "startForegroundService failed", e)
                writeStatus(context, false, 0, e.message)
                false
            }
        }

        /**
         * وضعیت برای پردازهٔ برنامه. فایل وضعیت را می‌خواند و heartbeat
         * کهنه را «متوقف با خطا» حساب می‌کند.
         */
        fun status(context: Context): Map<String, Any?> {
            val file = statusFile(context)
            if (!file.exists()) {
                return mapOf("running" to false, "port" to 0, "error" to null)
            }
            return try {
                val json = JSONObject(file.readText())
                val running = json.optBoolean("running", false)
                val port = json.optInt("port", 0)
                val error = if (json.isNull("error")) null else json.optString("error")
                val at = json.optLong("at", 0L)
                val stale = running && System.currentTimeMillis() - at > STALE_MS
                if (stale) {
                    mapOf(
                        "running" to false,
                        "port" to 0,
                        "error" to (error ?: "Lantern core stopped unexpectedly"),
                    )
                } else {
                    mapOf("running" to running, "port" to port, "error" to error)
                }
            } catch (e: Exception) {
                mapOf("running" to false, "port" to 0, "error" to e.message)
            }
        }

        /**
         * توقف. LanternManager را اینجا صدا نزن: این متد در پردازهٔ برنامه
         * اجرا می‌شود و صدا زدن هستهٔ Go همان چیزی است که برنامه را می‌بست.
         * توقف واقعی هسته در onDestroy همین سرویس (پردازهٔ :lantern) انجام
         * می‌شود.
         */
        fun stop(context: Context) {
            try {
                context.stopService(Intent(context, LanternService::class.java))
            } catch (_: Exception) {
            }
            writeStatus(context, false, 0, null)
        }
    }

    @Volatile
    private var heartbeatAlive = false

    private var heartbeatThread: Thread? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val port = intent?.getIntExtra(EXTRA_PORT, 0) ?: 0
        val appName = intent?.getStringExtra(EXTRA_APP) ?: "HasanVPN"
        if (port <= 0) {
            SafeLog.e(TAG, "Lantern start: bad port")
            stopSelf()
            return START_NOT_STICKY
        }

        val notification = NotificationHelper.build(
            this,
            NotificationHelper.ID_LANTERN,
            "Lantern",
            "در حال اتصال…",
            showAction = false,
        )
        NotificationHelper.startForegroundSafe(
            this,
            NotificationHelper.ID_LANTERN,
            notification,
        )

        // از همین لحظه «در حال راه‌اندازی» گزارش می‌شود؛ چون راه‌اندازی هسته
        // می‌تواند ۱۰–۳۰ ثانیه طول بکشد و اگر وضعیت false بماند، لایهٔ Dart
        // آن را «Lantern stopped early» می‌خواند. اگر پردازه بمیرد، heartbeat
        // قطع می‌شود و پس از STALE_MS وضعیت «متوقف با خطا» می‌شود.
        writeStatus(applicationContext, true, port, null)
        startHeartbeat(port)

        kotlin.concurrent.thread(name = "lantern-runner") {
            try {
                SafeLog.i(TAG, "[LANTERN] setup(app=$appName) start(:$port)")
                LanternManager.setup(applicationContext, appName, "$appName/config")
                LanternManager.startLantern(":$port", false)
                writeStatus(applicationContext, true, port, null)
                SafeLog.i(TAG, "[LANTERN] started on :$port")
            } catch (e: Throwable) {
                // Throwable (نه فقط Exception): خطای بومی/Go هم همین‌جا
                // گرفته می‌شود و فقط این پردازه را پایان می‌دهد.
                heartbeatAlive = false
                writeStatus(applicationContext, false, 0, e.message ?: e.toString())
                SafeLog.e(TAG, "Lantern start failed", e as? Exception ?: Exception(e))
            }
        }
        return START_NOT_STICKY
    }

    private fun startHeartbeat(port: Int) {
        heartbeatAlive = true
        heartbeatThread = kotlin.concurrent.thread(name = "lantern-heartbeat") {
            while (heartbeatAlive) {
                try {
                    Thread.sleep(HEARTBEAT_MS)
                } catch (_: InterruptedException) {
                    return@thread
                }
                if (!heartbeatAlive) return@thread
                writeStatus(applicationContext, true, port, null)
            }
        }
    }

    override fun onDestroy() {
        heartbeatAlive = false
        heartbeatThread?.interrupt()
        heartbeatThread = null
        try {
            LanternManager.stopLantern()
        } catch (_: Throwable) {
        }
        writeStatus(applicationContext, false, 0, null)
        super.onDestroy()
    }
}
