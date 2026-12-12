// SPDX-License-Identifier: AGPL-3.0-or-later

import Cleaner
import Foundation
import Localization
import Metrics

/// 报告只接收下列检查产生的数值和枚举。清理预览的 evidence、错误原文和设备标识不能进入分享内容。
struct SystemCheckReport: Sendable {
  struct Reading: Sendable {
    let finding: SystemCheckFinding

    fileprivate init(_ finding: SystemCheckFinding) {
      self.finding = finding
    }
  }

  enum Item: String, CaseIterable, Sendable {
    case capacity, smart, battery, memory, startup, updates
    case helper, networkExtension, screenRecording, dns, publicIP, connectivity, temperature, fans

    var title: String {
      switch self {
      case .capacity: tr("启动磁盘")
      case .smart: "SMART"
      case .battery: tr("电池健康")
      case .memory: tr("内存压力")
      case .startup: tr("启动项")
      case .updates: tr("系统更新（本机记录）")
      case .helper: tr("辅助工具")
      case .networkExtension: tr("网络扩展")
      case .screenRecording: tr("屏幕录制权限")
      case .dns: tr("DNS 服务器")
      case .publicIP: tr("公网 IP")
      case .connectivity: tr("连接质量")
      case .temperature: tr("CPU 温度")
      case .fans: tr("风扇转速")
      }
    }

    fileprivate func result(
      _ status: SystemCheckFinding.Status, _ detail: String, complete: Bool? = nil
    ) -> Reading {
      Reading(
        SystemCheckFinding(
          id: rawValue, title: title, status: status,
          isComplete: complete ?? (status != .unchecked),
          detail: detail))
    }

    var unavailable: Reading { result(.unchecked, tr("不可用")) }
    var disabled: Reading { result(.optional, tr("未启用")) }
    var timedOut: Reading { result(.unchecked, tr("超时")) }
  }

  let findings: [SystemCheckFinding]

  private init(findings: [SystemCheckFinding]) {
    self.findings = findings
  }

  typealias Probe = @Sendable (Item) async throws -> Reading

  @concurrent
  static func collect(
    items: [Item] = Item.allCases, timeout: Duration = .seconds(3), probe: @escaping Probe
  ) async throws -> Self {
    var findings: [SystemCheckFinding] = []
    for item in items {
      try Task.checkCancellation()
      let result = try await check(item, timeout: timeout, probe: probe)
      try Task.checkCancellation()
      findings.append(result.finding)
    }
    return Self(findings: findings)
  }

  /// 同步 IOKit 调用不能强制中断。只取首个结果，超时即取消本项，迟到返回不能阻塞或覆盖后续检查。
  private static func check(_ item: Item, timeout: Duration, probe: @escaping Probe) async throws
    -> Reading
  {
    let (stream, continuation) = AsyncStream<Reading>.makeStream(
      bufferingPolicy: .bufferingOldest(1))
    let work = Task {
      do {
        try Task.checkCancellation()
        let result = try await probe(item)
        if !Task.isCancelled { continuation.yield(result) }
      } catch {
        if !Task.isCancelled { continuation.yield(item.unavailable) }
      }
    }
    let deadline = Task {
      try await Task.sleep(for: timeout)
      continuation.yield(item.timedOut)
    }
    defer {
      continuation.finish()
      work.cancel()
      deadline.cancel()
    }
    var iterator = stream.makeAsyncIterator()
    guard let result = await iterator.next() else { throw CancellationError() }
    return result
  }

  static func capacity(_ disk: DiskUsage?) -> Reading {
    guard let disk, disk.total > 0, disk.available <= disk.total else {
      return Item.capacity.unavailable
    }
    let low = Double(disk.available) / Double(disk.total) < 0.1 || disk.available < 10_000_000_000
    let available = Format.bytes(disk.available, base: .decimal)
    let total = Format.bytes(disk.total, base: .decimal)
    return Item.capacity.result(low ? .attention : .normal, tr("可用 \(available) / 共 \(total)"))
  }

  static func smart(_ disk: DiskHealth?) -> Reading {
    guard let disk else { return Item.smart.unavailable }
    let warning = disk.tone != .success
    let life = (Double(disk.remainingLife) / 100).formatted(.percent.locale(L10n.locale))
    let errors = disk.mediaErrors.formatted(.number.locale(L10n.locale))
    let detail = "\(tr("剩余寿命")) \(life) · \(tr("介质错误")) \(errors)"
    return Item.smart.result(
      warning ? .attention : .normal, warning ? detail + " · " + disk.summary : detail)
  }

  static var noBattery: Reading { Item.battery.result(.notApplicable, tr("未检测到电池")) }

  static func battery(health: Double?, cycles: Int?) -> Reading {
    let validHealth = health.flatMap { (0...1).contains($0) ? $0 : nil }
    let validCycles = cycles.flatMap { $0 >= 0 ? $0 : nil }
    let percentage = validHealth?.formatted(
      .percent.precision(.fractionLength(0...1)).locale(L10n.locale))
    let count = validCycles?.formatted(.number.locale(L10n.locale))
    let warning = validHealth.map { $0 < 0.8 } == true || validCycles.map { $0 >= 1000 } == true
    let complete = percentage != nil && count != nil
    let status: SystemCheckFinding.Status = complete ? .normal : .unchecked
    return Item.battery.result(
      warning ? .attention : status,
      "\(percentage ?? tr("未知")) · \(tr("循环次数")) \(count ?? tr("未知"))", complete: complete)
  }

  static func memory(pressure: MemoryPressure?, swap: UInt64?) -> Reading {
    let status: SystemCheckFinding.Status
    switch pressure {
    case .critical, .warning: status = .attention
    case .normal: status = swap == nil ? .unchecked : .normal
    case nil: status = .unchecked
    }
    return Item.memory.result(
      status,
      "\(pressure?.title ?? tr("未知")) · \(tr("交换区")) \(swap.map { Format.bytes($0) } ?? tr("未知"))",
      complete: pressure != nil && swap != nil)
  }

  static func startup(_ items: [LaunchItem]) throws -> Reading {
    var agents = 0
    var invalid = 0
    for item in items {
      try Task.checkCancellation()
      if item.scope != .system { agents += 1 }
      if item.configurationIssue != nil { invalid += 1 }
    }
    let services = items.count - agents
    let detail = tr(
      "后台代理 \(agents.formatted(.number.locale(L10n.locale))) · 系统服务 \(services.formatted(.number.locale(L10n.locale)))"
    )
    guard invalid > 0 else { return Item.startup.result(.normal, detail) }
    return Item.startup.result(
      .attention, detail + " · " + tr("\(invalid.formatted(.number.locale(L10n.locale))) 项失败"))
  }

  static func updates(count: Int?) -> Reading {
    guard let count, count >= 0 else { return Item.updates.unavailable }
    return Item.updates.result(
      count > 0 ? .attention : .normal, tr("\(count.formatted(.number.locale(L10n.locale))) 项"))
  }

  static func helper(_ status: HelperClient.Status) -> Reading {
    switch status {
    case .enabled: Item.helper.result(.normal, tr("已启用"))
    case .notInstalled: Item.helper.result(.optional, tr("未安装"))
    case .requiresApproval: Item.helper.result(.attention, tr("等待批准"))
    case .unavailable: Item.helper.unavailable
    }
  }

  static var unsupportedExtension: Reading {
    Item.networkExtension.result(.notApplicable, tr("需要 macOS 15 或更新版本"))
  }

  static var missingExtension: Reading { Item.networkExtension.result(.optional, tr("未安装")) }

  static func networkExtension(
    _ status: NetworkMonitorController.Status, needsApproval: Bool,
    filterEnabled: Bool?
  ) -> Reading {
    if status == .needsApproval || needsApproval {
      return Item.networkExtension.result(.attention, tr("等待系统授权"))
    }
    switch status {
    case .running: return Item.networkExtension.result(.normal, tr("已启用"))
    case .restartRequired: return Item.networkExtension.result(.attention, tr("需要重启系统"))
    case .starting: return Item.networkExtension.result(.optional, tr("正在启用…"))
    case .idle:
      guard let filterEnabled else { return Item.networkExtension.unavailable }
      return filterEnabled
        ? Item.networkExtension.result(.normal, tr("已启用")) : Item.networkExtension.disabled
    default: return Item.networkExtension.unavailable
    }
  }

  static func screenRecording(allowed: Bool) -> Reading {
    Item.screenRecording.result(allowed ? .normal : .optional, allowed ? tr("已授权") : tr("未授权"))
  }

  static func dns(_ servers: [String]) -> Reading {
    guard !servers.isEmpty else { return Item.dns.unavailable }
    return Item.dns.result(.normal, servers.count.formatted(.number.locale(L10n.locale)))
  }

  static func publicIP(_ addresses: PublicAddresses) -> Reading {
    var families = [String]()
    if let ip = addresses.ipv4, ConnectivityProbe.numericAddress(ip) != nil {
      families.append("IPv4")
    }
    if let ip = addresses.ipv6, ConnectivityProbe.numericAddress(ip) != nil {
      families.append("IPv6")
    }
    guard !families.isEmpty else { return Item.publicIP.unavailable }
    return Item.publicIP.result(.normal, families.joined(separator: " / "))
  }

  static func connectivity(_ latency: Double?) -> Reading {
    guard let latency, latency.isFinite, latency >= 0 else { return Item.connectivity.unavailable }
    let ms = latency.formatted(.number.precision(.fractionLength(0...1)).locale(L10n.locale))
    return Item.connectivity.result(latency >= 200 ? .attention : .normal, "ICMP · \(ms) ms")
  }

  static func temperature(_ celsius: Double?, threshold: Int, fahrenheit: Bool) -> Reading {
    guard let celsius, celsius.isFinite else { return Item.temperature.unavailable }
    let value = fahrenheit ? celsius * 1.8 + 32 : celsius
    let degrees = value.formatted(.number.precision(.fractionLength(0...1)).locale(L10n.locale))
    return Item.temperature.result(
      celsius >= Double(threshold) ? .attention : .normal, degrees + (fahrenheit ? " °F" : " °C"))
  }

  static func fans(_ readings: SensorReadings?) -> Reading {
    guard let readings else { return Item.fans.unavailable }
    if readings.fanCount == 0 { return Item.fans.result(.notApplicable, tr("未检测到风扇")) }
    let speeds = readings.fans.map(\.current).filter { $0.isFinite && $0 >= 0 }
    guard !speeds.isEmpty else { return Item.fans.unavailable }
    let detail =
      speeds.map { $0.formatted(.number.precision(.fractionLength(0)).locale(L10n.locale)) }
      .joined(separator: " / ") + " RPM"
    return Item.fans.result(readings.fanCount == speeds.count ? .normal : .unchecked, detail)
  }
}
