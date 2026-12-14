package com.hasan.hasan_vpn

import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.IBinder
import java.io.File
import kotlin.concurrent.thread

/**
 * هستهٔ URnetwork (`liburnetwork.so`) به‌صورت پردازهٔ فرزند.
 *
 * فایل از سورس خود URnetwork ساخته شده (MPL-2.0) و در jniLibs است؛ چون
 * `extractNativeLibs=true` است، اندروید آن را در `nativeLibraryDir` می‌گذارد و
 * از همان‌جا اجرا می‌شود.
 *
 * دو کار:
 *   • `create` — یک حساب فوری می‌سازد و عبارت بازیابی را برمی‌گرداند.
 *   • `run`    — دستگاه را وصل می‌کند و یک SOCKS5 محلی روی 127.0.0.1 باز می‌کند؛
 *                Xray ترافیک را از همان می‌فرستد.
 */
class UrnetworkService : Service() {

    companion object {
        private const val TAG = "UrnetworkService"
        private const val BINARY = "liburnetwork.so"
        private const val EXTRA_PORT = "port"
        private const val EXTRA_MODE = "mode"
        private const val MODE_RUN = "run"
        private const val TAIL = 40

        private val lock = Any()

        @Volatile private var running = false
        @Volatile private var listening = false
        @Volatile private var lastError: String? = null
        @Volatile private var lastLine = ""
        @Volatile private var accountName = ""
        @Volatile private var seed = ""
        private var port = 0
        private var process: Process? = null
        private val tail = mutableListOf<String>()

        fun binaryFile(context: Context): File =
            File(context.applicationInfo.nativeLibraryDir, BINARY)

        private fun accountFile(context: Context) =
            File(File(context.filesDir, "urnetwork").apply { mkdirs() }, "account")

        private fun stateDir(context: Context) =
            File(File(context.filesDir, "urnetwork"), "home").apply { mkdirs() }

        /**
         * حساب فوری می‌سازد. تا ۹۰ ثانیه صبر می‌کند.
         * نتیجه: `ok`، `seed`، `name` یا `error`.
         */
        fun create(context: Context): Map<String, Any?> {
            val binary = binaryFile(context)
            if (!binary.isFile) {
                return mapOf("ok" to false, "error" to "$BINARY is not in the app")
            }
            if (!binary.canExecute()) binary.setExecutable(true, false)
            val args = listOf(
                binary.absolutePath,
                "-state", stateDir(context).absolutePath,
                "-account", accountFile(context).absolutePath,
                "-create",
            )
            return try {
                val pb = ProcessBuilder(args)
                    .directory(context.filesDir)
                    .redirectErrorStream(true)
                pb.environment()["HOME"] = context.filesDir.absolutePath
                pb.environment()["TMPDIR"] = context.cacheDir.absolutePath
                val proc = pb.start()
                var phrase = ""
                var name = ""
                val reader = proc.inputStream.bufferedReader()
                val deadline = System.currentTimeMillis() + 90_000
                while (System.currentTimeMillis() < deadline) {
                    val line = reader.readLine() ?: break
                    if (line.startsWith("[ur] seed ")) phrase = line.removePrefix("[ur] seed ").trim()
                    if (line.startsWith("[ur] account ")) name = line.removePrefix("[ur] account ").trim()
                    if (line.startsWith("[ur] error ")) {
                        lastError = line.removePrefix("[ur] error ").trim()
                    }
                }
                val finished = proc.waitFor(10, java.util.concurrent.TimeUnit.SECONDS)
                if (!finished) proc.destroyForcibly()
                val ok = phrase.isNotEmpty() && accountFile(context).length() > 0
                synchronized(lock) {
                    if (ok) {
                        seed = phrase
                        accountName = name
                        lastError = null
                    }
                }
                if (ok) {
                    mapOf("ok" to true, "seed" to phrase, "name" to name)
                } else {
                    mapOf("ok" to false, "error" to (lastError ?: "no recovery phrase from the core"))
                }
            } catch (error: Exception) {
                mapOf("ok" to false, "error" to (error.message ?: error.javaClass.simpleName))
            }
        }

        fun hasAccount(context: Context): Boolean =
            accountFile(context).isFile && accountFile(context).length() > 0

        fun start(context: Context, socksPort: Int): Boolean {
            if (running) return true
            if (!hasAccount(context)) {
                lastError = "No URnetwork account yet"
                return false
            }
            try {
                val intent = Intent(context, UrnetworkService::class.java)
                    .putExtra(EXTRA_MODE, MODE_RUN)
                    .putExtra(EXTRA_PORT, socksPort)
                if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                return true
            } catch (error: Exception) {
                lastError = error.message ?: error.javaClass.simpleName
                return false
            }
        }

        fun stop(context: Context) {
            destroy()
            runCatching { context.stopService(Intent(context, UrnetworkService::class.java)) }
        }

        fun status(): Map<String, Any?> = synchronized(lock) {
            mapOf(
                "running" to running,
                "listening" to listening,
                "port" to port,
                "error" to lastError,
                "lastLine" to lastLine,
                "account" to accountName,
                "hasAccount" to accountName.isNotEmpty(),
                "log" to tail.takeLast(12).joinToString("\n"),
            )
        }

        private fun destroy() {
            val victim = synchronized(lock) {
                val v = process
                process = null
                running = false
                listening = false
                v
            } ?: return
            runCatching { victim.destroy() }
            runCatching {
                if (!victim.waitFor(3, java.util.concurrent.TimeUnit.SECONDS)) victim.destroyForcibly()
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.getStringExtra(EXTRA_MODE) != MODE_RUN) {
            stopSelf()
            return START_NOT_STICKY
        }
        val socksPort = intent.getIntExtra(EXTRA_PORT, 0)
        if (socksPort <= 0) {
            lastError = "No SOCKS port"
            stopSelf()
            return START_NOT_STICKY
        }
        enterForeground()
        launch(socksPort)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        destroy()
        super.onDestroy()
    }

    private fun enterForeground() {
        val notification = NotificationHelper.build(
            this,
            NotificationHelper.ID_URNETWORK,
            "Hasan VPN — URnetwork",
            "The core is running",
        )
        NotificationHelper.startForegroundSafe(this, NotificationHelper.ID_URNETWORK, notification)
    }

    private fun launch(socksPort: Int) {
        val binary = binaryFile(this)
        if (!binary.isFile) {
            synchronized(lock) { lastError = "$BINARY is not in the app" }
            stopSelf()
            return
        }
        if (!binary.canExecute()) binary.setExecutable(true, false)

        destroy()
        val args = listOf(
            binary.absolutePath,
            "-state", stateDir(this).absolutePath,
            "-account", accountFile(this).absolutePath,
            "-socks", "127.0.0.1:$socksPort",
            "-control",
            "-desc", "Hasan VPN",
        )
        val proc = try {
            val pb = ProcessBuilder(args)
                .directory(filesDir)
                .redirectErrorStream(true)
            pb.environment()["HOME"] = filesDir.absolutePath
            pb.environment()["TMPDIR"] = cacheDir.absolutePath
            pb.start()
        } catch (error: Exception) {
            synchronized(lock) { lastError = "Cannot start the core: ${error.message}" }
            stopSelf()
            return
        }

        synchronized(lock) {
            process = proc
            running = true
            listening = false
            lastError = null
            port = socksPort
            tail.clear()
        }

        thread(name = "urnetwork-log", isDaemon = true) {
            try {
                proc.inputStream.bufferedReader().forEachLine { raw ->
                    val line = raw.trim()
                    if (line.isEmpty()) return@forEachLine
                    synchronized(lock) {
                        lastLine = line
                        tail.add(line)
                        if (tail.size > TAIL) tail.removeAt(0)
                        if (line.startsWith("[ur] listening")) listening = true
                        if (line.startsWith("[ur] error ")) {
                            lastError = line.removePrefix("[ur] error ")
                        }
                    }
                }
            } catch (_: Exception) {
            }
            synchronized(lock) {
                running = false
                listening = false
            }
        }

        thread(name = "urnetwork-wait", isDaemon = true) {
            val code = try {
                proc.waitFor()
            } catch (_: InterruptedException) {
                return@thread
            }
            synchronized(lock) {
                if (process === proc) {
                    running = false
                    listening = false
                    if (code != 0) lastError = "the core stopped (code $code)"
                }
            }
        }
    }
}
