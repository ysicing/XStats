// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

extension SyncCipher {
  func directoryName(_ logical: String, in parent: [String]) throws -> String {
    let isMonth = parent.isEmpty
    let validDate =
      isMonth ? ActivitySyncShard.validMonth(logical) : ActivitySyncShard.validDay(logical)
    guard validDate, parent.count < 2, SyncRemotePath.validShardDirectory(parent)
    else { throw SyncFailure.invalidListing }
    return try wrap(Data(logical.utf8), tag: isMonth ? 1 : 2, length: 16, parent: parent)
  }

  func directoryName(from remote: String, in parent: [String]) throws -> String {
    guard parent.count < 2, SyncRemotePath.validShardDirectory(parent)
    else { throw SyncFailure.invalidListing }
    let isMonth = parent.isEmpty
    let bytes = try unwrap(remote, tag: isMonth ? 1 : 2, length: isMonth ? 7 : 10, parent: parent)
    let logical = String(decoding: bytes, as: UTF8.self)
    guard isMonth ? ActivitySyncShard.validMonth(logical) : ActivitySyncShard.validDay(logical)
    else { throw SyncFailure.invalidListing }
    return logical
  }

  func shardName(_ shard: ActivitySyncShard, in parent: [String]) throws -> String {
    guard (2...3).contains(parent.count), SyncRemotePath.validShardDirectory(parent),
      shard.digest.utf8.prefix(65).count == 64, let digest = Self.unhex(shard.digest)
    else { throw SyncFailure.invalidShard }
    var uuid = shard.device.uuid
    var bytes = withUnsafeBytes(of: &uuid) { Data($0) }
    bytes.append(digest)
    return try wrap(bytes, tag: 3, length: 56, parent: parent)
  }

  func shard(from remote: String, day: String, in parent: [String]) throws -> ActivitySyncShard {
    guard (2...3).contains(parent.count), SyncRemotePath.validShardDirectory(parent)
    else { throw SyncFailure.invalidListing }
    let bytes = try unwrap(remote, tag: 3, length: 48, parent: parent)
    return ActivitySyncShard(
      day: day, device: Self.device(from: bytes), digest: Self.hex(bytes.dropFirst(16)))
  }

  func partition(for device: UUID, page: UInt16, in parent: [String]) throws -> String {
    guard parent.count == 2, SyncRemotePath.validShardDirectory(parent)
    else { throw SyncFailure.invalidListing }
    var bytes = withUnsafeBytes(of: device.uuid) { Data($0) }
    bytes.append(UInt8(page >> 8))
    bytes.append(UInt8(truncatingIfNeeded: page))
    return try wrap(bytes, tag: 5, length: 24, parent: parent)
  }

  func partitionInfo(_ name: String, in parent: [String]) throws -> (device: UUID, page: UInt16) {
    guard parent.count == 2, SyncRemotePath.isPartition(name)
    else { throw SyncFailure.invalidListing }
    let bytes = try unwrap(name, tag: 5, length: 18, parent: parent)
    return (Self.device(from: bytes), UInt16(bytes[16]) << 8 | UInt16(bytes[17]))
  }

  func path(for shard: ActivitySyncShard) throws -> [String] {
    let month = try directoryName(shard.month, in: [])
    let day = try directoryName(shard.day, in: [month])
    return try [month, day, shardName(shard, in: [month, day])]
  }

  func seal(_ plaintext: Data, at path: [String]) throws -> Data {
    guard SyncRemotePath.validShardObject(path)
    else { throw SyncFailure.invalidListing }
    guard plaintext.count <= SyncRemotePath.maximumBytes - Self.overhead else {
      throw SyncFailure.limit
    }
    return try Self.seal(plaintext, key: encryptionKey, context: context(for: path))
  }

  func open(_ ciphertext: Data, at path: [String]) throws -> Data {
    guard SyncRemotePath.validShardObject(path)
    else { throw SyncFailure.invalidListing }
    guard ciphertext.count <= SyncRemotePath.maximumBytes else {
      throw SyncFailure.limit
    }
    return try Self.open(ciphertext, key: encryptionKey, context: context(for: path))
  }

  private func context(for path: [String]) -> Data {
    Data(("XStats.Activity.v2/shard/" + path.joined(separator: "/")).utf8)
  }
}
