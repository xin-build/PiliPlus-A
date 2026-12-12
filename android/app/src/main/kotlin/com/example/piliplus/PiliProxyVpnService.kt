package com.example.piliplus

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor

class PiliProxyVpnService : VpnService() {

    companion object {
        const val ACTION_START_VPN = "com.example.piliplus.action.START_AGENT_VPN"
        const val ACTION_STOP_VPN = "com.example.piliplus.action.STOP_AGENT_VPN"
        const val EXTRA_MIXED_PORT = "mixed_port"
        const val EXTRA_TUN2SOCKS_PATH = "tun2socks_path"
        const val EXTRA_BYPASS_DOMAINS = "bypass_domains"
        private const val CHANNEL_ID = "piliplus_agent_proxy_vpn"
        private const val NOTIFICATION_ID = 40922

        @Volatile
        var isVpnActive: Boolean = false
            private set
    }

    private var vpnInterface: ParcelFileDescriptor? = null
    private var tunForwardProcess: Process? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP_VPN) {
            stopVpnTunnel()
            stopSelf()
            return START_NOT_STICKY
        }

        val mixedPort = intent?.getIntExtra(EXTRA_MIXED_PORT, 27890) ?: 27890
        val tun2SocksPath = intent?.getStringExtra(EXTRA_TUN2SOCKS_PATH) ?: ""
        if (tun2SocksPath.isEmpty() || !java.io.File(tun2SocksPath).canExecute()) {
            // Never open an unread TUN blackhole that drops all device network packets
            stopSelf()
            return START_NOT_STICKY
        }
        startForegroundNotification(mixedPort)
        establishTunnel(mixedPort, tun2SocksPath)
        return START_STICKY
    }

    private fun startForegroundNotification(mixedPort: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            val existing = nm?.getNotificationChannel(CHANNEL_ID)
            if (existing == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "PiliPlus AI 内置代理",
                    NotificationManager.IMPORTANCE_LOW,
                )
                nm?.createNotificationChannel(ch)
            }
            val notif = Notification.Builder(this, CHANNEL_ID)
                .setContentTitle("PiliPlus AI 透明代理运行中")
                .setContentText("本地端口 127.0.0.1:$mixedPort · 点击设置可随时关闭")
                .setSmallIcon(applicationInfo.icon)
                .setOngoing(true)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    NOTIFICATION_ID,
                    notif,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                )
            } else {
                startForeground(NOTIFICATION_ID, notif)
            }
        }
    }

    private fun establishTunnel(mixedPort: Int, tun2SocksPath: String) {
        try {
            stopVpnTunnel()
            val builder = Builder()
                .setSession("PiliPlus-AI-Proxy-$mixedPort")
                .setMtu(8500)
                .addAddress("198.18.0.1", 30)
                .addRoute("0.0.0.0", 0)
                .addDnsServer("198.18.0.2")

            try {
                // Exclude self so proxy core sockets bypass TUN loop
                builder.addDisallowedApplication(packageName)
            } catch (_: Exception) {}

            val pfd = builder.establish() ?: return
            vpnInterface = pfd
            val cfgFile = java.io.File(cacheDir, "hev_socks5_tunnel.yml")
            cfgFile.writeText(
                """
                tunnel:
                  mtu: 8500
                socks5:
                  port: ${mixedPort + 1}
                  address: 127.0.0.1
                  udp: 'udp'
                """.trimIndent(),
            )
            tunForwardProcess = ProcessBuilder(
                tun2SocksPath,
                cfgFile.absolutePath,
            ).apply {
                environment()["TUN_FD"] = pfd.fd.toString()
            }.start()
            isVpnActive = true
        } catch (_: Exception) {
            stopVpnTunnel()
            isVpnActive = false
        }
    }

    private fun stopVpnTunnel() {
        isVpnActive = false
        try {
            tunForwardProcess?.destroyForcibly()
        } catch (_: Exception) {}
        tunForwardProcess = null
        try {
            vpnInterface?.close()
        } catch (_: Exception) {}
        vpnInterface = null
        try {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } catch (_: Exception) {}
    }

    override fun onRevoke() {
        stopVpnTunnel()
        super.onRevoke()
    }

    override fun onDestroy() {
        stopVpnTunnel()
        super.onDestroy()
    }
}
