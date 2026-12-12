package com.example.piliplus

import android.app.ActivityOptions
import android.app.PictureInPictureParams
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Rect
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaMuxer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Base64
import android.util.Rational
import android.view.WindowManager.LayoutParams
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    companion object {
        private const val MEDIA_EXPORT_CHANNEL = "com.example.piliplus/media_export"
        private const val SHARE_CARD_CHANNEL = "com.example.piliplus/share_card"
        private const val FILE_EXTERNAL_CHANNEL = "com.example.piliplus/file_external"
        private const val MULTITASK_WINDOW_CHANNEL = "com.example.piliplus/multitask_window"
    }

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var agentRuntimeBridge: AgentRuntimeBridge? = null
    private var multitaskChannel: MethodChannel? = null
    private var pendingMultitaskRoute: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        agentRuntimeBridge = AgentRuntimeBridge(this).also {
            it.register(flutterEngine)
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MEDIA_EXPORT_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "copyFileToContentUri" -> {
                    val sourcePath = call.argument<String>("sourcePath")
                    val contentUri = call.argument<String>("contentUri")
                    if (sourcePath.isNullOrEmpty() || contentUri.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "sourcePath or contentUri is empty", null)
                        return@setMethodCallHandler
                    }
                    ioExecutor.execute {
                        try {
                            val srcFile = File(sourcePath)
                            if (!srcFile.exists()) {
                                runOnUiThread { result.success(false) }
                                return@execute
                            }
                            val uri = Uri.parse(contentUri)
                            contentResolver.openOutputStream(uri, "wt")?.use { outStream ->
                                FileInputStream(srcFile).use { inStream ->
                                    val buffer = ByteArray(1024 * 1024)
                                    var bytesRead: Int
                                    while (inStream.read(buffer).also { bytesRead = it } != -1) {
                                        outStream.write(buffer, 0, bytesRead)
                                    }
                                    outStream.flush()
                                }
                            } ?: throw IllegalStateException("Unable to open output stream for $contentUri")
                            runOnUiThread { result.success(true) }
                        } catch (e: Exception) {
                            runOnUiThread { result.success(false) }
                        }
                    }
                }
                "muxDashToMp4" -> {
                    val videoPath = call.argument<String>("videoPath")
                    val audioPath = call.argument<String>("audioPath")
                    val outputPath = call.argument<String>("outputPath")
                    if (videoPath.isNullOrEmpty() || outputPath.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "videoPath or outputPath is empty", null)
                        return@setMethodCallHandler
                    }
                    ioExecutor.execute {
                        val ok = muxStreamsNative(videoPath, audioPath, outputPath)
                        runOnUiThread { result.success(ok) }
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SHARE_CARD_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "shareOfficialCard" -> handleShareOfficialCard(call.arguments, result)
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            FILE_EXTERNAL_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openFileExternal" -> handleExternalFileIntent(call.arguments, shareOnly = false, result = result)
                "shareFileExternal" -> handleExternalFileIntent(call.arguments, shareOnly = true, result = result)
                else -> result.notImplemented()
            }
        }

        multitaskChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MULTITASK_WINDOW_CHANNEL
        ).also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumePendingMultitaskRoute" -> {
                        val pending = pendingMultitaskRoute
                        pendingMultitaskRoute = null
                        result.success(pending)
                    }
                    "enterSystemPip" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            try {
                                val params = PictureInPictureParams.Builder()
                                    .setAspectRatio(Rational(16, 9))
                                    .build()
                                result.success(enterPictureInPictureMode(params))
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    }
                    "launchSystemFreeform" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                            try {
                                val map = call.arguments as? Map<*, *>
                                val w = ((map?.get("width") as? Number)?.toInt() ?: 400).coerceIn(260, 1200)
                                val h = ((map?.get("height") as? Number)?.toInt() ?: 620).coerceIn(280, 1400)
                                val dm = resources.displayMetrics
                                val wPx = (w * dm.density).toInt()
                                val hPx = (h * dm.density).toInt()
                                val left = (dm.widthPixels - wPx - (24 * dm.density).toInt()).coerceAtLeast(16)
                                val top = (64 * dm.density).toInt()
                                val opts = ActivityOptions.makeBasic()
                                opts.launchBounds = Rect(left, top, left + wPx, top + hPx)
                                val launchIntent = Intent(this, MainActivity::class.java).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_LAUNCH_ADJACENT or Intent.FLAG_ACTIVITY_MULTIPLE_TASK)
                                    putExtra("multitask_route", map?.get("route")?.toString() ?: "/")
                                }
                                startActivity(launchIntent, opts.toBundle())
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    }
                    "isInMultiWindowMode" -> {
                        result.success(
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && isInMultiWindowMode
                        )
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun isPackageInstalled(pkg: String): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(pkg, 0)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun b64(value: String): String =
        Uri.encode(Base64.encodeToString(value.toByteArray(Charsets.UTF_8), Base64.NO_WRAP))

    private fun handleShareOfficialCard(args: Any?, result: MethodChannel.Result) {
        val map = (args as? Map<*, *>) ?: emptyMap<String, Any?>()
        val channel = map["channel"]?.toString() ?: "QQ"
        val title = (map["title"]?.toString() ?: "哔哩哔哩").take(100)
        val summary = (map["summary"]?.toString() ?: "来自哔哩哔哩").take(140)
        val targetUrl = map["targetUrl"]?.toString() ?: "https://www.bilibili.com"
        val imageUrl = map["imageUrl"]?.toString() ?: ""
        val miniAppId = map["miniProgramAppId"]?.toString() ?: "1109937557"
        val miniAppPath = map["miniProgramPath"]?.toString() ?: ""
        val preferWebCard = (map["preferWebCard"] as? Boolean) ?: false
        val appName = map["appName"]?.toString() ?: "哔哩哔哩"
        val qqAppId = map["qqAppId"]?.toString() ?: "100951776"

        if (channel == "WEIXIN" || channel == "WEIXIN_MONMENT") {
            val formatted = "【$appName】$title\n$summary\n$targetUrl"
            val cb = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
            cb?.setPrimaryClip(ClipData.newPlainText("bili_card", formatted))

            if (isPackageInstalled("com.tencent.mm")) {
                try {
                    val sendIntent = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, formatted)
                        putExtra(Intent.EXTRA_SUBJECT, title)
                        setPackage("com.tencent.mm")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(sendIntent)
                    result.success(mapOf(
                        "launched" to true,
                        "mode" to "wechat_targeted",
                        "detail" to "已携带官方短链文案拉起微信发送卡片"
                    ))
                    return
                } catch (_: Exception) {
                    val launch = packageManager.getLaunchIntentForPackage("com.tencent.mm")
                    if (launch != null) {
                        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(launch)
                        result.success(mapOf(
                            "launched" to true,
                            "mode" to "wechat_clipboard",
                            "detail" to "已复制官方卡片内容并打开微信"
                        ))
                        return
                    }
                }
            }
            val chooser = Intent.createChooser(
                Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, formatted)
                },
                "分享卡片至微信"
            ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
            startActivity(chooser)
            result.success(mapOf(
                "launched" to false,
                "mode" to "system",
                "detail" to "未检测到微信客户端，已复制卡片并打开系统分享"
            ))
            return
        }

        // QQ / QZONE 官方 mqqapi://share/to_fri 构造（对齐 APK Tencent OpenSDK）
        val qqPkg = when {
            isPackageInstalled("com.tencent.mobileqq") -> "com.tencent.mobileqq"
            isPackageInstalled("com.tencent.tim") -> "com.tencent.tim"
            isPackageInstalled("com.tencent.qqlite") -> "com.tencent.qqlite"
            else -> null
        }
        val qzonePkg = if (isPackageInstalled("com.qzone")) "com.qzone" else null
        val cflag = if (channel == "QZONE") "1" else "0"
        if (qqPkg != null) {
            if (!preferWebCard &&
                channel != "QZONE" &&
                miniAppPath.isNotEmpty() &&
                miniAppId.isNotEmpty()
            ) {
                val miniUri = buildString {
                    append("mqqapi://share/to_fri?file_type=miniapp&src_type=app&version=1")
                    append("&share_id=").append(qqAppId)
                    append("&req_type=").append(b64("7"))
                    append("&cflag=").append(b64(cflag))
                    append("&title=").append(b64(title))
                    append("&description=").append(b64(summary))
                    append("&url=").append(b64(targetUrl))
                    if (imageUrl.isNotEmpty()) append("&image_url=").append(b64(imageUrl))
                    append("&app_name=").append(b64(appName))
                    append("&mini_program_appid=").append(b64(miniAppId))
                    append("&mini_program_path=").append(b64(miniAppPath))
                    append("&mini_program_type=").append(b64("3"))
                }
                try {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(miniUri)).apply {
                        setPackage(qqPkg)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    })
                    result.success(mapOf(
                        "launched" to true,
                        "mode" to "miniapp",
                        "detail" to "已使用官方小程序卡片拉起 QQ ($qqPkg)"
                    ))
                    return
                } catch (_: Exception) {}
            }

            // Rich news/link card fallback (`req_type=1`)
            val newsUri = buildString {
                append("mqqapi://share/to_fri?file_type=news&src_type=app&version=1")
                append("&share_id=").append(qqAppId)
                append("&req_type=").append(b64("1"))
                append("&cflag=").append(b64(cflag))
                append("&title=").append(b64(title))
                append("&description=").append(b64(summary))
                append("&url=").append(b64(targetUrl))
                if (imageUrl.isNotEmpty()) append("&image_url=").append(b64(imageUrl))
                append("&app_name=").append(b64(appName))
            }
            try {
                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(newsUri)).apply {
                    setPackage(qqPkg)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                })
                result.success(mapOf(
                    "launched" to true,
                    "mode" to "rich_link",
                    "detail" to if (channel == "QZONE") "已拉起 QQ 空间图文分享" else "已拉起 QQ 富媒体图文卡片"
                ))
                return
            } catch (_: Exception) {}
        }

        if (channel == "QZONE" && qzonePkg != null) {
            val formattedQzone = "【$appName】$title\n$summary\n$targetUrl"
            try {
                val qzoneIntent = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, formattedQzone)
                    putExtra(Intent.EXTRA_SUBJECT, title)
                    setPackage(qzonePkg)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(qzoneIntent)
                result.success(mapOf(
                    "launched" to true,
                    "mode" to "qzone_app",
                    "detail" to "已拉起 QQ 空间客户端分享"
                ))
                return
            } catch (_: Exception) {}
        }

        val shareText = "【$appName】$title\n$targetUrl"
        val cb = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        cb?.setPrimaryClip(ClipData.newPlainText("bili_card", shareText))
        val chooser = Intent.createChooser(
            Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, shareText)
            },
            "分享至 QQ"
        ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
        startActivity(chooser)
        result.success(mapOf(
            "launched" to (qqPkg != null),
            "mode" to if (qqPkg == null) "not_installed" else "system",
            "detail" to if (qqPkg == null) "未安装 QQ/TIM，已复制卡片链接并拉起系统分享" else "已拉起系统分享面板"
        ))
    }

    private fun handleExternalFileIntent(
        args: Any?,
        shareOnly: Boolean,
        result: MethodChannel.Result
    ) {
        val map = (args as? Map<*, *>) ?: emptyMap<String, Any?>()
        val filePath = map["path"]?.toString() ?: ""
        val mimeHint = map["mimeType"]?.toString()
        if (filePath.isEmpty()) {
            result.error("INVALID_ARGS", "Missing path", null)
            return
        }
        val file = File(filePath)
        if (!file.exists()) {
            result.error("NOT_FOUND", "File does not exist", null)
            return
        }
        try {
            val authority = "$packageName.fileprovider"
            val contentUri = FileProvider.getUriForFile(this, authority, file)
            val ext = file.extension.lowercase()
            val detectedMime = mimeHint?.takeIf { it.isNotEmpty() }
                ?: MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                ?: "*/*"
            val intent = if (shareOnly) {
                Intent(Intent.ACTION_SEND).apply {
                    type = detectedMime
                    putExtra(Intent.EXTRA_STREAM, contentUri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            } else {
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(contentUri, detectedMime)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            }
            val chooser = Intent.createChooser(
                intent,
                if (shareOnly) "发送文件到外部应用" else "使用外部应用打开"
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(chooser)
            result.success(contentUri.toString())
        } catch (e: Exception) {
            result.error("FILE_INTENT_ERROR", e.message, null)
        }
    }

    private fun muxStreamsNative(videoPath: String, audioPath: String?, outputPath: String): Boolean {
        val tempFile = File("$outputPath.tmp")
        var muxer: MediaMuxer? = null
        var videoExtractor: MediaExtractor? = null
        var audioExtractor: MediaExtractor? = null
        var muxerStarted = false
        try {
            if (tempFile.exists()) {
                tempFile.delete()
            }
            muxer = MediaMuxer(tempFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)

            videoExtractor = MediaExtractor()
            videoExtractor.setDataSource(videoPath)
            var videoTrackIndex = -1
            var muxerVideoTrack = -1
            for (i in 0 until videoExtractor.trackCount) {
                val format = videoExtractor.getTrackFormat(i)
                val mime = format.getString(android.media.MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("video/")) {
                    videoExtractor.selectTrack(i)
                    videoTrackIndex = i
                    muxerVideoTrack = muxer.addTrack(format)
                    break
                }
            }
            if (videoTrackIndex == -1 || muxerVideoTrack == -1) {
                return false
            }

            var muxerAudioTrack = -1
            if (!audioPath.isNullOrEmpty() && File(audioPath).exists()) {
                audioExtractor = MediaExtractor()
                audioExtractor.setDataSource(audioPath)
                for (i in 0 until audioExtractor.trackCount) {
                    val format = audioExtractor.getTrackFormat(i)
                    val mime = format.getString(android.media.MediaFormat.KEY_MIME) ?: ""
                    if (mime.startsWith("audio/")) {
                        audioExtractor.selectTrack(i)
                        muxerAudioTrack = muxer.addTrack(format)
                        break
                    }
                }
            }

            muxer.start()
            muxerStarted = true

            val bufferSize = 2 * 1024 * 1024
            val buffer = ByteBuffer.allocateDirect(bufferSize)
            val bufferInfo = MediaCodec.BufferInfo()

            while (true) {
                val sampleSize = videoExtractor.readSampleData(buffer, 0)
                if (sampleSize < 0) break
                bufferInfo.offset = 0
                bufferInfo.size = sampleSize
                bufferInfo.presentationTimeUs = videoExtractor.sampleTime
                var codecFlags = 0
                val sampleFlags = videoExtractor.sampleFlags
                if ((sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                    codecFlags = codecFlags or MediaCodec.BUFFER_FLAG_KEY_FRAME
                }
                if ((sampleFlags and MediaExtractor.SAMPLE_FLAG_PARTIAL_FRAME) != 0) {
                    codecFlags = codecFlags or MediaCodec.BUFFER_FLAG_PARTIAL_FRAME
                }
                bufferInfo.flags = codecFlags
                muxer.writeSampleData(muxerVideoTrack, buffer, bufferInfo)
                videoExtractor.advance()
            }

            if (audioExtractor != null && muxerAudioTrack != -1) {
                while (true) {
                    val sampleSize = audioExtractor.readSampleData(buffer, 0)
                    if (sampleSize < 0) break
                    bufferInfo.offset = 0
                    bufferInfo.size = sampleSize
                    bufferInfo.presentationTimeUs = audioExtractor.sampleTime
                    var codecFlags = 0
                    val sampleFlags = audioExtractor.sampleFlags
                    if ((sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                        codecFlags = codecFlags or MediaCodec.BUFFER_FLAG_KEY_FRAME
                    }
                    bufferInfo.flags = codecFlags
                    muxer.writeSampleData(muxerAudioTrack, buffer, bufferInfo)
                    audioExtractor.advance()
                }
            }

            muxer.stop()
            muxerStarted = false
            muxer.release()
            muxer = null

            val outFile = File(outputPath)
            if (outFile.exists()) {
                outFile.delete()
            }
            return tempFile.renameTo(outFile)
        } catch (e: Exception) {
            if (tempFile.exists()) {
                try {
                    tempFile.delete()
                } catch (_: Exception) {}
            }
            return false
        } finally {
            try {
                videoExtractor?.release()
            } catch (_: Exception) {}
            try {
                audioExtractor?.release()
            } catch (_: Exception) {}
            try {
                if (muxerStarted) {
                    muxer?.stop()
                }
            } catch (_: Exception) {}
            try {
                muxer?.release()
            } catch (_: Exception) {}
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (AndroidHelper.isFoldable) {
            AndroidHelper.ToDart.onConfigurationChanged?.run()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val initialRoute = intent?.getStringExtra("multitask_route")
        if (!initialRoute.isNullOrBlank() && initialRoute != "/") {
            pendingMultitaskRoute = initialRoute
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val route = intent.getStringExtra("multitask_route")
        if (!route.isNullOrBlank() && route != "/") {
            pendingMultitaskRoute = route
            multitaskChannel?.invokeMethod("onMultitaskRoute", route)
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        AndroidHelper.ToDart.onUserLeaveHint?.run()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration?) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        AndroidHelper.isPipMode = isInPictureInPictureMode
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (agentRuntimeBridge?.onActivityResult(requestCode, resultCode) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        agentRuntimeBridge?.dispose()
        agentRuntimeBridge = null
        multitaskChannel = null
        ioExecutor.shutdown()
        super.onDestroy()
    }
}
