package com.example.piliplus

import android.content.res.Configuration
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaMuxer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager.LayoutParams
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
    }

    private val ioExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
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

    override fun onDestroy() {
        ioExecutor.shutdown()
        super.onDestroy()
    }
}
