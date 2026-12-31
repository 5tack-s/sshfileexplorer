package com.example.sshfileexplorer

import android.app.NotificationManager
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private companion object {
        // Keep in sync with ProberService.statusNotificationId.
        const val SSH_NOTIFICATION_ID = 42
    }

    private var downloads: PublicDownloads? = null
    private val frames = Executors.newSingleThreadExecutor()
    private var multicast: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        downloads = PublicDownloads(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ssh/thumbnail")
            .setMethodCallHandler { call, result ->
                val url = call.argument<String>("url")
                if (call.method != "frame" || url == null ||
                    !url.startsWith("http://127.0.0.1:")) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val edge = (call.argument<Int>("edge") ?: 160).coerceIn(1, 512)
                frames.execute {
                    val bytes = try {
                        thumbnail(url, edge)
                    } catch (_: Exception) {
                        null
                    }
                    runOnUiThread { result.success(bytes) }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ssh/discovery")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                        if (multicast == null) {
                            multicast = wifi.createMulticastLock("ssh-discovery").apply { acquire() }
                        }
                    }
                    "stop" -> releaseMulticast()
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(null)
            }
    }

    private fun thumbnail(url: String, edge: Int): ByteArray? {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(url, emptyMap<String, String>())
            val option = MediaMetadataRetriever.OPTION_CLOSEST_SYNC
            val frame = if (Build.VERSION.SDK_INT >= 27) {
                retriever.getScaledFrameAtTime(0L, option, edge, edge)
            } else {
                retriever.getFrameAtTime(0L, option)
            } ?: return null
            try {
                val scale = minOf(1.0, edge.toDouble() / maxOf(frame.width, frame.height))
                val small = Bitmap.createScaledBitmap(
                    frame, maxOf(1, (frame.width * scale).toInt()),
                    maxOf(1, (frame.height * scale).toInt()), true
                )
                try {
                    val output = ByteArrayOutputStream()
                    if (!small.compress(Bitmap.CompressFormat.JPEG, 75, output)) return null
                    return output.toByteArray()
                } finally {
                    if (small !== frame) small.recycle()
                }
            } finally {
                frame.recycle()
            }
        } finally {
            retriever.release()
        }
    }

    private fun releaseMulticast() {
        multicast?.release()
        multicast = null
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        downloads?.permissionResult(requestCode, grantResults)
    }

    override fun onDestroy() {
        if (shouldDestroyEngineWithHost()) {
            val notifications = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notifications.cancel(SSH_NOTIFICATION_ID)
        }
        downloads?.dispose()
        releaseMulticast()
        frames.shutdownNow()
        super.onDestroy()
    }
}
