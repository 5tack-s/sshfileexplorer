package com.example.sshfileexplorer

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

class PublicDownloads(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "ssh/downloads")
    private val transfers = Executors.newSingleThreadExecutor()
    private var permission: MethodChannel.Result? = null
    private val requestCode = 6184

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "prepare" -> prepare(result)
                "save" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        transfers.execute {
                            try {
                                result.success(save(call))
                            } catch (_: Exception) {
                                result.error("download", "Could not save to Downloads", null)
                            }
                        }
                    } else {
                        result.notImplemented()
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun prepare(result: MethodChannel.Result) {
        val write = Manifest.permission.WRITE_EXTERNAL_STORAGE
        when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q -> result.success(null)
            Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
                activity.checkSelfPermission(write) == PackageManager.PERMISSION_GRANTED ->
                result.success(legacyFolder())
            permission != null -> result.error("busy", "Permission request pending", null)
            else -> {
                permission = result
                activity.requestPermissions(arrayOf(write), requestCode)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun legacyFolder(): String =
        Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS).absolutePath

    fun permissionResult(code: Int, grants: IntArray) {
        if (code != requestCode) return
        val pending = permission ?: return
        permission = null
        if (grants.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            pending.success(legacyFolder())
        } else {
            pending.error("denied", "Storage permission denied", null)
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun save(call: MethodCall): String {
        val name = requireNotNull(call.argument<String>("name"))
        val size = requireNotNull(call.argument<Number>("size")).toLong()
        val id = requireNotNull(call.argument<Int>("id"))
        require(size >= 0 && name.isNotEmpty() && name != "." && name != "..")
        require('/' !in name && '\\' !in name && '\u0000' !in name)
        val mime = MimeTypeMap.getSingleton()
            .getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase())
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime ?: "application/octet-stream")
            put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val resolver = activity.contentResolver
        val uri = checkNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values))
        try {
            checkNotNull(resolver.openOutputStream(uri)).use { output ->
                if (size > 0) {
                    val url = URL(requireNotNull(call.argument<String>("url")))
                    require(url.protocol == "http" && url.host == "127.0.0.1" && url.port > 0)
                    val connection = url.openConnection() as HttpURLConnection
                    try {
                        connection.instanceFollowRedirects = false
                        connection.useCaches = false
                        connection.connectTimeout = 10000
                        connection.readTimeout = 60000
                        check(connection.responseCode == HttpURLConnection.HTTP_OK)
                        connection.inputStream.use { input ->
                            val buffer = ByteArray(65536)
                            var received = 0L
                            var last = 0
                            while (true) {
                                val count = input.read(buffer)
                                if (count == -1) break
                                received += count
                                check(received <= size)
                                output.write(buffer, 0, count)
                                val percent = (100.0 * received / size).toInt()
                                if (percent > last) {
                                    last = percent
                                    activity.runOnUiThread {
                                        channel.invokeMethod("progress", listOf(id, percent))
                                    }
                                }
                            }
                            check(received == size)
                        }
                    } finally {
                        connection.disconnect()
                    }
                }
            }
            // MediaStore may have selected a different name to avoid a collision.
            val column = MediaStore.MediaColumns.DISPLAY_NAME
            val actual = resolver.query(uri, arrayOf(column), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            } ?: name
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            check(resolver.update(uri, values, null, null) == 1)
            return actual
        } catch (error: Exception) {
            resolver.delete(uri, null, null)
            throw error
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        permission?.error("cancelled", "Activity closed", null)
        permission = null
        transfers.shutdownNow()
    }
}
