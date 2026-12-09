// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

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

  static func encode(_ sessions: [ActivitySession]) throws -> Data {
    guard sessions.count <= Self.batchSize else { throw SyncFailure.limit }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(sessions)
    guard data.count <= SyncRemotePath.maximumBytes - SyncCipher.overhead else {
      throw SyncFailure.limit
    }
    return data
  }

  func decode(_ data: Data) throws -> [ActivitySession] {
    guard data.count <= SyncRemotePath.maximumBytes - SyncCipher.overhead else {
      throw SyncFailure.limit
    }
    guard SyncCipher.checksum(data) == digest else { throw SyncFailure.invalidShard }
    let sessions = try JSONDecoder().decode([ActivitySession].self, from: data)
    guard !sessions.isEmpty, sessions.count <= Self.batchSize else {
      throw SyncFailure.limit
    }
    var ids = Set<UUID>()
    for session in sessions {
      try Task.checkCancellation()
      guard session.deviceID == device, session.start.timeIntervalSince1970 >= -62_135_596_800,
        session.end.timeIntervalSince1970 <= 253_402_300_800, session.start < session.end,
        Self.day(of: session.start) == day, ids.insert(session.id).inserted
      else { throw SyncFailure.invalidShard }
    }
    return sessions
  }
}

/// 失败分片保留重试机会，不能阻塞其他设备。
actor ActivitySyncEngine {
  private var lastMonth = ""
  private var cursors: [String: String] = [:]
  private var importedRecords = false
  private(set) var continuationDay: String?

  func run(
    store: ActivityStore, round: SyncRound,
    mode: SyncMode = .automatic, now: Date = Date()
  ) async throws {
    try Task.checkCancellation()
    importedRecords = false
    defer {
      if importedRecords {
        NotificationCenter.default.post(name: .init("XStatsActivitySyncFinished"), object: store)
      }
    }
    let today = ActivitySyncShard.day(of: now)
    let current = String(today.prefix(7))
    let repository = round.repository
    let device = round.deviceID
    let root = try await repository.list([])
    let remote = try listedDirectories(
      root.subtracting([SyncRemotePath.marker, SyncRemotePath.metadata]), in: [],
      cipher: round.cipher)
    let days = try await store.localDays(deviceID: device)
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
          resume, listed: true, store: store, round: round, mode: mode)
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
            try await repository.list([remoteMonth]), in: [remoteMonth], cipher: round.cipher)
          guard remoteDays.keys.allSatisfy({ $0.hasPrefix(month) }) else {
            throw SyncFailure.invalidListing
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
              day, listed: remoteDays[day] != nil, store: store, round: round, mode: mode),
              continuationDay == nil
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

  private func listedDirectories(
    _ entries: Set<String>, in path: [String], cipher: SyncCipher
  ) throws -> [String: String] {
    var result: [String: String] = [:]
    for entry in entries {
      try Task.checkCancellation()
      let logical = try cipher.directoryName(from: entry, in: path)
      result[logical] = entry
    }
    return result
  }

  private func synchronize(
    _ day: String, listed: Bool, store: ActivityStore, round: SyncRound, mode: SyncMode
  ) async throws -> Bool {
    let cipher = round.cipher
    let repository = round.repository
    let device = round.deviceID
    let dataset = round.datasetIdentifier + "/" + device.uuidString
    let remoteMonth = try cipher.directoryName(String(day.prefix(7)), in: [])
    let parent = try [remoteMonth, cipher.directoryName(day, in: [remoteMonth])]
    let listing = listed ? try await repository.listObjects(parent) : SyncListing()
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
        if SyncRemotePath.isPartition(name) {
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
        let children = try await repository.listObjects(directory)
        if partition.device == device, ownPage.map({ $0.number < partition.page }) ?? true {
          ownPage = (partition.page, children.names.count)
        }
        for child in children.names {
          try Task.checkCancellation()
          let shard = try cipher.shard(from: child, day: day, in: directory)
          guard shard.device == partition.device else { throw SyncFailure.invalidShard }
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
    let receipts = try await store.syncReceipts(dataset: dataset, paths: Array(shards.keys))
    var published = Set<UUID>()
    var pending = [String: [String]]()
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
        pending[path.dropFirst(2).joined(separator: "/")] = path
      }
    }
    let names = Array(pending.keys)
    let selected = mode == .manual ? names.sorted() : slice(names, key: day, limit: 4)
    var unverifiedOwn = pending.values.count { shards[$0]?.device == device }
    for name in selected {
      guard let path = pending[name], let shard = shards[path] else { continue }
      do {
        guard let ciphertext = try await repository.read(path) else {
          throw SyncFailure.invalidListing
        }
        let sessions = try shard.decode(cipher.open(ciphertext, at: path))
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
    var outstanding = selected.count < names.count
    if unverifiedOwn == 0 && !ownListingFailed {
      // 手动同步遍历本轮快照；自动同步限制每轮批数，单个分片的上限相同。
      let batchSize = ActivitySyncShard.batchSize
      let missing = try await store.unpublishedSessions(
        on: day, deviceID: device, excluding: published,
        limit: mode == .manual ? nil : 2 * batchSize + 1)
      let count = mode == .manual ? missing.count : min(missing.count, 2 * batchSize)
      outstanding = outstanding || count < missing.count
      for offset in stride(from: 0, to: count, by: batchSize) {
        try Task.checkCancellation()
        let batch = Array(missing[offset..<min(offset + batchSize, missing.count)])
        let plaintext = try ActivitySyncShard.encode(batch)
        let shard = ActivitySyncShard(
          day: day, device: device, digest: SyncCipher.checksum(plaintext))
        var writeDirectory = parent
        if ownPage != nil || dayEntries >= SyncRemotePath.flatDayThreshold {
          var partition = ownPage ?? (number: 0, count: 0)
          if partition.count >= SyncRemotePath.flatDayThreshold {
            guard partition.number < UInt16.max else { throw SyncFailure.limit }
            partition = (partition.number + 1, 0)
          }
          if partition.count == 0 {
            guard dayEntries < SyncRemotePath.maximumEntries else {
              throw SyncFailure.limit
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
          else { throw SyncFailure.invalidShard }
        }
        try await store.insert(
          [],
          receipt: .init(
            dataset: dataset, path: path, ownRecords: batch.map(\.id), version: result.version))
      }
    }
    if let failure { throw failure }
    try Task.checkCancellation()
    return outstanding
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
