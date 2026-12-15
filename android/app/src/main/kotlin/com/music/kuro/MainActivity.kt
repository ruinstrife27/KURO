package com.music.kuro

import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.StatFs
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.javascriptengine.IsolateStartupParameters
import androidx.javascriptengine.JavaScriptIsolate
import androidx.javascriptengine.JavaScriptSandbox
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONTokener
import java.util.ArrayDeque
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

// Extends the audio service's activity (it shares one Flutter engine with the
// playback service), and is the one the manifest launches, so the channels
// below exist.
class MainActivity : AudioServiceActivity() {
    companion object {
        const val ACTION_OPEN_LINK = "com.music.kuro.OPEN_LINK"
        const val EXTRA_LINK = "link"

        /// The link (or shared text holding one) an intent carries, or null.
        fun linkFrom(intent: Intent?): String? {
            intent ?: return null
            val text = when (intent.action) {
                ACTION_OPEN_LINK -> intent.getStringExtra(EXTRA_LINK)
                Intent.ACTION_VIEW -> intent.dataString
                Intent.ACTION_SEND ->
                    if (intent.type?.startsWith("text/") == true) {
                        intent.getStringExtra(Intent.EXTRA_TEXT)
                    } else {
                        null
                    }
                else -> null
            }
            return text?.takeIf { it.isNotBlank() }?.take(4000)
        }
    }

    private var links: MethodChannel? = null

    // A link waits here until the app has taken it.
    private var pendingLink: String? = null

    // An APK downloaded inside KURO waiting for "Allow from this source" to be switched on.
    private var pendingInstallApkPath: String? = null

    private var audioDevicesChannel: MethodChannel? = null
    private var audioDeviceCallback: android.media.AudioDeviceCallback? = null

    private data class PendingJsCall(
        val script: String,
        val timeoutMs: Long,
        val result: MethodChannel.Result,
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val jsLock = Any()
    private val jsExecutor = Executors.newSingleThreadExecutor()
    private var jsSandbox: JavaScriptSandbox? = null
    private var jsIsolate: JavaScriptIsolate? = null
    private var jsSandboxFailed = false
    private val pendingSandbox = ArrayDeque<PendingJsCall>()
    private var sandboxBusy = false

    private var jsWebView: WebView? = null
    private var jsPageLoaded = false
    private var jsBusy = false
    private var activeWebViewEvalId = 0L
    private var activeWebViewTimeout: Runnable? = null
    private val pendingJs = ArrayDeque<PendingJsCall>()

    override fun onCreate(savedInstanceState: Bundle?) {
        // Only a fresh start carries a new link; a screen rebuilt by the phone
        // keeps the intent it was started with, already opened.
        if (savedInstanceState == null) pendingLink = linkFrom(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onResume() {
        super.onResume()
        val waitingPath = pendingInstallApkPath
        if (waitingPath != null && canRequestApkInstalls()) {
            pendingInstallApkPath = null
            val file = java.io.File(waitingPath)
            if (isSafeUpdateFile(file)) {
                try {
                    launchApkInstaller(file)
                } catch (_: Exception) {}
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = linkFrom(intent) ?: return
        pendingLink = link
        sendPendingLink()
    }

    /// Hands the waiting link to the app. When it is not listening yet (it is
    /// still starting), the link stays for it to ask for.
    private fun sendPendingLink() {
        val link = pendingLink ?: return
        links?.invokeMethod(
            "open",
            link,
            object : MethodChannel.Result {
                override fun success(result: Any?) {
                    if (pendingLink == link) pendingLink = null
                }

                override fun error(code: String, message: String?, details: Any?) {}

                override fun notImplemented() {}
            },
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        links = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.music.kuro/links")
            .also { channel ->
                channel.setMethodCallHandler { call, result ->
                    when (call.method) {
                        // The link that started the app, once.
                        "initial" -> {
                            result.success(pendingLink)
                            pendingLink = null
                        }
                        else -> result.notImplemented()
                    }
                }
            }
        // The app may already be running (the playback service kept it), and
        // then it takes the link at once.
        sendPendingLink()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.music.kuro/haptics")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "play" -> result.success(play(call.arguments as? String ?: "tick"))
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.music.kuro/account")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // The web view's cookies for some pages, including the ones hidden
                    // from scripts, joined into one header (a name appears once).
                    "cookies" -> {
                        val manager = CookieManager.getInstance()
                        manager.setAcceptCookie(true)
                        val urls = call.argument<List<String>>("urls")
                            ?: listOfNotNull(call.argument<String>("url"))
                        val byName = LinkedHashMap<String, String>()
                        for (url in urls) {
                            val header = manager.getCookie(url) ?: continue
                            for (part in header.split(";")) {
                                val pair = part.trim()
                                val eq = pair.indexOf('=')
                                if (eq > 0) byName.putIfAbsent(pair.substring(0, eq), pair)
                            }
                        }
                        result.success(
                            if (byName.isEmpty()) null else byName.values.joinToString("; ")
                        )
                    }
                    "clear" -> {
                        CookieManager.getInstance().removeAllCookies { result.success(null) }
                        CookieManager.getInstance().flush()
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.music.kuro/storage")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Bytes free where the app keeps its files (the downloads).
                    "freeBytes" -> result.success(
                        try {
                            StatFs(applicationContext.filesDir.path).availableBytes
                        } catch (_: Exception) {
                            null
                        },
                    )
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.music.kuro/power")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // True while the phone is plugged in (or on a wireless pad).
                    "charging" -> result.success(
                        try {
                            val status = registerReceiver(
                                null,
                                IntentFilter(Intent.ACTION_BATTERY_CHANGED),
                            )?.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
                            status == BatteryManager.BATTERY_STATUS_CHARGING ||
                                status == BatteryManager.BATTERY_STATUS_FULL
                        } catch (_: Exception) {
                            null
                        },
                    )
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.music.kuro/display")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // The screen's modes (size and refresh rate) and the one running.
                    "modes" -> result.success(displayModes())
                    // Asks for a mode by id; 0 takes the request back.
                    "prefer" -> result.success(preferMode(call.argument<Int>("id") ?: 0))
                    // Holds the screen awake while synced lyrics play in the foreground.
                    "keepOn" -> result.success(keepScreenOn(call.argument<Boolean>("enabled") ?: false))
                    else -> result.notImplemented()
                }
            }
        attachAudioDeviceWatcher(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.music.kuro/network")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "kind" -> result.success(networkKind())
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.music.kuro/widget")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // The song that plays, for the home-screen widget.
                    "update" -> {
                        KuroWidgetProvider.update(
                            applicationContext,
                            call.argument<String>("title") ?: "",
                            call.argument<String>("artist") ?: "",
                            call.argument<Boolean>("playing") ?: false,
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.music.kuro/js")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "eval" -> {
                        val script = call.argument<String>("script")
                        val timeoutMs = (call.argument<Number>("timeoutMs")?.toLong() ?: 20000L)
                            .coerceIn(1000L, 60000L)
                        if (script.isNullOrEmpty()) {
                            result.error("INVALID_ARGS", "Missing JS script", null)
                        } else {
                            evalJs(script, timeoutMs, result)
                        }
                    }
                    "reset" -> {
                        resetAllJsEngines("JS runtime reset")
                        result.success(true)
                    }
                    "capabilities" -> {
                        queryJsCapabilities(result)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.music.kuro/updater")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getUpdateCacheDir" -> {
                        try {
                            val dir = java.io.File(cacheDir, "kuro_updates").apply { mkdirs() }
                            result.success(dir.absolutePath)
                        } catch (e: Exception) {
                            result.error("CACHE_DIR_ERROR", e.message, null)
                        }
                    }
                    "canInstallPackages" -> result.success(canRequestApkInstalls())
                    "openInstallPermissionSettings" -> result.success(openUnknownSourcesSettings())
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.success("missing_file")
                        } else {
                            result.success(handleInstallApk(java.io.File(path)))
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun canRequestApkInstalls(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()

    private fun isSafeUpdateFile(file: java.io.File): Boolean {
        return try {
            if (!file.exists() || !file.isFile || file.length() <= 0L) return false
            val allowedDir = java.io.File(cacheDir, "kuro_updates").canonicalPath
            val targetPath = file.canonicalPath
            targetPath.startsWith("$allowedDir${java.io.File.separator}")
        } catch (_: Exception) {
            false
        }
    }

    private fun openUnknownSourcesSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return try {
            val intent = Intent(
                android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                android.net.Uri.parse("package:$packageName"),
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun handleInstallApk(file: java.io.File): String {
        if (!isSafeUpdateFile(file)) return "missing_file"
        if (!canRequestApkInstalls()) {
            pendingInstallApkPath = file.absolutePath
            openUnknownSourcesSettings()
            return "needs_permission"
        }
        pendingInstallApkPath = null
        return try {
            launchApkInstaller(file)
            "launched"
        } catch (_: Exception) {
            "failed"
        }
    }

    private fun launchApkInstaller(file: java.io.File) {
        val uri = androidx.core.content.FileProvider.getUriForFile(
            this,
            "$packageName.updateprovider",
            file,
        )
        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(installIntent)
    }

    private fun currentScreen(): android.view.Display? = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display
        } else {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay
        }
    } catch (_: Exception) {
        null
    }

    /// Every mode the screen offers and the id of the one it runs, or null when
    /// the phone cannot say (before Android 6).
    private fun displayModes(): Map<String, Any>? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null
        val screen = currentScreen() ?: return null
        return mapOf(
            "active" to screen.mode.modeId,
            "modes" to screen.supportedModes.map {
                mapOf(
                    "id" to it.modeId,
                    "width" to it.physicalWidth,
                    "height" to it.physicalHeight,
                    "hz" to it.refreshRate.toDouble(),
                )
            },
        )
    }

    /// Asks the window to run in the mode with this id (0 = no preference). The
    /// phone may still decide otherwise, for example in battery saver.
    private fun preferMode(id: Int): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        return try {
            val attributes = window.attributes
            attributes.preferredDisplayModeId = id
            window.attributes = attributes
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun keepScreenOn(enabled: Boolean): Boolean = try {
        if (enabled) {
            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
        true
    } catch (_: Exception) {
        false
    }

    private fun isHeadsetSink(device: android.media.AudioDeviceInfo): Boolean {
        if (!device.isSink) return false
        val type = device.type
        if (type == android.media.AudioDeviceInfo.TYPE_WIRED_HEADSET ||
            type == android.media.AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
            type == android.media.AudioDeviceInfo.TYPE_BLUETOOTH_A2DP
        ) {
            return true
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            type == android.media.AudioDeviceInfo.TYPE_USB_HEADSET
        ) {
            return true
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            (type == android.media.AudioDeviceInfo.TYPE_BLE_HEADSET ||
                type == android.media.AudioDeviceInfo.TYPE_BLE_SPEAKER)
        ) {
            return true
        }
        return false
    }

    private fun attachAudioDeviceWatcher(flutterEngine: FlutterEngine) {
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.music.kuro/audio_devices",
        )
        audioDevicesChannel = channel
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as? android.media.AudioManager
            ?: return
        audioDeviceCallback?.let { existing ->
            try {
                audioManager.unregisterAudioDeviceCallback(existing)
            } catch (_: Exception) {}
        }
        val knownSinkIds = audioManager
            .getDevices(android.media.AudioManager.GET_DEVICES_OUTPUTS)
            .filter { isHeadsetSink(it) }
            .map { it.id }
            .toMutableSet()
        val callback = object : android.media.AudioDeviceCallback() {
            override fun onAudioDevicesAdded(addedDevices: Array<out android.media.AudioDeviceInfo>) {
                var newlyConnected = false
                for (device in addedDevices) {
                    if (isHeadsetSink(device) && knownSinkIds.add(device.id)) {
                        newlyConnected = true
                    }
                }
                if (newlyConnected) {
                    mainHandler.post {
                        audioDevicesChannel?.invokeMethod("headsetConnected", null)
                    }
                }
            }

            override fun onAudioDevicesRemoved(removedDevices: Array<out android.media.AudioDeviceInfo>) {
                for (device in removedDevices) {
                    knownSinkIds.remove(device.id)
                }
            }
        }
        audioDeviceCallback = callback
        audioManager.registerAudioDeviceCallback(callback, mainHandler)
    }

    /// How the phone is connected: "wifi" (also wired), "cellular", or "none".
    private fun networkKind(): String {
        val manager = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return "none"
        val network = manager.activeNetwork ?: return "none"
        val caps = manager.getNetworkCapabilities(network) ?: return "none"
        return when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            else -> "none"
        }
    }

    private fun vibrator(): Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

    /// Plays a tap of the given kind ("tick", "light" or "medium"). Returns false
    /// when the phone has no vibrator, so Dart can use the system call instead.
    private fun play(kind: String): Boolean {
        val vibrator = vibrator() ?: return false
        if (!vibrator.hasVibrator()) return false
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val effect = when (kind) {
                    "medium" -> VibrationEffect.EFFECT_HEAVY_CLICK
                    "light" -> VibrationEffect.EFFECT_CLICK
                    else -> VibrationEffect.EFFECT_TICK
                }
                vibrator.vibrate(VibrationEffect.createPredefined(effect))
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val (millis, strength) = when (kind) {
                    "medium" -> 22L to 200
                    "light" -> 14L to 140
                    else -> 8L to 90
                }
                vibrator.vibrate(VibrationEffect.createOneShot(millis, strength))
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(
                    when (kind) {
                        "medium" -> 22L
                        "light" -> 14L
                        else -> 8L
                    },
                )
            }
            return true
        } catch (_: Exception) {
            return false
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun ensureJsWebView(onFailed: (Throwable) -> Unit): WebView? {
        jsWebView?.let { return it }
        return try {
            val view = WebView(applicationContext)
            view.settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = false
                blockNetworkLoads = true
                blockNetworkImage = true
                loadsImagesAutomatically = false
                cacheMode = WebSettings.LOAD_NO_CACHE
            }
            jsPageLoaded = false
            view.webViewClient = object : WebViewClient() {
                override fun onPageFinished(v: WebView?, url: String?) {
                    if (v === jsWebView) {
                        jsPageLoaded = true
                        drainJsQueue()
                    }
                }

                @TargetApi(Build.VERSION_CODES.O)
                override fun onRenderProcessGone(
                    v: WebView?,
                    detail: RenderProcessGoneDetail?,
                ): Boolean {
                    if (v === jsWebView) {
                        resetJsWebView("WebView renderer terminated")
                    }
                    return true
                }
            }
            jsWebView = view
            view.loadDataWithBaseURL(
                "https://localhost/",
                "<!DOCTYPE html><html></html>",
                "text/html",
                "utf-8",
                null,
            )
            view
        } catch (t: Throwable) {
            onFailed(t)
            null
        }
    }

    private fun canUseSandbox(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || jsSandboxFailed) return false
        return try {
            JavaScriptSandbox.isSupported()
        } catch (_: Throwable) {
            false
        }
    }

    private fun queryJsCapabilities(result: MethodChannel.Result) {
        val sandboxSupported = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                JavaScriptSandbox.isSupported()
            } catch (_: Throwable) {
                false
            }
        } else {
            false
        }
        if (!sandboxSupported || jsSandboxFailed) {
            result.success(
                mapOf(
                    "engine" to "webview",
                    "sandboxSupported" to sandboxSupported,
                    "largeScriptSupported" to true,
                ),
            )
            return
        }
        jsExecutor.execute {
            try {
                val sandbox = ensureSandboxLocked(5000L)
                val large = sandbox.isFeatureSupported(
                    JavaScriptSandbox.JS_FEATURE_EVALUATE_WITHOUT_TRANSACTION_LIMIT,
                )
                val heap = sandbox.isFeatureSupported(
                    JavaScriptSandbox.JS_FEATURE_ISOLATE_MAX_HEAP_SIZE,
                )
                if (!large) {
                    jsSandboxFailed = true
                    teardownSandbox()
                }
                mainHandler.post {
                    result.success(
                        mapOf(
                            "engine" to if (large) "sandbox" else "webview",
                            "sandboxSupported" to true,
                            "largeScriptSupported" to large,
                            "heapConfigurable" to heap,
                        ),
                    )
                }
            } catch (t: Throwable) {
                mainHandler.post {
                    result.success(
                        mapOf(
                            "engine" to "webview",
                            "sandboxSupported" to true,
                            "largeScriptSupported" to false,
                            "sandboxError" to (t.message ?: t.javaClass.simpleName),
                        ),
                    )
                }
            }
        }
    }

    @Throws(Exception::class)
    private fun ensureSandboxLocked(timeoutMs: Long): JavaScriptSandbox {
        synchronized(jsLock) {
            jsSandbox?.let { return it }
        }
        val created = JavaScriptSandbox.createConnectedInstanceAsync(applicationContext)
            .get(timeoutMs, TimeUnit.MILLISECONDS)
        synchronized(jsLock) {
            val existing = jsSandbox
            if (existing != null) {
                try {
                    created.close()
                } catch (_: Exception) {}
                return existing
            }
            jsSandbox = created
            return created
        }
    }

    @Throws(Exception::class)
    private fun ensureIsolateLocked(timeoutMs: Long): JavaScriptIsolate {
        synchronized(jsLock) {
            jsIsolate?.let { return it }
        }
        val sandbox = ensureSandboxLocked(timeoutMs)
        val params = IsolateStartupParameters()
        if (sandbox.isFeatureSupported(JavaScriptSandbox.JS_FEATURE_ISOLATE_MAX_HEAP_SIZE)) {
            params.setMaxHeapSizeBytes(128L * 1024L * 1024L)
        }
        val isolate = sandbox.createIsolate(params)
        synchronized(jsLock) {
            val existing = jsIsolate
            if (existing != null) {
                try {
                    isolate.close()
                } catch (_: Exception) {}
                return existing
            }
            jsIsolate = isolate
            return isolate
        }
    }

    private fun evalJs(script: String, timeoutMs: Long, result: MethodChannel.Result) {
        val call = PendingJsCall(script, timeoutMs, result)
        if (canUseSandbox()) {
            synchronized(jsLock) {
                pendingSandbox.addLast(call)
                if (!sandboxBusy) {
                    sandboxBusy = true
                    jsExecutor.execute { drainSandboxQueue() }
                }
            }
            return
        }
        evalJsWebView(call)
    }

    private fun drainSandboxQueue() {
        while (true) {
            val call = synchronized(jsLock) {
                if (pendingSandbox.isEmpty()) {
                    sandboxBusy = false
                    return
                }
                pendingSandbox.removeFirst()
            }
            try {
                val sandbox = ensureSandboxLocked(call.timeoutMs)
                val largeSupported = sandbox.isFeatureSupported(
                    JavaScriptSandbox.JS_FEATURE_EVALUATE_WITHOUT_TRANSACTION_LIMIT,
                )
                if (!largeSupported && call.script.length > 256 * 1024) {
                    // Fall back to WebView if this device's sandbox cannot pass multi-MB scripts.
                    jsSandboxFailed = true
                    val remaining = drainPendingSandbox()
                    mainHandler.post {
                        evalJsWebView(call)
                        for (queued in remaining) evalJsWebView(queued)
                    }
                    return
                }
                val isolate = ensureIsolateLocked(call.timeoutMs)
                val future = isolate.evaluateJavaScriptAsync(call.script)
                val raw = try {
                    future.get(call.timeoutMs, TimeUnit.MILLISECONDS)
                } catch (te: TimeoutException) {
                    future.cancel(true)
                    throw te
                }
                mainHandler.post {
                    if (raw == null) {
                        call.result.error("JS_NULL", "JavaScriptSandbox returned null", null)
                    } else {
                        call.result.success(raw)
                    }
                }
            } catch (te: TimeoutException) {
                teardownSandbox()
                val dropped = drainPendingSandbox()
                mainHandler.post {
                    call.result.error(
                        "JS_TIMEOUT",
                        "JavaScriptSandbox timed out after ${call.timeoutMs}ms",
                        null,
                    )
                    for (queued in dropped) {
                        queued.result.error(
                            "JS_TIMEOUT",
                            "JavaScriptSandbox reset after timeout",
                            null,
                        )
                    }
                }
                return
            } catch (t: Throwable) {
                val cause = if (t is ExecutionException && t.cause != null) t.cause!! else t
                teardownSandbox()
                val hadPending = synchronized(jsLock) { pendingSandbox.isNotEmpty() }
                if (!hadPending && !jsSandboxFailed &&
                    cause.javaClass.simpleName.contains("SandboxUnsupported")
                ) {
                    jsSandboxFailed = true
                    mainHandler.post { evalJsWebView(call) }
                    return
                }
                mainHandler.post {
                    call.result.error(
                        "JS_ERROR",
                        cause.message ?: cause.javaClass.simpleName,
                        null,
                    )
                }
            }
        }
    }

    private fun drainPendingSandbox(): List<PendingJsCall> {
        synchronized(jsLock) {
            val copy = ArrayList<PendingJsCall>(pendingSandbox.size)
            while (pendingSandbox.isNotEmpty()) {
                copy.add(pendingSandbox.removeFirst())
            }
            sandboxBusy = false
            return copy
        }
    }

    private fun teardownSandbox() {
        val oldIsolate: JavaScriptIsolate?
        val oldSandbox: JavaScriptSandbox?
        synchronized(jsLock) {
            oldIsolate = jsIsolate
            oldSandbox = jsSandbox
            jsIsolate = null
            jsSandbox = null
        }
        try {
            oldIsolate?.close()
        } catch (_: Exception) {}
        try {
            oldSandbox?.close()
        } catch (_: Exception) {}
    }

    private fun resetAllJsEngines(reason: String) {
        teardownSandbox()
        val droppedSandbox = drainPendingSandbox()
        mainHandler.post {
            for (queued in droppedSandbox) {
                queued.result.error("JS_RESET", reason, null)
            }
            resetJsWebView(reason)
        }
    }

    private fun evalJsWebView(call: PendingJsCall) {
        mainHandler.post {
            pendingJs.addLast(call)
            val view = ensureJsWebView { err ->
                while (pendingJs.isNotEmpty()) {
                    pendingJs.removeFirst().result.error(
                        "WEBVIEW_UNAVAILABLE",
                        err.message ?: "WebView initialization failed",
                        null,
                    )
                }
            }
            if (view != null && jsPageLoaded) {
                drainJsQueue()
            }
        }
    }

    private fun drainJsQueue() {
        if (jsBusy || !jsPageLoaded || pendingJs.isEmpty()) return
        val view = jsWebView ?: return
        jsBusy = true
        val call = pendingJs.removeFirst()
        val evalId = ++activeWebViewEvalId
        val timeoutRunnable = Runnable {
            if (activeWebViewEvalId != evalId) return@Runnable
            activeWebViewTimeout = null
            call.result.error(
                "JS_TIMEOUT",
                "WebView JS timed out after ${call.timeoutMs}ms",
                null,
            )
            resetJsWebView("WebView JS timed out")
        }
        activeWebViewTimeout = timeoutRunnable
        mainHandler.postDelayed(timeoutRunnable, call.timeoutMs)
        try {
            view.onResume()
            view.resumeTimers()
        } catch (_: Exception) {}
        view.evaluateJavascript(call.script) { raw ->
            if (activeWebViewEvalId != evalId) return@evaluateJavascript
            activeWebViewTimeout?.let { mainHandler.removeCallbacks(it) }
            activeWebViewTimeout = null
            jsBusy = false
            if (raw == null || raw == "null") {
                call.result.error("JS_NULL", "WebView JS returned null", null)
                resetJsWebView("WebView reset")
            } else {
                val decoded = try {
                    val value = JSONTokener(raw).nextValue()
                    value as? String ?: raw
                } catch (_: Exception) {
                    raw
                }
                call.result.success(decoded)
            }
            drainJsQueue()
        }
    }

    private fun resetJsWebView(pendingReason: String?) {
        activeWebViewTimeout?.let { mainHandler.removeCallbacks(it) }
        activeWebViewTimeout = null
        activeWebViewEvalId++
        val old = jsWebView
        jsWebView = null
        jsPageLoaded = false
        jsBusy = false
        try {
            old?.destroy()
        } catch (_: Exception) {}
        if (pendingReason != null) {
            while (pendingJs.isNotEmpty()) {
                pendingJs.removeFirst().result.error("WEBVIEW_RESET", pendingReason, null)
            }
        }
    }

    override fun onDestroy() {
        audioDeviceCallback?.let { callback ->
            try {
                (getSystemService(Context.AUDIO_SERVICE) as? android.media.AudioManager)
                    ?.unregisterAudioDeviceCallback(callback)
            } catch (_: Exception) {}
        }
        audioDeviceCallback = null
        audioDevicesChannel = null
        teardownSandbox()
        drainPendingSandbox()
        resetJsWebView("Activity destroyed")
        jsExecutor.shutdownNow()
        super.onDestroy()
    }
}
