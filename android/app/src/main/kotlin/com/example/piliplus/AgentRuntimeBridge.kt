package com.example.piliplus

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.system.Os
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class AgentRuntimeBridge(private val activity: Activity) {

    companion object {
        const val LINUX_CONTAINER_CHANNEL = "com.example.piliplus/linux_container"
        const val LINUX_CONTAINER_STREAM_CHANNEL = "com.example.piliplus/linux_container_stream"
        const val AGENT_PROXY_CHANNEL = "com.example.piliplus/agent_proxy"
        const val REQUEST_VPN_PERMISSION = 40921
    }

    private val workerExecutor = Executors.newCachedThreadPool()
    private val activeContainerProcesses = CopyOnWriteArrayList<Process>()
    private val sessionProcesses = ConcurrentHashMap<String, Process>()
    private val proxyLogLines = CopyOnWriteArrayList<String>()

    @Volatile
    private var containerStreamSink: EventChannel.EventSink? = null

    @Volatile
    private var proxyCoreProcess: Process? = null

    @Volatile
    private var lastRootfsDir: String = ""

    @Volatile
    private var lastBinDir: String = ""

    @Volatile
    private var lastContainerBackend: String = "proot"

    @Volatile
    private var pendingVpnResult: MethodChannel.Result? = null

    private fun appendProxyLog(line: String) {
        val clean = line.trimEnd()
        if (clean.isEmpty()) return
        proxyLogLines.add(clean)
        while (proxyLogLines.size > 200) {
            proxyLogLines.removeAt(0)
        }
    }

    fun register(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, LINUX_CONTAINER_CHANNEL).setMethodCallHandler { call, result ->
            handleLinuxContainerCall(call, result)
        }

        EventChannel(messenger, LINUX_CONTAINER_STREAM_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    containerStreamSink = events
                }

                override fun onCancel(arguments: Any?) {
                    containerStreamSink = null
                }
            },
        )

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
                val backend = call.argument<String>("backend") ?: "proot"
                workerExecutor.execute {
                    val cap = probeContainerCapabilities(rootfsDir, binDir, backend)
                    activity.runOnUiThread { result.success(cap) }
                }
            }
            "prepareProot", "prepareBinary" -> {
                val path = call.argument<String>("prootPath") ?: call.argument<String>("path") ?: ""
                val name = call.argument<String>("name") ?: File(path).name
                workerExecutor.execute {
                    val ok = ensureExecutable(path)
                    if (ok && name == "ruri" && probeRootSu()) {
                        stageRootBinary(path, name)
                    }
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
                val backend = call.argument<String>("backend") ?: "proot"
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
                        backend = backend,
                        extraEnv = envArg,
                        timeoutMs = timeoutMs,
                    )
                    activity.runOnUiThread { result.success(execResult) }
                }
            }
            "startContainerStream" -> {
                val sessionId = call.argument<String>("sessionId") ?: "term-1"
                val command = call.argument<String>("command") ?: ""
                val rootfsDir = call.argument<String>("rootfsDir") ?: ""
                val binDir = call.argument<String>("binDir") ?: ""
                val tmpDir = call.argument<String>("tmpDir") ?: ""
                val workspaceDir = call.argument<String>("workspaceDir") ?: ""
                val workingDir = call.argument<String>("workingDir") ?: "/root/workspace"
                val backend = call.argument<String>("backend") ?: "proot"
                val envArg = call.argument<Map<*, *>>("env")
                val timeoutMs = (call.argument<Number>("timeoutMs")?.toLong() ?: 120_000L)
                    .coerceIn(1_000L, 600_000L)

                workerExecutor.execute {
                    val launched = startContainerStreamCommand(
                        sessionId = sessionId,
                        command = command,
                        rootfsDir = rootfsDir,
                        binDir = binDir,
                        tmpDir = tmpDir,
                        workspaceDir = workspaceDir,
                        workingDir = workingDir,
                        backend = backend,
                        extraEnv = envArg,
                        timeoutMs = timeoutMs,
                    )
                    activity.runOnUiThread { result.success(launched) }
                }
            }
            "sendContainerStdin" -> {
                val sessionId = call.argument<String>("sessionId") ?: ""
                val input = call.argument<String>("input") ?: ""
                val rawBytes = call.argument<Boolean>("raw") == true
                workerExecutor.execute {
                    val ok = writeContainerStdin(sessionId, input, rawBytes)
                    activity.runOnUiThread { result.success(ok) }
                }
            }
            "stopContainerSession" -> {
                val sessionId = call.argument<String>("sessionId") ?: ""
                workerExecutor.execute {
                    val stopped = stopContainerSessionProcess(sessionId)
                    activity.runOnUiThread { result.success(stopped) }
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
                    if (ok && probeRootSu()) {
                        stageRootBinary(path, File(path).name)
                    }
                    activity.runOnUiThread { result.success(ok) }
                }
            }
            "getProxyLogs" -> {
                result.success(proxyLogLines.toList())
            }
            "isProxyCoreAlive" -> {
                result.success(proxyCoreProcess?.isAlive == true)
            }
            "hasRootSu" -> {
                workerExecutor.execute {
                    val hasSu = probeRootSu()
                    activity.runOnUiThread { result.success(hasSu) }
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

    private fun resolveSuBinary(): String? {
        for (p in listOf("/system/xbin/su", "/system/bin/su", "/sbin/su", "/debug_ramdisk/su", "/su/bin/su")) {
            val f = File(p)
            if (f.exists()) return p
        }
        return "su"
    }

    private fun probeRootSu(): Boolean {
        val suBin = resolveSuBinary() ?: return false
        return try {
            val proc = ProcessBuilder(suBin, "-c", "id -u").redirectErrorStream(true).start()
            val finished = proc.waitFor(2500L, TimeUnit.MILLISECONDS)
            if (!finished) {
                proc.destroyForcibly()
                return false
            }
            val out = proc.inputStream.bufferedReader().readText().trim()
            proc.exitValue() == 0 && out == "0"
        } catch (_: Exception) {
            false
        }
    }

    private fun shSingleQuote(raw: String): String =
        "'" + raw.replace("'", "'\"'\"'") + "'"

    private fun stageRootBinary(srcPath: String, name: String): String? {
        val src = File(srcPath)
        if (!src.exists() || src.length() < 4096L) return null
        val safeName = name.replace(Regex("[^A-Za-z0-9._-]"), "_")
        val dst = "/data/local/tmp/piliplus_bin/$safeName"
        val script = "mkdir -p /data/local/tmp/piliplus_bin && cp ${shSingleQuote(src.absolutePath)} ${shSingleQuote(dst)} && chmod 0755 ${shSingleQuote(dst)}"
        return try {
            val proc = ProcessBuilder(resolveSuBinary() ?: "su", "-c", script).start()
            if (proc.waitFor(4000L, TimeUnit.MILLISECONDS) && proc.exitValue() == 0) dst else null
        } catch (_: Exception) {
            null
        }
    }

    private fun resolveProotBinary(binDir: String): String {
        val nativeLibDir = activity.applicationInfo.nativeLibraryDir
        val candidates = listOf(
            File(nativeLibDir, "libproot.so"),
            File(binDir, "proot"),
            File("/data/local/tmp/piliplus_bin/proot"),
        )
        for (c in candidates) {
            if (c.exists() && c.length() > 10_240L) {
                ensureExecutable(c.absolutePath)
                return c.absolutePath
            }
        }
        return ""
    }

    private fun resolveRuriBinary(binDir: String): String {
        val staged = File("/data/local/tmp/piliplus_bin/ruri")
        if (staged.exists() && staged.length() > 10_240L) {
            return staged.absolutePath
        }
        val local = File(binDir, "ruri")
        if (local.exists() && local.length() > 10_240L) {
            ensureExecutable(local.absolutePath)
            return local.absolutePath
        }
        for (sys in listOf("/data/local/tmp/ruri", "/system/bin/ruri", "/system/xbin/ruri")) {
            val f = File(sys)
            if (f.exists() && f.length() > 10_240L) return f.absolutePath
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
        dir.walkTopDown().maxDepth(16).onEnter { child ->
            child == dir || (child.name !in setOf("proc", "sys", "dev", "workspace") &&
                child.canonicalPath == child.absolutePath)
        }.forEach { f ->
            if (f.isFile) {
                total += f.length()
            }
        }
        return total
    }

    private fun probeContainerCapabilities(
        rootfsDir: String,
        binDir: String,
        backend: String = "proot",
    ): Map<String, Any> {
        val rootfs = File(rootfsDir)
        val installed = File(rootfs, "bin/sh").isFile && File(rootfs, "usr/bin/env").isFile
        val rootAvailable = backend != "proot" && probeRootSu()
        val prootPath = resolveProotBinary(binDir)
        val prootFound = prootPath.isNotEmpty()
        var ruriPath = resolveRuriBinary(binDir)
        if (backend == "ruri" && ruriPath.isNotEmpty() && rootAvailable && !ruriPath.startsWith("/data/local/tmp/piliplus_bin/")) {
            stageRootBinary(ruriPath, "ruri")?.let { ruriPath = it }
        }
        val ruriFound = ruriPath.isNotEmpty()
        val diskBytes = measureDirBytes(rootfs)
        val arch = detectDebianArch()
        val sdkInt = Build.VERSION.SDK_INT

        val canExec = when (backend) {
            "chroot" -> rootAvailable && installed
            "ruri" -> rootAvailable && ruriFound && installed
            else -> prootFound && installed
        }

        val note = when (backend) {
            "chroot" -> when {
                !rootAvailable -> "Chroot 方案需要 Root 权限（未检测到 su，请切换为 PRoot 或授权 Root）"
                !installed -> "已检测到 Root 权限，下载 Debian RootFS 后即可使用 Chroot"
                else -> "Android Root Chroot ($arch) 已就绪 · 原生系统调用直通"
            }
            "ruri" -> when {
                !rootAvailable -> "Ruri 方案需要 Root 权限（未检测到 su，请切换为 PRoot 或授权 Root）"
                !ruriFound -> "已检测到 Root，请先点击「部署 Ruri 二进制」或下载镜像自动拉取"
                !installed -> "Ruri ($arch) 与 Root 已就绪，下载 Debian RootFS 后即可启动"
                else -> "Android Ruri 轻量容器 ($arch) 已就绪 · 支持 Unshare 隔离与高性能挂载"
            }
            else -> when {
                prootFound && installed -> "Android $sdkInt PRoot ($arch) 已就绪 · 支持免 Root 运行 Debian 与 AGY ACP"
                prootFound -> "检测到 PRoot 二进制，下载 Debian RootFS 后即可启动"
                installed -> "已安装 Debian RootFS，但尚未检测到 PRoot 可执行文件（点击重新下载自动修复）"
                else -> "Android 免 Root PRoot 沙盒就绪 ($arch)，按需下载 Debian 后启用"
            }
        }
        return mapOf(
            "arch" to arch,
            "backendKind" to "android_$backend",
            "canExecuteShell" to canExec,
            "prootAvailable" to prootFound,
            "rootAvailable" to rootAvailable,
            "ruriAvailable" to ruriFound,
            "prootPath" to prootPath,
            "ruriPath" to ruriPath,
            "rootfsPath" to rootfsDir,
            "rootfsInstalled" to installed,
            "diskUsageBytes" to diskBytes,
            "note" to note,
        )
    }

    private data class PreparedContainerLaunch(
        val processBuilder: ProcessBuilder?,
        val backendUsed: String,
        val errorResult: Map<String, Any>? = null,
    )

    private fun prepareContainerProcessBuilder(
        command: String,
        rootfsDir: String,
        binDir: String,
        tmpDir: String,
        workspaceDir: String,
        workingDir: String,
        backend: String,
        extraEnv: Map<*, *>?,
    ): PreparedContainerLaunch {
        lastRootfsDir = rootfsDir
        lastBinDir = binDir
        lastContainerBackend = backend

        val rootfs = File(rootfsDir)
        val tmp = File(tmpDir).apply { if (!exists()) mkdirs() }
        val workspace = File(workspaceDir).apply { if (!exists()) mkdirs() }
        val hasShellInRootfs = File(rootfs, "bin/sh").isFile && File(rootfs, "usr/bin/env").isFile

        if (!hasShellInRootfs) {
            return PreparedContainerLaunch(
                processBuilder = null,
                backendUsed = "android_$backend",
                errorResult = mapOf(
                    "exitCode" to 127,
                    "stdout" to "",
                    "stderr" to "未找到 Debian RootFS 中的 /bin/sh 或 /usr/bin/env（镜像尚未下载或解压不完整，请点击「重新下载/修复镜像」）",
                    "backendUsed" to "android_$backend",
                ),
            )
        }

        val cleanEnvPairs = mutableListOf(
            "HOME" to "/root",
            "TERM" to "xterm-256color",
            "LANG" to "C.UTF-8",
            "DEBIAN_FRONTEND" to "noninteractive",
            "PATH" to "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
        )
        extraEnv?.forEach { (k, v) ->
            val ks = k?.toString()?.trim()
            val vs = v?.toString()
            if (!ks.isNullOrEmpty() && vs != null &&
                ks != "HOME" && ks != "TERM" && ks != "LANG" &&
                ks != "DEBIAN_FRONTEND" && ks != "PATH" &&
                ks != "LD_LIBRARY_PATH" && ks != "PROOT_TMP_DIR"
            ) {
                cleanEnvPairs.add(ks to vs)
            }
        }

        val safeCwd = shSingleQuote(workingDir)
        val wrappedCmd = "mkdir -p /root/workspace 2>/dev/null || true; cd $safeCwd 2>/dev/null || cd /root/workspace 2>/dev/null || cd /; $command"
        val cmdArgs: List<String>
        val backendUsed: String

        when (backend) {
            "ruri" -> {
                if (!probeRootSu()) {
                    return PreparedContainerLaunch(
                        processBuilder = null,
                        backendUsed = "android_ruri",
                        errorResult = mapOf(
                            "exitCode" to 126,
                            "stdout" to "",
                            "stderr" to "Ruri 容器需要 Root (su) 权限，当前设备未授权或无 Root，请切换 PRoot 免 Root 模式",
                            "backendUsed" to "android_ruri",
                        ),
                    )
                }
                var ruriPath = resolveRuriBinary(binDir)
                if (ruriPath.isEmpty()) {
                    return PreparedContainerLaunch(
                        processBuilder = null,
                        backendUsed = "android_ruri",
                        errorResult = mapOf(
                            "exitCode" to 127,
                            "stdout" to "",
                            "stderr" to "未找到 Ruri 容器二进制文件，请在容器面板点击「下载 Ruri」或重新部署镜像",
                            "backendUsed" to "android_ruri",
                        ),
                    )
                }
                if (!ruriPath.startsWith("/data/local/tmp/piliplus_bin/")) {
                    ruriPath = stageRootBinary(ruriPath, "ruri") ?: ruriPath
                }
                val ruriParts = mutableListOf(
                    shSingleQuote(ruriPath),
                    "-m", shSingleQuote(workspace.absolutePath), "/root/workspace",
                )
                for ((k, v) in cleanEnvPairs) {
                    ruriParts.add("-e")
                    ruriParts.add(shSingleQuote(k))
                    ruriParts.add(shSingleQuote(v))
                }
                ruriParts.add(shSingleQuote(rootfs.absolutePath))
                ruriParts.add("/bin/sh")
                ruriParts.add("-lc")
                ruriParts.add(shSingleQuote(wrappedCmd))
                cmdArgs = listOf(resolveSuBinary() ?: "su", "-c", ruriParts.joinToString(" "))
                backendUsed = "android_ruri"
            }

            "chroot" -> {
                if (!probeRootSu()) {
                    return PreparedContainerLaunch(
                        processBuilder = null,
                        backendUsed = "android_chroot",
                        errorResult = mapOf(
                            "exitCode" to 126,
                            "stdout" to "",
                            "stderr" to "Linux Chroot 需要 Root (su) 权限，当前设备未授权或无 Root，请切换 PRoot 免 Root 模式",
                            "backendUsed" to "android_chroot",
                        ),
                    )
                }
                val rf = shSingleQuote(rootfs.absolutePath)
                val ws = shSingleQuote(workspace.absolutePath)
                val envAssignments = cleanEnvPairs.joinToString(" ") { (k, v) ->
                    "${shSingleQuote("$k=$v")}"
                }
                val mountScript = listOf(
                    "R=$rf",
                    "mkdir -p \"\$R/proc\" \"\$R/sys\" \"\$R/dev\" \"\$R/dev/pts\" \"\$R/root/workspace\"",
                    "{ grep -Fqs \" \$R/proc \" /proc/mounts || mount -t proc proc \"\$R/proc\"; }",
                    "{ grep -Fqs \" \$R/sys \" /proc/mounts || mount -t sysfs sysfs \"\$R/sys\"; }",
                    "{ grep -Fqs \" \$R/dev \" /proc/mounts || mount --bind /dev \"\$R/dev\"; }",
                    "{ grep -Fqs \" \$R/dev/pts \" /proc/mounts || mount --bind /dev/pts \"\$R/dev/pts\" 2>/dev/null || true; }",
                    "{ grep -Fqs \" \$R/root/workspace \" /proc/mounts || mount --bind $ws \"\$R/root/workspace\"; }",
                    "exec chroot \"\$R\" /usr/bin/env -i $envAssignments /bin/sh -lc ${shSingleQuote(wrappedCmd)}",
                ).joinToString(" && ")
                cmdArgs = listOf(resolveSuBinary() ?: "su", "-c", mountScript)
                backendUsed = "android_chroot"
            }

            else -> {
                val prootPath = resolveProotBinary(binDir)
                if (prootPath.isEmpty()) {
                    return PreparedContainerLaunch(
                        processBuilder = null,
                        backendUsed = "android_proot",
                        errorResult = mapOf(
                            "exitCode" to 127,
                            "stdout" to "",
                            "stderr" to "未找到 PRoot 二进制，请点击「重新下载/修复镜像」自动拉取 PRoot 与 libtalloc",
                            "backendUsed" to "android_proot",
                        ),
                    )
                }
                val guestEnvArgs = mutableListOf("/usr/bin/env", "-i")
                for ((k, v) in cleanEnvPairs) {
                    guestEnvArgs.add("$k=$v")
                }
                val args = mutableListOf(
                    prootPath,
                    "-0",
                    "--link2symlink",
                    "-r", rootfs.absolutePath,
                    "-b", "/dev",
                    "-b", "/proc",
                    "-b", "/sys",
                    "-b", "${tmp.absolutePath}:/tmp",
                    "-b", "${workspace.absolutePath}:/root/workspace",
                )
                if (File("/etc/resolv.conf").exists()) {
                    args.addAll(listOf("-b", "/etc/resolv.conf:/etc/resolv.conf"))
                }
                args.addAll(listOf("-w", "/"))
                args.addAll(guestEnvArgs)
                args.addAll(listOf("/bin/sh", "-lc", wrappedCmd))
                cmdArgs = args
                backendUsed = "android_proot"
            }
        }

        val pb = ProcessBuilder(cmdArgs)
        val env = pb.environment()
        env["PROOT_TMP_DIR"] = tmp.absolutePath
        env["PROOT_NO_SECCOMP"] = "1"
        if (backend == "proot") {
            val loader = File(binDir, "loader")
            if (loader.isFile) env["PROOT_LOADER"] = loader.absolutePath
        }
        if (File(binDir).exists()) {
            val curLd = env["LD_LIBRARY_PATH"]
            env["LD_LIBRARY_PATH"] = if (curLd.isNullOrBlank()) binDir else "$binDir:$curLd"
        }
        if (workspace.exists()) {
            pb.directory(workspace)
        }
        return PreparedContainerLaunch(processBuilder = pb, backendUsed = backendUsed)
    }

    private fun runContainerCommand(
        command: String,
        rootfsDir: String,
        binDir: String,
        tmpDir: String,
        workspaceDir: String,
        workingDir: String,
        backend: String,
        extraEnv: Map<*, *>?,
        timeoutMs: Long,
    ): Map<String, Any> {
        if (command.isBlank()) {
            return mapOf("exitCode" to 0, "stdout" to "", "stderr" to "", "backendUsed" to "android_$backend")
        }

        val prep = prepareContainerProcessBuilder(
            command = command,
            rootfsDir = rootfsDir,
            binDir = binDir,
            tmpDir = tmpDir,
            workspaceDir = workspaceDir,
            workingDir = workingDir,
            backend = backend,
            extraEnv = extraEnv,
        )
        if (prep.errorResult != null || prep.processBuilder == null) {
            return prep.errorResult ?: mapOf("exitCode" to 1, "stdout" to "", "stderr" to "容器未就绪", "backendUsed" to prep.backendUsed)
        }

        return try {
            val proc = prep.processBuilder.start()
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
                    "backendUsed" to prep.backendUsed,
                )
            }
            tOut.join(500)
            tErr.join(500)
            activeContainerProcesses.remove(proc)
            mapOf(
                "exitCode" to proc.exitValue(),
                "stdout" to outBuf.toString("UTF-8"),
                "stderr" to errBuf.toString("UTF-8"),
                "backendUsed" to prep.backendUsed,
            )
        } catch (e: Exception) {
            val hint = if (e.message?.contains("Permission denied") == true) {
                "\n提示：系统阻止应用目录直接执行二进制，请升级安装 targetSdk 28 版本或切换 Root Chroot/Ruri 模式。"
            } else {
                ""
            }
            mapOf(
                "exitCode" to 1,
                "stdout" to "",
                "stderr" to "${e.javaClass.simpleName}: ${e.message}$hint",
                "backendUsed" to prep.backendUsed,
            )
        }
    }

    private fun emitStreamEvent(payload: Map<String, Any?>) {
        val sink = containerStreamSink ?: return
        activity.runOnUiThread {
            try {
                sink.success(payload)
            } catch (_: Exception) {}
        }
    }

    private fun startContainerStreamCommand(
        sessionId: String,
        command: String,
        rootfsDir: String,
        binDir: String,
        tmpDir: String,
        workspaceDir: String,
        workingDir: String,
        backend: String,
        extraEnv: Map<*, *>?,
        timeoutMs: Long,
    ): Map<String, Any> {
        stopContainerSessionProcess(sessionId)
        val prep = prepareContainerProcessBuilder(
            command = command,
            rootfsDir = rootfsDir,
            binDir = binDir,
            tmpDir = tmpDir,
            workspaceDir = workspaceDir,
            workingDir = workingDir,
            backend = backend,
            extraEnv = extraEnv,
        )
        if (prep.errorResult != null || prep.processBuilder == null) {
            val err = prep.errorResult ?: mapOf("exitCode" to 1, "stderr" to "容器未就绪")
            emitStreamEvent(
                mapOf(
                    "type" to "stderr",
                    "sessionId" to sessionId,
                    "data" to (err["stderr"]?.toString() ?: ""),
                ),
            )
            emitStreamEvent(
                mapOf(
                    "type" to "exit",
                    "sessionId" to sessionId,
                    "exitCode" to (err["exitCode"] ?: 1),
                    "backendUsed" to prep.backendUsed,
                ),
            )
            return err + mapOf("started" to false, "backendUsed" to prep.backendUsed)
        }

        return try {
            val proc = prep.processBuilder.start()
            sessionProcesses[sessionId] = proc
            activeContainerProcesses.add(proc)

            fun pumpStream(stream: InputStream, type: String): Thread {
                return Thread {
                    val buf = ByteArray(4096)
                    try {
                        while (true) {
                            val n = stream.read(buf)
                            if (n <= 0) break
                            val text = String(buf, 0, n, Charsets.UTF_8)
                            emitStreamEvent(
                                mapOf(
                                    "type" to type,
                                    "sessionId" to sessionId,
                                    "data" to text,
                                ),
                            )
                        }
                    } catch (_: Exception) {}
                }.apply { start() }
            }

            val tOut = pumpStream(proc.inputStream, "stdout")
            val tErr = pumpStream(proc.errorStream, "stderr")

            workerExecutor.execute {
                try {
                    val finished = proc.waitFor(timeoutMs, TimeUnit.MILLISECONDS)
                    var exitCode = 0
                    if (!finished) {
                        proc.destroyForcibly()
                        exitCode = 124
                        emitStreamEvent(
                            mapOf(
                                "type" to "stderr",
                                "sessionId" to sessionId,
                                "data" to "\n[Android Container] 命令执行超时 (${timeoutMs}ms)",
                            ),
                        )
                    } else {
                        exitCode = proc.exitValue()
                    }
                    tOut.join(500)
                    tErr.join(500)
                    emitStreamEvent(
                        mapOf(
                            "type" to "exit",
                            "sessionId" to sessionId,
                            "exitCode" to exitCode,
                            "backendUsed" to prep.backendUsed,
                        ),
                    )
                } catch (e: Exception) {
                    emitStreamEvent(
                        mapOf(
                            "type" to "stderr",
                            "sessionId" to sessionId,
                            "data" to "\n${e.message}",
                        ),
                    )
                    emitStreamEvent(
                        mapOf(
                            "type" to "exit",
                            "sessionId" to sessionId,
                            "exitCode" to 1,
                            "backendUsed" to prep.backendUsed,
                        ),
                    )
                } finally {
                    if (sessionProcesses[sessionId] === proc) {
                        sessionProcesses.remove(sessionId)
                    }
                    activeContainerProcesses.remove(proc)
                }
            }
            mapOf("started" to true, "backendUsed" to prep.backendUsed)
        } catch (e: Exception) {
            emitStreamEvent(
                mapOf(
                    "type" to "stderr",
                    "sessionId" to sessionId,
                    "data" to "${e.javaClass.simpleName}: ${e.message}",
                ),
            )
            emitStreamEvent(
                mapOf(
                    "type" to "exit",
                    "sessionId" to sessionId,
                    "exitCode" to 1,
                    "backendUsed" to prep.backendUsed,
                ),
            )
            mapOf("started" to false, "backendUsed" to prep.backendUsed, "stderr" to (e.message ?: "容器启动失败"))
        }
    }

    private fun writeContainerStdin(sessionId: String, input: String, raw: Boolean): Boolean {
        val proc = sessionProcesses[sessionId] ?: return false
        return try {
            val text = if (raw) input else "$input\n"
            proc.outputStream.write(text.toByteArray(Charsets.UTF_8))
            proc.outputStream.flush()
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun stopContainerSessionProcess(sessionId: String): Boolean {
        val proc = sessionProcesses.remove(sessionId) ?: return false
        activeContainerProcesses.remove(proc)
        return try {
            proc.destroyForcibly()
            true
        } catch (_: Exception) {
            false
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
        sessionProcesses.clear()
        val snapshot = activeContainerProcesses.toList()
        activeContainerProcesses.clear()
        for (proc in snapshot) {
            try {
                proc.destroyForcibly()
            } catch (_: Exception) {}
        }
        val rf = lastRootfsDir
        if (rf.isNotBlank() && lastContainerBackend != "proot" && probeRootSu()) {
            val suBin = resolveSuBinary() ?: "su"
            try {
                if (lastContainerBackend == "ruri") {
                    val ruriPath = resolveRuriBinary(lastBinDir)
                    if (ruriPath.isNotEmpty()) {
                        ProcessBuilder(suBin, "-c", "${shSingleQuote(ruriPath)} -U ${shSingleQuote(rf)}")
                            .start()
                            .waitFor(3000L, TimeUnit.MILLISECONDS)
                    }
                } else if (lastContainerBackend == "chroot") {
                    val qRf = shSingleQuote(rf)
                    val umountCmd = "R=$qRf; umount -l \"\$R/root/workspace\" \"\$R/dev/pts\" \"\$R/dev\" \"\$R/sys\" \"\$R/proc\" 2>/dev/null || true"
                    ProcessBuilder(suBin, "-c", umountCmd)
                        .start()
                        .waitFor(3000L, TimeUnit.MILLISECONDS)
                }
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
        proxyLogLines.clear()
        val binFile = File(binaryPath)
        val confFile = File(configPath)
        if (!binFile.exists() || !confFile.exists()) {
            appendProxyLog("二进制或配置文件不存在: $binaryPath / $configPath")
            return false
        }
        ensureExecutable(binFile.absolutePath)

        val confDir = confFile.parentFile?.absolutePath ?: activity.filesDir.absolutePath
        val rawArgs = when (core) {
            "mihomo", "flclash" -> listOf(binFile.absolutePath, "-d", confDir, "-f", confFile.absolutePath)
            "singBox", "nekobox" -> listOf(binFile.absolutePath, "run", "-c", confFile.absolutePath)
            "xray" -> listOf(binFile.absolutePath, "run", "-config", confFile.absolutePath)
            else -> listOf(binFile.absolutePath, "-c", confFile.absolutePath)
        }

        val hasSu = probeRootSu()
        var effectiveCmd = rawArgs
        if (transparentProxy && hasSu) {
            val staged = stageRootBinary(binFile.absolutePath, binFile.name) ?: binFile.absolutePath
            val rootArgs = listOf(staged) + rawArgs.drop(1)
            val joined = rootArgs.joinToString(" ") { shSingleQuote(it) }
            effectiveCmd = listOf(resolveSuBinary() ?: "su", "-c", "cd ${shSingleQuote(confDir)} && exec $joined")
        }

        fun launchProcess(cmd: List<String>): Process {
            val pb = ProcessBuilder(cmd)
            pb.directory(File(confDir))
            pb.redirectErrorStream(true)
            val env = pb.environment()
            for (k in listOf("HTTP_PROXY", "http_proxy", "HTTPS_PROXY", "https_proxy", "ALL_PROXY", "all_proxy")) {
                env.remove(k)
            }
            return pb.start()
        }

        return try {
            var proc: Process
            try {
                proc = launchProcess(effectiveCmd)
            } catch (e: Exception) {
                if (hasSu && e.message?.contains("Permission denied") == true) {
                    val staged = stageRootBinary(binFile.absolutePath, binFile.name) ?: binFile.absolutePath
                    val rootArgs = listOf(staged) + rawArgs.drop(1)
                    val joined = rootArgs.joinToString(" ") { shSingleQuote(it) }
                    proc = launchProcess(listOf(resolveSuBinary() ?: "su", "-c", "cd ${shSingleQuote(confDir)} && exec $joined"))
                } else {
                    appendProxyLog("启动内核失败: ${e.message}")
                    return false
                }
            }
            proxyCoreProcess = proc

            workerExecutor.execute {
                try {
                    proc.inputStream.bufferedReader().useLines { lines ->
                        for (line in lines) {
                            appendProxyLog(line)
                        }
                    }
                } catch (_: Exception) {}
            }

            // 等待短暂初始化以捕获秒退错误（端口占用 / YAML 语法错误 / W^X）
            val exitedEarly = proc.waitFor(450L, TimeUnit.MILLISECONDS)
            if (exitedEarly) {
                appendProxyLog("内核进程提前退出 (code=${proc.exitValue()})")
                proxyCoreProcess = null
                return false
            }

            if (transparentProxy && !hasSu) {
                // 非 Root 无原生 TUN 转发工具时禁止启动空 VpnService 黑洞断网
                val tun2Socks = File(binFile.parentFile ?: File(confDir), "hev-socks5-tunnel")
                if (tun2Socks.exists() && tun2Socks.canExecute()) {
                    val vpnIntent = Intent(activity, PiliProxyVpnService::class.java).apply {
                        action = PiliProxyVpnService.ACTION_START_VPN
                        putExtra(PiliProxyVpnService.EXTRA_MIXED_PORT, mixedPort)
                        putExtra(PiliProxyVpnService.EXTRA_TUN2SOCKS_PATH, tun2Socks.absolutePath)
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
                } else {
                    appendProxyLog("提示：未检测到 Root 或 hev-socks5-tunnel，已自动保持应用内独立代理模式以免影响系统整机联网")
                }
            }
            true
        } catch (e: Exception) {
            appendProxyLog("启动异常: ${e.javaClass.simpleName}: ${e.message}")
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
