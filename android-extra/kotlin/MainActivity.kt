package com.hasan.hasan_vpn

import android.Manifest
import android.app.ActivityManager
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    // بخش ۵ — کانال Aether (هسته‌ی WARP بومی libaether.so)
    private val aetherChannel = "com.hasan.hasan_vpn/aether"
    private val psiphonChannel = "com.hasan.hasan_vpn/psiphon"
    private val deviceChannel = "com.hasan.hasan_vpn/device"
    private val torChannel = "com.hasan.hasan_vpn/tor"
    private val monitorChannel = "com.hasan.hasan_vpn/monitor"
    private val widgetChannel = "com.hasan.hasan_vpn/widget"
    private val logsChannel = "com.hasan.hasan_vpn/logs"
    private val desyncChannelName = "com.hasan.hasan_vpn/desync"
    private val gameBoosterChannel = "com.hasan.hasan_vpn/game_booster"
    private val sanctionChannel = "com.hasan.hasan_vpn/sanction"
    private val amneziaChannel = "com.hasan.hasan_vpn/amnezia"
    private val openVpnChannel = "com.hasan.hasan_vpn/openvpn"
    private val urnetworkChannel = "com.hasan.hasan_vpn/urnetwork"

    private var widgetChannelRef: MethodChannel? = null

    /**
     * کار سنگین (اتصال تونل) روی رشتهٔ خودش، جواب روی رشتهٔ اصلی.
     * AmneziaService.start تا ۲۵ ثانیه بلاک می‌کند و روی رشتهٔ اصلی UI را می‌خواباند.
     */
    private fun background(
        work: () -> Map<String, Any?>,
        done: (Map<String, Any?>) -> Unit,
    ) {
        Thread {
            val out = try {
                work()
            } catch (error: Exception) {
                mapOf("ok" to false, "up" to false, "error" to (error.message ?: error.javaClass.simpleName))
            }
            runOnUiThread { done(out) }
        }.apply { isDaemon = true }.start()
    }

    companion object {
    }

    override fun onDestroy() {
        try {
            if (isFinishing && !GameDnsVpnService.isXrayRunning(this)) {
                NotificationHelper.cancelAll(applicationContext)
            }
        } catch (_: Exception) {}
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        SafeLog.enabled =
            (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0

        // بخش ۵ — پل Dart ⇄ AetherService (هسته‌ی WARP بومی).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, aetherChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "info" -> result.success(AetherService.info(applicationContext))
                    "start" -> {
                        val env = call.argument<String>("env")
                        val remark = call.argument<String>("remark") ?: "Aether"
                        if (env.isNullOrEmpty()) {
                            result.error("bad_args", "env is missing", null)
                        } else {
                            result.success(AetherService.start(applicationContext, env, remark))
                        }
                    }
                    "status" -> result.success(AetherService.status())
                    "stop" -> { AetherService.stop(applicationContext); result.success(true) }
                    "resetIdentity" -> result.success(AetherService.resetIdentity(applicationContext))
                    "importIdentity" -> {
                        val fileName = call.argument<String>("fileName") ?: ""
                        val content = call.argument<String>("content") ?: ""
                        Thread {
                            val ok = AetherService.importIdentity(
                                applicationContext, fileName, content,
                            )
                            runOnUiThread { result.success(ok) }
                        }.start()
                    }
                    "testBinary" -> {
                        Thread {
                            val map = AetherService.testBinary(applicationContext)
                            runOnUiThread { result.success(map) }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, psiphonChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(PsiphonService.status())
                    "start" -> {
                        val config = call.argument<String>("config") ?: ""
                        val timeout = call.argument<Int>("timeoutSec") ?: 90
                        Thread {
                            val map = PsiphonService.start(applicationContext, config, timeout.toLong())
                            runOnUiThread { result.success(map) }
                        }.start()
                    }
                    "stop" -> { PsiphonService.stop(applicationContext); result.success(true) }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, deviceChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "abis" -> result.success(Build.SUPPORTED_ABIS.toList())
                    "vpnServiceRunning", "isXrayVpnServiceRunning" ->
                        result.success(isXrayVpnServiceRunning())
                    "getBatteryOptStatus" -> result.success(mapOf("ignored" to false))
                    "requestBatteryOpt", "openBatterySettings" -> result.success(true)
                    // بخش ۶ — پیاده‌سازی واقعی (قبلاً استاب خالی بود — نقض
                    // قانون طلایی ۱). همان enumeration ی listApps، فیلترشده
                    // به اپ‌های اجراشدنی.
                    "getInstalledApps" -> {
                        Thread {
                            try {
                                val pm = applicationContext.packageManager
                                val myPkg = applicationContext.packageName
                                val packages = if (android.os.Build.VERSION.SDK_INT >= 33) {
                                    pm.getInstalledPackages(android.content.pm.PackageManager.PackageInfoFlags.of(0L))
                                } else {
                                    @Suppress("DEPRECATION")
                                    pm.getInstalledPackages(0)
                                }
                                val out = ArrayList<Map<String, Any?>>()
                                val seen = HashSet<String>()
                                for (pi in packages) {
                                    val pkg = pi.packageName ?: continue
                                    if (pkg == myPkg) continue
                                    if (seen.contains(pkg)) continue
                                    // فقط اپ‌هایی که آیکون لانچر دارند (اجرا شدنی)
                                    if (pm.getLaunchIntentForPackage(pkg) == null) continue
                                    seen.add(pkg)
                                    val appInfo = pi.applicationInfo ?: continue
                                    val label = try {
                                        pm.getApplicationLabel(appInfo).toString()
                                    } catch (_: Exception) {
                                        pkg
                                    }
                                    val isSystem = (appInfo.flags and android.content.pm.ApplicationInfo.FLAG_SYSTEM) != 0
                                    out.add(mapOf(
                                        "package" to pkg,
                                        "label" to label,
                                        "isSystem" to isSystem,
                                        "icon" to null,
                                    ))
                                }
                                out.sortBy { (it["label"] as? String)?.lowercase() ?: "" }
                                android.util.Log.d("Hasan-GameHub", "getInstalledApps: ${out.size} launchable app(s)")
                                runOnUiThread { result.success(out) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("getInstalledApps", e.message, null) }
                            }
                        }.start()
                    }
                    "openApp" -> {
                        val pkg = call.argument<String>("package")
                        if (pkg.isNullOrBlank()) {
                            result.error("openApp", "missing package", null)
                        } else {
                            try {
                                val intent = applicationContext.packageManager
                                    .getLaunchIntentForPackage(pkg)
                                if (intent == null) {
                                    result.error("openApp", "not installed", null)
                                } else {
                                    intent.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                                    applicationContext.startActivity(intent)
                                    result.success(true)
                                }
                            } catch (e: Exception) {
                                result.error("openApp", e.message, null)
                            }
                        }
                    }
                    "notifPermission" -> { requestNotificationPermission(); result.success(true) }
                    "telemetryShow" -> {
                        val title = call.argument<String>("title") ?: "Hasan VPN"
                        val text = call.argument<String>("text") ?: ""
                        TelemetryNotifier.show(applicationContext, title, text)
                        result.success(true)
                    }
                    "telemetryHide" -> { TelemetryNotifier.hide(applicationContext); result.success(true) }
                    "listApps" -> {
                        Thread {
                            try {
                                val pm = applicationContext.packageManager
                                val myPkg = applicationContext.packageName
                                val packages = if (android.os.Build.VERSION.SDK_INT >= 33) {
                                    pm.getInstalledPackages(android.content.pm.PackageManager.PackageInfoFlags.of(0L))
                                } else {
                                    @Suppress("DEPRECATION")
                                    pm.getInstalledPackages(0)
                                }
                                val out = ArrayList<Map<String, Any?>>()
                                val seen = HashSet<String>()
                                for (pi in packages) {
                                    val pkg = pi.packageName ?: continue
                                    if (pkg == myPkg) continue
                                    if (seen.contains(pkg)) continue
                                    seen.add(pkg)
                                    val appInfo = pi.applicationInfo ?: continue
                                    val label = try {
                                        pm.getApplicationLabel(appInfo).toString()
                                    } catch (_: Exception) {
                                        pkg
                                    }
                                    val isSystem = (appInfo.flags and android.content.pm.ApplicationInfo.FLAG_SYSTEM) != 0
                                    var iconB64: String? = null
                                    try {
                                        val drawable = pm.getApplicationIcon(appInfo)
                                        val bmp = if (drawable is android.graphics.drawable.BitmapDrawable) {
                                            drawable.bitmap
                                        } else {
                                            val w = if (drawable.intrinsicWidth > 0) drawable.intrinsicWidth else 48
                                            val h = if (drawable.intrinsicHeight > 0) drawable.intrinsicHeight else 48
                                            val b = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.ARGB_8888)
                                            val c = android.graphics.Canvas(b)
                                            drawable.setBounds(0, 0, c.width, c.height)
                                            drawable.draw(c)
                                            b
                                        }
                                        val scaled = android.graphics.Bitmap.createScaledBitmap(bmp, 48, 48, true)
                                        val bos = java.io.ByteArrayOutputStream()
                                        scaled.compress(android.graphics.Bitmap.CompressFormat.PNG, 80, bos)
                                        iconB64 = android.util.Base64.encodeToString(bos.toByteArray(), android.util.Base64.NO_WRAP)
                                    } catch (_: Exception) {}
                                    out.add(mapOf(
                                        "package" to pkg,
                                        "label" to label,
                                        "isSystem" to isSystem,
                                        "icon" to iconB64,
                                    ))
                                }
                                out.sortBy { (it["label"] as? String)?.lowercase() ?: "" }
                                runOnUiThread { result.success(out) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("listApps", e.message, null) }
                            }
                        }.start()
                    }
                    "fetchViaSocks" -> {
                        val urlStr = call.argument<String>("url")
                        val port = call.argument<Int>("port") ?: 9050
                        if (urlStr.isNullOrBlank()) {
                            result.error("fetchViaSocks", "missing url", null)
                        } else {
                            Thread {
                                try {
                                    val proxy = java.net.Proxy(
                                        java.net.Proxy.Type.SOCKS,
                                        java.net.InetSocketAddress("127.0.0.1", port),
                                    )
                                    val conn = java.net.URL(urlStr)
                                        .openConnection(proxy) as java.net.HttpURLConnection
                                    conn.connectTimeout = 20000
                                    conn.readTimeout = 30000
                                    conn.instanceFollowRedirects = true
                                    conn.setRequestProperty(
                                        "User-Agent",
                                        "Mozilla/5.0 (Linux; Android 12) " +
                                            "AppleWebKit/537.36 Chrome/120 Mobile",
                                    )
                                    conn.requestMethod = "GET"
                                    val code = conn.responseCode
                                    if (code in 200..299) {
                                        val body = conn.inputStream
                                            .bufferedReader().use { it.readText() }
                                        runOnUiThread { result.success(body) }
                                    } else {
                                        runOnUiThread {
                                            result.error("fetchViaSocks", "HTTP $code", null)
                                        }
                                    }
                                } catch (e: Exception) {
                                    runOnUiThread {
                                        result.error(
                                            "fetchViaSocks",
                                            e.message ?: "err",
                                            null,
                                        )
                                    }
                                }
                            }.start()
                        }
                    }
                    "postViaSocks" -> {
                        val urlStr = call.argument<String>("url")
                        val port = call.argument<Int>("port") ?: 10808
                        val bodyStr = call.argument<String>("body") ?: ""
                        @Suppress("UNCHECKED_CAST")
                        val headers = call.argument<Map<String, String>>("headers")
                            ?: emptyMap()
                        if (urlStr.isNullOrBlank()) {
                            result.error("postViaSocks", "missing url", null)
                        } else {
                            Thread {
                                try {
                                    val proxy = java.net.Proxy(
                                        java.net.Proxy.Type.SOCKS,
                                        java.net.InetSocketAddress("127.0.0.1", port),
                                    )
                                    val conn = java.net.URL(urlStr)
                                        .openConnection(proxy) as java.net.HttpURLConnection
                                    conn.connectTimeout = 30000
                                    conn.readTimeout = 30000
                                    conn.instanceFollowRedirects = true
                                    conn.doOutput = true
                                    conn.requestMethod = "POST"
                                    for ((k, v) in headers) conn.setRequestProperty(k, v)
                                    conn.setRequestProperty("Content-Type", "application/json; charset=UTF-8")
                                    conn.outputStream.use { it.write(bodyStr.toByteArray(Charsets.UTF_8)) }
                                    val code = conn.responseCode
                                    val stream = if (code in 200..299) conn.inputStream
                                                 else conn.errorStream
                                    val body = stream?.bufferedReader()?.use { it.readText() } ?: ""
                                    runOnUiThread {
                                        result.success(mapOf("code" to code, "body" to body))
                                    }
                                } catch (e: Exception) {
                                    runOnUiThread {
                                        result.error(
                                            "postViaSocks",
                                            e.message ?: "err",
                                            null,
                                        )
                                    }
                                }
                            }.start()
                        }
                    }
                    "setVpnTunParams" -> {
                        val mtu = call.argument<Int>("mtu")
                        val enableIpv6 = call.argument<Boolean>("enableIpv6")
                        @Suppress("UNCHECKED_CAST")
                        val dns = call.argument<List<String>>("dns")
                        @Suppress("UNCHECKED_CAST")
                        val dns6 = call.argument<List<String>>("dns6")
                        VpnTuner.update(mtu, enableIpv6, dns, dns6)
                        VpnTuner.persist(applicationContext)
                        result.success(true)
                    }
                    "setAssetDir" -> {
                        val dir = (call.arguments as? String)
                            ?: call.argument<String>("dir")
                            ?: ""
                        VpnTuner.applyAssetDir(dir)
                        VpnTuner.persist(applicationContext)
                        VpnTuner.ensureAssetSymlinks(applicationContext)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }


        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, torChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(TorService.status())
                    "start" -> {
                        val bridgeType = call.argument<String>("bridgeType") ?: "vanilla"
                        val customBridges = call.argument<List<String>>("customBridges")
                        val sni = call.argument<String>("sni")
                        Thread {
                            val map = TorService.start(applicationContext, bridgeType, customBridges, sni)
                            runOnUiThread { result.success(map) }
                        }.start()
                    }
                    "stop" -> { TorService.stopWithContext(applicationContext); result.success(true) }
                    "fetchMoatBridges" -> {
                        val type = call.argument<String>("type")
                            ?: call.argument<String>("bridgeType")
                            ?: "obfs4"
                        val country = call.argument<String>("country") ?: "ir"
                        Thread {
                            val map = TorMoatFetcher.fetch(type, country)
                            runOnUiThread { result.success(map) }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, monitorChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "snapshot" -> {
                        try { result.success(LiveMonitorService.snapshot(applicationContext)) }
                        catch (e: Exception) { result.error("monitor_error", e.message, null) }
                    }
                    else -> result.notImplemented()
                }
            }


        val desyncCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, desyncChannelName)
        desyncCh.setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val args = call.argument<List<String>>("args") ?: emptyList()
                        val port = call.argument<Int>("port") ?: 0
                        val actualPort = DesyncEngine.start(args, port)
                        if (actualPort > 0) {
                            result.success(actualPort)
                        } else {
                            result.error("start_failed", DesyncEngine.getLastError() ?: "unknown", null)
                        }
                    }
                    "stop" -> {
                        DesyncEngine.stop()
                        result.success(true)
                    }
                    "status" -> {
                        result.success(mapOf(
                            "running" to DesyncEngine.isActive(),
                            "port" to DesyncEngine.activePort(),
                        ))
                    }
                    else -> result.notImplemented()
                }
            }


        for (name in listOf(
            "com.hasan.hasan_vpn/masterdns",
            "com.hasan.hasan_vpn/tunnel",
            "com.hasan.hasan_vpn/warpmasque",
        )) {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, name)
                .setMethodCallHandler { call, result ->
                    when (call.method) {
                        "status" -> result.success(
                            mapOf("running" to false, "ok" to false)
                        )
                        else -> result.success(false)
                    }
                }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, logsChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getLogs" -> result.success(SafeLog.dump())
                    "clearLogs" -> { SafeLog.clear(); result.success(true) }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, gameBoosterChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "raceDns" -> {
                        val hostname = call.argument<String>("hostname") ?: "pubgmobile.com"
                        Thread {
                            val map = com.hasan.hasan_vpn.game.GameBoosterManager.raceDns(hostname)
                            runOnUiThread { result.success(map) }
                        }.start()
                    }
                    "listGames" -> {
                        Thread {
                            val map = com.hasan.hasan_vpn.game.GameBoosterManager.listGames(applicationContext)
                            runOnUiThread { result.success(map) }
                        }.start()
                    }
                    "pingGame" -> {
                        val id = call.argument<String>("id") ?: ""
                        val region = call.argument<String>("region")
                        Thread {
                            val map = com.hasan.hasan_vpn.game.GameBoosterManager.pingGame(id, region)
                            runOnUiThread { result.success(map) }
                        }.start()
                    }
                    "startDnsBoost" -> {
                        val consent = android.net.VpnService.prepare(this)
                        if (consent != null) {
                            startActivityForResult(consent, 4711)
                            result.success(mapOf("ok" to false, "needsPermission" to true,
                                "error" to "Allow the VPN permission, then tap again."))
                            return@setMethodCallHandler
                        }
                        val resolver = call.argument<String>("resolver") ?: ""
                        val secondary = call.argument<String>("secondary")
                        Thread {
                            val map = com.hasan.hasan_vpn.game.GameBoosterManager.startDnsBoost(
                                applicationContext, resolver, secondary
                            )
                            runOnUiThread { result.success(map) }
                        }.start()
                    }
                    "stopDnsBoost" -> {
                        Thread {
                            val map = com.hasan.hasan_vpn.game.GameBoosterManager.stopDnsBoost(applicationContext)
                            runOnUiThread { result.success(map) }
                        }.start()
                    }
                    "status" -> {
                        result.success(com.hasan.hasan_vpn.game.GameBoosterManager.status())
                    }
                    else -> result.notImplemented()
                }
            }

        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, sanctionChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(AntiSanctionManager.status(applicationContext))
                    "setFilterBypass" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        result.success(AntiSanctionManager.setFilterBypass(applicationContext, enabled))
                    }
                    "setGeminiFix" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        result.success(AntiSanctionManager.setGeminiFix(applicationContext, enabled))
                    }
                    "setGeminiUsExit" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        result.success(AntiSanctionManager.setGeminiUsExit(applicationContext, enabled))
                    }
                    else -> result.notImplemented()
                }
            }

        // ── Store — اجراپذیر کردن و آزمایش باینری‌های استور (فاز P2b) ──
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.hasan.hasan_vpn/store")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "makeExecutable" -> {
                        val path = call.argument<String>("path") ?: ""
                        result.success(
                            try {
                                val f = java.io.File(path)
                                f.exists() && f.setExecutable(true, true)
                            } catch (_: Exception) {
                                false
                            }
                        )
                    }
                    "probe" -> {
                        val path = call.argument<String>("path") ?: ""
                        val args = call.argument<List<String>>("args") ?: emptyList()
                        kotlin.concurrent.thread(name = "store-probe") {
                            var output = ""
                            var code = -1
                            try {
                                val cmd = listOf("/system/bin/linker64", path) + args
                                val pb = ProcessBuilder(cmd)
                                pb.redirectErrorStream(true)
                                pb.environment().clear()
                                pb.environment()["HOME"] = filesDir.absolutePath
                                pb.environment()["TMPDIR"] = cacheDir.absolutePath
                                val p = pb.start()
                                output = p.inputStream.bufferedReader().use { r ->
                                    r.readText().take(2000)
                                }
                                code = p.waitFor()
                            } catch (e: Exception) {
                                output = e.message ?: "probe error"
                            }
                            // هسته‌ها معمولاً --help را با 0 می‌بندند؛ برخی با غیر صفر
                            // ولی خروجی مفید — هر دو «کار می‌کند» حساب می‌شوند (مثل MLM).
                            result.success(mapOf(
                                "ok" to (code == 0 || output.isNotBlank()),
                                "exitCode" to code,
                                "output" to output,
                            ))
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // ── Lantern — SDK رسمی (فاز P2d) ──
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.hasan.hasan_vpn/lantern")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val port = call.argument<Int>("port") ?: 0
                        val appName = call.argument<String>("app") ?: "HasanVPN"
                        result.success(LanternService.start(applicationContext, port, appName))
                    }
                    "status" -> result.success(LanternService.status(applicationContext))
                    "stop" -> {
                        LanternService.stop(applicationContext)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        // ── Geph — هستهٔ geph5-client (فاز P2b) ──
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.hasan.hasan_vpn/geph")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val binary = call.argument<String>("binary") ?: ""
                        val config = call.argument<String>("config") ?: ""
                        val port = call.argument<Int>("port") ?: 0
                        val remark = call.argument<String>("remark") ?: "Geph"
                        result.success(
                            GephService.start(
                                applicationContext, binary, config, port, remark,
                            )
                        )
                    }
                    "status" -> result.success(GephService.status())
                    "stop" -> {
                        GephService.stop(applicationContext)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        // ── AmneziaWG — کتابخانهٔ amneziawg-android، تونل در پردازهٔ :awg ──
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, amneziaChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val config = call.argument<String>("config") ?: ""
                        if (config.isEmpty()) {
                            result.error("bad_args", "config is missing", null)
                        } else {
                            background({ AmneziaService.start(applicationContext, config) }) {
                                result.success(it)
                            }
                        }
                    }
                    "status" -> background({ AmneziaService.status(applicationContext) }) {
                        result.success(it)
                    }
                    "stop" -> background({ AmneziaService.stop(applicationContext) }) {
                        result.success(it)
                    }
                    else -> result.notImplemented()
                }
            }

        // ── OpenVPN — کتابخانهٔ io.github.tim06:openvpn، تونل در :openvpn ──
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, openVpnChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val config = call.argument<String>("config") ?: ""
                        if (config.isEmpty()) {
                            result.error("bad_args", "config is missing", null)
                        } else {
                            background({ OpenVpnHost.start(applicationContext, config) }) {
                                result.success(it)
                            }
                        }
                    }
                    "status" -> result.success(OpenVpnHost.status())
                    "stop" -> background({ OpenVpnHost.stop(applicationContext) }) {
                        result.success(it)
                    }
                    else -> result.notImplemented()
                }
            }

        // ── URnetwork — هستهٔ liburnetwork.so به‌صورت پردازهٔ فرزند ──
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, urnetworkChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "create" -> background({ UrnetworkService.create(applicationContext) }) {
                        result.success(it)
                    }
                    "start" -> {
                        val port = call.argument<Int>("port") ?: 0
                        if (port <= 0) {
                            result.error("bad_args", "port is missing", null)
                        } else {
                            result.success(UrnetworkService.start(applicationContext, port))
                        }
                    }
                    "status" -> result.success(UrnetworkService.status())
                    "stop" -> {
                        UrnetworkService.stop(applicationContext)
                        result.success(true)
                    }
                    "hasAccount" -> result.success(UrnetworkService.hasAccount(applicationContext))
                    else -> result.notImplemented()
                }
            }

        widgetChannelRef = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, widgetChannel)
        widgetChannelRef!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "updateWidgets" -> { refreshAllWidgets(); result.success(true) }
                "updateAllWidgets" -> { QuickConnectWidget1x1.updateAllWidgets(this@MainActivity); result.success(true) }
                "getInitialIntent" -> result.success(intentToMap(intent))
                "getLaunchExtras" -> result.success(intentToMap(intent))
                "moveTaskToBack" -> { moveTaskToBack(true); result.success(true) }
                else -> result.notImplemented()
            }
        }

    }

    private var autoMoveToBackOnWidget = false

    override fun onResume() {
        super.onResume()
        if (intent?.getBooleanExtra("widget_bg_connect", false) == true) {
            intent.removeExtra("widget_bg_connect")
            autoMoveToBackOnWidget = true
            window?.decorView?.postDelayed({
                if (autoMoveToBackOnWidget) {
                    moveTaskToBack(true)
                    autoMoveToBackOnWidget = false
                }
            }, 150)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val map = intentToMap(intent)
        if (map.isNotEmpty()) {
            try {
                widgetChannelRef?.invokeMethod("onWidgetIntent", map)
            } catch (_: Exception) { }
        }
    }

    private fun intentToMap(intent: Intent?): Map<String, Any?> {
        if (intent == null) return emptyMap()

        val needsServer = intent.getBooleanExtra("widget_needs_server", false)
        val widgetId = intent.getIntExtra("widget_id", -1)
        val action = intent.getStringExtra("widget_action")

        if (needsServer && widgetId > 0) {
            val map = mutableMapOf<String, Any?>(
                "widget_needs_server" to true,
                "widget_id" to widgetId,
            )
            intent.removeExtra("widget_needs_server")
            intent.removeExtra("widget_id")
            return map
        }

        if (action == null) return emptyMap()

        val map = mutableMapOf<String, Any?>(
            "widget_action" to action,
            "widget_id" to widgetId,
            "widget_type" to intent.getStringExtra("widget_type"),
            "widget_payload" to intent.getStringExtra("widget_payload"),
            "widget_title" to intent.getStringExtra("widget_title"),
            "widget_slot" to intent.getIntExtra("widget_slot", 0),
            "widget_auto_connect" to intent.getBooleanExtra("widget_auto_connect", false),
            "widget_bg_connect" to intent.getBooleanExtra("widget_bg_connect", false),
        )
        intent.removeExtra("widget_action")
        return map
    }

    private fun refreshAllWidgets() {
        val mgr = AppWidgetManager.getInstance(this)
        try {
            val w1 = ComponentName(this, QuickConnectWidget1x1::class.java)
            for (id in mgr.getAppWidgetIds(w1)) QuickConnectWidget1x1.updateAppWidget(this, mgr, id)
        } catch (_: Exception) { }
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33) {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED
            ) {
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7001)
            }
        }
    }

    /** True when this app's XrayVPNService is alive (own-process services only). */
    private fun isXrayVpnServiceRunning(): Boolean = try {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        @Suppress("DEPRECATION")
        am.getRunningServices(Integer.MAX_VALUE).any {
            it.service.className.endsWith("XrayVPNService")
        }
    } catch (e: Exception) {
        Log.w("MainActivity", "isXrayVpnServiceRunning failed", e)
        false
    }
}
