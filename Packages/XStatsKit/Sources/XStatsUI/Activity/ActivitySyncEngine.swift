// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Foundation

enum ActivitySyncFailure: Error, Equatable {
  case cloudUnavailable, downloadRequested, folderUnavailable, invalidShard, limit, invalidListing,
    authenticationFailed,
    busy, keyPending, cannotRemoveLocalDevice, conditionalWritesUnavailable, retentionChanged,
    retentionClockUnavailable, shardChanged
}

struct ActivitySyncShard: Hashable, Sendable {
  static let batchSize = 64
  let day: String
  let device: UUID
  let digest: String
  var month: String { String(day.prefix(7)) }

  static func validDay(_ day: String) -> Bool {
    guard day.utf8.count == 10, validMonth(String(day.prefix(7))), day.dropFirst(7).first == "-",
      day.suffix(2).utf8.allSatisfy({ (48...57).contains($0) }),
      let date = try? utc.parse(day)
    else { return false }
    return self.day(of: date) == day
  }

  static func validMonth(_ value: String) -> Bool {
    let bytes = Array(value.utf8)
    return bytes.count == 7 && bytes[4] == 45 && value.prefix(4) != "0000"
      && (bytes.prefix(4) + bytes.suffix(2)).allSatisfy { (48...57).contains($0) }
      && ("01"..."12").contains(String(value.suffix(2)))
  }

  static let utc = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
  static func day(of date: Date) -> String {
    Date(timeIntervalSinceReferenceDate: floor(date.timeIntervalSinceReferenceDate)).formatted(utc)
  }

  static func checksum(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  static func encode(_ sessions: [ActivitySession]) throws -> Data {
    guard sessions.count <= Self.batchSize else { throw ActivitySyncFailure.limit }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(sessions)
    guard data.count <= ActivitySyncRemotePath.maximumBytes - ActivitySyncCipher.overhead else {
      throw ActivitySyncFailure.limit
    }
    return data
  }

  func decode(_ data: Data) throws -> [ActivitySession] {
    guard data.count <= ActivitySyncRemotePath.maximumBytes - ActivitySyncCipher.overhead else {
      throw ActivitySyncFailure.limit
    }
    guard Self.checksum(data) == digest else { throw ActivitySyncFailure.invalidShard }
    let sessions = try JSONDecoder().decode([ActivitySession].self, from: data)
    guard !sessions.isEmpty, sessions.count <= Self.batchSize else {
      throw ActivitySyncFailure.limit
    }
    var ids = Set<UUID>()
    for session in sessions {
      try Task.checkCancellation()
      guard session.deviceID == device, session.start.timeIntervalSince1970 >= -62_135_596_800,
        session.end.timeIntervalSince1970 <= 253_402_300_800, session.start < session.end,
        Self.day(of: session.start) == day, ids.insert(session.id).inserted
      else { throw ActivitySyncFailure.invalidShard }
    }
    return sessions
  }
}

protocol ActivitySyncRepository: Sendable {
  func list(_ directory: [String]) async throws -> Set<String>
  func listActivityObjects(_ directory: [String]) async throws -> ActivitySyncListing
  func read(_ path: [String]) async throws -> Data?
  func create(_ data: Data, at path: [String]) async throws -> Bool
  func createWithVersion(_ data: Data, at path: [String]) async throws
    -> (created: Bool, version: String?)
  func replaceMetadata(_ data: Data, at path: [String]) async throws
  func deleteMetadata(at path: [String]) async throws
}

protocol ActivityCloudRetentionRepository: ActivitySyncRepository {
  var supportsCloudRetention: Bool { get }
  func readVersioned(_ path: [String]) async throws -> ActivitySyncVersionedObject?
  func verifyRetentionSupport() async throws
  func replaceMarker(_ data: Data, ifVersion version: String) async throws -> Bool
  func deleteActivityObject(_ path: [String], ifVersion version: String) async throws -> Bool
}

struct ActivitySyncVersionedObject: Sendable {
  let data: Data
  let version: String?
  var serverDate: Date?
}

struct ActivitySyncListing: Sendable {
  var names: Set<String> = []
  var versions: [String: String] = [:]
  var placeholders: Set<String> = []
}

extension ActivitySyncRepository {
  func listActivityObjects(_ directory: [String]) async throws -> ActivitySyncListing {
    try await ActivitySyncListing(names: list(directory))
  }

  func createWithVersion(_ data: Data, at path: [String]) async throws
    -> (created: Bool, version: String?)
  {
    (try await create(data, at: path), nil)
  }

  func replaceMetadata(_ data: Data, at path: [String]) async throws {
    throw ActivitySyncFailure.folderUnavailable
  }

  func deleteMetadata(at path: [String]) async throws {
    throw ActivitySyncFailure.folderUnavailable
  }
}

enum ActivitySyncMode: Equatable, Sendable {
  case automatic, manual
}

/// 每个设置目标独享游标和成功记录；失败分片保留重试机会，不能阻塞其他设备。
actor ActivitySyncEngine {
  private static let emptyDayAutomaticRecheck: Duration = .seconds(3600)
  private static let emptyDayManualRecheck: Duration = .seconds(60)
  private static let emptyDayLimit = 4096

  private var cipher: ActivitySyncCipher
  private var key: SymmetricKey
  var authenticatedKey: SymmetricKey? { authenticatedDataset ? key : nil }
  private(set) var datasetIdentifier: String? = nil
  private let sharedKeys: ActivitySharedKeys?
  private let explicitlyImported: Bool
  private var publishedMarker: Data?
  private var legacyMarker: Data?
  private var cloudRetention: ActivityCloudRetention?
  private(set) var cloudRetentionSnapshot: (markerID: String, policy: ActivityCloudRetention?)?
  private let localSyncKey: SymmetricKey
  private var authenticatedDataset = false
  private var running = false
  private var lastMonth = ""
  private var cursors: [String: String] = [:]
  private var importedRecords = false
  private(set) var continuationDay: String?
  private let clockNow: @Sendable () -> ContinuousClock.Instant
  private var emptyExpiredDays: [String: ContinuousClock.Instant] = [:]
  /// 按强 ETag 或文件版本缓存已验证的设置元数据，空闲轮次无需重新下载并解密设备文档。
  /// 只用于发布前的读取；发布后的回读校验始终读取远端。数据集变化时清空。
  private var metadataCache: [String: (version: String, device: UUID, data: Data)] = [:]

  init(
    key: SymmetricKey, sharedKeys: ActivitySharedKeys? = nil, explicitlyImported: Bool = false,
    clockNow: @escaping @Sendable () -> ContinuousClock.Instant = { .now }
  ) {
    self.key = key
    self.localSyncKey = key
    self.sharedKeys = sharedKeys
    self.explicitlyImported = explicitlyImported
    self.clockNow = clockNow
    cipher = ActivitySyncCipher(key: key)
  }

  func run(
    store: ActivityStore, device: UUID, repository: any ActivitySyncRepository,
    mode: ActivitySyncMode = .automatic, now: Date = Date(), recordsActivity: Bool = true,
    retentionChange: ActivityCloudRetention.Change? = nil
  ) async throws {
    try Task.checkCancellation()
    guard !running else { throw ActivitySyncFailure.busy }
    running = true
    cloudRetentionSnapshot = nil
    importedRecords = false
    defer {
      if importedRecords {
        NotificationCenter.default.post(name: .init("XStatsActivitySyncFinished"), object: store)
      }
      running = false
    }
    let today = ActivitySyncShard.day(of: now)
    let current = String(today.prefix(7))
    let marker = try await authenticateDataset(repository: repository)
    let retentionRepository = repository as? any ActivityCloudRetentionRepository
    try await prepareCloudRetention(
      retentionRepository, marker: marker, change: retentionChange, now: now)
    if retentionChange != nil {
      emptyExpiredDays.removeAll()
    } else if !emptyExpiredDays.isEmpty {
      let oldest = clockNow() - Self.emptyDayAutomaticRecheck
      emptyExpiredDays = emptyExpiredDays.filter { $0.value > oldest }
    }
    if !recordsActivity && cloudRetention == nil { return }
    try Task.checkCancellation()
    let root = try await repository.list([])
    let remote = try listedDirectories(
      root.subtracting([ActivitySyncRemotePath.marker, ActivitySyncRemotePath.metadata]), in: [])
    let days = recordsActivity ? try await store.localDays(deviceID: device) : []
    let months = Set(remote.keys)
      .union(days.map { String($0.prefix(7)) })
    var selected = [current]
    let historical = months.filter { $0 != current }.sorted()
    if mode == .manual {
      selected += historical
    } else if let next = historical.first(where: { $0 > lastMonth }) ?? historical.first {
      selected.append(next)
      lastMonth = next
    }
    var failure: (any Error)?
    let resume = mode == .automatic ? continuationDay : nil
    continuationDay = nil
    var visited = Set<String>()
    if let resume {
      do {
        if try await synchronize(
          resume, listed: true, store: store, device: device, repository: repository, mode: mode,
          recordsActivity: recordsActivity, retentionRepository: retentionRepository)
        {
          continuationDay = resume
        }
        visited.insert(resume)
      } catch {
        try Task.checkCancellation()
        failure = error
        visited.insert(resume)
      }
    }
    for month in selected {
      try Task.checkCancellation()
      do {
        let remoteDays: [String: String]
        if let remoteMonth = remote[month] {
          remoteDays = try listedDirectories(
            try await repository.list([remoteMonth]), in: [remoteMonth])
          guard remoteDays.keys.allSatisfy({ $0.hasPrefix(month) }) else {
            throw ActivitySyncFailure.invalidListing
          }
        } else {
          remoteDays = [:]
        }
        let available = Set(remoteDays.keys).union(days.filter { $0.hasPrefix(month) })
        let otherDays = Array(available.filter { $0 != today })
        var batch = mode == .manual ? otherDays.sorted() : slice(otherDays, key: month, limit: 1)
        if available.contains(today) { batch.insert(today, at: 0) }
        for day in batch where !visited.contains(day) {
          try Task.checkCancellation()
          do {
            if try await synchronize(
              day, listed: remoteDays[day] != nil, store: store, device: device,
              repository: repository, mode: mode, recordsActivity: recordsActivity,
              retentionRepository: retentionRepository), continuationDay == nil
            {
              continuationDay = day
            }
          } catch {
            try Task.checkCancellation()
            failure = error
          }
        }
      } catch {
        try Task.checkCancellation()
        failure = error
      }
    }
    if let failure { throw failure }
  }

  private func prepareCloudRetention(
    _ repository: (any ActivityCloudRetentionRepository)?, marker: ActivitySyncVersionedObject?,
    change: ActivityCloudRetention.Change?, now: Date
  ) async throws {
    guard cloudRetention != nil || change != nil else { return }
    guard let repository, repository.supportsCloudRetention,
      let legacyMarker, let marker, let markerVersion = marker.version
    else { throw ActivitySyncFailure.conditionalWritesUnavailable }
    if let change {
      guard change.markerID == cloudRetentionSnapshot?.markerID,
        change.revision == cloudRetention?.revision
      else {
        throw ActivitySyncFailure.retentionChanged
      }
    }
    let selection = change?.selection ?? cloudRetention?.selection ?? .forever
    // 没有服务器日期时，只执行此前已承诺的清理。
    if selection != .forever && marker.serverDate == nil {
      if change != nil { throw ActivitySyncFailure.retentionClockUnavailable }
      return
    }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    // 截止日不可撤回，以两个时钟中较早的时间为准，给本机慢钟留一天余量。
    let latestEligibleTime = now.addingTimeInterval(86_400)
    let eligible = marker.serverDate.flatMap {
      selection.cutoff(at: min($0, latestEligibleTime), calendar: calendar)
    }.map(ActivitySyncShard.day)
    guard let cutoff = [eligible, cloudRetention?.cutoffDay].compactMap({ $0 }).max() else {
      return
    }
    if change == nil && cutoff == cloudRetention?.cutoffDay { return }
    if cloudRetention == nil { try await repository.verifyRetentionSupport() }
    let policy = ActivityCloudRetention(
      days: selection.rawValue,
      revision: change == nil ? cloudRetention?.revision ?? UUID() : UUID(),
      cutoffDay: cutoff)
    let updated = try cipher.marker(retaining: policy, basedOn: legacyMarker)
    try Task.checkCancellation()
    guard try await repository.replaceMarker(updated, ifVersion: markerVersion) else {
      _ = try await authenticateDataset(repository: repository)
      throw ActivitySyncFailure.retentionChanged
    }
    try Task.checkCancellation()
    _ = try await authenticateDataset(repository: repository)
    guard cloudRetention == policy else { throw ActivitySyncFailure.retentionChanged }
  }

  @discardableResult
  func exchangeMetadata(
    device: UUID, repository: any ActivitySyncRepository,
    transform: @Sendable ([UUID: Data]) async throws -> Data?
  ) async throws -> [UUID: Data]? {
    try Task.checkCancellation()
    guard !running else { throw ActivitySyncFailure.busy }
    running = true
    defer { running = false }

    try await authenticateDataset(repository: repository)
    let verifiedMarker = legacyMarker
    try Task.checkCancellation()
    let path = try cipher.metadataPath(for: device)
    let snapshot = try await readMetadata(repository: repository, cached: true, ownPath: path)
    let updated = try await transform(snapshot)
    try Task.checkCancellation()
    guard let updated else { return nil }
    guard snapshot[device] != nil || snapshot.count < ActivitySyncRemotePath.maximumMetadataEntries
    else { throw ActivitySyncFailure.limit }
    let ciphertext = try cipher.sealMetadata(updated, at: path)
    try await authenticateDataset(repository: repository)
    guard legacyMarker == verifiedMarker else {
      throw ActivitySyncFailure.authenticationFailed
    }
    try Task.checkCancellation()
    try await repository.replaceMetadata(ciphertext, at: path)

    try Task.checkCancellation()
    try await authenticateDataset(repository: repository)
    guard legacyMarker == verifiedMarker else {
      throw ActivitySyncFailure.authenticationFailed
    }
    let verified = try await readMetadata(repository: repository, cached: false, ownPath: path)
    guard verified[device] == updated else { throw ActivitySyncFailure.authenticationFailed }
    return verified
  }

  func removeDevice(
    _ device: UUID, localDeviceID: UUID, dataset: String, repository: any ActivitySyncRepository
  ) async throws {
    guard device != localDeviceID else { throw ActivitySyncFailure.cannotRemoveLocalDevice }
    try Task.checkCancellation()
    guard !running else { throw ActivitySyncFailure.busy }
    running = true
    defer { running = false }

    // 移除只作用于列表对应的数据集，空目录或被替换的同步位置不能在此初始化。
    guard let marker = try await repository.read([ActivitySyncRemotePath.marker]) else {
      throw ActivitySyncFailure.authenticationFailed
    }
    try acceptMarker(marker)
    guard datasetIdentifier == dataset else { throw ActivitySyncFailure.authenticationFailed }
    let path = try cipher.metadataPath(for: device)
    try Task.checkCancellation()
    try await repository.deleteMetadata(at: path)
    metadataCache[path[1]] = nil
  }

  private func readMetadata(
    repository: any ActivitySyncRepository, cached: Bool, ownPath: [String]
  ) async throws -> [UUID: Data] {
    let directory = [ActivitySyncRemotePath.metadata]
    let listing = try await repository.listActivityObjects(directory)
    guard listing.names.count <= ActivitySyncRemotePath.maximumMetadataEntries else {
      throw ActivitySyncFailure.limit
    }
    var snapshot: [UUID: Data] = [:]
    var refreshed: [String: (version: String, device: UUID, data: Data)] = [:]
    for name in listing.names {
      try Task.checkCancellation()
      let path = directory + [name]
      guard ActivitySyncRemotePath.validMetadataObject(path) else {
        throw ActivitySyncFailure.invalidListing
      }
      let version = listing.versions[name]
      let device: UUID
      let data: Data
      if cached, let version, let entry = metadataCache[name], entry.version == version {
        (device, data) = (entry.device, entry.data)
      } else {
        guard let ciphertext = try await repository.read(path) else {
          throw ActivitySyncFailure.invalidListing
        }
        let metadata = try cipher.openMetadata(ciphertext, at: path)
        (device, data) = (metadata.device, metadata.data)
      }
      guard snapshot.updateValue(data, forKey: device) == nil else {
        throw ActivitySyncFailure.invalidListing
      }
      if let version { refreshed[name] = (version, device, data) }
    }
    // 目录可能漏列本机槽位，直接认证该对象后再判断能否重新注册。
    if !listing.names.contains(ownPath[1]), let ciphertext = try await repository.read(ownPath) {
      guard snapshot.count < ActivitySyncRemotePath.maximumMetadataEntries else {
        throw ActivitySyncFailure.limit
      }
      let metadata = try cipher.openMetadata(ciphertext, at: ownPath)
      guard snapshot.updateValue(metadata.data, forKey: metadata.device) == nil else {
        throw ActivitySyncFailure.invalidListing
      }
    }
    try Task.checkCancellation()
    // 只保留当前列表中的条目，数量受 maximumMetadataEntries 约束。
    metadataCache = refreshed
    return snapshot
  }

  @discardableResult
  private func authenticateDataset(repository: any ActivitySyncRepository) async throws
    -> ActivitySyncVersionedObject?
  {
    let path = [ActivitySyncRemotePath.marker]
    let conditional = repository as? any ActivityCloudRetentionRepository
    if let marker = try await readDatasetMarker(repository: repository) {
      return marker
    }

    // 标记丢失或远端已有对象时不能重新初始化。并发创建后只信任已存储且验证通过的标记。
    guard !authenticatedDataset else { throw ActivitySyncFailure.authenticationFailed }
    let root = try await repository.list([])
    if root.isEmpty {
      try Task.checkCancellation()
      if let sharedKeys, !explicitlyImported {
        let preferred = try sharedKeys.read("default") ?? sharedKeys.insert("default", key)
        key = preferred
        cipher = ActivitySyncCipher(key: preferred)
      }
      let marker = try cipher.makeMarker()
      if try await repository.create(marker, at: path) {
        try acceptMarker(marker)
        if conditional?.supportsCloudRetention == true {
          cloudRetentionSnapshot = (ActivitySyncShard.checksum(marker), nil)
        }
        return nil
      }
    } else if !root.contains(ActivitySyncRemotePath.marker) {
      throw ActivitySyncFailure.authenticationFailed
    }
    guard let winner = try await readDatasetMarker(repository: repository) else {
      throw ActivitySyncFailure.authenticationFailed
    }
    return winner
  }

  private func readDatasetMarker(repository: any ActivitySyncRepository) async throws
    -> ActivitySyncVersionedObject?
  {
    let path = [ActivitySyncRemotePath.marker]
    if let conditional = repository as? any ActivityCloudRetentionRepository,
      conditional.supportsCloudRetention
    {
      guard let marker = try await conditional.readVersioned(path) else { return nil }
      try acceptMarker(marker.data)
      if let legacyMarker {
        cloudRetentionSnapshot = (ActivitySyncShard.checksum(legacyMarker), cloudRetention)
      }
      return marker
    }
    guard let bytes = try await repository.read(path) else { return nil }
    try acceptMarker(bytes)
    return .init(data: bytes, version: nil)
  }

  private func acceptMarker(_ bytes: Data) throws {
    guard
      (ActivitySyncCipher.legacyMarkerLength...ActivitySyncCipher.maximumMarkerLength)
        .contains(bytes.count)
    else { throw ActivitySyncFailure.authenticationFailed }
    if publishedMarker == bytes { return }
    let legacy = Data(bytes.prefix(ActivitySyncCipher.legacyMarkerLength))
    var identifier = try? cipher.authenticateMarker(legacy)
    if let sharedKeys {
      let account = ActivitySyncShard.checksum(legacy)
      if identifier == nil {
        // 已经使用过的目标不能被另一份数据集静默替换；只有首次加入才从钥匙串选择匹配的密钥。
        guard !authenticatedDataset, !explicitlyImported else {
          throw ActivitySyncFailure.authenticationFailed
        }
        let candidates = [
          localSyncKey, try sharedKeys.read(account), try sharedKeys.read("default"),
        ]
        for candidate in candidates.compactMap({ $0 }) {
          let candidateCipher = ActivitySyncCipher(key: candidate)
          guard let match = try? candidateCipher.authenticateMarker(legacy) else { continue }
          key = candidate
          cipher = candidateCipher
          identifier = match
          break
        }
        guard identifier != nil else { throw ActivitySyncFailure.keyPending }
      }
      guard try sharedKeys.insert(account, key) == key else {
        throw ActivitySyncFailure.authenticationFailed
      }
    }
    let retention = try cipher.retention(in: bytes, legacy: legacy)
    guard let identifier,
      cloudRetention.map({ (retention?.cutoffDay ?? "") >= $0.cutoffDay }) ?? true
    else { throw ActivitySyncFailure.authenticationFailed }
    if legacyMarker != legacy {
      metadataCache.removeAll()
      emptyExpiredDays.removeAll()
    }
    legacyMarker = legacy
    cloudRetention = retention
    publishedMarker = bytes
    datasetIdentifier = identifier
    authenticatedDataset = true
  }

  private func listedDirectories(_ entries: Set<String>, in path: [String]) throws -> [String:
    String]
  {
    var result: [String: String] = [:]
    for entry in entries {
      try Task.checkCancellation()
      let logical = try cipher.directoryName(from: entry, in: path)
      result[logical] = entry
    }
    return result
  }

  private func synchronize(
    _ day: String, listed: Bool, store: ActivityStore, device: UUID,
    repository: any ActivitySyncRepository, mode: ActivitySyncMode,
    recordsActivity: Bool, retentionRepository: (any ActivityCloudRetentionRepository)?
  ) async throws -> Bool {
    let cleanup = cloudRetention.flatMap { day < $0.cutoffDay ? $0.cutoff : nil }
    guard recordsActivity || cleanup != nil else { return false }
    guard let datasetIdentifier else { throw ActivitySyncFailure.authenticationFailed }
    let recheckAfter = mode == .manual ? Self.emptyDayManualRecheck : Self.emptyDayAutomaticRecheck
    if listed, let cleanup, let checked = emptyExpiredDays[day],
      checked.duration(to: clockNow()) < recheckAfter
    {
      // 服务端可能保留空目录，也可能收到迟到分片。短时间复用空目录的观察结果；
      // 本机有跨过截止时间的待上传记录时，仍需即时核对远端目录和分页。
      if !recordsActivity { return false }
      let local = try await store.unpublishedSessions(
        on: day, deviceID: device, excluding: [], endingAfter: cleanup, limit: 1)
      if local.isEmpty { return false }
    }
    emptyExpiredDays[day] = nil
    let dataset = datasetIdentifier + "/" + device.uuidString
    let remoteMonth = try cipher.directoryName(String(day.prefix(7)), in: [])
    let parent = try [remoteMonth, cipher.directoryName(day, in: [remoteMonth])]
    let listing = listed ? try await repository.listActivityObjects(parent) : ActivitySyncListing()
    let entries = listing.names
    var shards: [[String]: ActivitySyncShard] = [:]
    var versions: [[String]: String] = [:]
    var placeholders = Set<[String]>()
    var ownPage: (number: UInt16, count: Int)?
    var failure: (any Error)?
    var ownListingFailed = false
    var ownPartitions: [String] = []
    var peerPartitions: [String] = []
    for name in entries.sorted() {
      try Task.checkCancellation()
      do {
        if ActivitySyncRemotePath.isPartition(name) {
          let partition = try cipher.partitionInfo(name, in: parent)
          if partition.device == device {
            ownPartitions.append(name)
          } else {
            peerPartitions.append(name)
          }
        } else {
          let path = parent + [name]
          shards[path] = try cipher.shard(from: name, day: day, in: parent)
          versions[path] = listing.versions[name]
          if listing.placeholders.contains(name) { placeholders.insert(path) }
        }
      } catch {
        failure = error
        ownListingFailed = true
      }
    }
    let scannedPeers =
      mode == .manual ? peerPartitions : slice(peerPartitions, key: "pages/" + day, limit: 4)
    for name in ownPartitions + scannedPeers {
      try Task.checkCancellation()
      let partition = try cipher.partitionInfo(name, in: parent)
      let directory = parent + [name]
      do {
        let children = try await repository.listActivityObjects(directory)
        if partition.device == device, ownPage.map({ $0.number < partition.page }) ?? true {
          ownPage = (partition.page, children.names.count)
        }
        for child in children.names {
          try Task.checkCancellation()
          let shard = try cipher.shard(from: child, day: day, in: directory)
          guard shard.device == partition.device else { throw ActivitySyncFailure.invalidShard }
          let path = directory + [child]
          shards[path] = shard
          versions[path] = children.versions[child]
          if children.placeholders.contains(child) { placeholders.insert(path) }
        }
      } catch {
        try Task.checkCancellation()
        failure = error
        if partition.device == device { ownListingFailed = true }
      }
    }
    var dayEntries = entries.count
    let receipts =
      recordsActivity
      ? try await store.syncReceipts(dataset: dataset, paths: Array(shards.keys)) : [:]
    var published = Set<UUID>()
    var pending = [String: [String]]()
    var needsImport = Set<[String]>()
    for (path, shard) in shards {
      let version = versions[path]
      // iCloud 释放本地副本后仍可复用回执。普通文件缺失版本时仍按原规则校验。
      if let receipt = receipts[path],
        placeholders.contains(path)
          || (receipt.version == version
            && (version != nil || mode != .manual || shard.device != device))
      {
        published.formUnion(receipt.ownRecords)
      } else {
        if recordsActivity { needsImport.insert(path) }
      }
      if cleanup != nil || needsImport.contains(path) {
        pending[path.dropFirst(2).joined(separator: "/")] = path
      }
    }
    let names = Array(pending.keys)
    let selected = mode == .manual ? names.sorted() : slice(names, key: day, limit: 4)
    var cleared =
      listed && cleanup != nil && scannedPeers.count == peerPartitions.count
      && selected.count == shards.count
    var unverifiedOwn = needsImport.count { shards[$0]?.device == device }
    var selectedImports = 0
    for name in selected {
      guard let path = pending[name], let shard = shards[path] else { continue }
      let needsReceipt = needsImport.contains(path)
      if needsReceipt { selectedImports += 1 }
      do {
        let sessions: [ActivitySession]
        if let cleanup, let retentionRepository {
          guard let object = try await retentionRepository.readVersioned(path) else {
            // 其他设备可能在目录列出后已经移除了该分片。
            if needsReceipt && shard.device == device { unverifiedOwn -= 1 }
            continue
          }
          let remote = try shard.decode(cipher.open(object.data, at: path))
          sessions = remote.filter { $0.end > cleanup }
          if !sessions.isEmpty { cleared = false }
          if sessions.count != remote.count {
            guard let version = object.version else {
              throw ActivitySyncFailure.conditionalWritesUnavailable
            }
            try await replaceExpiredShard(
              at: path, shard: shard, keeping: sessions, version: version,
              repository: retentionRepository)
          }
        } else {
          guard let ciphertext = try await repository.read(path) else {
            throw ActivitySyncFailure.invalidListing
          }
          sessions = try shard.decode(cipher.open(ciphertext, at: path))
        }
        guard needsReceipt else { continue }
        try Task.checkCancellation()
        let ids = shard.device == device ? sessions.map(\.id) : []
        let changed = try await store.insert(
          sessions,
          receipt: .init(dataset: dataset, path: path, ownRecords: ids, version: versions[path]))
        importedRecords = importedRecords || changed
        if shard.device == device {
          published.formUnion(ids)
          unverifiedOwn -= 1
        }
      } catch {
        try Task.checkCancellation()
        failure = error
      }
    }
    var outstanding =
      selectedImports < needsImport.count || (cleanup != nil && selected.count < pending.count)
    if recordsActivity && unverifiedOwn == 0 && !ownListingFailed {
      // 手动同步遍历本轮快照；自动同步限制每轮批数，单个分片的上限相同。
      let batchSize = ActivitySyncShard.batchSize
      let missing = try await store.unpublishedSessions(
        on: day, deviceID: device, excluding: published, endingAfter: cleanup,
        limit: mode == .manual ? nil : 2 * batchSize + 1)
      let count = mode == .manual ? missing.count : min(missing.count, 2 * batchSize)
      outstanding = outstanding || count < missing.count
      if count > 0 { cleared = false }
      for offset in stride(from: 0, to: count, by: batchSize) {
        try Task.checkCancellation()
        let batch = Array(missing[offset..<min(offset + batchSize, missing.count)])
        let plaintext = try ActivitySyncShard.encode(batch)
        let shard = ActivitySyncShard(
          day: day, device: device, digest: ActivitySyncShard.checksum(plaintext))
        var writeDirectory = parent
        if ownPage != nil || dayEntries >= ActivitySyncRemotePath.flatDayThreshold {
          var partition = ownPage ?? (number: 0, count: 0)
          if partition.count >= ActivitySyncRemotePath.flatDayThreshold {
            guard partition.number < UInt16.max else { throw ActivitySyncFailure.limit }
            partition = (partition.number + 1, 0)
          }
          if partition.count == 0 {
            guard dayEntries < ActivitySyncRemotePath.maximumEntries else {
              throw ActivitySyncFailure.limit
            }
            dayEntries += 1
          }
          writeDirectory += [try cipher.partition(for: device, page: partition.number, in: parent)]
          partition.count += 1
          ownPage = partition
        } else {
          dayEntries += 1
        }
        let name = try cipher.shardName(shard, in: writeDirectory)
        let path = writeDirectory + [name]
        let ciphertext = try cipher.seal(plaintext, at: path)
        let result = try await repository.createWithVersion(ciphertext, at: path)
        if !result.created {
          guard let existing = try await repository.read(path),
            try cipher.open(existing, at: path) == plaintext
          else { throw ActivitySyncFailure.invalidShard }
        }
        try await store.insert(
          [],
          receipt: .init(
            dataset: dataset, path: path, ownRecords: batch.map(\.id), version: result.version))
      }
    }
    if let failure { throw failure }
    try Task.checkCancellation()
    if cleared && emptyExpiredDays.count < Self.emptyDayLimit {
      emptyExpiredDays[day] = clockNow()
    }
    return outstanding
  }

  private func replaceExpiredShard(
    at path: [String], shard: ActivitySyncShard, keeping sessions: [ActivitySession],
    version: String, repository: any ActivityCloudRetentionRepository
  ) async throws {
    if !sessions.isEmpty {
      let plaintext = try ActivitySyncShard.encode(sessions)
      let replacement = ActivitySyncShard(
        day: shard.day, device: shard.device, digest: ActivitySyncShard.checksum(plaintext))
      let parent = Array(path.dropLast())
      let destination = try parent + [cipher.shardName(replacement, in: parent)]
      let ciphertext = try cipher.seal(plaintext, at: destination)
      try Task.checkCancellation()
      _ = try await repository.create(ciphertext, at: destination)
      guard let stored = try await repository.read(destination),
        try cipher.open(stored, at: destination) == plaintext
      else { throw ActivitySyncFailure.invalidShard }
    }
    // 保留内容先在云端落盘并读回。中途失败可重试，原分片是否可删取决于同一次 GET 的强版本。
    try Task.checkCancellation()
    if try await !repository.deleteActivityObject(path, ifVersion: version) {
      // 其他设备可能已删除该分片；只有路径仍存在时才需要重试。
      if try await repository.readVersioned(path) != nil {
        throw ActivitySyncFailure.shardChanged
      }
    }
  }

  private func slice(_ names: [String], key: String, limit: Int) -> [String] {
    let sorted = names.sorted()
    let pivot = sorted.firstIndex { $0 > (cursors[key] ?? "") } ?? sorted.endIndex
    let result = Array((sorted[pivot...] + sorted[..<pivot]).prefix(limit))
    if cursors.count >= 8192 { cursors.removeAll(keepingCapacity: true) }
    if let last = result.last { cursors[key] = last }
    return result
  }
}
