// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Foundation

struct ImageUploadSyncSnapshot: Codable, Sendable, Equatable {
  var profiles: [UUID: Item] = [:]
  var history: [UUID: Item] = [:]
  var preferences: [Preference: Item] = [:]

  struct Preference: RawRepresentable, Codable, Hashable, Sendable {
    let rawValue: String

    static let targetID = Self(rawValue: "targetID")
    static let showMenuBar = Self(rawValue: "showMenuBar")
    static let showFinderAction = Self(rawValue: "showFinderAction")
    static let openImageUpload = Self(rawValue: "openImageUpload")
    static let uploadClipboardImage = Self(rawValue: "uploadClipboardImage")
  }

  struct Item: Codable, Sendable, Equatable {
    var revision: Date
    // 调用方只编码允许同步的 JSON 字段，凭据和待上传文件留在本机。
    // 上传目标的 nil 表示已删除。
    var data: Data?

    func nextRevision(at now: Date) -> Date {
      Date(
        timeIntervalSinceReferenceDate: max(
          now.timeIntervalSinceReferenceDate, revision.timeIntervalSinceReferenceDate.nextUp))
    }

    fileprivate func merged(with other: Self) -> Self {
      if revision != other.revision { return revision > other.revision ? self : other }
      // 同一时间戳优先保留删除标记，内容冲突按字节排序以便两端收敛。
      guard let data else { return self }
      guard let otherData = other.data else { return other }
      return data.lexicographicallyPrecedes(otherData) ? other : self
    }
  }

  fileprivate static let historyLimit = 50

  func merged(with other: Self) -> Self {
    var result = self
    result.profiles.merge(other.profiles) { $0.merged(with: $1) }
    result.history.merge(other.history) { $0.merged(with: $1) }
    if result.history.count > Self.historyLimit {
      let oldest = result.history.sorted { first, second in
        if first.value.revision != second.value.revision {
          return first.value.revision < second.value.revision
        }
        return first.key.uuidString > second.key.uuidString
      }
      for (id, _) in oldest.prefix(result.history.count - Self.historyLimit) {
        result.history.removeValue(forKey: id)
      }
    }
    result.preferences.merge(other.preferences) { $0.merged(with: $1) }
    return result
  }
}

enum ImageUploadSync {
  static let historyItemByteLimit = 24 * 1024
  private static let maximumProfiles = 4_096
  private static let domain = "XStats.ImageUpload.v1"

  private struct Dataset: Sendable {
    let directory: [String]
    let key: SymmetricKey
    private let nameKey: SymmetricKey

    init(id: String, recoveryKey: SymmetricKey) {
      // 旧客户端用根目录中的 metadata 判断远端是否已有数据，避免重新创建丢失的标记。
      directory = [SyncRemotePath.metadata, SyncRemotePath.guardedObjects, id]
      key = SyncCipher.derive(recoveryKey, salt: Data(), info: "\(domain)/snapshot")
      nameKey = SyncCipher.derive(recoveryKey, salt: Data(), info: "\(domain)/name")
    }

    func slotName(for deviceID: UUID) -> String {
      let tag = HMAC<SHA256>.authenticationCode(
        for: Data(deviceID.uuidString.utf8), using: nameKey)
      return tag.map { String(format: "%02x", $0) }.joined()
        + SyncRemotePath.guardedObjectSuffix
    }

    func read(_ data: Data, named name: String) throws -> ImageUploadSyncSnapshot {
      guard data.count <= SyncRemotePath.maximumGuardedObjectBytes else {
        throw SyncFailure.limit
      }
      let decoded = try SyncCipher.open(data, key: key, context: context(for: name))
      let snapshot = try JSONDecoder().decode(ImageUploadSyncSnapshot.self, from: decoded)
      try validate(snapshot)
      return snapshot
    }

    func seal(_ snapshot: ImageUploadSyncSnapshot, named name: String) throws -> Data {
      try validate(snapshot)
      let data = try JSONEncoder().encode(snapshot)
      guard
        data.count <= SyncRemotePath.maximumGuardedObjectBytes - SyncCipher.overhead
      else { throw SyncFailure.limit }
      return try SyncCipher.seal(data, key: key, context: context(for: name))
    }

    private func context(for name: String) -> Data {
      Data(("\(domain)/" + (directory + [name]).joined(separator: "/")).utf8)
    }
  }

  // 只保存最近一轮的合并值和版本，不为每台设备保留一套缩略图。
  struct Checkpoint: Sendable {
    let datasetID: String
    let deviceID: UUID
    let snapshot: ImageUploadSyncSnapshot
    let versions: [String: String]
  }

  static func synchronize(
    _ local: ImageUploadSyncSnapshot, deviceID: UUID, datasetID: String, marker: Data,
    key: SymmetricKey,
    repository: any SyncRepository, previous: Checkpoint?
  ) async throws -> Checkpoint {
    let dataset = Dataset(id: datasetID, recoveryKey: key)
    let ownName = dataset.slotName(for: deviceID)
    let listing = try await repository.listObjects(dataset.directory)
    let names = listing.names
    guard names.count <= SyncRemotePath.maximumGuardedObjects else { throw SyncFailure.limit }
    var versions = listing.versions.filter {
      names.contains($0.key) && !listing.placeholders.contains($0.key)
    }
    // 仅当本机仍包含上轮完整合并结果时，才可跳过已经吸收过的版本。
    let reusable =
      previous?.datasetID == datasetID && previous?.deviceID == deviceID
      && previous?.snapshot == local
    let changed = names.filter { name in
      guard reusable, let version = versions[name] else { return true }
      return previous?.versions[name] != version
    }
    let incoming = try await merge(
      local, with: changed.subtracting([ownName]), in: dataset, repository: repository)
    if (!names.contains(ownName) && incoming == .init())
      || (names.contains(ownName) && !changed.contains(ownName) && incoming == local)
    {
      return Checkpoint(
        datasetID: datasetID, deviceID: deviceID, snapshot: incoming, versions: versions)
    }
    guard names.contains(ownName) || names.count < SyncRemotePath.maximumGuardedObjects
    else { throw SyncFailure.limit }
    let saved = try await repository.updateGuardedObject(
      at: dataset.directory + [ownName], marker: marker
    ) {
      ciphertext in
      let existing = try ciphertext.map { try dataset.read($0, named: ownName) }
      guard existing != nil || !names.contains(ownName) else {
        throw SyncFailure.folderUnavailable
      }
      let result = incoming.merged(with: existing ?? .init())
      let data = result == existing ? nil : try dataset.seal(result, named: ownName)
      return (data, result)
    }
    versions[ownName] = saved.version
    return Checkpoint(
      datasetID: datasetID, deviceID: deviceID, snapshot: saved.value, versions: versions)
  }

  private static func merge(
    _ local: ImageUploadSyncSnapshot, with names: Set<String>, in dataset: Dataset,
    repository: any SyncRepository
  ) async throws -> ImageUploadSyncSnapshot {
    var merged = local
    var waitingForDownload = false
    for name in names.sorted() {
      let path = dataset.directory + [name]
      guard SyncRemotePath.validGuardedObject(path) else {
        throw SyncFailure.invalidListing
      }
      try Task.checkCancellation()
      do {
        guard let ciphertext = try await repository.read(path) else {
          throw SyncFailure.folderUnavailable
        }
        merged = try merged.merged(with: dataset.read(ciphertext, named: name))
        try validate(merged)
      } catch SyncFailure.downloadRequested {
        waitingForDownload = true
      }
    }
    if waitingForDownload { throw SyncFailure.downloadRequested }
    return merged
  }

  private static func validate(_ snapshot: ImageUploadSyncSnapshot) throws {
    guard snapshot.profiles.count <= maximumProfiles,
      snapshot.history.count <= ImageUploadSyncSnapshot.historyLimit
    else { throw SyncFailure.limit }
    for item in snapshot.history.values {
      guard let data = item.data else { throw SyncFailure.invalidListing }
      guard data.count <= historyItemByteLimit else { throw SyncFailure.limit }
    }
    if snapshot.preferences.values.contains(where: { $0.data == nil }) {
      throw SyncFailure.invalidListing
    }
    var remaining = SyncRemotePath.maximumGuardedObjectBytes - SyncCipher.overhead
    let items =
      Array(snapshot.profiles.values) + Array(snapshot.history.values)
      + Array(snapshot.preferences.values)
    for item in items {
      guard item.revision.timeIntervalSinceReferenceDate.isFinite else {
        throw SyncFailure.invalidListing
      }
      let size = item.data?.count ?? 0
      guard size <= remaining else { throw SyncFailure.limit }
      remaining -= size
    }
  }
}
