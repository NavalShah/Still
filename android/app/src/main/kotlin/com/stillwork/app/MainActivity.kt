package com.stillwork.app

import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.os.Environment
import android.provider.MediaStore
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private var originalBrightness: Float? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "stillwork/media")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "prepareStorage", "normalize", "export", "save" -> worker.execute {
                        try {
                            when (call.method) {
                                "prepareStorage" -> cacheDir.listFiles { file ->
                                    file.isFile && file.name.startsWith("CAP") && file.extension == "jpg"
                                }?.forEach { it.delete() }
                                "normalize" -> TimelapseEncoder.normalize(
                                    File(requireNotNull(call.argument<String>("input"))),
                                    File(requireNotNull(call.argument<String>("output"))),
                                    call.argument<Boolean>("front") == true
                                )
                                "export" -> TimelapseEncoder.encode(
                                    requireNotNull(call.argument<List<String>>("frames")),
                                    File(requireNotNull(call.argument<String>("output")))
                                )
                                "save" -> saveVideo(File(requireNotNull(call.argument<String>("path"))))
                            }
                            runOnUiThread { result.success(null) }
                        } catch (error: Exception) {
                            runOnUiThread { result.error("media", error.localizedMessage, null) }
                        }
                    }
                    "share" -> {
                        try {
                            shareVideo(File(requireNotNull(call.argument<String>("path"))))
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("share", error.localizedMessage, null)
                        }
                    }
                    "awake" -> {
                        if (call.argument<Boolean>("value") == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    "dim" -> {
                        setDim(call.argument<Boolean>("value") == true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onPause() {
        setDim(false)
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        super.onPause()
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }

    private fun setDim(dim: Boolean) {
        val attributes = window.attributes
        if (dim) {
            if (originalBrightness == null) originalBrightness = attributes.screenBrightness
            attributes.screenBrightness = 0.04f
        } else {
            attributes.screenBrightness = originalBrightness ?: return
            originalBrightness = null
        }
        window.attributes = attributes
    }

    private fun saveVideo(file: File) {
        val values = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, "Stillwork-${file.parentFile?.name}.mp4")
            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
            put(MediaStore.Video.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MOVIES}/Stillwork")
            put(MediaStore.Video.Media.IS_PENDING, 1)
        }
        val uri = checkNotNull(contentResolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values))
        try {
            checkNotNull(contentResolver.openOutputStream(uri)).use { output ->
                file.inputStream().use { it.copyTo(output) }
            }
            values.clear()
            values.put(MediaStore.Video.Media.IS_PENDING, 0)
            check(contentResolver.update(uri, values, null, null) == 1)
        } catch (error: Exception) {
            contentResolver.delete(uri, null, null)
            throw error
        }
    }

    private fun shareVideo(file: File) {
        val uri = FileProvider.getUriForFile(this, "$packageName.share", file)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "video/mp4"
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newUri(contentResolver, "Stillwork timelapse", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(send, "Share timelapse"))
    }
}
