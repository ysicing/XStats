// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Foundation

struct SyncRound: Sendable {
  let datasetIdentifier: String
  let marker: Data
  let cipher: SyncCipher
  let key: SymmetricKey
  let repository: any SyncRepository
  let deviceID: UUID

  func verifyMarker() async throws {
    guard try await repository.read([SyncRemotePath.marker]) == marker else {
      throw SyncFailure.authenticationFailed
    }
  }
}

actor SyncDataset {
  private var cipher: SyncCipher
  private var key: SymmetricKey
  var authenticatedKey: SymmetricKey? { authenticatedDataset ? key : nil }
  private(set) var datasetIdentifier: String? = nil
  private let sharedKeys: SyncSharedKeys?
  private let explicitlyImported: Bool
  private var publishedMarker: Data?
  private let localSyncKey: SymmetricKey
  private var authenticatedDataset = false
  private var running = false
  /// 按文件版本缓存已验证的设置元数据，空闲轮次无需重新下载并解密设备文档。
  /// 只用于发布前的读取；发布后的回读校验始终读取远端。数据集变化时清空。
  private var metadataCache: [String: (version: String, device: UUID, data: Data)] = [:]

  init(key: SymmetricKey, sharedKeys: SyncSharedKeys? = nil, explicitlyImported: Bool = false) {
    self.key = key
    self.localSyncKey = key
    self.sharedKeys = sharedKeys
    self.explicitlyImported = explicitlyImported
    cipher = SyncCipher(key: key)
  }

  // actor 在 await 时可重入，必须持有占用状态直到整个操作退出。
  func withExclusiveAccess<Result: Sendable>(
    _ operation: @Sendable () async throws -> Result
  ) async throws -> Result {
    try begin()
    defer { running = false }
    return try await operation()
  }

  private func begin() throws {
    try Task.checkCancellation()
    guard !running else { throw SyncFailure.busy }
    running = true
  }

  /// 只在整轮独占作用域内认证，客户端取得 marker 验证后的密钥。
  func authenticate(device: UUID, repository: any SyncRepository) async throws -> SyncRound {
    try Task.checkCancellation()
    try await authenticateDataset(repository: repository)
    guard let datasetIdentifier, let publishedMarker else {
      throw SyncFailure.authenticationFailed
    }
    return SyncRound(
      datasetIdentifier: datasetIdentifier, marker: publishedMarker, cipher: cipher, key: key,
      repository: repository, deviceID: device)
  }

  /// 元数据阶段沿用整轮持有的互斥，和其他阶段串行执行。
  @discardableResult
  func exchangeMetadata(
    device: UUID, repository: any SyncRepository,
    transform: @Sendable ([UUID: Data], String) async throws -> Data?
  ) async throws -> [UUID: Data]? {
    let round = try await authenticate(device: device, repository: repository)
    try Task.checkCancellation()
    let path = try cipher.metadataPath(for: device)
    let snapshot = try await readMetadata(repository: repository, cached: true, ownPath: path)
    let updated = try await transform(snapshot, round.datasetIdentifier)
    try Task.checkCancellation()
    guard let updated else { return nil }
    guard snapshot[device] != nil || snapshot.count < SyncRemotePath.maximumMetadataEntries
    else { throw SyncFailure.limit }
    let ciphertext = try cipher.sealMetadata(updated, at: path)
    try await authenticateDataset(repository: repository)
    guard publishedMarker == round.marker else {
      throw SyncFailure.authenticationFailed
    }
    try Task.checkCancellation()
    try await repository.replaceMetadata(ciphertext, at: path)

    try Task.checkCancellation()
    try await authenticateDataset(repository: repository)
    guard publishedMarker == round.marker else {
      throw SyncFailure.authenticationFailed
    }
    let verified = try await readMetadata(repository: repository, cached: false, ownPath: path)
    guard verified[device] == updated else { throw SyncFailure.authenticationFailed }
    return verified
  }

  func removeDevice(
    _ device: UUID, localDeviceID: UUID, dataset: String, repository: any SyncRepository
  ) async throws {
    guard device != localDeviceID else { throw SyncFailure.cannotRemoveLocalDevice }
    try begin()
    defer { running = false }

    // 移除只作用于列表对应的数据集，空目录或被替换的同步位置不能在此初始化。
    guard let marker = try await repository.read([SyncRemotePath.marker]) else {
      throw SyncFailure.authenticationFailed
    }
    try acceptMarker(marker)
    guard datasetIdentifier == dataset else { throw SyncFailure.authenticationFailed }
    let path = try cipher.metadataPath(for: device)
    try Task.checkCancellation()
    try await repository.deleteMetadata(at: path)
    metadataCache[path[1]] = nil
  }

  private func readMetadata(
    repository: any SyncRepository, cached: Bool, ownPath: [String]
  ) async throws -> [UUID: Data] {
    let directory = [SyncRemotePath.metadata]
    let listing = try await repository.listObjects(directory)
    guard listing.names.count <= SyncRemotePath.maximumMetadataEntries else {
      throw SyncFailure.limit
    }
    var snapshot: [UUID: Data] = [:]
    var refreshed: [String: (version: String, device: UUID, data: Data)] = [:]
    for name in listing.names {
      try Task.checkCancellation()
      let path = directory + [name]
      guard SyncRemotePath.validMetadataObject(path) else {
        throw SyncFailure.invalidListing
      }
      let version = listing.versions[name]
      let device: UUID
      let data: Data
      if cached, let version, let entry = metadataCache[name], entry.version == version {
        (device, data) = (entry.device, entry.data)
      } else {
        guard let ciphertext = try await repository.read(path) else {
          throw SyncFailure.invalidListing
        }
        let metadata = try cipher.openMetadata(ciphertext, at: path)
        (device, data) = (metadata.device, metadata.data)
      }
      guard snapshot.updateValue(data, forKey: device) == nil else {
        throw SyncFailure.invalidListing
      }
      if let version { refreshed[name] = (version, device, data) }
    }
    // 目录可能漏列本机槽位，直接认证该对象后再判断能否重新注册。
    if !listing.names.contains(ownPath[1]), let ciphertext = try await repository.read(ownPath) {
      guard snapshot.count < SyncRemotePath.maximumMetadataEntries else {
        throw SyncFailure.limit
      }
      let metadata = try cipher.openMetadata(ciphertext, at: ownPath)
      guard snapshot.updateValue(metadata.data, forKey: metadata.device) == nil else {
        throw SyncFailure.invalidListing
      }
    }
    try Task.checkCancellation()
    // 只保留当前列表中的条目，数量受 maximumMetadataEntries 约束。
    metadataCache = refreshed
    return snapshot
  }

  private func authenticateDataset(repository: any SyncRepository) async throws {
    let path = [SyncRemotePath.marker]
    if let bytes = try await repository.read(path) {
      try acceptMarker(bytes)
      return
    }

    // 标记丢失或远端已有对象时不能重新初始化。并发创建后只信任已存储且验证通过的标记。
    guard !authenticatedDataset else { throw SyncFailure.authenticationFailed }
    let root = try await repository.list([])
    if root.isEmpty {
      try Task.checkCancellation()
      if let sharedKeys, !explicitlyImported {
        let preferred = try sharedKeys.read("default") ?? sharedKeys.insert("default", key)
        key = preferred
        cipher = SyncCipher(key: preferred)
      }
      let marker = try cipher.makeMarker()
      if try await repository.create(marker, at: path) {
        try acceptMarker(marker)
        return
      }
    } else if !root.contains(SyncRemotePath.marker) {
      throw SyncFailure.authenticationFailed
    }
    guard let winner = try await repository.read(path) else {
      throw SyncFailure.authenticationFailed
    }
    try acceptMarker(winner)
  }

  private func acceptMarker(_ bytes: Data) throws {
    guard bytes.count == SyncCipher.markerLength else {
      throw SyncFailure.authenticationFailed
    }
    if publishedMarker == bytes { return }
    var identifier = try? cipher.authenticateMarker(bytes)
    if let sharedKeys {
      let account = SyncCipher.checksum(bytes)
      if identifier == nil {
        // 已经使用过的目标不能被另一份数据集静默替换；只有首次加入才从钥匙串选择匹配的密钥。
        guard !authenticatedDataset, !explicitlyImported else {
          throw SyncFailure.authenticationFailed
        }
        let candidates = [
          localSyncKey, try sharedKeys.read(account), try sharedKeys.read("default"),
        ]
        for candidate in candidates.compactMap({ $0 }) {
          let candidateCipher = SyncCipher(key: candidate)
          guard let match = try? candidateCipher.authenticateMarker(bytes) else { continue }
          key = candidate
          cipher = candidateCipher
          identifier = match
          break
        }
        guard identifier != nil else { throw SyncFailure.keyPending }
      }
      guard try sharedKeys.insert(account, key) == key else {
        throw SyncFailure.authenticationFailed
      }
    }
    guard let identifier else { throw SyncFailure.authenticationFailed }
    metadataCache.removeAll()
    publishedMarker = bytes
    datasetIdentifier = identifier
    authenticatedDataset = true
  }
}
