import Flutter
import Foundation
import NetworkExtension
import UIKit

/// iOS Sandbox Debian RootFS + Antigravity ACP bridge
final class LinuxContainerPlugin: NSObject, FlutterPlugin {
  private static let channelName = "com.example.piliplus/linux_container"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = LinuxContainerPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "getCapabilities":
      let rootfsDir = args["rootfsDir"] as? String ?? ""
      DispatchQueue.global(qos: .userInitiated).async {
        let cap = self.probeCapabilities(rootfsDir: rootfsDir)
        DispatchQueue.main.async { result(cap) }
      }

    case "prepareProot":
      // iOS sandbox prohibits arbitrary unsigned fork/exec; return true for local storage preparation.
      result(true)

    case "execInContainer":
      let command = args["command"] as? String ?? ""
      let rootfsDir = args["rootfsDir"] as? String ?? ""
      let workspaceDir = args["workspaceDir"] as? String ?? ""
      let workingDir = args["workingDir"] as? String ?? "/root/workspace"
      let envMap = args["env"] as? [String: String] ?? [:]
      DispatchQueue.global(qos: .userInitiated).async {
        let res = self.executeSandboxCommand(
          command: command,
          rootfsDir: rootfsDir,
          workspaceDir: workspaceDir,
          workingDir: workingDir,
          envMap: envMap
        )
        DispatchQueue.main.async { result(res) }
      }

    case "stopAll":
      result(true)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func measureDirectoryBytes(_ path: String) -> Int64 {
    let fm = FileManager.default
    var isDir: ObjCBool = false
    guard !path.isEmpty, fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
      return 0
    }
    guard let enumerator = fm.enumerator(
      at: URL(fileURLWithPath: path),
      includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
      options: [.skipsHiddenFiles]
    ) else {
      return 0
    }
    var total: Int64 = 0
    for case let fileUrl as URL in enumerator {
      if let vals = try? fileUrl.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
         vals.isRegularFile == true,
         let sz = vals.fileSize {
        total += Int64(sz)
      }
    }
    return total
  }

  private func probeCapabilities(rootfsDir: String) -> [String: Any] {
    let fm = FileManager.default
    let osRelease = (rootfsDir as NSString).appendingPathComponent("etc/os-release")
    let binDir = (rootfsDir as NSString).appendingPathComponent("bin")
    let usrDir = (rootfsDir as NSString).appendingPathComponent("usr")
    let installed = !rootfsDir.isEmpty && (
      fm.fileExists(atPath: osRelease) ||
        fm.fileExists(atPath: binDir) ||
        fm.fileExists(atPath: usrDir)
    )
    let diskBytes = measureDirectoryBytes(rootfsDir)
    return [
      "arch": "arm64",
      "backendKind": "ios_user_sandbox",
      "canExecuteShell": true,
      "prootAvailable": false,
      "prootPath": "",
      "rootfsPath": rootfsDir,
      "rootfsInstalled": installed,
      "diskUsageBytes": diskBytes,
      "note": installed
        ? "iOS 沙盒容器 RootFS 与工作区已就绪（无越狱受限于系统禁止 fork/execve，支持文件沙盒命令、配对网关及 ACP 远端协同）"
        : "iOS 沙盒轻量化容器环境已就绪，按需下载 Debian RootFS 或连接 ACP/WSL 协同工作区",
    ]
  }

  private func resolveSandboxPath(_ virtualPath: String, rootfsDir: String, workspaceDir: String) -> String {
    let clean = virtualPath.trimmingCharacters(in: .whitespacesAndNewlines)
    if clean == "/root/workspace" || clean.hasPrefix("/root/workspace/") {
      let suffix = String(clean.dropFirst("/root/workspace".count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
      if !workspaceDir.isEmpty {
        return suffix.isEmpty ? workspaceDir : (workspaceDir as NSString).appendingPathComponent(suffix)
      }
    }
    let rel = clean.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    return rel.isEmpty ? rootfsDir : (rootfsDir as NSString).appendingPathComponent(rel)
  }

  private func executeSandboxCommand(
    command: String,
    rootfsDir: String,
    workspaceDir: String,
    workingDir: String,
    envMap: [String: String]
  ) -> [String: Any] {
    let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
      return ["exitCode": 0, "stdout": "", "stderr": "", "backendUsed": "ios_user_sandbox"]
    }

    let fm = FileManager.default
    let parts = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
    let verb = parts.first ?? ""
    let rest = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""

    switch verb {
    case "pwd":
      return ["exitCode": 0, "stdout": "\(workingDir)\n", "stderr": "", "backendUsed": "ios_user_sandbox"]

    case "whoami":
      return ["exitCode": 0, "stdout": "root\n", "stderr": "", "backendUsed": "ios_user_sandbox"]

    case "uname":
      let ver = ProcessInfo.processInfo.operatingSystemVersionString
      return ["exitCode": 0, "stdout": "Linux Debian-iOS-Sandbox arm64 (\(ver))\n", "stderr": "", "backendUsed": "ios_user_sandbox"]

    case "echo":
      return ["exitCode": 0, "stdout": "\(rest)\n", "stderr": "", "backendUsed": "ios_user_sandbox"]

    case "env":
      let rendered = envMap.sorted(by: { $0.key < $1.key }).map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
      return ["exitCode": 0, "stdout": "\(rendered)\n", "stderr": "", "backendUsed": "ios_user_sandbox"]

    case "ls":
      let targetV = rest.isEmpty ? workingDir : rest
      let hostPath = resolveSandboxPath(targetV, rootfsDir: rootfsDir, workspaceDir: workspaceDir)
      if let items = try? fm.contentsOfDirectory(atPath: hostPath) {
        return ["exitCode": 0, "stdout": items.sorted().joined(separator: "\n") + "\n", "stderr": "", "backendUsed": "ios_user_sandbox"]
      }
      return ["exitCode": 2, "stdout": "", "stderr": "ls: cannot access '\(targetV)': No such file or directory\n", "backendUsed": "ios_user_sandbox"]

    case "cat":
      if rest.isEmpty {
        return ["exitCode": 1, "stdout": "", "stderr": "cat: missing file operand\n", "backendUsed": "ios_user_sandbox"]
      }
      let hostPath = resolveSandboxPath(rest, rootfsDir: rootfsDir, workspaceDir: workspaceDir)
      if let content = try? String(contentsOfFile: hostPath, encoding: .utf8) {
        return ["exitCode": 0, "stdout": content, "stderr": "", "backendUsed": "ios_user_sandbox"]
      }
      return ["exitCode": 1, "stdout": "", "stderr": "cat: \(rest): No such file or unreadable\n", "backendUsed": "ios_user_sandbox"]

    case "mkdir":
      let targetRaw = rest.replacingOccurrences(of: "-p", with: "").trimmingCharacters(in: .whitespaces)
      let hostPath = resolveSandboxPath(targetRaw, rootfsDir: rootfsDir, workspaceDir: workspaceDir)
      do {
        try fm.createDirectory(atPath: hostPath, withIntermediateDirectories: true)
        return ["exitCode": 0, "stdout": "", "stderr": "", "backendUsed": "ios_user_sandbox"]
      } catch {
        return ["exitCode": 1, "stdout": "", "stderr": "mkdir: \(error.localizedDescription)\n", "backendUsed": "ios_user_sandbox"]
      }

    case "which":
      let candidate = resolveSandboxPath("/usr/local/bin/\(rest)", rootfsDir: rootfsDir, workspaceDir: workspaceDir)
      if !rest.isEmpty && fm.fileExists(atPath: candidate) {
        return ["exitCode": 0, "stdout": "/usr/local/bin/\(rest)\n", "stderr": "", "backendUsed": "ios_user_sandbox"]
      }
      return ["exitCode": 1, "stdout": "", "stderr": "", "backendUsed": "ios_user_sandbox"]

    case "antigravity":
      let agyBin = resolveSandboxPath("/usr/local/bin/antigravity", rootfsDir: rootfsDir, workspaceDir: workspaceDir)
      let exists = fm.fileExists(atPath: agyBin)
      if exists {
        return [
          "exitCode": 0,
          "stdout": "Antigravity CLI (iOS Sandbox Bridge) · rootfs ready at \(rootfsDir)\n",
          "stderr": "提示：iOS 平台由于 Apple 沙盒限制禁止直接在 App 进程内 fork 外部 ELF 二进制，ACP 对话可通过 HTTP/SSH/远端网关桥接或内置直连运行。",
          "backendUsed": "ios_user_sandbox",
        ]
      }
      return [
        "exitCode": 127,
        "stdout": "",
        "stderr": "sh: antigravity: not found（请先在容器面板一键配置 Antigravity）\n",
        "backendUsed": "ios_user_sandbox",
      ]

    default:
      return [
        "exitCode": 126,
        "stdout": "",
        "stderr": "[iOS 沙盒提示] iOS 系统安全策略禁止未越狱应用直接执行外部原生 ELF/Shell 进程 (`\(verb)`)。\n当前支持内置沙盒命令（pwd/ls/cat/mkdir/env/uname/which/antigravity），完整 Debian APT/Node 运行时建议通过桌面 WSL/Android PRoot 或配对远端 ACP 网关执行。\n",
        "backendUsed": "ios_user_sandbox",
      ]
    }
  }
}

/// iOS Agent Proxy & NetworkExtension configuration bridge
final class AgentProxyPlugin: NSObject, FlutterPlugin {
  private static let channelName = "com.example.piliplus/agent_proxy"
  private static let defaultsKey = "piliplus_agent_proxy_state"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = AgentProxyPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "prepareCoreBinary":
      result(true)

    case "setSystemProxyConfig":
      let core = args["core"] as? String ?? "mihomo"
      let configPath = args["configPath"] as? String ?? ""
      let mixedPort = args["mixedPort"] as? Int ?? 7890
      let socksPort = args["socksPort"] as? Int ?? 7891
      let transparentProxy = args["transparentProxy"] as? Bool ?? false

      UserDefaults.standard.set([
        "core": core,
        "configPath": configPath,
        "mixedPort": mixedPort,
        "socksPort": socksPort,
        "transparentProxy": transparentProxy,
        "updatedAt": Date().timeIntervalSince1970,
      ], forKey: AgentProxyPlugin.defaultsKey)

      NETunnelProviderManager.loadAllFromPreferences { managers, error in
        let hasConfiguredTunnel = (error == nil) && !(managers?.isEmpty ?? true)
        DispatchQueue.main.async {
          result([
            "tunnelReady": hasConfiguredTunnel && transparentProxy,
            "note": hasConfiguredTunnel
              ? "已检测到 iOS NetworkExtension Tunnel 配置"
              : "iOS 代理规则已写入沙盒（全局 TUN 需 Apple Developer NetworkExtension 签发，当前 AI Agent 请求将使用配置策略）",
          ])
        }
      }

    case "stopCoreProcess":
      UserDefaults.standard.removeObject(forKey: AgentProxyPlugin.defaultsKey)
      result(true)

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
