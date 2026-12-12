// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import CryptoKit
import Localization
import Observation
import OSLog
import Security

@MainActor @Observable
final class SyncService {
  private(set) var enabled: Bool
  private(set) var intervalMinutes: Int
  private(set) var preferences: SyncPreferences?
  @ObservationIgnored private var clients: [any SyncClient] = []
  @ObservationIgnored private let preferenceStore: SyncPreferences?
  @ObservationIgnored private var preparedScope: String?
  @ObservationIgnored private var localKey: SymmetricKey?
  private var sessionAvailable = false
  var active: Bool {
    enabled && sessionAvailable
  }
  private(set) var syncMode: SyncMode?
  var syncing: Bool { syncMode != nil }
  enum SyncMessage {
    case text(String)
    case downloadRequested
    case completed

    func description(automaticRetry: Bool) -> String {
      switch self {
      case .downloadRequested:
        automaticRetry
          ? tr("已请求下载同步文件，XStats 会自动重试。")
          : tr("已请求下载同步文件，请稍后重试。")
      case .text(let text): text
      case .completed: tr("本轮同步完成")
      }
    }
  }
  private var lastMessage: SyncMessage?
  private var lastResult: (finishedAt: Date, message: SyncMessage)?
  var lastResultAt: Date? { lastResult?.finishedAt }
  var message: String? {
    let status = lastMessage ?? lastResult?.message
    if case .completed = status, needsSettingsReview { return tr("等待确认设置差异") }
    return status?.description(automaticRetry: intervalMinutes > 0)
  }
  var needsSettingsReview: Bool {
    guard let preferences else { return false }
    return preferences.firstChoice != nil || !preferences.conflicts.isEmpty
  }
  private(set) var removingDevice = false
  var canRemoveDevice: Bool { active && !syncing && !changingKey && !removingDevice }
  let deviceID: UUID
  private let defaults: UserDefaults
  private let repository: (any SyncRepository)?
  @ObservationIgnored private var dataset: SyncDataset?
  private let keys: SyncKeyStore
  private let sharedKeys: SyncSharedKeys?
  private static let importedKeyFingerprint = "activity.sync.importedKeyFingerprint"
  private(set) var changingKey = false
  @ObservationIgnored private var generation = UUID()
  @ObservationIgnored private var timer: Task<Void, Never>?
  @ObservationIgnored private var worker: Task<Void, Never>?
  @ObservationIgnored private var requestedSync = false
  @ObservationIgnored private var retrying = false
  /// 上一轮自动同步结束的时间；唤醒或解锁后据此只等待剩余间隔，不立即重新同步。
  /// ContinuousClock 在系统睡眠期间继续计时，长时间睡眠后会按到期处理。
  @ObservationIgnored private var lastFinished: ContinuousClock.Instant?
  /// 连续失败轮数；断网或服务不可用时按指数放宽间隔，最长 60 分钟。
  @ObservationIgnored private var failureStreak = 0
  private let logger = Logger(subsystem: "work.12306.xstats", category: "Sync")

  init(
    deviceID deviceIDOverride: UUID? = nil, defaults: UserDefaults,
    repository: (any SyncRepository)? = nil, settings: AppSettings? = nil,
    deviceName: String? = nil, sharedKeys: SyncSharedKeys? = nil
  ) {
    let deviceIDKey = "activity.deviceID"
    let deviceID: UUID
    if let supplied = deviceIDOverride {
      deviceID = supplied
    } else if let existing = defaults.string(forKey: deviceIDKey).flatMap(UUID.init(uuidString:)) {
      deviceID = existing
    } else {
      deviceID = UUID()
      defaults.set(deviceID.uuidString, forKey: deviceIDKey)
    }
    self.deviceID = deviceID
    self.defaults = defaults
    self.repository = repository
    self.sharedKeys =
      sharedKeys ?? (defaults === UserDefaults.standard ? SyncSharedKeys.available : nil)
    preferenceStore = settings.map {
      SyncPreferences(settings: $0, deviceID: deviceID, deviceName: deviceName, defaults: defaults)
    }
    keys = SyncKeyStore(persistent: defaults === UserDefaults.standard)
    let savedProvider = defaults.string(forKey: "activity.sync.provider")
    let hadLegacyDestination = savedProvider == "webDAV" || savedProvider == "googleDrive"
    enabled = !hadLegacyDestination && defaults.bool(forKey: "sync.enabled")
    let minutes = defaults.object(forKey: "sync.intervalMinutes") as? Int
    intervalMinutes = minutes.flatMap { [0, 5, 10, 30, 60].contains($0) ? $0 : nil } ?? 10
    if hadLegacyDestination {
      // 旧目标的开启状态不能直接用于 iCloud。清除目标标记后，用户可重新开启同步。
      defaults.set(false, forKey: "sync.enabled")
      if defaults === UserDefaults.standard {
        // 原 activity. 账户名由旧地址和用户名派生。此服务只存放 XStats 的 WebDAV 密码。
        let query: [String: Any] = [
          kSecClass as String: kSecClassGenericPassword,
          kSecAttrService as String: "work.12306.xstats.webdav",
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
          logger.notice("Could not remove legacy sync credentials (status: \(status))")
        }
      }
      defaults.removeObject(forKey: "activity.sync.provider")
    }
    preferenceStore?.onNeedsSync = { [weak self] in self?.preferenceRequest() }
  }

  deinit {
    timer?.cancel()
    worker?.cancel()
  }

  func register(_ client: any SyncClient) {
    clients.append(client)
  }

  func setSessionAvailable(_ available: Bool, clientParticipationChanged: Bool = false) {
    guard sessionAvailable != available || clientParticipationChanged else { return }
    // 仅会话可用性变化（锁屏、休眠、唤醒）时保留上次完成时间，恢复后只等待剩余间隔。
    sessionAvailable = available
    restart(keepingSchedule: !clientParticipationChanged)
    if available, enabled, preferences == nil, preferenceStore != nil,
      SyncPreferences.hasSavedState(scope, deviceID: deviceID, defaults: defaults)
    {
      Task { await preparePreferences() }
    }
  }

  func setEnabled(_ value: Bool) {
    guard enabled != value else { return }
    if !value { defaults.set(true, forKey: "sync.revoke." + scope) }
    enabled = value
    defaults.set(value, forKey: "sync.enabled")
    restart()
    if !value {
      for client in clients { client.syncDidDisable() }
      do { try revokePendingPreferences() } catch {
        lastMessage = .text(tr("无法更改设置同步"))
      }
    }
    if value, preferenceStore != nil, preferences == nil {
      Task { await preparePreferences() }
    }
  }

  func setIntervalMinutes(_ value: Int) {
    guard [0, 5, 10, 30, 60].contains(value), intervalMinutes != value else { return }
    intervalMinutes = value
    defaults.set(value, forKey: "sync.intervalMinutes")
    timer?.cancel()
    timer = nil
    if value == 0, syncMode == .automatic {
      restart()
    } else if worker == nil {
      schedule()
    }
  }

  func clientDidRequestSync() {
    startSync(.automatic)
  }

  func syncNow() {
    startSync(.manual)
  }

  let destinationID = "iCloud"

  private var scope: String {
    let id = destinationID
    return id + (defaults.string(forKey: "sync.scope." + id) ?? "")
  }

  func preparePreferences() async {
    do {
      try await loadPreferences()
      if active, worker == nil, timer == nil { startSync(.automatic) }
    } catch {
      if !Task.isCancelled { lastMessage = .text(tr("无法读取或保存活动密钥，请检查钥匙串")) }
    }
  }

  private func loadPreferences() async throws {
    let id = scope
    guard let preferenceStore else { return }
    if preparedScope == id {
      try revokePendingPreferences()
      return
    }
    if localKey == nil {
      let persistent = defaults === UserDefaults.standard
      let key = try await Task.detached {
        persistent
          ? try SyncKeys.preferencesKey(createIfMissing: true) : SymmetricKey(size: .bits256)
      }.value
      if localKey == nil { localKey = key }
    }
    try Task.checkCancellation()
    guard id == scope, let localKey else { throw CancellationError() }
    guard preparedScope != id else { return }
    try preferenceStore.selectDestination(id, key: localKey)
    preparedScope = id
    preferences = preferenceStore
    try revokePendingPreferences()
  }

  private func revokePendingPreferences() throws {
    let key = "sync.revoke." + scope
    guard defaults.bool(forKey: key), let preferences else { return }
    try preferences.cancel()
    defaults.removeObject(forKey: key)
  }

  private func preferenceRequest() {
    // 用户确认首轮设置或解决冲突时立即交换；仅手动模式不启动后续定时轮询。
    generation = UUID()
    worker?.cancel()
    timer?.cancel()
    timer = nil
    requestedSync = preferences?.wantsSync == true
    if worker == nil, !removingDevice {
      if requestedSync {
        requestedSync = false
        startSync(.manual, clientMode: .automatic)
      } else {
        schedule()
      }
    }
  }

  private func synchronize(
    _ dataset: SyncDataset, repository: any SyncRepository,
    mode: SyncMode, clientMode: SyncMode, ticket: UUID
  ) async throws {
    try checkRound(ticket)
    let authenticate: @Sendable () async throws -> SyncRound = { [deviceID] in
      try await dataset.authenticate(device: deviceID, repository: repository)
    }
    var clientFailure: (any Error)?
    for client in clients where client.participatesInSync {
      let separateFailure = client.reportsFailureSeparately
      do {
        try await client.synchronize(
          mode: separateFailure ? mode : clientMode, ticket: ticket, authenticate: authenticate)
      } catch {
        if !separateFailure { clientFailure = error }
      }
      try checkRound(ticket)
    }

    // 未参与业务同步的设备也要登记本轮时间，独立同步项的失败由其自身呈现。
    let syncedAt: Date? = clientFailure == nil ? .now : nil
    try await loadPreferences()
    try checkRound(ticket)
    if let preferences {
      let verified = try await dataset.exchangeMetadata(
        device: deviceID, repository: repository
      ) { documents, identifier in
        try await self.prepareMetadata(
          documents, identifier: identifier, syncedAt: syncedAt, mode: mode, ticket: ticket)
      }
      try checkRound(ticket)
      if let verified { try preferences.didPublish(verified) }
    }
    if let clientFailure { throw clientFailure }
  }

  func checkRound(_ ticket: UUID) throws {
    try Task.checkCancellation()
    guard ticket == generation else { throw CancellationError() }
  }

  private func prepareMetadata(
    _ documents: [UUID: Data], identifier: String, syncedAt: Date?, mode: SyncMode,
    ticket: UUID
  ) async throws -> Data? {
    try checkRound(ticket)
    let markerKey = "sync.marker." + destinationID
    if let previous = defaults.string(forKey: markerKey), previous != identifier {
      defaults.set("." + identifier, forKey: "sync.scope." + destinationID)
      clearPreferences()
      try await loadPreferences()
    }
    defaults.set(identifier, forKey: markerKey)
    guard generation == ticket else { throw CancellationError() }
    return try preferences?.prepare(
      documents, syncedAt: syncedAt,
      minimumStatusInterval: mode == .automatic ? 3_600 : 0)
  }

  private func clearPreferences() {
    preferenceStore?.clearDestination()
    preparedScope = nil
    preferences = nil
  }

  func recoveryCode() async throws -> String {
    if let key = await dataset?.authenticatedKey { return SyncKeys.recoveryCode(for: key) }
    return try await SyncKeys.recoveryCode(for: keys.key())
  }

  func importRecoveryCode(_ code: String, confirmExisting: Bool = false) async throws {
    let imported = try SyncKeys.decode(code)
    guard !changingKey, !removingDevice else { throw SyncKeys.Failure.unavailable }
    changingKey = true
    if !confirmExisting {
      do {
        let activeKey = await dataset?.authenticatedKey
        let sharedKey = try sharedKeys?.read("default")
        if [activeKey, sharedKey].contains(where: { $0 != nil && $0 != imported }) {
          throw SyncKeys.Failure.replacementRequired
        }
      } catch {
        changingKey = false
        throw error
      }
    }
    restart()
    await worker?.value
    defer {
      changingKey = false
      restart()
    }
    try await keys.replace(with: code, confirmExisting: confirmExisting)
    // 先保存本机导入意图。即使共享钥匙串暂时写入失败或应用重启，也不能回退到旧密钥。
    defaults.set(
      imported.withUnsafeBytes { SyncCipher.checksum(Data($0)) },
      forKey: Self.importedKeyFingerprint)
    dataset = nil
    for client in clients { client.syncDatasetDidChange() }
    do {
      try sharedKeys?.replace("default", imported)
    } catch {
      throw SyncKeys.Failure.sharedKeyUnavailable
    }
  }

  func cancelManualSync() {
    guard syncMode == .manual else { return }
    defaults.set(true, forKey: "sync.revoke." + scope)
    do { try revokePendingPreferences() } catch {
      lastMessage = .text(tr("无法更改设置同步"))
    }
    worker?.cancel()
  }

  func removeDevice(_ id: UUID) async throws {
    guard id != deviceID else { throw SyncFailure.cannotRemoveLocalDevice }
    guard canRemoveDevice, let preferences else { throw SyncFailure.busy }
    guard preferences.devices.contains(where: { $0.id == id }) else { return }
    guard let dataset = defaults.string(forKey: "sync.marker." + destinationID) else {
      throw SyncFailure.authenticationFailed
    }
    // 删除与同步共用目标和数据集。远端提交后先更新加密快照，再恢复调度。
    removingDevice = true
    timer?.cancel()
    timer = nil
    defer {
      removingDevice = false
      if requestedSync {
        requestedSync = false
        startSync(.manual, clientMode: .automatic)
      } else if lastFinished == nil, active, intervalMinutes > 0 {
        startSync(.automatic)
      } else {
        schedule()
      }
    }
    do {
      let syncDataset = try await currentDataset()
      let repository = try roundRepository()
      try await syncDataset.removeDevice(
        id, localDeviceID: deviceID, dataset: dataset, repository: repository)
      try preferences.forgetDevice(id)
      logger.info("Removed a synchronization device")
    } catch {
      logger.notice("Could not remove a synchronization device")
      throw error
    }
  }

  func deviceRemovalHint(for error: any Error) -> String? {
    troubleshootingMessage(for: error)?.description(automaticRetry: false)
  }

  func troubleshootingMessage(for error: any Error) -> SyncMessage? {
    switch error {
    case is SyncKeys.Failure:
      return .text(tr("无法读取或保存活动密钥，请检查钥匙串"))
    case SyncFailure.keyPending:
      return .text(tr("正在等待 iCloud 钥匙串同步密钥。也可在同步设置中导入恢复密钥。"))
    case SyncFailure.authenticationFailed:
      return .text(tr("无法验证同步数据，请核对恢复密钥。"))
    case SyncFailure.cloudUnavailable:
      return .text(tr("暂时无法访问 iCloud 云盘，请在系统设置中确认已开启“同步此 Mac”。"))
    case SyncFailure.downloadRequested:
      return .downloadRequested
    default:
      return nil
    }
  }

  private func currentDataset() async throws -> SyncDataset {
    if let dataset { return dataset }
    let key = try await keys.key()
    try Task.checkCancellation()
    let explicitlyImported =
      defaults.string(forKey: Self.importedKeyFingerprint)
      == key.withUnsafeBytes { SyncCipher.checksum(Data($0)) }
    let dataset = SyncDataset(
      key: key, sharedKeys: sharedKeys, explicitlyImported: explicitlyImported)
    self.dataset = dataset
    return dataset
  }

  private func roundRepository() throws -> any SyncRepository {
    try Task.checkCancellation()
    if let repository { return repository }
    return try SyncFolder.iCloudDrive()
  }

  /// 设置交换请求只需立即发布设置，主同步项仍按自动模式增量处理。
  private func startSync(_ mode: SyncMode, clientMode: SyncMode? = nil) {
    let clientMode = clientMode ?? mode
    guard active, worker == nil, !changingKey, !removingDevice,
      mode == .manual || intervalMinutes > 0
    else { return }
    timer?.cancel()
    timer = nil
    let ticket = generation
    syncMode = mode
    if mode == .manual { lastMessage = nil }
    worker = Task { [weak self] in
      guard let self else { return }
      var errorMessage: SyncMessage?
      do {
        try Task.checkCancellation()
        let dataset = try await currentDataset()
        let repository = try roundRepository()
        try await dataset.withExclusiveAccess {
          try await self.synchronize(
            dataset, repository: repository, mode: mode, clientMode: clientMode, ticket: ticket)
        }
      } catch {
        errorMessage = troubleshootingMessage(for: error) ?? .text(tr("同步失败"))
      }
      if ticket == generation { preferences?.discardPrepared() }
      worker = nil
      syncMode = nil
      guard ticket == generation else {
        if requestedSync {
          requestedSync = false
          startSync(.manual, clientMode: .automatic)
        } else if lastFinished == nil {
          startSync(.automatic)
        } else {
          schedule()
        }
        return
      }
      if Task.isCancelled {
        schedule()
        return
      }
      lastFinished = .now
      // 等待 iCloud 下载属于正常进度，按原间隔重试，不计入退避。
      if case .text = errorMessage { failureStreak += 1 } else { failureStreak = 0 }
      if retrying != (errorMessage != nil) {
        if errorMessage == nil {
          logger.info("Synchronization recovered")
        } else {
          logger.notice("Synchronization pending; will retry")
        }
      }
      retrying = errorMessage != nil
      lastMessage = nil
      lastResult = (Date(), errorMessage ?? .completed)
      schedule()
    }
  }

  /// keepingSchedule 仅用于会话恢复：未到间隔时只排定剩余时间。其他调用（开关或密钥变化）
  /// 清除上次完成时间并立即同步。
  private func restart(keepingSchedule: Bool = false) {
    if !keepingSchedule {
      lastFinished = nil
      failureStreak = 0
      lastResult = nil
    }
    generation = UUID()
    preferences?.discardPrepared()
    timer?.cancel()
    timer = nil
    worker?.cancel()
    requestedSync = false
    retrying = false
    lastMessage = nil
    guard worker == nil else { return }
    if lastFinished == nil { startSync(.automatic) } else { schedule() }
  }

  private func schedule() {
    timer?.cancel()
    guard intervalMinutes > 0, active, !removingDevice else {
      timer = nil
      return
    }
    let base = intervalMinutes * 60
    // 首次失败按原间隔重试，之后每次翻倍；间隔本身超过 60 分钟时不再放宽。
    let backoff = min(base << min(max(failureStreak - 1, 0), 4), max(base, 3_600))
    let interval = Duration.seconds(backoff)
    let elapsed = lastFinished.map { $0.duration(to: .now) } ?? .zero
    let delay = max(.zero, interval - elapsed)
    // 分钟级同步无需精确到秒，放宽容差便于系统合并唤醒。
    let tolerance = Duration.seconds(intervalMinutes * 6)
    timer = Task { [weak self] in
      do { try await Task.sleep(for: delay, tolerance: tolerance) } catch { return }
      self?.startSync(.automatic)
    }
  }
}
