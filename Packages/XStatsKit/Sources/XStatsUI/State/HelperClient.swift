// Copyright (c) 2026 GiantAccel, LLC
// XStats modifications Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later AND MIT
// See LICENSE, LICENSING.md and LICENSES/OpenStats-MIT.txt.

import Foundation
import HelperShared
import Localization
import Observation
import ServiceManagement

/// 与 root 辅助工具的连接。安装通过 SMAppService.daemon，用户需在“登录项”中批准一次。
@MainActor
@Observable
public final class HelperClient {
  public enum Status: Equatable, Sendable {
    case notInstalled
    case requiresApproval
    case enabled
    case unavailable(String)

    var title: String {
      switch self {
      case .notInstalled: tr("未安装")
      case .requiresApproval: tr("等待批准")
      case .enabled: tr("已启用")
      case .unavailable: tr("不可用")
      }
    }
  }

  public private(set) var status: Status = .notInstalled
  public private(set) var isWorking = false
  public private(set) var lastError: String?
  /// 正在运行的辅助工具比应用旧：登记的是另一份应用包里的辅助工具，或替换应用后旧进程还没退出
  public private(set) var isOutdated = false
  public private(set) var isResolvingIdentity = false

  /// 连接中断后重新连上时回调，用于重新下发风扇 / 防休眠状态
  @ObservationIgnored var onReconnect: (() -> Void)?

  @ObservationIgnored private var connection: NSXPCConnection?
  @ObservationIgnored private let service: any HelperRegistration
  @ObservationIgnored private var teamIdentifier: String?
  @ObservationIgnored private var identityTask: Task<String?, Never>?
  @ObservationIgnored private let versionProbe: (@MainActor () async -> Int?)?
  private var isCheckingVersion = false
  private var verifiedVersion: Int?
  private var hasVerifiedConnection: Bool { HelperConstants.isCompatible(version: verifiedVersion) }
  private var hasInstallationError = false

  public convenience init() {
    self.init(
      service: SystemHelperRegistration(),
      readTeamIdentifier: { CodeSigningInfo.currentTeamIdentifier() })
  }

  convenience init(
    service: any HelperRegistration, readTeamIdentifier: @escaping @Sendable () -> String?,
    versionProbe: (@MainActor () async -> Int?)? = nil
  ) {
    self.init(teamIdentifier: nil, service: service, versionProbe: versionProbe)
    isResolvingIdentity = true
    // 读取带时间戳的签名会触发证书信任评估；启动和 SwiftUI 布局都不能同步执行。
    // 所有调用共享一次读取，完成前不能把“尚未读取”误判为 ad-hoc 并注销服务。
    identityTask = Task.detached(priority: .utility) { readTeamIdentifier() }
  }

  init(
    teamIdentifier: String?, service: any HelperRegistration,
    versionProbe: (@MainActor () async -> Int?)? = nil
  ) {
    self.teamIdentifier = teamIdentifier
    self.service = service
    self.versionProbe = versionProbe
  }

  public var canInstall: Bool {
    !isResolvingIdentity && HelperConstants.clientRequirement(teamIdentifier: teamIdentifier) != nil
  }
  public var isReady: Bool {
    canInstall && status == .enabled && hasVerifiedConnection && !isOutdated && !isWorking
      && !isCheckingVersion
  }
  public var canWriteHosts: Bool {
    isReady && HelperConstants.supportsHosts(version: verifiedVersion)
  }
  static var signingMessage: String {
    L10n.helperSigningMessage
  }

  static var outdatedMessage: String { tr("辅助工具版本比应用旧，部分功能可能无法使用，请重新安装一次（需要管理员授权）。") }

  /// 未安装、待批准或版本过旧，需要用户处理
  var needsAttention: Bool { !isReady || isOutdated }

  public func refreshStatus() {
    guard !isResolvingIdentity else {
      Task { await verifyVersion() }
      return
    }
    guard canInstall else {
      verifiedVersion = nil
      status = .unavailable(Self.signingMessage)
      return
    }
    switch service.status {
    case .enabled: status = .enabled
    case .requiresApproval: status = .requiresApproval
    case .notRegistered: status = .notInstalled
    case .notFound:
      // 首次注册前系统同样返回 notFound，需结合包内文件判断
      let plist = Bundle.main.bundleURL
        .appendingPathComponent(
          "Contents/Library/LaunchDaemons/\(HelperConstants.launchdPlistName)")
      status =
        FileManager.default.fileExists(atPath: plist.path)
        ? .notInstalled
        : .unavailable(tr("应用包内未找到辅助工具，请使用完整构建的 XStats.app"))
    @unknown default: status = .unavailable(tr("未知状态"))
    }
    if status != .enabled { verifiedVersion = nil }
    if status == .enabled, !hasVerifiedConnection || hasInstallationError,
      !isCheckingVersion, !isWorking, !isOutdated
    {
      Task {
        guard !hasVerifiedConnection || hasInstallationError, !isOutdated else { return }
        await verifyVersion()
      }
    }
  }

  public func install() {
    guard !isResolvingIdentity else { return }
    guard canInstall, !isWorking else {
      if !canInstall {
        status = .unavailable(Self.signingMessage)
        lastError = Self.signingMessage
      }
      return
    }
    isWorking = true
    defer { isWorking = false }
    lastError = nil
    hasInstallationError = false
    do {
      try service.register()
      // 新注册的服务需要重新核对。清除旧标记，避免握手超时后刷新状态时跳过重试。
      isOutdated = false
    } catch {
      hasInstallationError = true
      lastError = tr("安装失败：\(error.localizedDescription)")
      Log.helper.error("安装失败：\(String(error.localizedDescription.prefix(500)), privacy: .private)")
    }
    refreshStatus()
    if status == .requiresApproval {
      SMAppService.openSystemSettingsLoginItems()
    } else if status == .enabled, !isCheckingVersion {
      Task { await verifyVersion() }
    }
  }

  public func uninstall() async {
    isWorking = true
    defer { isWorking = false }
    lastError = nil
    hasInstallationError = false
    connection?.invalidate()
    connection = nil
    verifiedVersion = nil
    do {
      // 使用回调版本：不把非 Sendable 的 SMAppService 跨隔离域传递
      try await service.unregister()
    } catch {
      lastError = tr("卸载失败：\(error.localizedDescription)")
      Log.helper.error("卸载失败：\(String(error.localizedDescription.prefix(500)), privacy: .private)")
    }
    refreshStatus()
  }

  /// 卸载后重新登记，让 launchd 运行当前应用包里的辅助工具
  public func reinstall() async {
    guard !isWorking else { return }
    await uninstall()
    guard lastError == nil, canInstall else { return }
    install()
    await verifyVersion(allowRestart: false)
  }

  /// 注册状态不等于可安全调用。版本 5 之前必须注销旧服务，再注册并核对当前版本。
  func verifyVersion(allowRestart: Bool = true) async {
    await resolveSigningIdentity()
    guard !isCheckingVersion, !isWorking else { return }
    isCheckingVersion = true
    defer { isCheckingVersion = false }
    // 没有团队签名时不连接旧 daemon，注销已注册服务以关闭旧的宽松鉴权进程。
    guard canInstall else {
      if service.status == .enabled || service.status == .requiresApproval { await uninstall() }
      refreshStatus()
      return
    }
    guard let version = await probeVersionForVerification() else { return }
    guard !HelperConstants.isCompatible(version: version) else {
      isOutdated = false
      // 注册可能曾失败，但用户批准后服务已恢复；只在握手成功后移除过期错误。
      if hasInstallationError {
        lastError = nil
        hasInstallationError = false
      }
      return
    }
    isOutdated = true
    connection?.invalidate()
    connection = nil
    // 不能等待旧进程“自行空闲退出”：其他连接可能一直让它存活。
    // 注销失败时保留过期状态，禁止后续特权调用，也不继续注册。
    await uninstall()
    guard lastError == nil, allowRestart else { return }
    install()
    guard lastError == nil, service.status == .enabled else { return }
    if let version = await probeVersionForVerification() {
      isOutdated = !HelperConstants.isCompatible(version: version)
    }
  }

  private func probeVersionForVerification() async -> Int? {
    do {
      return try await readRemoteProtocolVersion()
    } catch {
      verifiedVersion = nil
      // 超时可能是临时无响应，留待下次握手。其他失败时为已启用的服务保留重新安装入口。
      if (error as? HostsFileError) != .timeout {
        isOutdated = service.status == .enabled
      }
      return nil
    }
  }

  private func resolveSigningIdentity() async {
    guard let identityTask else { return }
    teamIdentifier = await identityTask.value
    self.identityTask = nil
    isResolvingIdentity = false
  }

  public func openLoginItemsSettings() {
    SMAppService.openSystemSettingsLoginItems()
  }

  // MARK: 远程调用

  func setFanTarget(fan: Int, rpm: Double) async -> String? {
    await call { proxy, reply in proxy.setFanTarget(fan: fan, rpm: rpm, reply: reply) }
  }

  func setFanAutomatic(fan: Int) async -> String? {
    await call { proxy, reply in proxy.setFanAutomatic(fan: fan, reply: reply) }
  }

  func resetAllFans() async -> String? {
    await call { proxy, reply in proxy.resetAllFans(reply: reply) }
  }

  func setSleepDisabled(_ disabled: Bool) async -> String? {
    // Helper 的状态队列还处理风扇写入，给排队与 pmset 自身的执行时限留出余量。
    await call(replyTimeout: .seconds(30)) { proxy, reply in
      proxy.setSleepDisabled(disabled, reply: reply)
    }
  }

  func run(_ command: MaintenanceCommand) async -> String? {
    switch command {
    case .flushDNS: await call { proxy, reply in proxy.flushDNSCache(reply: reply) }
    case .purgeMemory: await call { proxy, reply in proxy.purgeMemory(reply: reply) }
    }
  }

  func setDNSServers(service: String, servers: [String]) async -> String? {
    await call { proxy, reply in
      proxy.setDNSServers(service: service, servers: servers, reply: reply)
    }
  }

  func deleteLocalSnapshots(identifiers: [String]) async -> String? {
    await call { proxy, reply in proxy.deleteLocalSnapshots(identifiers: identifiers, reply: reply)
    }
  }

  public func replaceHosts(expected: String?, with replacement: String?) async throws {
    guard (expected?.utf8.count ?? 0) <= HostsFile.managedByteLimit,
      (replacement?.utf8.count ?? 0) <= HostsFile.managedByteLimit
    else { throw HostsFileError.tooLarge }
    let channel = try await hostsConnection()
    let generation = try await hostsGeneration(on: channel, settling: false)
    try Task.checkCancellation()
    guard connection === channel, service.status == .enabled, !isWorking else {
      throw HostsFileError.helperUnavailable
    }
    // 从发送这一刻起，超时或断连都不能证明磁盘没有提交。
    let code = await withCheckedContinuation { (continuation: CheckedContinuation<Int, Never>) in
      let once = HelperReply(
        continuation, deadline: .now() + .seconds(10),
        timeout: HostsFileError.writeUncertain.rawValue)
      let proxy =
        channel.remoteObjectProxyWithErrorHandler { _ in
          once.resume(HostsFileError.writeUncertain.rawValue)
        } as? XStatsHelperProtocol
      guard let proxy else { return once.resume(HostsFileError.connectionFailed.rawValue) }
      proxy.replaceHosts(expected: expected, with: replacement, generation: generation) {
        once.resume($0)
      }
    }
    guard code == 0 else { throw HostsFileError(rawValue: code) ?? .writeUncertain }
  }

  /// 返回时，以前已入队的写入均已结束，旧连接上仍在路上的写入代号均已作废。
  public func settleHosts() async throws {
    let channel = try await hostsConnection()
    _ = try await hostsGeneration(on: channel, settling: true)
  }

  private func hostsConnection() async throws -> NSXPCConnection {
    await resolveSigningIdentity()
    refreshStatus()
    guard canInstall, status == .enabled, !isWorking else { throw HostsFileError.helperUnavailable }
    let handshake = try await versionHandshake()
    guard HelperConstants.supportsHosts(version: handshake.version) else {
      throw HostsFileError.helperOutdated
    }
    guard let channel = handshake.connection, connection === channel, service.status == .enabled,
      !isWorking
    else { throw HostsFileError.helperUnavailable }
    return channel
  }

  private func hostsGeneration(on channel: NSXPCConnection, settling: Bool) async throws -> String {
    let result = await withCheckedContinuation {
      (continuation: CheckedContinuation<Result<String, HostsFileError>, Never>) in
      let once = HelperReply(
        continuation, deadline: .now() + .seconds(5), timeout: .failure(.timeout))
      let proxy =
        channel.remoteObjectProxyWithErrorHandler { _ in
          once.resume(.failure(.connectionFailed))
        } as? XStatsHelperProtocol
      guard let proxy else { return once.resume(.failure(.connectionFailed)) }
      proxy.hostsGeneration(settling: settling) { value in
        guard UUID(uuidString: value) != nil else {
          return once.resume(.failure(.connectionFailed))
        }
        once.resume(.success(value))
      }
    }
    return try result.get()
  }

  /// 已安装的辅助工具的协议版本；旧版本不认识新增的方法，调用前先确认
  func remoteProtocolVersion() async -> Int? {
    try? await readRemoteProtocolVersion()
  }

  private func readRemoteProtocolVersion() async throws -> Int {
    await resolveSigningIdentity()
    refreshStatus()
    guard canInstall, status == .enabled else { throw HostsFileError.helperUnavailable }
    return try await versionHandshake().version
  }

  private func versionHandshake() async throws -> (connection: NSXPCConnection?, version: Int) {
    let channel = versionProbe == nil ? ensureConnection() : nil
    let result = await withCheckedContinuation {
      (continuation: CheckedContinuation<Result<Int, HostsFileError>, Never>) in
      let once = HelperReply(
        continuation, deadline: .now() + .seconds(3), timeout: .failure(.timeout))
      if let versionProbe {
        Task { @MainActor in
          if let version = await versionProbe() {
            once.resume(.success(version))
          } else {
            once.resume(.failure(.connectionFailed))
          }
        }
        return
      }
      let proxy =
        channel?.remoteObjectProxyWithErrorHandler { _ in
          once.resume(.failure(.connectionFailed))
        } as? XStatsHelperProtocol
      guard let proxy else { return once.resume(.failure(.connectionFailed)) }
      proxy.protocolVersion { once.resume(.success($0)) }
    }
    guard connection === channel else { throw HostsFileError.connectionFailed }
    verifiedVersion = try? result.get()
    return (channel, try result.get())
  }

  /// 退出应用时使用：同步恢复风扇与睡眠设置。
  ///
  /// 在主线程上阻塞，因此总等待时间设上限；每一步互相独立——取代理失败只跳过当前这步，
  /// 不能提前 return，否则第一步失败就会连带跳过“恢复睡眠设置”，让 Mac 保持禁止睡眠。
  func restoreDefaultsSynchronously() {
    guard isReady else { return }
    let connection = ensureConnection()
    let steps: [(XStatsHelperProtocol, @escaping @Sendable (String?) -> Void) -> Void] = [
      { proxy, reply in proxy.resetAllFans(reply: reply) },
      { proxy, reply in proxy.setSleepDisabled(false, reply: reply) },
    ]
    let deadline = DispatchTime.now() + Self.restoreBudget
    for step in steps {
      let semaphore = DispatchSemaphore(value: 0)
      guard
        let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in semaphore.signal() })
          as? XStatsHelperProtocol
      else { continue }
      step(proxy) { _ in semaphore.signal() }
      _ = semaphore.wait(timeout: deadline)
    }
  }

  /// 退出时为恢复操作预留的总时长；辅助工具无响应时不让退出卡住超过这个值
  private static let restoreBudget: DispatchTimeInterval = .milliseconds(1500)

  private func call(
    replyTimeout: DispatchTimeInterval? = nil,
    _ body: (XStatsHelperProtocol, @escaping @Sendable (String?) -> Void) -> Void
  ) async -> String? {
    await resolveSigningIdentity()
    refreshStatus()
    if canInstall { await verifyVersion() }
    guard isReady else { return tr("辅助工具未启用") }
    let connection = ensureConnection()
    return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
      let once =
        if let replyTimeout {
          ResumeOnce(
            continuation, deadline: .now() + replyTimeout,
            timeout: tr("无法连接辅助工具：\(tr("超时"))"))
        } else {
          ResumeOnce(continuation)
        }
      let proxy =
        connection.remoteObjectProxyWithErrorHandler { error in
          Log.helper.error(
            "XPC 调用失败：\(String(error.localizedDescription.prefix(500)), privacy: .private)")
          once.resume(tr("无法连接辅助工具：\(error.localizedDescription)"))
        } as? XStatsHelperProtocol
      guard let proxy else {
        once.resume(tr("无法连接辅助工具"))
        return
      }
      body(proxy) { once.resume($0) }
    }
  }

  private func ensureConnection() -> NSXPCConnection {
    if let connection { return connection }
    let connection = NSXPCConnection(
      machServiceName: HelperConstants.machServiceName, options: .privileged)
    connection.remoteObjectInterface = NSXPCInterface(with: XStatsHelperProtocol.self)
    connection.interruptionHandler = { [weak self, weak connection] in
      Task { @MainActor in
        guard let self, self.connection === connection else { return }
        self.verifiedVersion = nil
        await self.verifyVersion()
        if self.isReady { self.onReconnect?() }
      }
    }
    connection.invalidationHandler = { [weak self, weak connection] in
      Task { @MainActor in
        guard let self, self.connection === connection else { return }
        self.connection = nil
        self.verifiedVersion = nil
      }
    }
    connection.resume()
    self.connection = connection
    return connection
  }
}

private typealias ResumeOnce = HelperReply<String?>
