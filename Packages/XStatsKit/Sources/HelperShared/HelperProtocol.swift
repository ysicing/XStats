// Copyright (c) 2026 GiantAccel, LLC
// XStats modifications Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later AND MIT
// See LICENSE, LICENSING.md and LICENSES/OpenStats-MIT.txt.

import Foundation
import Security

public enum HelperConstants {
  public static let machServiceName = "work.12306.xstats.helper"
  public static let launchdPlistName = "work.12306.xstats.helper.plist"
  public static let appBundleIdentifier = "work.12306.xstats.app"
  /// 第 5 版起强制团队签名；第 6 版新增带跨连接屏障的 Hosts 写入。
  public static let protocolVersion = 6

  public static func isCompatible(version: Int?) -> Bool {
    guard let version else { return false }
    return version >= 5
  }

  public static func supportsHosts(version: Int?) -> Bool {
    guard let version else { return false }
    return version >= 6
  }

  /// 辅助工具对调用方的签名要求：与辅助工具自身同一团队签名的 XStats。
  ///
  /// ad-hoc 签名的开发构建没有团队，此时返回 nil 表示“无法安全鉴权”。不能退化成只校验
  /// bundle identifier：单独的 `identifier` 不含 anchor 约束，任何进程 `codesign -s -`
  /// 伪造同一个 identifier 即可通过校验，进而以 root 驱动 DNS、睡眠、快照与风扇。
  /// 在线升级在 ad-hoc 下同样是直接禁用（见 UpdateController），两处保持一致。
  public static func clientRequirement(teamIdentifier: String?) -> String? {
    guard let teamIdentifier, !teamIdentifier.isEmpty else { return nil }
    return "identifier \"\(appBundleIdentifier)\" and anchor apple generic"
      + " and certificate leaf[subject.OU] = \"\(teamIdentifier)\""
  }
}

public enum CodeSigningInfo {
  /// 当前进程签名所属的 Team ID；ad-hoc 签名时为 nil
  public static func currentTeamIdentifier() -> String? {
    var code: SecCode?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
    var staticCode: SecStaticCode?
    guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
      return nil
    }
    var information: CFDictionary?
    guard
      SecCodeCopySigningInformation(
        staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
      let dictionary = information as? [String: Any]
    else { return nil }
    return dictionary[kSecCodeInfoTeamIdentifier as String] as? String
  }
}

/// 辅助工具以 root 运行，只暴露固定的少量操作，不提供任意命令执行能力。
/// 所有回调中的 `String?` 为错误描述，nil 表示成功。
@objc public protocol XStatsHelperProtocol {
  func protocolVersion(reply: @escaping @Sendable (Int) -> Void)
  func setFanTarget(fan: Int, rpm: Double, reply: @escaping @Sendable (String?) -> Void)
  func setFanAutomatic(fan: Int, reply: @escaping @Sendable (String?) -> Void)
  func resetAllFans(reply: @escaping @Sendable (String?) -> Void)
  func setSleepDisabled(_ disabled: Bool, reply: @escaping @Sendable (String?) -> Void)
  func flushDNSCache(reply: @escaping @Sendable (String?) -> Void)
  func purgeMemory(reply: @escaping @Sendable (String?) -> Void)
  /// 为指定网络服务设置 DNS；`servers` 为空表示恢复自动获取。辅助工具会校验服务名与每个地址
  func setDNSServers(
    service: String, servers: [String], reply: @escaping @Sendable (String?) -> Void)
  /// 删除 Time Machine 本地快照；每个标识都按固定格式校验，逐个执行
  func deleteLocalSnapshots(identifiers: [String], reply: @escaping @Sendable (String?) -> Void)
  /// 屏障轮换代号并返回新代号。旧连接上迟到的写入即使此时才送达也无法执行。
  func hostsGeneration(settling: Bool, reply: @escaping @Sendable (String) -> Void)
  /// 仅允许用当前代号更新系统托管块；回传 0 或稳定的 HostsFileError 错误码。
  func replaceHosts(
    expected: String?, with replacement: String?, generation: String,
    reply: @escaping @Sendable (Int) -> Void)
}

/// 所有客户端共用同一条 FIFO。代号仅在队列上读写，Helper 重启会自然失效旧代号。
@_spi(PrivilegedHelper)
public final class HostsWriteQueue: @unchecked Sendable {
  private let queue = DispatchQueue(label: "work.12306.xstats.helper.hosts")
  private var generation = UUID().uuidString

  public init() {}

  public func generation(settling: Bool, reply: @escaping @Sendable (String) -> Void) {
    queue.async { [self] in
      if settling { generation = UUID().uuidString }
      reply(generation)
    }
  }

  public func write(
    generation expected: String, operation: @escaping @Sendable () throws -> Void,
    reply: @escaping @Sendable (Int) -> Void
  ) {
    queue.async { [self] in
      guard expected == generation else { return reply(HostsFileError.changed.rawValue) }
      do {
        try operation()
        reply(0)
      } catch {
        reply((error as? HostsFileError ?? .writeFailed).rawValue)
      }
    }
  }
}

/// XPC 正常回复、断连与可选截止时间竞争同一 continuation。先完成者释放计时器。
package final class HelperReply<Value: Sendable>: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<Value, Never>?
  private var timer: DispatchSourceTimer?

  package init(_ continuation: CheckedContinuation<Value, Never>) {
    self.continuation = continuation
  }

  package convenience init(
    _ continuation: CheckedContinuation<Value, Never>, deadline: DispatchTime, timeout: Value
  ) {
    self.init(continuation)
    let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
    self.timer = timer
    timer.setEventHandler { self.resume(timeout) }
    timer.schedule(deadline: deadline)
    timer.resume()
  }

  package func resume(_ value: Value) {
    lock.lock()
    let pending = continuation
    continuation = nil
    let timer = self.timer
    self.timer = nil
    lock.unlock()
    timer?.cancel()
    pending?.resume(returning: value)
  }
}

/// 需要管理员权限的系统维护命令。辅助工具与未安装辅助工具时的授权回退共用同一份固定命令
public enum MaintenanceCommand: String, Sendable, CaseIterable {
  case flushDNS, purgeMemory

  public var steps: [(path: String, arguments: [String])] {
    switch self {
    case .flushDNS:
      [("/usr/bin/dscacheutil", ["-flushcache"]), ("/usr/bin/killall", ["-HUP", "mDNSResponder"])]
    case .purgeMemory: [("/usr/sbin/purge", [])]
    }
  }

  public var shellCommand: String {
    steps.map { ([$0.path] + $0.arguments).joined(separator: " ") }.joined(separator: "; ")
  }
}
