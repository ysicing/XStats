import AppKit
import Foundation
import HelperShared
import Localization
import Metrics
import Observation
import os
import UniformTypeIdentifiers

/// 运行日志：写入系统统一日志（子系统 work.12306.xstats.app），导出诊断信息时一并收集
enum Log {
  static let subsystem = "work.12306.xstats.app"
  static let app = Logger(subsystem: subsystem, category: "app")
  static let helper = Logger(subsystem: subsystem, category: "helper")
  static let fans = Logger(subsystem: subsystem, category: "fans")
  static let power = Logger(subsystem: subsystem, category: "power")
  static let network = Logger(subsystem: subsystem, category: "network")
  static let update = Logger(subsystem: subsystem, category: "update")
  static let sync = Logger(subsystem: subsystem, category: "sync")
}

/// 导出诊断信息：版本与系统、辅助工具状态、主要设置、最近 3 天的运行日志、清理记录与最新 5 份崩溃报告，打成一个 zip。
/// 不包含序列号、IP 地址与硬件地址。
@MainActor
@Observable
final class DiagnosticsExporter {
  /// 仅收集本产品的四个子系统，避免扩大到其他应用或系统网络日志。
  nonisolated static let unifiedLogPredicate =
    "subsystem IN {\"work.12306.xstats.app\", \"work.12306.xstats.helper\", \"work.12306.xstats.networkmonitor\", \"work.12306.xstats.app.networkextension\"}"
  enum Phase: Equatable {
    case idle
    case collecting
    case finished(URL)
    case failed(String)
  }

  enum Stage: Int, CaseIterable, Sendable {
    case summary = 1
    case logs, cleanup, crashes, archive

    var message: String {
      switch self {
      case .summary: tr("正在汇总系统信息…")
      case .logs: tr("正在收集运行日志…")
      case .cleanup: tr("正在收集清理记录…")
      case .crashes: tr("正在处理崩溃报告…")
      case .archive: tr("正在压缩打包…")
      }
    }

    var detail: String {
      let step = rawValue.formatted(.number.locale(L10n.locale))
      let total = Self.allCases.count.formatted(.number.locale(L10n.locale))
      return message + "\n" + tr("第 \(step)/\(total) 步")
    }
  }

  private(set) var phase: Phase = .idle
  private(set) var stage: Stage = .summary

  func export(model: AppModel) {
    guard phase != .collecting else { return }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = tr("XStats-诊断-\(Self.fileDate()).zip")
    panel.allowedContentTypes = [.zip]
    panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
    NSApp.activate()
    guard panel.runModal() == .OK, let destination = panel.url else { return }

    stage = .summary
    phase = .collecting
    Task {
      let summary = await Self.summary(model: model)
      do {
        try await Task.detached {
          try await Self.writeArchive(summary: summary, to: destination) { stage in
            self.stage = stage
          }
        }.value
        Log.app.notice("已导出诊断信息")
        phase = .finished(destination)
      } catch {
        phase = .failed(tr("导出失败：\(error.localizedDescription)"))
      }
    }
  }

  /// 只格式化体检专用的只读摘要，不混入诊断包中的设备、路径或原始日志。
  nonisolated static func markdown(
    _ report: SystemCheckReport, at date: Date,
    version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
      as? String
  ) -> String {
    let timestamp = date.formatted(
      .dateTime.year().month().day().hour().minute().second().timeZone().locale(L10n.locale))
    // 版本来自构建元数据，仅允许项目使用的数字版本，避免附加描述夹带标识或 Markdown。
    let release = version.flatMap {
      $0.wholeMatch(of: /[0-9]+\.[0-9]+(?:\.[0-9]+)?/) == nil ? nil : $0
    }
    var lines = [
      "# XStats · \(tr("系统体检报告"))", "",
      "- \(tr("检查时间")) · \(timestamp)",
      "- \(tr("版本")) · \(release ?? tr("开发版"))", "",
    ]
    for finding in report.findings {
      let flag = finding.status == .attention ? " · **\(tr("需要注意"))**" : ""
      lines.append("- **\(finding.title)** · \(finding.detail)\(flag)")
    }
    return redact(lines.joined(separator: "\n")) + "\n"
  }

  static func saveReport(_ markdown: String) async throws {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "XStats-\(tr("系统体检报告"))-\(fileDate()).md"
    panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
    guard await panel.begin() == .OK, let url = panel.url else { return }
    try await Task.detached(priority: .utility) {
      try markdown.write(to: url, atomically: true, encoding: .utf8)
    }.value
    Log.app.notice("System report saved")
  }

  func reveal() {
    if case .finished(let url) = phase { NSWorkspace.shared.activateFileViewerSelecting([url]) }
  }

  // MARK: 内容

  static func summary(
    model: AppModel,
    readTeamIdentifier: @escaping @Sendable () -> String? = {
      CodeSigningInfo.currentTeamIdentifier()
    }
  ) async -> String {
    let bundle = Bundle.main
    let settings = model.settings
    let store = model.store
    let process = ProcessInfo.processInfo
    let remoteVersion = await model.helper.remoteProtocolVersion()
    // SigningInformation 会连带校验证书链及时间戳；async 汇总仍在 MainActor，
    // 必须把同步 Security 调用显式移到后台，避免导出时触发 SecTrust 主线程警告。
    let teamIdentifier = await Task.detached(priority: .utility) { readTeamIdentifier() }.value
    var lines: [String] = []
    func section(_ title: String) {
      lines.append("")
      lines.append("## \(title)")
    }
    func row(_ key: String, _ value: Any?) {
      lines.append("\(key): \(value.map { "\($0)" } ?? "—")")
    }

    lines.append(tr("# XStats 诊断信息"))
    row(tr("导出时间"), ISO8601DateFormatter().string(from: Date()))

    section(tr("应用"))
    row(tr("版本"), bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString"))
    row(tr("构建"), bundle.object(forInfoDictionaryKey: "CFBundleVersion"))
    row(tr("位置"), (bundle.bundleURL.path as NSString).abbreviatingWithTildeInPath)
    row(tr("签名团队"), teamIdentifier ?? tr("未签名（开发构建）"))
    row(tr("已运行"), Format.uptime(since: launchDate))

    section(tr("系统"))
    row(tr("机型"), tr("\(store.system.modelName)（\(store.system.modelIdentifier)）"))
    row("macOS", tr("\(store.system.osVersion)（\(store.system.osBuild)）"))
    row(tr("处理器核心"), process.activeProcessorCount)
    row(tr("内存"), Format.bytes(process.physicalMemory))
    row(tr("开机以来"), Format.uptime(since: Date().addingTimeInterval(-process.systemUptime)))
    row(tr("语言"), Locale.preferredLanguages.prefix(3).joined(separator: ", "))
    row(tr("温度传感器"), store.sensors.map { tr("\($0.temperatures.count) 组") })
    row(tr("风扇"), store.sensors.map { tr("\($0.fans.count) 个") })
    row(
      tr("电池"),
      store.battery.map {
        tr(
          "\(Format.percent($0.level))，\($0.isPluggedIn ? tr("接通电源") : tr("使用电池"))，健康 \($0.health.map(Format.percent) ?? "—")"
        )
      } ?? tr("无"))

    section(tr("辅助工具"))
    row(tr("状态"), model.helper.status.title)
    if case .unavailable(let reason) = model.helper.status { row(tr("原因"), reason) }
    row(
      tr("协议版本"),
      tr(
        "应用 \(HelperConstants.protocolVersion) / 辅助工具 \(remoteVersion.map(String.init) ?? tr("未连接"))"
      ))
    row(tr("最近错误"), model.helper.lastError)

    section(tr("状态"))
    row(tr("风扇模式"), model.fans.mode.title)
    row(tr("防休眠"), model.keepAwake.isActive ? model.keepAwake.mode.title : tr("关闭"))
    row(tr("合盖运行"), model.keepAwake.lidClosedActive ? tr("开启") : tr("关闭"))
    row(tr("登录时启动"), model.launchAtLoginEnabled ? tr("开启") : tr("关闭"))
    row(
      tr("在线升级"),
      tr(
        "上次检查 \(model.updates.lastChecked.map { ISO8601DateFormatter().string(from: $0) } ?? tr("从未"))，最新 \(model.updates.release?.version ?? tr("当前版本"))"
      ))

    section(tr("设置"))
    row(tr("菜单栏项目"), settings.orderedMenuBarItems.map(\.rawValue).joined(separator: ", "))
    if settings.menuBarLayout == .combined, settings.customMenuBarPlacementEnabled {
      row(tr("状态总览"), settings.orderedOverviewItems.map(\.rawValue).joined(separator: ", "))
    }
    row(tr("菜单栏布局"), settings.menuBarLayout.rawValue)
    row(tr("菜单栏风格"), settings.menuBarStyle.rawValue)
    row(tr("刷新间隔"), tr("\(settings.refreshSeconds) 秒"))
    row(tr("外观"), settings.appearance.rawValue)
    row(
      tr("连接探测"),
      settings.probeEnabled
        ? tr(
          "\(settings.probeTarget.rawValue)，后台\(settings.probeInBackground ? tr("开启") : tr("关闭"))")
        : tr("关闭"))
    row(tr("公网 IP 查询"), settings.publicIPLookup ? tr("开启") : tr("关闭"))
    row(tr("风扇安全温度"), "\(settings.fanSafetyTemperature)°C")
    row(tr("合盖电量下限"), "\(settings.lidModeBatteryFloor)%")
    return lines.joined(separator: "\n") + "\n"
  }

  /// 旧版本日志可能很大：先限制磁盘读取，再按完整行截取，避免 UTF-8 从字符中间解码。
  nonisolated static func cleanupLogTail(at url: URL, maximumBytes: Int = 256 * 1024) throws
    -> String
  {
    guard maximumBytes > 0 else { return "" }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let size = try handle.seekToEnd()
    let count = min(size, UInt64(maximumBytes))
    try handle.seek(toOffset: size - count)
    var data = try handle.read(upToCount: Int(count)) ?? Data()
    if size > count {
      guard let newline = data.firstIndex(of: 0x0A) else { return "" }
      data = Data(data.suffix(from: data.index(after: newline)))
    }
    return String(decoding: data, as: UTF8.self)
      .split(separator: "\n").suffix(500).joined(separator: "\n")
  }

  nonisolated static func writeArchive(
    summary: String, to destination: URL,
    progress: @MainActor @Sendable (Stage) -> Void = { _ in }
  ) async throws {
    let manager = FileManager.default
    let work = manager.temporaryDirectory.appendingPathComponent(
      "XStats-diagnostics-\(UUID().uuidString)")
    let folder = work.appendingPathComponent(tr("XStats-诊断-\(fileDate())"))
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: work) }

    try summary.write(
      to: folder.appendingPathComponent("summary.txt"), atomically: true, encoding: .utf8)

    // 阶段切换先交给主线程显示，再执行后台阻塞 I/O；不按时间估算百分比，也不新增轮询。
    await progress(.logs)
    // 统一日志：主程序、辅助工具、网络组件与系统扩展最近 3 天的记录。
    let log = run(
      "/usr/bin/log",
      [
        "show", "--style", "compact", "--last", "3d", "--info",
        "--predicate", unifiedLogPredicate,
      ], timeout: 15, maximumBytes: 8 * 1024 * 1024)
    try redact(log).write(
      to: folder.appendingPathComponent("xstats.log"), atomically: true, encoding: .utf8)

    await progress(.cleanup)
    let home = URL(fileURLWithPath: NSHomeDirectory())
    let cleanup = home.appendingPathComponent("Library/Logs/XStats/cleanup.log")
    if let recent = try? cleanupLogTail(at: cleanup) {
      try redact(recent).write(
        to: folder.appendingPathComponent("cleanup.log"), atomically: true, encoding: .utf8)
    }

    await progress(.crashes)
    // 最近 5 份崩溃 / 卡死报告
    let reports = home.appendingPathComponent("Library/Logs/DiagnosticReports")
    let crashes =
      ((try? manager.contentsOfDirectory(
        at: reports, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
      .filter { $0.lastPathComponent.hasPrefix("XStats") }
      .sorted { modified($0) > modified($1) }
      .prefix(5)
    if !crashes.isEmpty {
      let crashFolder = folder.appendingPathComponent("crashes")
      try manager.createDirectory(at: crashFolder, withIntermediateDirectories: true)
      // 崩溃报告同样要脱敏：.ips 里可能夹带进程内存中的字符串（服务地址、用户名、公网 IP、
      // 主机名），而界面承诺导出内容不含 IP、序列号与硬件地址。读不出文本的不放进压缩包。
      for crash in crashes {
        guard let text = try? String(contentsOf: crash, encoding: .utf8) else { continue }
        try? redact(text).write(
          to: crashFolder.appendingPathComponent(crash.lastPathComponent),
          atomically: true, encoding: .utf8)
      }
    }

    await progress(.archive)
    try? manager.removeItem(at: destination)
    let zip = run(
      "/usr/bin/ditto",
      ["-c", "-k", "--sequesterRsrc", "--keepParent", folder.path, destination.path])
    guard manager.fileExists(atPath: destination.path) else {
      throw NSError(domain: "XStats", code: 1, userInfo: [NSLocalizedDescriptionKey: zip])
    }
  }

  /// 去掉用户目录名、IPv4 / IPv6 地址与硬件地址
  nonisolated static func redact(_ text: String) -> String {
    var result = text.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    // 顺序有关：硬件地址先于 IPv6；IPv6 至少 4 段或含 “::”，避免把 12:30:45 这样的时间当成地址
    let patterns: [(String, String)] = [
      (#"\b(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}\b"#, "<MAC>"),
      (#"\b(?:[0-9a-fA-F]{1,4}:){3,7}[0-9a-fA-F]{1,4}\b"#, "<IPv6>"),
      (
        #"(?:\b[0-9a-fA-F]{1,4})?(?::[0-9a-fA-F]{1,4})*::(?:[0-9a-fA-F]{1,4}(?::[0-9a-fA-F]{1,4})*\b)?"#,
        "<IPv6>"
      ),
      (#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, "<IPv4>"),
    ]
    for (pattern, replacement) in patterns {
      result = result.replacingOccurrences(
        of: pattern, with: replacement, options: .regularExpression)
    }
    return result
  }

  nonisolated private static func modified(_ url: URL) -> Date {
    (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
      ?? .distantPast
  }

  nonisolated private static func fileDate() -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyyMMdd-HHmm"
    return formatter.string(from: Date())
  }

  /// 日志采集限定时长和大小，超限时保留部分文本；仅终止本次启动的子进程。
  nonisolated static func run(
    _ executable: String, _ arguments: [String],
    timeout: TimeInterval? = nil, maximumBytes: Int? = nil
  ) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do { try process.run() } catch { return error.localizedDescription }
    try? pipe.fileHandleForWriting.close()
    let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
    if let timeout {
      DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: deadline)
    }
    defer {
      deadline.cancel()
      try? pipe.fileHandleForReading.close()
    }
    var data = Data()
    var truncated = false
    while let chunk = try? pipe.fileHandleForReading.read(upToCount: 64 * 1024), !chunk.isEmpty {
      if let maximumBytes, chunk.count > maximumBytes - data.count {
        data.append(chunk.prefix(max(0, maximumBytes - data.count)))
        truncated = true
        if process.isRunning { process.terminate() }
        // 输出上限达到后关闭读端，避免子进程仍向满管道写入。
        try? pipe.fileHandleForReading.close()
        break
      }
      data.append(chunk)
    }
    process.waitUntilExit()
    if timeout != nil && process.terminationReason == .uncaughtSignal { truncated = true }
    let text = String(decoding: data, as: UTF8.self)
    return truncated ? text + "\n[XStats: log collection stopped at time or size limit]\n" : text
  }

  /// AppController 启动时读取一次，记下应用启动时间
  static let launchDate = Date()
}
