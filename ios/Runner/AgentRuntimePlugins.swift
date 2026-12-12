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
      "canExecuteShell": false,
      "prootAvailable": false,
      "prootPath": "",
      "rootfsPath": rootfsDir,
      "rootfsInstalled": installed,
      "diskUsageBytes": diskBytes,
      "note": installed
        ? "iOS 沙盒受限于 Apple W^X 禁止执行外部 ELF/Node，支持目录浏览与基础只读指令（推荐桌面 WSL 或 Android PRoot/Ruri）"
        : "iOS 沙盒容器目录就绪（受限于 Apple 系统策略不支持直接运行原生 Debian 二进制，可用于文件检查与远程网关协同）",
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

    case "antigravity", "agy":
      let agyBin = resolveSandboxPath("/usr/local/bin/agy", rootfsDir: rootfsDir, workspaceDir: workspaceDir)
      let altBin = resolveSandboxPath("/usr/local/bin/antigravity", rootfsDir: rootfsDir, workspaceDir: workspaceDir)
      let exists = fm.fileExists(atPath: agyBin) || fm.fileExists(atPath: altBin)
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
            "supported": false,
            "tunnelReady": hasConfiguredTunnel && transparentProxy,
            "note": hasConfiguredTunnel
              ? "检测到 iOS NetworkExtension 配置，但内置未签名扩展不支持本地代理内核二进制"
              : "iOS 系统沙盒不允许下载执行外部代理内核二进制（mihomo/sing-box/xray），内置代理仅在 Android/Windows/Linux/macOS 可用",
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

/// iOS native file preview / external share bridge
final class FileExternalPlugin: NSObject, FlutterPlugin, UIDocumentInteractionControllerDelegate {
  private static let channelName = "com.example.piliplus/file_external"
  private var interactionController: UIDocumentInteractionController?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = FileExternalPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "openFileExternal" || call.method == "shareFileExternal" else {
      result(FlutterMethodNotImplemented)
      return
    }
    let args = call.arguments as? [String: Any] ?? [:]
    let path = args["path"] as? String ?? ""
    guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
      result(FlutterError(code: "NOT_FOUND", message: "文件不存在", details: path))
      return
    }
    DispatchQueue.main.async {
      guard let rootVc = self.topViewController() else {
        result(FlutterError(code: "NO_VC", message: "无可用窗口控制器", details: nil))
        return
      }
      let url = URL(fileURLWithPath: path)
      if call.method == "openFileExternal" {
        let doc = UIDocumentInteractionController(url: url)
        doc.delegate = self
        self.interactionController = doc
        if !doc.presentPreview(animated: true) {
          doc.presentOptionsMenu(from: rootVc.view.bounds, in: rootVc.view, animated: true)
        }
        result("ok")
      } else {
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = activity.popoverPresentationController {
          pop.sourceView = rootVc.view
          pop.sourceRect = CGRect(x: rootVc.view.bounds.midX, y: rootVc.view.bounds.midY, width: 1, height: 1)
        }
        rootVc.present(activity, animated: true)
        result("ok")
      }
    }
  }

  func documentInteractionControllerViewControllerForPreview(_ controller: UIDocumentInteractionController) -> UIViewController {
    return topViewController() ?? UIViewController()
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let keyWindow = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
    var vc = keyWindow?.rootViewController
    while let presented = vc?.presentedViewController {
      vc = presented
    }
    return vc
  }
}
