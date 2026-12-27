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

    private var videoDestination: MethodChannel.Result? = null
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
                "createVideoDocument" -> {
                    if (videoDestination != null) {
                        result.error("BUSY", "请先完成上一次导出", null)
                        return@setMethodCallHandler
                    }
                    videoDestination = result
                    try {
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "video/mp4"
                            putExtra(Intent.EXTRA_TITLE, call.argument<String>("filename") ?: "video.mp4")
                        }
                        startActivityForResult(intent, 0x5076)
                    } catch (e: Exception) {
                        videoDestination = null
                        result.error("PICKER", e.message, null)
                    }
                }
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
                                val args = call.arguments as? Map<*, *>
                                var width = ((args?.get("width") as? Number)?.toInt() ?: 16).coerceAtLeast(1)
                                var height = ((args?.get("height") as? Number)?.toInt() ?: 9).coerceAtLeast(1)
                                val ratio = width.toDouble() / height.toDouble()
                                if (!ratio.isFinite() || ratio < 0.41841 || ratio > 2.39) {
                                    if (height > width) { width = 9; height = 16 }
                                    else { width = 16; height = 9 }
                                }
                                val params = PictureInPictureParams.Builder()
                                    .setAspectRatio(Rational(width, height))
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

    private fun downloadShareCoverUri(rawUrl: String): Uri? {
        val cleanUrl = rawUrl.trim().let {
            when {
                it.startsWith("//") -> "https:$it"
                it.startsWith("http://") -> it.replaceFirst("http://", "https://")
                else -> it
            }
        }
        if (!cleanUrl.startsWith("https://")) return null
        return try {
            val dir = File(cacheDir, "share_cards")
            if (!dir.exists()) dir.mkdirs()
            // Clean stale cached images older than 1 hour
            val cutoff = System.currentTimeMillis() - 3600_000L
            dir.listFiles()?.forEach { old ->
                if (old.lastModified() < cutoff) old.delete()
            }
            val conn = (java.net.URL(cleanUrl).openConnection() as java.net.HttpURLConnection).apply {
                connectTimeout = 2200
                readTimeout = 2600
                instanceFollowRedirects = true
                setRequestProperty("User-Agent", "Mozilla/5.0 BiliDroid/8.43.0")
            }
            conn.connect()
            if (conn.responseCode !in 200..299) {
                conn.disconnect()
                return null
            }
            val cType = conn.contentType?.lowercase() ?: ""
            val ext = when {
                cType.contains("png") -> "png"
                cType.contains("webp") -> "webp"
                else -> "jpg"
            }
            val outFile = File(dir, "share_${System.currentTimeMillis()}.$ext")
            conn.inputStream.use { input ->
                outFile.outputStream().use { out ->
                    val buf = ByteArray(16384)
                    var total = 0
                    var read: Int
                    while (input.read(buf).also { read = it } != -1) {
                        total += read
                        if (total > 4 * 1024 * 1024) {
                            outFile.delete()
                            conn.disconnect()
                            return null
                        }
                        out.write(buf, 0, read)
                    }
                }
            }
            conn.disconnect()
            if (!outFile.exists() || outFile.length() == 0L) return null
            FileProvider.getUriForFile(this, "$packageName.fileprovider", outFile)
        } catch (_: Exception) {
            null
        }
    }

    private fun buildRichSendIntent(
        text: String,
        title: String,
        imageUri: Uri?,
        targetPkg: String?,
        targetClass: String? = null,
        extraMomentsDesc: Boolean = false
    ): Intent {
        val intent = Intent(Intent.ACTION_SEND).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra(Intent.EXTRA_SUBJECT, title)
            putExtra(Intent.EXTRA_TEXT, text)
            if (extraMomentsDesc) {
                putExtra("Kdescription", text)
            }
            if (imageUri != null) {
                type = "image/*"
                putExtra(Intent.EXTRA_STREAM, imageUri)
                clipData = ClipData.newUri(contentResolver, title, imageUri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } else {
                type = "text/plain"
            }
            if (!targetPkg.isNullOrEmpty() && !targetClass.isNullOrEmpty()) {
                component = android.content.ComponentName(targetPkg, targetClass)
            } else if (!targetPkg.isNullOrEmpty()) {
                setPackage(targetPkg)
            }
        }
        if (imageUri != null && !targetPkg.isNullOrEmpty()) {
            try {
                grantUriPermission(targetPkg, imageUri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (_: Exception) {}
        }
        return intent
    }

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
        val formatted = "【$appName】$title\n$summary\n$targetUrl"

        val cb = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        cb?.setPrimaryClip(ClipData.newPlainText("bili_card", formatted))

        ioExecutor.execute {
            val coverUri = if (imageUrl.isNotEmpty()) downloadShareCoverUri(imageUrl) else null
            runOnUiThread {
                dispatchOfficialShareCardOnUi(
                    channel = channel,
                    title = title,
                    summary = summary,
                    targetUrl = targetUrl,
                    imageUrl = imageUrl,
                    coverUri = coverUri,
                    miniAppId = miniAppId,
                    miniAppPath = miniAppPath,
                    preferWebCard = preferWebCard,
                    appName = appName,
                    qqAppId = qqAppId,
                    formatted = formatted,
                    result = result
                )
            }
        }
    }

    private fun dispatchOfficialShareCardOnUi(
        channel: String,
        title: String,
        summary: String,
        targetUrl: String,
        imageUrl: String,
        coverUri: Uri?,
        miniAppId: String,
        miniAppPath: String,
        preferWebCard: Boolean,
        appName: String,
        qqAppId: String,
        formatted: String,
        result: MethodChannel.Result
    ) {
        if (channel == "WEIXIN" || channel == "WEIXIN_MONMENT") {
            val wechatInstalled = isPackageInstalled("com.tencent.mm")
            val isMoment = channel == "WEIXIN_MONMENT"
            if (wechatInstalled) {
                if (isMoment) {
                    if (coverUri != null) {
                        val momentTargets = listOf(
                            buildRichSendIntent(
                                text = formatted,
                                title = title,
                                imageUri = coverUri,
                                targetPkg = "com.tencent.mm",
                                targetClass = "com.tencent.mm.ui.tools.ShareToTimeLineUI",
                                extraMomentsDesc = true
                            ),
                            buildRichSendIntent(
                                text = formatted,
                                title = title,
                                imageUri = coverUri,
                                targetPkg = "com.tencent.mm",
                                extraMomentsDesc = true
                            )
                        )
                        for (candidate in momentTargets) {
                            try {
                                startActivity(candidate)
                                result.success(mapOf(
                                    "launched" to true,
                                    "mode" to "wechat_moments_media",
                                    "detail" to "已携带封面图与复制卡片文案拉起微信朋友圈"
                                ))
                                return
                            } catch (_: Exception) {}
                        }
                    }
                    // 微信朋友圈不支持纯文本直发，改走带提示的系统分享面板而非空开微信首页
                    val chooser = Intent.createChooser(
                        buildRichSendIntent(
                            text = formatted,
                            title = title,
                            imageUri = coverUri,
                            targetPkg = null,
                            extraMomentsDesc = true
                        ),
                        "分享至朋友圈（卡片文案已复制）"
                    ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
                    startActivity(chooser)
                    result.success(mapOf(
                        "launched" to false,
                        "mode" to if (coverUri == null) "wechat_moments_no_image" else "system_chooser",
                        "detail" to if (coverUri == null) "当前内容无封面图，微信朋友圈无法直接纯文本发布，已复制卡片文案并打开系统分享" else "当前微信版本限制直接拉起朋友圈入口，已复制文案并打开系统分享"
                    ))
                    return
                }

                // 微信好友会话：优先尝试图文直达（绕开第三方未签名 AppID 限制），失败回退微信包文本发送，再回退系统分享
                val wechatCandidates = listOfNotNull(
                    if (coverUri != null) {
                        buildRichSendIntent(
                            text = formatted,
                            title = title,
                            imageUri = coverUri,
                            targetPkg = "com.tencent.mm",
                            targetClass = "com.tencent.mm.ui.tools.ShareImgUI"
                        )
                    } else null,
                    buildRichSendIntent(
                        text = formatted,
                        title = title,
                        imageUri = coverUri,
                        targetPkg = "com.tencent.mm"
                    ),
                    buildRichSendIntent(
                        text = formatted,
                        title = title,
                        imageUri = null,
                        targetPkg = "com.tencent.mm"
                    )
                )
                for (candidate in wechatCandidates) {
                    try {
                        startActivity(candidate)
                        result.success(mapOf(
                            "launched" to true,
                            "mode" to if (candidate.type == "image/*") "wechat_media" else "wechat_text",
                            "detail" to if (candidate.type == "image/*") "已携带封面与官方短链拉起微信好友选择（文案已同步复制）" else "已携带官方短链拉起微信发送（第三方客户端无官方微信 App 签名无法直接生成小程序卡片）"
                        ))
                        return
                    } catch (_: Exception) {}
                }
            }

            val chooser = Intent.createChooser(
                buildRichSendIntent(
                    text = formatted,
                    title = title,
                    imageUri = coverUri,
                    targetPkg = null
                ),
                "分享卡片至微信（文案已复制）"
            ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
            startActivity(chooser)
            result.success(mapOf(
                "launched" to false,
                "mode" to if (wechatInstalled) "system_fallback" else "not_installed",
                "detail" to if (wechatInstalled) "微信拒绝了直达意图，已复制卡片文案并打开系统分享" else "未检测到微信客户端，已复制卡片并打开系统分享"
            ))
            return
        }

        val qqPkg = when {
            isPackageInstalled("com.tencent.mobileqq") -> "com.tencent.mobileqq"
            isPackageInstalled("com.tencent.tim") -> "com.tencent.tim"
            isPackageInstalled("com.tencent.qqlite") -> "com.tencent.qqlite"
            else -> null
        }
        val qzonePkg = if (isPackageInstalled("com.qzone")) "com.qzone" else null
        val cflag = if (channel == "QZONE") "1" else "0"
        // QQ accepts the official share id independently from the caller's
        // package. Do not disable the protocol just because PiliPlus is a
        // third-party client; if QQ rejects the card we still fall back to a
        // normal rich-link share below.
        if (qqPkg != null) {
            if (!preferWebCard &&
                channel != "QZONE" &&
                miniAppPath.isNotEmpty() &&
                miniAppId.isNotEmpty()
            ) {
                val miniUri = buildString {
                    append("mqqapi://share/to_fri?file_type=news&src_type=app&version=1")
                    append("&share_id=").append(qqAppId)
                    append("&pkg_name=").append(b64(packageName))
                    // QQ's mini-program extension uses cflag=64 (friend share).
                    // Keep the SDK's Base64 encoding for the legacy cflag field.
                    append("&cflag=").append(b64("64"))
                    append("&title=").append(b64(title))
                    append("&description=").append(b64(summary))
                    append("&url=").append(b64(targetUrl))
                    if (imageUrl.isNotEmpty()) append("&image_url=").append(b64(imageUrl))
                    append("&app_name=").append(b64(appName))
                    // QQ's mqqapi parser expects these exact mini-program keys.
                    append("&mini_appid=").append(Uri.encode(miniAppId))
                    append("&mini_path=").append(b64(miniAppPath))
                    append("&mini_type=3")
                    append("&mini_code64=1")
                    append("&mini_weburl=").append(b64(targetUrl))
                    append("&objectlocation=url")
                    append("&thirdAppDisplayName=").append(b64(appName))
                }
                try {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(miniUri)).apply {
                        setPackage(qqPkg)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    })
                    result.success(mapOf(
                        "launched" to true,
                        "mode" to "miniapp",
                        "detail" to "已尝试 QQ 小程序卡片拉起 ($qqPkg)"
                    ))
                    return
                } catch (_: Exception) {}
            }

            val newsUri = buildString {
                append("mqqapi://share/to_fri?file_type=news&src_type=app&version=1")
                append("&share_id=").append(qqAppId)
                append("&pkg_name=").append(b64(packageName))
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
            try {
                startActivity(
                    buildRichSendIntent(
                        text = formatted,
                        title = title,
                        imageUri = coverUri,
                        targetPkg = qzonePkg
                    )
                )
                result.success(mapOf(
                    "launched" to true,
                    "mode" to "qzone_app",
                    "detail" to "已拉起 QQ 空间客户端分享（卡片文案已同步复制）"
                ))
                return
            } catch (_: Exception) {}
        }

        // 第三方编译签名包走无阻塞 QQ 原生图文直发（避免 mqqapi 校验 official share_id 卡死），可在预览弹窗选「QQ 网页卡片」
        if (qqPkg != null) {
            val qqCandidates = listOfNotNull(
                if (coverUri != null) {
                    buildRichSendIntent(
                        text = formatted,
                        title = title,
                        imageUri = coverUri,
                        targetPkg = qqPkg
                    )
                } else null,
                buildRichSendIntent(
                    text = formatted,
                    title = title,
                    imageUri = null,
                    targetPkg = qqPkg
                )
            )
            for (candidate in qqCandidates) {
                try {
                    startActivity(candidate)
                    result.success(mapOf(
                        "launched" to true,
                        "mode" to if (candidate.type == "image/*") "qq_direct_media" else "qq_direct_text",
                        "detail" to if (candidate.type == "image/*") "已携带封面与短链直达 QQ 选择联系人（完整卡片文案已复制，避免签名校验卡死）" else "已直达 QQ 发送面板并复制卡片链接"
                    ))
                    return
                } catch (_: Exception) {}
            }
        }

        val chooser = Intent.createChooser(
            buildRichSendIntent(
                text = formatted,
                title = title,
                imageUri = coverUri,
                targetPkg = null
            ),
            "分享至 QQ（卡片文案已复制）"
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

            if (!audioPath.isNullOrEmpty() && muxerAudioTrack < 0) return false
            if (videoExtractor.sampleTime < 0 || (audioExtractor?.sampleTime ?: 0L) < 0L) return false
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
        if (requestCode == 0x5076) {
            val pending = videoDestination
            videoDestination = null
            pending?.success(if (resultCode == android.app.Activity.RESULT_OK) data?.data?.toString() else null)
            return
        }
        if (agentRuntimeBridge?.onActivityResult(requestCode, resultCode) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        videoDestination?.success(null)
        videoDestination = null
        agentRuntimeBridge?.dispose()
        agentRuntimeBridge = null
        multitaskChannel = null
        ioExecutor.shutdown()
        super.onDestroy()
    }
}
