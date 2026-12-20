package com.devparadise.aperturex

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Rect
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.Surface
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.ByteArrayInputStream
import java.nio.ByteBuffer
import java.util.concurrent.Executors

/**
 * Hosts spike B's zero-copy preview texture and the high-zoom ROI region
 * decoder (#16/#55).
 *
 * Android owns a `SurfaceProducer`-backed texture from the Flutter
 * `TextureRegistry`; Dart drives creation/binding over the [CHANNEL] method
 * channel, and Rust ([bindPreviewSurface]) writes graded frames straight into
 * the producer's `Surface`/`ANativeWindow`. When this class is absent
 * (iOS/tests) every call degrades and Dart keeps the return-frame path.
 *
 * [ROI_CHANNEL] decodes full-width source bands with `BitmapRegionDecoder`
 * so a >100 MP frame never materialises as a full RGBA buffer; any failure
 * raises a `PlatformException` and Dart falls back to the in-process Rust
 * decoder.
 */
class MainActivity : FlutterActivity() {
    private val producers = mutableMapOf<Long, TextureRegistry.SurfaceProducer>()
    private val roiExecutor = Executors.newSingleThreadExecutor()
    private var intentChannel: MethodChannel? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val bytes = readImageBytesFromIntent(intent)
        if (bytes != null) {
            intentChannel?.invokeMethod("onImageReceived", bytes)
        }
    }

    private fun readImageBytesFromIntent(intent: Intent?): ByteArray? {
        if (intent == null) return null
        val uri: Uri? = when (intent.action) {
            Intent.ACTION_VIEW, Intent.ACTION_EDIT -> intent.data
            Intent.ACTION_SEND -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
                }
            }
            else -> null
        }
        if (uri == null) return null
        return try {
            contentResolver.openInputStream(uri)?.use { it.readBytes() }
        } catch (t: Throwable) {
            NativeLog.record("Failed to read image bytes from intent URI: $uri", t, level = "warning")
            null
        }
    }

    // Runtime media permissions are requested by photo_manager via
    // requestPermissionExtend() so there is no concurrent requestPermissions()
    // race on Android 10–12L (API 29–32).
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        enableHighRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        enableHighRefreshRate()
    }

    /**
     * Enables 90 Hz / 120 Hz / 144 Hz display refresh rates on supported Android
     * devices (API 23+), unlocking full 120 FPS editing and viewport scrubbing.
     */
    private fun enableHighRefreshRate() {
        try {
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.R) {
                val currentDisplay = display
                if (currentDisplay != null) {
                    val maxMode = currentDisplay.supportedModes.maxByOrNull { it.refreshRate }
                    if (maxMode != null && maxMode.refreshRate > 60.0f) {
                        val params = window.attributes
                        params.preferredDisplayModeId = maxMode.modeId
                        window.attributes = params
                    }
                }
            } else if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.M) {
                @Suppress("DEPRECATION")
                val defaultDisplay = windowManager.defaultDisplay
                val maxMode = defaultDisplay?.supportedModes?.maxByOrNull { it.refreshRate }
                if (maxMode != null && maxMode.refreshRate > 60.0f) {
                    val params = window.attributes
                    params.preferredDisplayModeId = maxMode.modeId
                    window.attributes = params
                }
            }
        } catch (t: Throwable) {
            NativeLog.record("enableHighRefreshRate failed", t, level = "warning")
        }
    }

    /// Requests READ_EXTERNAL_STORAGE on Android 10 (API 29) through Android 12L (API 32),
    // where scoped storage is not yet the default and the photo_manager plugin needs
    // this permission to read the media store. On Android 13+ (API 33),
    // READ_MEDIA_IMAGES is requested by the photo_manager plugin via
    // requestPermissionExtend().
    private fun requestStoragePermissionIfNeeded() {
        if (Build.VERSION.SDK_INT <= 32) {
            if (ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.READ_EXTERNAL_STORAGE
                ) != PackageManager.PERMISSION_GRANTED
            ) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE),
                    REQUEST_STORAGE_PERMISSION
                )
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_STORAGE_PERMISSION) {
            if (grantResults.isEmpty() || grantResults[0] != PackageManager.PERMISSION_GRANTED) {
                NativeLog.record("Storage permission denied", level = "warning")
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // ADR 0012 §6: every handler is fault-contained — a platform throw
        // becomes a Dart `PlatformException` (popup + log, app lives), never a
        // process death.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "create" -> createTexture(flutterEngine, call.argument("width"), call.argument("height"), result)
                        "bind" -> bindTexture(call.argument("textureId"), call.argument("handle"), result)
                        "resize" -> resizeTexture(call.argument("textureId"), call.argument("width"), call.argument("height"), result)
                        "dispose" -> disposeTexture(call.argument("textureId"), result)
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    NativeLog.record("preview channel '${call.method}' failed", t)
                    result.error("native_error", t.message, null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ROI_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "decodeBand" -> decodeBand(
                            call.argument<ByteArray>("jpeg"),
                            call.argument<Int>("x") ?: 0,
                            call.argument<Int>("y") ?: 0,
                            call.argument<Int>("width") ?: -1,
                            call.argument<Int>("height") ?: -1,
                            result,
                        )
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    NativeLog.record("roi channel '${call.method}' failed", t)
                    result.error("native_error", t.message, null)
                }
            }

        // Kotlin's own evidence, read by Dart at startup (ADR 0012 §4).
        NativeLog.init(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NATIVE_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "readEntries" -> result.success(NativeLog.readEntries(call.argument<Int>("limit") ?: 100))
                        "readCrashMarker" -> result.success(NativeLog.readCrashMarker())
                        "clearCrashMarker" -> {
                            NativeLog.clearCrashMarker()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    NativeLog.record("native_log channel '${call.method}' failed", t)
                    result.error("native_error", t.message, null)
                }
            }

        val inChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, INTENT_CHANNEL)
        intentChannel = inChannel
        inChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialImage" -> {
                    val bytes = readImageBytesFromIntent(intent)
                    result.success(bytes)
                }
                else -> result.notImplemented()
            }
        }

        // Background export queue: starts/updates/stops the foreground service
        // that keeps the process alive while an export runs.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, EXPORT_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "start" -> {
                            startBackgroundExportService(call.argument("title"), call.argument("progress"))
                            result.success(null)
                        }
                        "update" -> {
                            startBackgroundExportService(call.argument("title"), call.argument("progress"))
                            result.success(null)
                        }
                        "stop" -> {
                            stopBackgroundExportService()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    NativeLog.record("background export channel '${call.method}' failed", t)
                    result.error("native_error", t.message, null)
                }
            }
    }

    private fun startBackgroundExportService(title: String?, progress: Double?) {
        val intent = Intent(this, BackgroundExportService::class.java)
        intent.putExtra(BackgroundExportService.EXTRA_TITLE, title ?: BackgroundExportService.DEFAULT_TITLE)
        val percent = progress?.let { Math.round(it * 100.0).toInt() } ?: -1
        intent.putExtra(BackgroundExportService.EXTRA_PROGRESS, percent)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun stopBackgroundExportService() {
        val intent = Intent(this, BackgroundExportService::class.java)
        intent.action = BackgroundExportService.ACTION_STOP
        startService(intent)
    }

    private fun createTexture(flutterEngine: FlutterEngine, widthArg: Int?, heightArg: Int?, result: MethodChannel.Result) {
        val width = widthArg ?: 1
        val height = heightArg ?: 1
        try {
            // SurfaceProducer, not createSurfaceTexture: the embedding logs a
            // migration warning for SurfaceTexture entries and Impeller prefers
            // this path. getSurface() below yields the Surface directly.
            val producer = flutterEngine.renderer.createSurfaceProducer()
            producer.setSize(width, height)
            producers[producer.id()] = producer
            result.success(producer.id().toInt())
        } catch (t: Throwable) {
            result.error("create_failed", t.message, null)
        }
    }

    private fun bindTexture(textureIdArg: Number?, handleArg: Number?, result: MethodChannel.Result) {
        val producer = producers[textureIdArg?.toLong()]
        if (producer == null) {
            result.success(false)
            return
        }
        val handle = handleArg?.toLong() ?: -1L
        val surface = try {
            producer.getSurface()
        } catch (t: Throwable) {
            result.success(false)
            return
        }
        val ptr = try {
            bindPreviewSurface(surface, handle)
        } catch (t: Throwable) {
            0L
        }
        result.success(ptr != 0L)
    }

    private fun resizeTexture(
        textureIdArg: Number?,
        widthArg: Int?,
        heightArg: Int?,
        result: MethodChannel.Result,
    ) {
        val producer = producers[textureIdArg?.toLong()]
        val width = widthArg ?: 0
        val height = heightArg ?: 0
        if (producer == null || width <= 0 || height <= 0) {
            result.success(false)
            return
        }
        try {
            producer.setSize(width, height)
            result.success(true)
        } catch (t: Throwable) {
            NativeLog.record("texture resize failed", t, level = "warning")
            result.success(false)
        }
    }

    private fun disposeTexture(textureIdArg: Number?, result: MethodChannel.Result) {
        val id = textureIdArg?.toLong()
        if (id != null) {
            try {
                producers.remove(id)?.release()
            } catch (t: Throwable) {
                NativeLog.record("texture release failed", t, level = "warning")
            }
        }
        result.success(null)
    }

    /** Decodes the full-width band `(x, y, width, height)` of [jpeg] off the
     * platform thread; errors are reported as `PlatformException`s so Dart can
     * fall back to the Rust decoder. */
    private fun decodeBand(jpeg: ByteArray?, x: Int, y: Int, width: Int, height: Int, result: MethodChannel.Result) {
        if (jpeg == null || width <= 0 || height <= 0 || x < 0 || y < 0) {
            result.error("bad_args", "invalid band arguments", null)
            return
        }
        roiExecutor.execute {
            try {
                val pixels = regionDecode(jpeg, x, y, width, height)
                runOnUiThread { result.success(pixels) }
            } catch (t: Throwable) {
                runOnUiThread { result.error("decode_failed", t.message, null) }
            }
        }
    }

    /** `BitmapRegionDecoder` keeps only [width]×[height] resident — never the
     * full decoded frame — which is the entire point of this channel. The
     * result is tightly packed RGBA (ARGB_8888 stores R,G,B,A per pixel). */
    @Suppress("DEPRECATION") // InputStream variant is the API < 31 entry point.
    private fun regionDecode(jpeg: ByteArray, x: Int, y: Int, width: Int, height: Int): Map<String, Any> {
        val decoder = BitmapRegionDecoder.newInstance(ByteArrayInputStream(jpeg), false)
            ?: throw IllegalStateException("BitmapRegionDecoder unavailable")
        try {
            val opts = BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.ARGB_8888 }
            val bitmap = decoder.decodeRegion(Rect(x, y, x + width, y + height), opts)
                ?: throw IllegalStateException("decodeRegion returned null")
            try {
                val out = ByteArray(bitmap.width * bitmap.height * 4)
                if (bitmap.rowBytes == bitmap.width * 4) {
                    bitmap.copyPixelsToBuffer(ByteBuffer.wrap(out))
                } else {
                    // Rare padded rows: copy the strided buffer, then repack.
                    val stride = bitmap.rowBytes
                    val strided = ByteBuffer.allocate(stride * bitmap.height)
                    bitmap.copyPixelsToBuffer(strided)
                    for (row in 0 until bitmap.height) {
                        strided.position(row * stride)
                        strided.get(out, row * bitmap.width * 4, bitmap.width * 4)
                    }
                }
                return mapOf("width" to bitmap.width, "height" to bitmap.height, "rgba" to out)
            } finally {
                bitmap.recycle()
            }
        } finally {
            decoder.recycle()
        }
    }

    override fun onDestroy() {
        intentChannel = null
        roiExecutor.shutdown()
        for (producer in producers.values) producer.release()
        producers.clear()
        super.onDestroy()
    }

    /** Wraps [surface] in an `ANativeWindow` and binds it to Rust preview [handle];
     * returns the window pointer (0 on failure). */
    private external fun bindPreviewSurface(surface: Surface, handle: Long): Long

    companion object {
        private const val CHANNEL = "aperturex/preview_texture"
        private const val ROI_CHANNEL = "aperturex/roi_decode"
        private const val NATIVE_CHANNEL = "aperturex/native_log"
        private const val INTENT_CHANNEL = "aperturex/incoming_intent"
        private const val EXPORT_CHANNEL = "aperturex/background_export"
        private const val REQUEST_STORAGE_PERMISSION = 1001

        init {
            System.loadLibrary("rust_lib_aperturex")
        }
    }
}
