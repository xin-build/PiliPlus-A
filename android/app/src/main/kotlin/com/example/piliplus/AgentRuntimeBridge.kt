package com.example.piliplus

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.system.Os
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class AgentRuntimeBridge(private val activity: Activity) {

    companion object {
        const val LINUX_CONTAINER_CHANNEL = "com.example.piliplus/linux_container"
        const val AGENT_PROXY_CHANNEL = "com.example.piliplus/agent_proxy"
        const val REQUEST_VPN_PERMISSION = 40921
    }

    private val workerExecutor = Executors.newCachedThreadPool()
    private val activeContainerProcesses = CopyOnWriteArrayList<Process>()

    @Volatile
    private var proxyCoreProcess: Process? = null

    @Volatile
    private var pendingVpnResult: MethodChannel.Result? = null

    fun register(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, LINUX_CONTAINER_CHANNEL).setMethodCallHandler { call, result ->
            handleLinuxContainerCall(call, result)
        }

        MethodChannel(messenger, AGENT_PROXY_CHANNEL).setMethodCallHandler { call, result ->
            handleAgentProxyCall(call, result)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQUEST_VPN_PERMISSION) return false
        val pending = pendingVpnResult
        pendingVpnResult = null
        pending?.success(resultCode == Activity.RESULT_OK)
        return true
    }

    fun dispose() {
        stopAllContainerProcesses()
        stopProxyCore()
        workerExecutor.shutdownNow()
    }

    private fun handleLinuxContainerCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getCapabilities" -> {
                val rootfsDir = call.argument<String>("rootfsDir") ?: ""
                val binDir = call.argument<String>("binDir") ?: ""
                workerExecutor.execute {
                    val cap = probeContainerCapabilities(rootfsDir, binDir)
                    activity.runOnUiThread { result.success(cap) }
                }
            }
            "prepareProot" -> {
                val prootPath = call.argument<String>("prootPath") ?: ""
                workerExecutor.execute {
                    val ok = ensureExecutable(prootPath)
                    activity.runOnUiThread { result.success(ok) }
                }
            }
            "execInContainer" -> {
                val command = call.argument<String>("command") ?: ""
                val rootfsDir = call.argument<String>("rootfsDir") ?: ""
                val binDir = call.argument<String>("binDir") ?: ""
                val tmpDir = call.argument<String>("tmpDir") ?: ""
                val workspaceDir = call.argument<String>("workspaceDir") ?: ""
                val workingDir = call.argument<String>("workingDir") ?: "/root/workspace"
                val envArg = call.argument<Map<*, *>>("env")
                val timeoutMs = (call.argument<Number>("timeoutMs")?.toLong() ?: 60_000L)
                    .coerceIn(1_000L, 600_000L)

                workerExecutor.execute {
                    val execResult = runContainerCommand(
                        command = command,
                        rootfsDir = rootfsDir,
                        binDir = binDir,
                        tmpDir = tmpDir,
                        workspaceDir = workspaceDir,
                        workingDir = workingDir,
                        extraEnv = envArg,
                        timeoutMs = timeoutMs,
                    )
                    activity.runOnUiThread { result.success(execResult) }
                }
            }
            "stopAll" -> {
                workerExecutor.execute {
                    stopAllContainerProcesses()
                    activity.runOnUiThread { result.success(true) }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun handleAgentProxyCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "prepareCoreBinary" -> {
                val path = call.argument<String>("path") ?: ""
                workerExecutor.execute {
                    val ok = ensureExecutable(path)
                    activity.runOnUiThread { result.success(ok) }
                }
            }
            "requestVpnPermission" -> {
                try {
                    val prepareIntent = VpnService.prepare(activity)
                    if (prepareIntent == null) {
                        result.success(true)
                    } else {
                        pendingVpnResult?.success(false)
                        pendingVpnResult = result
                        activity.startActivityForResult(prepareIntent, REQUEST_VPN_PERMISSION)
                    }
                } catch (_: Exception) {
                    result.success(false)
                }
            }
            "startCoreProcess" -> {
                val core = call.argument<String>("core") ?: "mihomo"
                val binaryPath = call.argument<String>("binaryPath") ?: ""
                val configPath = call.argument<String>("configPath") ?: ""
                val mixedPort = (call.argument<Number>("mixedPort")?.toInt() ?: 7890)
                val transparentProxy = call.argument<Boolean>("transparentProxy") ?: false
                val bypassDomains = (call.argument<List<*>>("bypassDomains"))
                    ?.mapNotNull { it?.toString() }
                    ?: emptyList()

                workerExecutor.execute {
                    val ok = startProxyCore(
                        core = core,
                        binaryPath = binaryPath,
                        configPath = configPath,
                        mixedPort = mixedPort,
                        transparentProxy = transparentProxy,
                        bypassDomains = bypassDomains,
                    )
                    activity.runOnUiThread { result.success(ok) }
                }
            }
            "stopCoreProcess" -> {
                workerExecutor.execute {
                    stopProxyCore()
                    activity.runOnUiThread { result.success(true) }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun detectDebianArch(): String {
        val abi = Build.SUPPORTED_ABIS.firstOrNull()?.lowercase() ?: "arm64-v8a"
        return when {
            abi.contains("arm64") || abi.contains("aarch64") -> "arm64"
            abi.contains("armeabi") -> "armhf"
            else -> "amd64"
        }
    }

    private fun resolveProotBinary(binDir: String): String {
        val nativeLibDir = activity.applicationInfo.nativeLibraryDir
        val candidates = listOf(
            File(binDir, "proot"),
            File(nativeLibDir, "libproot.so"),
        )
        for (c in candidates) {
            if (c.exists() && c.length() > 10_240L) {
                ensureExecutable(c.absolutePath)
                return c.absolutePath
            }
        }
        return ""
    }

    private fun ensureExecutable(path: String): Boolean {
        if (path.isBlank()) return false
        val file = File(path)
        if (!file.exists()) return false
        file.setExecutable(true, false)
        return try {
            Os.chmod(file.absolutePath, 493) // 0755
            true
        } catch (_: Exception) {
            file.canExecute()
        }
    }

    private fun measureDirBytes(dir: File): Long {
        if (!dir.exists()) return 0L
        var total = 0L
        dir.walkTopDown().maxDepth(16).forEach { f ->
            if (f.isFile) {
                total += f.length()
            }
        }
        return total
    }

    private fun probeContainerCapabilities(rootfsDir: String, binDir: String): Map<String, Any> {
        val rootfs = File(rootfsDir)
        val installed = rootfs.exists() && (
            File(rootfs, "etc/os-release").exists() ||
                File(rootfs, "bin").exists() ||
                File(rootfs, "usr").exists()
        )
        val prootPath = resolveProotBinary(binDir)
        val prootFound = prootPath.isNotEmpty()
        val diskBytes = measureDirBytes(rootfs)
        val arch = detectDebianArch()
        val sdkInt = Build.VERSION.SDK_INT
        val note = when {
            prootFound && installed -> "Android $sdkInt PRoot ($arch) 已就绪 · 支持免 Root 运行 Debian 与 AGY ACP"
            prootFound -> "检测到 PRoot 二进制，下载 Debian RootFS 后即可启动"
            installed -> "已安装 Debian RootFS · 正在使用 PRoot 轻量运行模式"
            else -> "Android 免 Root PRoot 沙盒就绪 ($arch)，按需下载 Debian 后启用"
        }
        return mapOf(
            "arch" to arch,
            "backendKind" to "android_proot",
            "canExecuteShell" to true,
            "prootAvailable" to prootFound,
            "prootPath" to prootPath,
            "rootfsPath" to rootfsDir,
            "rootfsInstalled" to installed,
            "diskUsageBytes" to diskBytes,
            "note" to note,
        )
    }

    private fun runContainerCommand(
        command: String,
        rootfsDir: String,
        binDir: String,
        tmpDir: String,
        workspaceDir: String,
        workingDir: String,
        extraEnv: Map<*, *>?,
        timeoutMs: Long,
    ): Map<String, Any> {
        if (command.isBlank()) {
            return mapOf("exitCode" to 0, "stdout" to "", "stderr" to "", "backendUsed" to "android_proot")
        }

        val rootfs = File(rootfsDir)
        val tmp = File(tmpDir).apply { if (!exists()) mkdirs() }
        val workspace = File(workspaceDir).apply { if (!exists()) mkdirs() }
        val prootPath = resolveProotBinary(binDir)
        val hasShellInRootfs = File(rootfs, "bin/sh").exists() || File(rootfs, "usr/bin/sh").exists()

        val cmdArgs: List<String>
        val backendUsed: String
        if (prootPath.isNotEmpty() && hasShellInRootfs) {
            val guestEnvArgs = mutableListOf(
                "/usr/bin/env", "-i",
                "HOME=/root",
                "TERM=xterm-256color",
                "LANG=C.UTF-8",
                "DEBIAN_FRONTEND=noninteractive",
                "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
            )
            extraEnv?.forEach { (k, v) ->
                val ks = k?.toString()
                val vs = v?.toString()
                if (!ks.isNullOrBlank() && vs != null && ks != "LD_LIBRARY_PATH" && ks != "PROOT_TMP_DIR") {
                    guestEnvArgs.add("$ks=$vs")
                }
            }
            cmdArgs = listOf(
                prootPath,
                "-0",
                "--link2symlink",
                "-r", rootfs.absolutePath,
                "-b", "/dev",
                "-b", "/proc",
                "-b", "/sys",
                "-b", "${tmp.absolutePath}:/tmp",
                "-b", "${workspace.absolutePath}:/root/workspace",
                "-w", workingDir,
            ) + guestEnvArgs + listOf("/bin/sh", "-lc", command)
            backendUsed = "android_proot"
        } else {
            val shPath = if (File(rootfs, "bin/sh").exists()) {
                File(rootfs, "bin/sh").absolutePath
            } else {
                "/system/bin/sh"
            }
            cmdArgs = listOf(shPath, "-c", command)
            backendUsed = "android_shell_fallback"
        }

        return try {
            val pb = ProcessBuilder(cmdArgs)
            val env = pb.environment()
            env["PROOT_TMP_DIR"] = tmp.absolutePath
            env["PROOT_NO_SECCOMP"] = "1"
            if (File(binDir).exists()) {
                val curLd = env["LD_LIBRARY_PATH"]
                env["LD_LIBRARY_PATH"] = if (curLd.isNullOrBlank()) binDir else "$binDir:$curLd"
            }
            extraEnv?.forEach { (k, v) ->
                val ks = k?.toString()
                val vs = v?.toString()
                if (!ks.isNullOrBlank() && vs != null) {
                    env[ks] = vs
                }
            }
            if (workspace.exists()) {
                pb.directory(workspace)
            }

            val proc = pb.start()
            activeContainerProcesses.add(proc)
            val outBuf = ByteArrayOutputStream()
            val errBuf = ByteArrayOutputStream()
            val tOut = Thread { copyStreamBounded(proc.inputStream, outBuf) }.apply { start() }
            val tErr = Thread { copyStreamBounded(proc.errorStream, errBuf) }.apply { start() }

            val finished = proc.waitFor(timeoutMs, TimeUnit.MILLISECONDS)
            if (!finished) {
                proc.destroyForcibly()
                activeContainerProcesses.remove(proc)
                tOut.join(500)
                tErr.join(500)
                return mapOf(
                    "exitCode" to 124,
                    "stdout" to outBuf.toString("UTF-8"),
                    "stderr" to "${errBuf.toString("UTF-8")}\n[Android Container] 命令执行超时 (${timeoutMs}ms)",
                    "backendUsed" to backendUsed,
                )
            }
            tOut.join(500)
            tErr.join(500)
            activeContainerProcesses.remove(proc)
            mapOf(
                "exitCode" to proc.exitValue(),
                "stdout" to outBuf.toString("UTF-8"),
                "stderr" to errBuf.toString("UTF-8"),
                "backendUsed" to backendUsed,
            )
        } catch (e: Exception) {
            val hint = if (e.message?.contains("Permission denied") == true) {
                "\n提示：Android ${Build.VERSION.SDK_INT} 对应用数据目录启用了 W^X 限制，可通过 Termux PRoot 或自带 libproot.so 执行。"
            } else {
                ""
            }
            mapOf(
                "exitCode" to 1,
                "stdout" to "",
                "stderr" to "${e.javaClass.simpleName}: ${e.message}$hint",
                "backendUsed" to backendUsed,
            )
        }
    }

    private fun copyStreamBounded(input: InputStream, output: ByteArrayOutputStream, maxBytes: Int = 512 * 1024) {
        val buf = ByteArray(4096)
        var total = 0
        try {
            while (true) {
                val n = input.read(buf)
                if (n <= 0) break
                val allow = minOf(n, maxBytes - total)
                if (allow > 0) {
                    output.write(buf, 0, allow)
                    total += allow
                }
                if (total >= maxBytes) break
            }
        } catch (_: Exception) {}
    }

    private fun stopAllContainerProcesses() {
        val snapshot = activeContainerProcesses.toList()
        activeContainerProcesses.clear()
        for (proc in snapshot) {
            try {
                proc.destroyForcibly()
            } catch (_: Exception) {}
        }
    }

    private fun startProxyCore(
        core: String,
        binaryPath: String,
        configPath: String,
        mixedPort: Int,
        transparentProxy: Boolean,
        bypassDomains: List<String>,
    ): Boolean {
        stopProxyCore()
        val binFile = File(binaryPath)
        val confFile = File(configPath)
        if (!binFile.exists() || !confFile.exists()) return false
        ensureExecutable(binFile.absolutePath)

        val confDir = confFile.parentFile?.absolutePath ?: activity.filesDir.absolutePath
        val args = when (core) {
            "mihomo", "flclash" -> listOf(binFile.absolutePath, "-d", confDir, "-f", confFile.absolutePath)
            "singBox", "nekobox" -> listOf(binFile.absolutePath, "run", "-c", confFile.absolutePath)
            "xray" -> listOf(binFile.absolutePath, "run", "-config", confFile.absolutePath)
            else -> listOf(binFile.absolutePath, "-c", confFile.absolutePath)
        }

        return try {
            val pb = ProcessBuilder(args)
            pb.directory(File(confDir))
            pb.redirectErrorStream(true)
            val proc = pb.start()
            proxyCoreProcess = proc

            // Drain process stdout in background so pipe never blocks
            workerExecutor.execute {
                val buf = ByteArray(2048)
                try {
                    val ins = proc.inputStream
                    while (ins.read(buf) != -1) {
                        // Discard or drain continuously
                    }
                } catch (_: Exception) {}
            }

            if (transparentProxy) {
                val vpnIntent = Intent(activity, PiliProxyVpnService::class.java).apply {
                    action = PiliProxyVpnService.ACTION_START_VPN
                    putExtra(PiliProxyVpnService.EXTRA_MIXED_PORT, mixedPort)
                    putStringArrayListExtra(
                        PiliProxyVpnService.EXTRA_BYPASS_DOMAINS,
                        ArrayList(bypassDomains),
                    )
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    activity.startForegroundService(vpnIntent)
                } else {
                    activity.startService(vpnIntent)
                }
            }
            true
        } catch (_: Exception) {
            proxyCoreProcess = null
            false
        }
    }

    private fun stopProxyCore() {
        val proc = proxyCoreProcess
        proxyCoreProcess = null
        if (proc != null) {
            try {
                proc.destroyForcibly()
            } catch (_: Exception) {}
        }
        try {
            val stopIntent = Intent(activity, PiliProxyVpnService::class.java).apply {
                action = PiliProxyVpnService.ACTION_STOP_VPN
            }
            activity.startService(stopIntent)
        } catch (_: Exception) {}
    }
}
