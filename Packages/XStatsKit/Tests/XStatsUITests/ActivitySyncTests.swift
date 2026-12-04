// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Foundation
import os
import Testing
@testable import XStatsUI

private actor Shards: ActivityCloudRetentionRepository {
  let key: SymmetricKey
  let createdVersion: String?
  var files: [[String]: Data] = [:]
  private var collections: Set<[String]> = []
  var listings = 0
  var writes = 0
  var reads = 0
  var markerCreateAttempts = 0
  var concurrentCreation = false
  var versions: [[String]: String] = [:]
  nonisolated let supportsCloudRetention: Bool
  let rejectsConditionalWrites: Bool
  let waitForProbeCancellation: Bool
  var retentionProbeStarted = false
  var serverDate: Date? = Date(timeIntervalSince1970: 1_700_000_000)
  var deleted: [[String]] = []
  var deleteRaceLeavesObject: Bool?

  init(
    key: SymmetricKey, createdVersion: String? = nil, supportsCloudRetention: Bool = false,
    rejectsConditionalWrites: Bool = false, waitForProbeCancellation: Bool = false
  ) {
    self.key = key
    self.createdVersion = createdVersion
    self.supportsCloudRetention = supportsCloudRetention
    self.rejectsConditionalWrites = rejectsConditionalWrites
    self.waitForProbeCancellation = waitForProbeCancellation
  }

  func list(_ path: [String]) -> Set<String> {
    listings += 1
    let directories = collections.compactMap { directory in
      directory.count == path.count + 1 && directory.starts(with: path)
        ? directory[path.count] : nil
    }
    let objects = files.keys.compactMap { key in
      key.count == path.count + 1 && key.starts(with: path) ? key[path.count] : nil
    }
    return Set(directories).union(objects)
  }

  func read(_ path: [String]) -> Data? {
    if ActivitySyncRemotePath.validActivityObject(path) { reads += 1 }
    return files[path]
  }

  func readVersioned(_ path: [String]) -> ActivitySyncVersionedObject? {
    read(path).map {
      .init(
        data: $0, version: ActivitySyncShard.checksum($0),
        serverDate: path == [ActivitySyncRemotePath.marker] ? serverDate : nil)
    }
  }

  func setServerDate(_ date: Date?) {
    serverDate = date
  }

  func verifyRetentionSupport() async throws {
    if rejectsConditionalWrites { throw ActivitySyncFailure.conditionalWritesUnavailable }
    retentionProbeStarted = true
    if waitForProbeCancellation { try await Task.sleep(for: .seconds(5)) }
  }

  func replaceMarker(_ data: Data, ifVersion version: String) -> Bool {
    let path = [ActivitySyncRemotePath.marker]
    guard files[path].map(ActivitySyncShard.checksum) == version else { return false }
    files[path] = data
    return true
  }

  func deleteActivityObject(_ path: [String], ifVersion version: String) -> Bool {
    guard files[path].map(ActivitySyncShard.checksum) == version else { return false }
    if let deleteRaceLeavesObject {
      self.deleteRaceLeavesObject = nil
      if deleteRaceLeavesObject {
        files[path]?.append(0)
      } else {
        files[path] = nil
      }
      return false
    }
    files[path] = nil
    deleted.append(path)
    return true
  }

  func simulateDeleteRace(leavingObject: Bool) {
    deleteRaceLeavesObject = leavingObject
  }

  func listActivityObjects(_ path: [String]) -> ActivitySyncListing {
    let names = list(path)
    return ActivitySyncListing(
      names: names,
      versions: Dictionary(
        uniqueKeysWithValues: names.compactMap { name in
          versions[path + [name]].map { (name, $0) }
        }))
  }

  func setVersion(_ version: String?, at path: [String], replacing data: Data? = nil) {
    versions[path] = version
    if let data {
      files[path] = data
      createCollections(for: path)
    }
  }

  func create(_ data: Data, at path: [String]) throws -> Bool {
    if path == [ActivitySyncRemotePath.marker] { markerCreateAttempts += 1 }
    guard files[path] == nil else { return false }
    createCollections(for: path)
    if ActivitySyncRemotePath.validActivityObject(path) {
      writes += 1
      if concurrentCreation {
        concurrentCreation = false
        let cipher = try fixtureCipher()
        let winner = try cipher.seal(cipher.open(data, at: path), at: path)
        #expect(winner != data)
        files[path] = winner
        return false
      }
    }
    files[path] = data
    return true
  }

  private func createCollections(for path: [String]) {
    // WebDAV 删除对象后仍保留其父目录。
    for depth in 1..<path.count { collections.insert(Array(path.prefix(depth))) }
  }

  func createWithVersion(_ data: Data, at path: [String]) async throws
    -> (created: Bool, version: String?)
  {
    guard try create(data, at: path) else { return (false, nil) }
    versions[path] = createdVersion
    return (true, createdVersion)
  }

  func simulateConcurrentCreation() { concurrentCreation = true }

  func fixtureCipher() throws -> ActivitySyncCipher {
    let cipher = ActivitySyncCipher(key: key)
    let path = [ActivitySyncRemotePath.marker]
    if let marker = files[path] {
      try cipher.authenticateMarker(Data(marker.prefix(ActivitySyncCipher.legacyMarkerLength)))
    } else {
      files[path] = try cipher.makeMarker()
    }
    return cipher
  }

  func seed(_ sessions: [ActivitySession], page: UInt16? = nil) throws -> [String] {
    let first = try #require(sessions.first)
    let data = try ActivitySyncShard.encode(sessions)
    let shard = ActivitySyncShard(
      day: ActivitySyncShard.day(of: first.start), device: first.deviceID,
      digest: ActivitySyncShard.checksum(data))
    let cipher = try fixtureCipher()
    var path = try cipher.path(for: shard)
    if let page {
      let day = Array(path.dropLast())
      let directory = try day + [cipher.partition(for: shard.device, page: page, in: day)]
      path = try directory + [cipher.shardName(shard, in: directory)]
    }
    files[path] = try cipher.seal(data, at: path)
    createCollections(for: path)
    return path
  }
}

struct ActivitySyncTests {
  @Test func sharedKeychainFailureDoesNotModifyAnEmptyRepository() async throws {
    let keychain = ActivitySharedKeys(
      read: { _ in throw ActivityKeys.Failure.unavailable },
      insert: { _, _ in throw ActivityKeys.Failure.unavailable },
      replace: { _, _ in throw ActivityKeys.Failure.unavailable })
    let repository = Shards(key: key)
    let engine = ActivitySyncEngine(key: key, sharedKeys: keychain)
    await #expect(throws: ActivityKeys.Failure.unavailable) {
      try await engine.run(
        store: ActivityStore(url: nil), device: UUID(), repository: repository, now: now)
    }
    #expect(await repository.files.isEmpty)
    #expect(await engine.authenticatedKey == nil)
  }

  @Test func authenticatedDatasetCannotSwitchToAnotherSharedKey() async throws {
    let otherKey = SymmetricKey(size: .bits256)
    let keychain = ActivitySharedKeys(
      read: { _ in otherKey },
      insert: { _, key in key },
      replace: { _, _ in })
    let repository = Shards(key: key)
    let store = ActivityStore(url: nil)
    let device = UUID()
    _ = try await repository.fixtureCipher()
    let engine = ActivitySyncEngine(key: key, sharedKeys: keychain)
    try await engine.run(store: store, device: device, repository: repository, now: now)
    let replacement = Shards(key: otherKey)
    _ = try await replacement.fixtureCipher()
    let before = await replacement.files
    await #expect(throws: ActivitySyncFailure.authenticationFailed) {
      try await engine.run(store: store, device: device, repository: replacement, now: now)
    }
    #expect(await replacement.files == before)
    #expect(await engine.authenticatedKey == key)
  }

  @Test func secondMacWaitsForTheSharedKeyThenJoinsAutomatically() async throws {
    let shared = OSAllocatedUnfairLock(initialState: [String: SymmetricKey]())
    let keychain = ActivitySharedKeys(
      read: { account in shared.withLock { $0[account] } },
      insert: { account, candidate in
        shared.withLock { items in
          if let existing = items[account] { return existing }
          items[account] = candidate
          return candidate
        }
      },
      replace: { account, key in shared.withLock { $0[account] = key } })
    let keyIsVisible = OSAllocatedUnfairLock(initialState: false)
    let secondKeychain = ActivitySharedKeys(
      read: { account in
        guard keyIsVisible.withLock({ $0 }) else { return nil }
        return try keychain.read(account)
      },
      insert: keychain.insert, replace: keychain.replace)
    let source = ActivityStore(url: nil)
    let destination = ActivityStore(url: nil)
    let sourceDevice = UUID()
    let secondDevice = UUID()
    let row = session(sourceDevice, offset: 0)
    try await source.insert([row])
    let repository = Shards(key: key)
    try await ActivitySyncEngine(key: key, sharedKeys: keychain).run(
      store: source, device: sourceDevice, repository: repository, now: now)
    let originalFiles = await repository.files
    let originalKeys = shared.withLock { $0 }
    let second = ActivitySyncEngine(key: SymmetricKey(size: .bits256), sharedKeys: secondKeychain)
    await #expect(throws: ActivitySyncFailure.keyPending) {
      try await second.run(
        store: destination, device: secondDevice, repository: repository, now: now)
    }
    #expect(await repository.files == originalFiles)
    #expect(shared.withLock { $0 } == originalKeys)
    keyIsVisible.withLock { $0 = true }
    try await second.run(store: destination, device: secondDevice, repository: repository, now: now)
    #expect(try await destination.sessions(in: DateInterval(start: now, duration: 60)) == [row])
    #expect(await second.authenticatedKey == key)
    #expect(await repository.files == originalFiles)
  }

  @Test func newMacsUseTheSharedKeyForIndependentEmptyFolders() async throws {
    let accountKey = SymmetricKey(size: .bits256)
    let keychain = ActivitySharedKeys(
      read: { account in account == "default" ? accountKey : nil },
      insert: { _, key in key },
      replace: { _, _ in })
    for _ in 0..<2 {
      let local = SymmetricKey(size: .bits256)
      let engine = ActivitySyncEngine(key: local, sharedKeys: keychain)
      let repository = Shards(key: accountKey)
      try await engine.run(
        store: ActivityStore(url: nil), device: UUID(), repository: repository, now: now)
      let bytes = try #require(await repository.read([ActivitySyncRemotePath.marker]))
      try ActivitySyncCipher(key: accountKey).authenticateMarker(bytes)
      #expect(throws: ActivitySyncFailure.self) {
        try ActivitySyncCipher(key: local).authenticateMarker(bytes)
      }
    }
  }

  @Test(arguments: [false, true])
  func explicitlyImportedKeyCannotFallBackToAStaleSharedKey(_ hasOldMarker: Bool) async throws {
    let oldKey = SymmetricKey(size: .bits256)
    let keychain = ActivitySharedKeys(
      read: { _ in oldKey },
      insert: { _, key in key },
      replace: { _, _ in })
    let engine = ActivitySyncEngine(key: key, sharedKeys: keychain, explicitlyImported: true)
    let repository = Shards(key: hasOldMarker ? oldKey : key)
    let store = ActivityStore(url: nil)
    let device = UUID()
    if hasOldMarker {
      _ = try await repository.fixtureCipher()
      let original = await repository.files
      await #expect(throws: ActivitySyncFailure.authenticationFailed) {
        try await engine.run(store: store, device: device, repository: repository, now: now)
      }
      #expect(await repository.files == original)
      #expect(await engine.authenticatedKey == nil)
    } else {
      try await engine.run(store: store, device: device, repository: repository, now: now)
      let bytes = try #require(await repository.read([ActivitySyncRemotePath.marker]))
      try ActivitySyncCipher(key: key).authenticateMarker(bytes)
      #expect(await engine.authenticatedKey == key)
    }
  }

  private let now = Date(timeIntervalSince1970: 1_700_000_000)
  private let key = SymmetricKey(size: .bits256)
  private func session(_ device: UUID, offset: Int) -> ActivitySession {
    let start = now.addingTimeInterval(Double(offset))
    return ActivitySession(
      id: UUID(), deviceID: device, appID: "app", appName: "App",
      category: "work", start: start, end: start.addingTimeInterval(1))
  }

  @Test func twoSQLiteDevicesRoundTripThroughSharedFolderWithoutDuplicateShards() async throws {
    let files = FileManager.default
    let workspace = files.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent("ActivitySyncTests-\(UUID().uuidString)", isDirectory: true)
    let shared = workspace.appendingPathComponent("shared", isDirectory: true)
    try files.createDirectory(at: shared, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: workspace) }
    let firstDevice = UUID()
    let secondDevice = UUID()
    let firstStore = ActivityStore(url: workspace.appendingPathComponent("first.sqlite"))
    let secondStore = ActivityStore(url: workspace.appendingPathComponent("second.sqlite"))
    let firstEngine = ActivitySyncEngine(key: key)
    let secondEngine = ActivitySyncEngine(key: key)
    let folder = ActivitySyncFolder(root: shared)
    var firstRows = [session(firstDevice, offset: 0), session(firstDevice, offset: 5)]
    firstRows[0].subcategory = "design"
    firstRows[0].deviceName = "before-rename (MacBook Air)"
    let deviceName = "studio-laptop (MacBook Air)"
    firstRows[1].deviceName = deviceName
    let secondRows = [session(secondDevice, offset: 10), session(secondDevice, offset: 15)]
    let day = ActivitySyncShard.day(of: now)
    let interval = DateInterval(start: now, duration: 60)
    #expect(try await secondStore.sessions(in: interval).isEmpty)

    try await firstStore.insert([firstRows[1]])
    try await firstStore.insert([firstRows[0]])
    try await firstEngine.run(store: firstStore, device: firstDevice, repository: folder, now: now)
    let storedMarker = try await folder.read([ActivitySyncRemotePath.marker])
    let marker = try #require(storedMarker)
    let encryptedRoot = try await folder.list([])
    let cipher = ActivitySyncCipher(key: key)
    try cipher.authenticateMarker(marker)
    let month = try cipher.directoryName(String(day.prefix(7)), in: [])
    let path = try [month, cipher.directoryName(day, in: [month])]
    let originalNames = try await folder.list(path)
    #expect(originalNames.count == 1)
    try await secondEngine.run(
      store: secondStore, device: secondDevice, repository: folder, now: now)
    #expect(try await secondStore.sessions(in: interval) == firstRows)

    try await secondStore.insert(secondRows)
    try await secondEngine.run(
      store: secondStore, device: secondDevice, repository: folder, now: now)
    try await firstEngine.run(store: firstStore, device: firstDevice, repository: folder, now: now)
    #expect(try await firstStore.sessions(in: interval) == firstRows + secondRows)
    let names = try await folder.list(path)
    #expect(names.count == 2)
    #expect(originalNames.isSubset(of: names))

    try await ActivitySyncEngine(key: key).run(
      store: firstStore, device: firstDevice, repository: folder, now: now)
    try await ActivitySyncEngine(key: key).run(
      store: secondStore, device: secondDevice, repository: folder, now: now)
    #expect(try await firstStore.sessions(in: interval) == firstRows + secondRows)
    #expect(try await secondStore.sessions(in: interval) == firstRows + secondRows)
    #expect(try await secondStore.deviceNames() == [firstDevice: deviceName])
    #expect(try await firstStore.deviceNames() == [firstDevice: deviceName])
    #expect(try await folder.list(path) == names)
    for name in names {
      let shard = try cipher.shard(from: name, day: day, in: path)
      let object = path + [name]
      let stored = try await folder.read(object)
      let ciphertext = try #require(stored)
      let plaintext = try cipher.open(ciphertext, at: object)
      #expect(ciphertext != plaintext)
      #expect(ciphertext.range(of: Data("appName".utf8)) == nil)
      #expect(ciphertext.range(of: Data(deviceName.utf8)) == nil)
      #expect(!name.contains(shard.device.uuidString.lowercased()))
      #expect(!name.contains(shard.digest))
      #expect(!path.contains(day))
      #expect(!path.contains(shard.month))
      let rows = try shard.decode(plaintext)
      #expect(rows == (shard.device == firstDevice ? firstRows : secondRows))
    }

    let wrongKey = SymmetricKey(size: .bits256)
    let wrongDevice = UUID()
    let wrongStore = ActivityStore(url: nil)
    let localOnly = session(wrongDevice, offset: 20)
    try await wrongStore.insert([localOnly])
    await #expect(throws: ActivitySyncFailure.authenticationFailed) {
      try await ActivitySyncEngine(key: wrongKey).run(
        store: wrongStore, device: wrongDevice, repository: folder, mode: .manual, now: now)
    }
    let unchanged = try await wrongStore.sessions(in: interval)
    let finalNames = try await folder.list(path)
    let finalRoot = try await folder.list([])
    #expect(unchanged == [localOnly])
    #expect(finalNames == names)
    #expect(finalRoot == encryptedRoot)
  }

  @Test func independentlyBootstrappedFoldersMergeDespiteDifferentSameKeyMarkers() async throws {
    let files = FileManager.default
    let workspace = files.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent("ActivitySyncOffline-\(UUID().uuidString)", isDirectory: true)
    defer { try? files.removeItem(at: workspace) }
    let firstRoot = workspace.appendingPathComponent("first", isDirectory: true)
    let secondRoot = workspace.appendingPathComponent("second", isDirectory: true)
    let mergedRoot = workspace.appendingPathComponent("merged", isDirectory: true)
    for root in [firstRoot, secondRoot, mergedRoot] {
      try files.createDirectory(at: root, withIntermediateDirectories: true)
    }

    let firstDevice = UUID()
    let secondDevice = UUID()
    let firstStore = ActivityStore(url: workspace.appendingPathComponent("first.sqlite"))
    let secondStore = ActivityStore(url: workspace.appendingPathComponent("second.sqlite"))
    let firstRow = session(firstDevice, offset: 0)
    let secondRow = session(secondDevice, offset: 5)
    try await firstStore.insert([firstRow])
    try await secondStore.insert([secondRow])
    let firstEngine = ActivitySyncEngine(key: key)
    let secondEngine = ActivitySyncEngine(key: key)
    let firstFolder = ActivitySyncFolder(root: firstRoot)
    let secondFolder = ActivitySyncFolder(root: secondRoot)
    let mergedFolder = ActivitySyncFolder(root: mergedRoot)
    try await firstEngine.run(
      store: firstStore, device: firstDevice, repository: firstFolder, now: now)
    try await secondEngine.run(
      store: secondStore, device: secondDevice, repository: secondFolder, now: now)

    let markerPath = [ActivitySyncRemotePath.marker]
    let firstMarkerBytes = try await firstFolder.read(markerPath)
    let secondMarkerBytes = try await secondFolder.read(markerPath)
    let firstMarker = try #require(firstMarkerBytes)
    let secondMarker = try #require(secondMarkerBytes)
    #expect(firstMarker != secondMarker)
    let cipher = ActivitySyncCipher(key: key)
    let identifier = try cipher.authenticateMarker(firstMarker)
    #expect(try cipher.authenticateMarker(secondMarker) == identifier)
    #expect(await firstEngine.datasetIdentifier == identifier)
    #expect(await secondEngine.datasetIdentifier == identifier)
    let markerCreated = try await mergedFolder.create(secondMarker, at: markerPath)
    #expect(markerCreated)
    let markerConflict = try await mergedFolder.create(firstMarker, at: markerPath)
    #expect(!markerConflict)

    let day = ActivitySyncShard.day(of: now)
    let month = try cipher.directoryName(String(day.prefix(7)), in: [])
    let parent = try [month, cipher.directoryName(day, in: [month])]
    for source in [firstFolder, secondFolder] {
      let names = try await source.list(parent)
      let name = try #require(names.first)
      #expect(names.count == 1)
      let object = parent + [name]
      let stored = try await source.read(object)
      let ciphertext = try #require(stored)
      let copied = try await mergedFolder.create(ciphertext, at: object)
      #expect(copied)
    }

    // 模拟云盘保留第二个标记，但合并两台设备未修改过的密文分片。
    try await firstEngine.run(
      store: firstStore, device: firstDevice, repository: mergedFolder, now: now)
    try await secondEngine.run(
      store: secondStore, device: secondDevice, repository: mergedFolder, mode: .manual, now: now)
    let interval = DateInterval(start: now, duration: 60)
    let firstRows = try await firstStore.sessions(in: interval)
    let secondRows = try await secondStore.sessions(in: interval)
    let names = try await mergedFolder.list(parent)
    let marker = try await mergedFolder.read(markerPath)
    #expect(firstRows == [firstRow, secondRow])
    #expect(secondRows == firstRows)
    #expect(names.count == 2)
    #expect(marker == secondMarker)
    #expect(await firstEngine.datasetIdentifier == identifier)
  }

  @Test func concurrentCreationAcceptsDifferentCiphertextForSameShardAndRetryAddsNothing()
    async throws
  {
    let repository = Shards(key: key)
    let device = UUID()
    let store = ActivityStore(url: nil)
    try await store.insert([session(device, offset: 0)])
    await repository.simulateConcurrentCreation()
    try await ActivitySyncEngine(key: key).run(
      store: store, device: device, repository: repository, now: now)
    let once = await repository.files
    #expect(once.count == 2)
    #expect(await repository.reads == 1)

    try await ActivitySyncEngine(key: key).run(
      store: store, device: device, repository: repository, now: now)
    let twice = await repository.files
    #expect(once == twice)
    #expect(await repository.writes == 1)
  }

  @Test func cloudCleanupPreservesCrossingIntervalsAndPreventsExpiredUploads() async throws {
    let repository = Shards(key: key, supportsCloudRetention: true)
    let device = UUID()
    let peer = UUID()
    let store = ActivityStore(url: nil)
    let utcMidnight = try ActivitySyncShard.utc.parse(ActivitySyncShard.day(of: now))
    let cutoff = utcMidnight.addingTimeInterval(-30 * 86_400)
    let expired = ActivitySession(
      id: UUID(), deviceID: peer, appID: "app", appName: "App", category: "work",
      start: cutoff.addingTimeInterval(-60), end: cutoff)
    let crossing = ActivitySession(
      id: UUID(), deviceID: peer, appID: "app", appName: "App", category: "work",
      start: cutoff.addingTimeInterval(-60), end: cutoff.addingTimeInterval(1))
    let heldLocally = ActivitySession(
      id: UUID(), deviceID: device, appID: "app", appName: "App", category: "work",
      start: expired.start, end: expired.end)
    try await store.insert([heldLocally])
    let mixed = try await repository.seed([expired, crossing], page: 0)
    let local = try await repository.seed([heldLocally])
    let engine = ActivitySyncEngine(key: key)
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: now)
    #expect(await repository.deleted.isEmpty)
    let snapshot = try #require(await engine.cloudRetentionSnapshot)
    #expect(snapshot.policy == nil)

    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: now,
      recordsActivity: false,
      retentionChange: .init(selection: .thirtyDays, markerID: snapshot.markerID, revision: nil))
    #expect(Set(await repository.deleted) == [mixed, local])
    let files = await repository.files
    let upgraded = try #require(files[[ActivitySyncRemotePath.marker]])
    #expect(throws: ActivitySyncFailure.authenticationFailed) {
      try ActivitySyncCipher(key: key).authenticateMarker(upgraded)
    }
    let replacement = try #require(
      files.first { ActivitySyncRemotePath.validActivityObject($0.key) })
    let day = ActivitySyncShard.day(of: crossing.start)
    let cipher = ActivitySyncCipher(key: key)
    let shard = try cipher.shard(
      from: try #require(replacement.key.last), day: day, in: Array(replacement.key.dropLast()))
    #expect(try shard.decode(cipher.open(replacement.value, at: replacement.key)) == [crossing])

    let second = ActivitySyncEngine(key: key)
    let freshStore = ActivityStore(url: nil)
    // 模拟协议升级前已开始、在升级后才完成的旧版写入。
    _ = try await repository.seed([expired])
    try await second.run(
      store: freshStore, device: device, repository: repository, mode: .manual, now: now)
    #expect(await second.cloudRetentionSnapshot?.policy?.selection == .thirtyDays)
    #expect(await repository.files == files)
    let interval = DateInterval(start: expired.start, end: crossing.end)
    #expect(try await freshStore.sessions(in: interval) == [crossing])
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: now)
    #expect(await repository.files == files)
    #expect(try await store.sessions(in: interval).contains(heldLocally))
  }

  @Test(arguments: [false, true])
  func retainedEmptyCollectionsDoNotRequireRescanningEveryDay(paged: Bool) async throws {
    let repository = Shards(key: key, supportsCloudRetention: true)
    let device = UUID()
    let peer = UUID()
    let store = ActivityStore(url: nil)
    let clock = OSAllocatedUnfairLock(initialState: ContinuousClock.now)
    let engine = ActivitySyncEngine(key: key, clockNow: { clock.withLock { $0 } })
    let first = try ActivitySyncShard.utc.parse("2022-10-01")
    let cutoff = try ActivitySyncShard.utc.parse("2023-10-01")
    await repository.setServerDate(cutoff.addingTimeInterval(30 * 86_400))
    for offset in 0..<365 {
      let start = first.addingTimeInterval(Double(offset) * 86_400)
      _ = try await repository.seed(
        [
          .init(
            id: UUID(), deviceID: peer, appID: "app", appName: "App", category: "work",
            start: start, end: start.addingTimeInterval(60))
        ], page: paged ? 0 : nil)
    }
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: now,
      recordsActivity: false)
    let snapshot = try #require(await engine.cloudRetentionSnapshot)
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: now,
      recordsActivity: false,
      retentionChange: .init(selection: .thirtyDays, markerID: snapshot.markerID, revision: nil))
    #expect(await repository.deleted.count == 365)

    let before = await repository.listings
    #expect(before == 13 + (paged ? 730 : 365))
    let reads = await repository.reads
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: now)
    let repeatedListings = await repository.listings - before
    #expect(repeatedListings == 13)
    #expect(await repository.reads == reads)
    #expect(await repository.deleted.count == 365)

    let expired = ActivitySession(
      id: UUID(), deviceID: peer, appID: "app", appName: "App", category: "work",
      start: cutoff.addingTimeInterval(-60), end: cutoff)
    let crossing = ActivitySession(
      id: UUID(), deviceID: peer, appID: "app", appName: "App", category: "work",
      start: expired.start, end: cutoff.addingTimeInterval(60))
    let late = try await repository.seed([expired, crossing], page: paged ? 0 : nil)
    clock.withLock { $0 += .seconds(60) }
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: now)
    #expect(await repository.deleted.contains(late))
    let interval = DateInterval(start: crossing.start, end: crossing.end)
    #expect(try await store.sessions(in: interval) == [crossing])

    let local = ActivitySession(
      id: UUID(), deviceID: device, appID: "app", appName: "App", category: "work",
      start: crossing.start.addingTimeInterval(-86_400), end: crossing.end)
    try await store.insert([local])
    let writes = await repository.writes
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: now)
    #expect(await repository.writes == writes + 1)
  }

  @Test func automaticCleanupRevisitsDaysWithUnscannedPartitions() async throws {
    let repository = Shards(key: key, supportsCloudRetention: true)
    let device = UUID()
    let peer = UUID()
    let store = ActivityStore(url: nil)
    let engine = ActivitySyncEngine(key: key)
    for page in 0..<5 {
      _ = try await repository.seed(
        [session(peer, offset: -40 * 86_400 + page)], page: UInt16(page))
    }
    try await engine.run(
      store: store, device: device, repository: repository, now: now,
      recordsActivity: false)
    let snapshot = try #require(await engine.cloudRetentionSnapshot)
    try await engine.run(
      store: store, device: device, repository: repository, now: now, recordsActivity: false,
      retentionChange: .init(selection: .thirtyDays, markerID: snapshot.markerID, revision: nil))
    #expect(await repository.deleted.count == 4)
    try await engine.run(
      store: store, device: device, repository: repository, now: now,
      recordsActivity: false)
    #expect(await repository.deleted.count == 5)
  }

  @Test func automaticCleanupContinuesTheSameDayWithUnselectedShards() async throws {
    let repository = Shards(key: key, supportsCloudRetention: true)
    let device = UUID()
    let store = ActivityStore(url: nil)
    let engine = ActivitySyncEngine(key: key)
    var firstDay: Set<[String]> = []
    for offset in 0..<5 {
      let expired = session(device, offset: -40 * 86_400 + offset)
      firstDay.insert(try await repository.seed([expired]))
    }
    _ = try await repository.seed([session(device, offset: -39 * 86_400)])
    try await engine.run(
      store: store, device: device, repository: repository, now: now, recordsActivity: false)
    let snapshot = try #require(await engine.cloudRetentionSnapshot)
    try await engine.run(
      store: store, device: device, repository: repository, now: now, recordsActivity: false,
      retentionChange: .init(selection: .thirtyDays, markerID: snapshot.markerID, revision: nil))
    let firstRound = Set(await repository.deleted)
    #expect(firstRound.count == 4 && firstRound.isSubset(of: firstDay))
    let expectedDay = ActivitySyncShard.day(of: now.addingTimeInterval(-40 * 86_400))
    #expect(await engine.continuationDay == expectedDay)

    try await engine.run(
      store: store, device: device, repository: repository, now: now, recordsActivity: false)
    #expect(firstDay.isSubset(of: Set(await repository.deleted)))
  }

  @Test(arguments: [false, true])
  func cleanupRechecksPathAfterConditionalDeleteLosesRace(leavesObject: Bool) async throws {
    let repository = Shards(key: key, supportsCloudRetention: true)
    let store = ActivityStore(url: nil)
    let device = UUID()
    let path = try await repository.seed([session(device, offset: -40 * 86_400)])
    let engine = ActivitySyncEngine(key: key)
    try await engine.run(
      store: store, device: device, repository: repository, now: now, recordsActivity: false)
    let snapshot = try #require(await engine.cloudRetentionSnapshot)
    let change = ActivityCloudRetention.Change(
      selection: .thirtyDays, markerID: snapshot.markerID, revision: nil)
    await repository.simulateDeleteRace(leavingObject: leavesObject)
    if leavesObject {
      await #expect(throws: ActivitySyncFailure.shardChanged) {
        try await engine.run(
          store: store, device: device, repository: repository, now: now, recordsActivity: false,
          retentionChange: change)
      }
    } else {
      try await engine.run(
        store: store, device: device, repository: repository, now: now, recordsActivity: false,
        retentionChange: change)
    }
    #expect((await repository.files[path] != nil) == leavesObject)
    #expect(await repository.reads == 2)
  }

  @Test func cloudCleanupRequiresConditionalSupportAndFreshConfirmation() async throws {
    for rejects in [true, false] {
      let repository = Shards(
        key: key, supportsCloudRetention: true, rejectsConditionalWrites: rejects)
      let device = UUID()
      let store = ActivityStore(url: nil)
      _ = try await repository.seed([session(device, offset: 0)])
      let engine = ActivitySyncEngine(key: key)
      try await engine.run(
        store: store, device: device, repository: repository, now: now, recordsActivity: false)
      let initial = try #require(await engine.cloudRetentionSnapshot)
      let files = await repository.files
      let change = ActivityCloudRetention.Change(
        selection: .thirtyDays, markerID: initial.markerID, revision: nil)
      if rejects {
        await #expect(throws: ActivitySyncFailure.conditionalWritesUnavailable) {
          try await engine.run(
            store: store, device: device, repository: repository, mode: .manual,
            now: now.addingTimeInterval(60 * 86_400), recordsActivity: false,
            retentionChange: change)
        }
        #expect(await repository.files == files)
        continue
      }
      try await engine.run(
        store: store, device: device, repository: repository, now: now,
        recordsActivity: false, retentionChange: change)
      let second = ActivitySyncEngine(key: key)
      await #expect(throws: ActivitySyncFailure.retentionChanged) {
        try await second.run(
          store: store, device: device, repository: repository, mode: .manual,
          now: now.addingTimeInterval(60 * 86_400), recordsActivity: false, retentionChange: change)
      }
      let current = try #require(await second.cloudRetentionSnapshot?.policy)
      try await second.run(
        store: store, device: device, repository: repository, mode: .manual,
        now: now.addingTimeInterval(60 * 86_400), recordsActivity: false,
        retentionChange: .init(
          selection: .forever, markerID: initial.markerID, revision: current.revision))
      #expect(await second.cloudRetentionSnapshot?.policy?.selection == .forever)
      #expect(await second.cloudRetentionSnapshot?.policy?.cutoffDay == current.cutoffDay)
      #expect(await repository.deleted.isEmpty)
    }
  }

  @MainActor
  @Test func disablingSyncCancelsTheRetentionChangeBeforeAnyCloudMutation() async throws {
    let suite = "ActivityCloudRetentionTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(ActivitySyncProvider.webDAV.rawValue, forKey: "activity.sync.provider")
    defaults.set("https://example.test/share/", forKey: "activity.sync.address")
    let repository = Shards(key: key, supportsCloudRetention: true, waitForProbeCancellation: true)
    _ = try await repository.seed([session(UUID(), offset: 0)])
    let initial = await repository.files
    let controller = ActivitySyncController(
      store: ActivityStore(url: nil), deviceID: UUID(), defaults: defaults, repository: repository)
    defer { controller.setEnabled(false) }
    try await controller.importRecoveryCode(ActivityKeys.recoveryCode(for: key))
    controller.setIntervalMinutes(0)
    controller.setEnabled(true)
    controller.setSession(available: true, recordsActivity: false)
    controller.syncNow()
    for _ in 0..<100 where controller.syncing { try await Task.sleep(for: .milliseconds(10)) }
    let change = try #require(controller.cloudRetentionChange(to: .thirtyDays))
    controller.applyCloudRetention(change)
    for _ in 0..<100 {
      if await repository.retentionProbeStarted { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    try #require(await repository.retentionProbeStarted)
    controller.setEnabled(false)
    for _ in 0..<100 where controller.syncing { try await Task.sleep(for: .milliseconds(10)) }
    #expect(!controller.syncing)
    #expect(!controller.showsCloudRetention)
    #expect(await repository.files == initial)
    controller.setEnabled(true)
    controller.syncNow()
    for _ in 0..<100 where controller.syncing { try await Task.sleep(for: .milliseconds(10)) }
    #expect(controller.cloudRetentionSelection == .forever)
  }

  @Test func cloudCutoffRequiresAgreementBetweenServerAndMacClocks() async throws {
    let repository = Shards(key: key, supportsCloudRetention: true)
    let device = UUID()
    let store = ActivityStore(url: nil)
    let path = try await repository.seed([session(device, offset: 0)])
    let engine = ActivitySyncEngine(key: key)
    let fastClock = now.addingTimeInterval(90 * 86_400)
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: fastClock,
      recordsActivity: false)
    let snapshot = try #require(await engine.cloudRetentionSnapshot)
    let change = ActivityCloudRetention.Change(
      selection: .thirtyDays, markerID: snapshot.markerID, revision: nil)
    await repository.setServerDate(nil)
    await #expect(throws: ActivitySyncFailure.retentionClockUnavailable) {
      try await engine.run(
        store: store, device: device, repository: repository, mode: .manual, now: fastClock,
        recordsActivity: false, retentionChange: change)
    }
    #expect(await repository.retentionProbeStarted == false)
    await repository.setServerDate(now)
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: fastClock,
      recordsActivity: false, retentionChange: change)
    #expect(await repository.deleted.isEmpty)
    await repository.setServerDate(nil)
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: fastClock,
      recordsActivity: false)
    #expect(await repository.deleted.isEmpty)
    let future = now.addingTimeInterval(60 * 86_400)
    await repository.setServerDate(future)
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: now,
      recordsActivity: false)
    // 本机时钟只允许一天余量，因此服务器单独快进仍不足以删除分片。
    let limitedCutoff = ActivitySyncShard.day(of: now.addingTimeInterval(-29 * 86_400))
    #expect(await engine.cloudRetentionSnapshot?.policy?.cutoffDay == limitedCutoff)
    #expect(await repository.files[path] != nil)
    #expect(await repository.deleted.isEmpty)

    // 已承诺的截止日不可撤回，服务器时间回拨后仍保留该截止日。
    await repository.setServerDate(now)
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: now,
      recordsActivity: false)
    #expect(await engine.cloudRetentionSnapshot?.policy?.cutoffDay == limitedCutoff)

    await repository.setServerDate(future)
    try await engine.run(
      store: store, device: device, repository: repository, mode: .manual, now: future,
      recordsActivity: false)
    #expect(await repository.deleted == [path])
  }

  @Test func rebuildingWithSameDeviceRestoresAllShardsBeforePublishing() async throws {
    let device = UUID()
    let repository = Shards(key: key)
    let original = (0..<7).map { session(device, offset: $0) }
    for row in original { _ = try await repository.seed([row]) }
    let store = ActivityStore(url: nil)
    let newRow = session(device, offset: 9)
    try await store.insert([newRow] + Array(original.suffix(3)))
    let engine = ActivitySyncEngine(key: key)
    try await engine.run(store: store, device: device, repository: repository, now: now)
    #expect(await repository.reads == 4)
    #expect(await repository.writes == 0)
    try await engine.run(store: store, device: device, repository: repository, now: now)
    #expect(await repository.writes == 1)
    let files = await repository.files.filter { $0.key.count == 3 }
    let cipher = try await repository.fixtureCipher()
    #expect(files.count == 8)
    for (path, data) in files {
      let shard = try cipher.shard(
        from: path[2], day: ActivitySyncShard.day(of: now), in: Array(path.prefix(2)))
      let rows = try shard.decode(cipher.open(data, at: path))
      #expect(rows.count == 1)
    }
    let data = try await store.unpublishedSessions(
      on: ActivitySyncShard.day(of: now), deviceID: device, excluding: [], limit: nil)
    #expect(Set(data.map(\.id)) == Set((original + [newRow]).map(\.id)))
    try await engine.run(store: store, device: device, repository: repository, now: now)
    #expect(await repository.reads == 7)
    #expect(await repository.writes == 1)
  }

  @Test func initiallyEmptyDeviceImportsAndPicksUpNewSameDayRecords() async throws {
    let source = UUID()
    let local = UUID()
    let engine = ActivitySyncEngine(key: key)
    let repository = Shards(key: key)
    let store = ActivityStore(url: nil)
    let first = session(source, offset: 0)
    let second = session(source, offset: 1)
    _ = try await repository.seed([first])
    try await confirmation("Imported records refresh the activity page") { notified in
      let observer = NotificationCenter.default.addObserver(
        forName: .init("XStatsActivitySyncFinished"), object: nil, queue: nil
      ) { note in
        if note.object as? ActivityStore === store { notified() }
      }
      defer { NotificationCenter.default.removeObserver(observer) }
      try await engine.run(store: store, device: local, repository: repository, now: now)
    }
    _ = try await repository.seed([second])
    try await engine.run(store: store, device: local, repository: repository, now: now)
    try await engine.run(store: store, device: local, repository: repository, now: now)
    #expect(await repository.reads == 2)
    #expect(await repository.writes == 0)
    let data = try await store.unpublishedSessions(
      on: ActivitySyncShard.day(of: now), deviceID: source, excluding: [], limit: nil)
    #expect(data == [first, second])
  }

  @Test func sqliteReceiptsSurviveReopeningAndAvoidReadingUnchangedShards() async throws {
    let repository = Shards(key: key)
    let first = UUID()
    let second = UUID()
    let workspace = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: workspace) }
    let url = workspace.appending(path: "activity.sqlite")
    let key = self.key
    let initial = ActivityStore(url: url, keyProvider: { key })
    let local = session(first, offset: 0)
    let remote = session(second, offset: 2)
    try await initial.insert([local])
    _ = try await repository.seed([remote])
    try await ActivitySyncEngine(key: key).run(
      store: initial, device: first, repository: repository, now: now)
    let reads = await repository.reads
    let writes = await repository.writes
    let reopened = ActivityStore(url: url, keyProvider: { key })
    try await ActivitySyncEngine(key: key).run(
      store: reopened, device: first, repository: repository, now: now)
    #expect(await repository.reads == reads)
    #expect(await repository.writes == writes)
    #expect(
      try await reopened.sessions(in: DateInterval(start: now, duration: 60)) == [local, remote])
  }

  @MainActor
  @Test(arguments: [true, false])
  func extendingRetentionRestoresUnchangedCloudHistory(filteredOnImport: Bool) async throws {
    let suite = "ActivityRetentionTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let workspace = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: workspace)
    }
    let settings = AppSettings(defaults: defaults)
    settings.activityRetention = filteredOnImport ? .thirtyDays : .forever
    let url = workspace.appending(path: "activity.sqlite")
    let key = self.key
    let retention: @MainActor @Sendable () -> ActivityRetention = { settings.activityRetention }
    let initial = ActivityStore(url: url, retention: retention, keyProvider: { key })
    let repository = Shards(key: key)
    let device = UUID()
    let current = Date()
    let start = current.addingTimeInterval(-45 * 86_400)
    let old = ActivitySession(
      id: UUID(), deviceID: UUID(), appID: "app", appName: "App", category: "work",
      start: start, end: start.addingTimeInterval(1))
    let path = try await repository.seed([old])
    await repository.setVersion("unchanged", at: path)
    let interval = DateInterval(start: start, end: old.end)
    let mode: ActivitySyncMode = filteredOnImport ? .manual : .automatic
    try await ActivitySyncEngine(key: key).run(
      store: initial, device: device, repository: repository, mode: mode, now: current)
    #expect(await repository.reads == 1)
    if !filteredOnImport {
      #expect(try await initial.sessions(in: interval) == [old])
      settings.activityRetention = .thirtyDays
      try await initial.pruneExpired()
    }
    #expect(try await initial.sessions(in: interval).isEmpty)

    let reopened = ActivityStore(url: url, retention: retention, keyProvider: { key })
    let engine = ActivitySyncEngine(key: key)
    try await engine.run(
      store: reopened, device: device, repository: repository, mode: mode, now: current)
    #expect(await repository.reads == 1)

    settings.activityRetention = filteredOnImport ? .ninetyDays : .forever
    try await engine.run(
      store: reopened, device: device, repository: repository, mode: mode, now: current)
    #expect(await repository.reads == 2)
    #expect(try await reopened.sessions(in: interval) == [old])
    try await engine.run(
      store: reopened, device: device, repository: repository, mode: mode, now: current)
    #expect(await repository.reads == 2)
    #expect(await repository.writes == 0)
  }

  @Test func changedCiphertextAtAListedPathIsNotTrustedFromTheReceipt() async throws {
    let repository = Shards(key: key)
    let source = UUID()
    let reader = UUID()
    let store = ActivityStore(url: nil)
    let path = try await repository.seed([session(source, offset: 0)])
    await repository.setVersion("original", at: path)
    try await ActivitySyncEngine(key: key).run(
      store: store, device: reader, repository: repository, now: now)
    try await ActivitySyncEngine(key: key).run(
      store: store, device: reader, repository: repository, now: now)
    #expect(await repository.reads == 1)
    await repository.setVersion("modified", at: path, replacing: Data(repeating: 0, count: 64))
    await #expect(throws: ActivitySyncFailure.authenticationFailed) {
      try await ActivitySyncEngine(key: key).run(
        store: store, device: reader, repository: repository, now: now)
    }
    #expect(await repository.reads == 2)
  }

  @Test(arguments: ["original", nil] as [String?])
  func createdShardsOnlyNeedReadingWhenTheirVersionChanges(_ version: String?) async throws {
    let repository = Shards(key: key, createdVersion: version)
    let device = UUID()
    let store = ActivityStore(url: nil)
    let engine = ActivitySyncEngine(key: key)
    try await store.insert([session(device, offset: 0)])

    try await engine.run(store: store, device: device, repository: repository, now: now)
    try await engine.run(store: store, device: device, repository: repository, now: now)
    #expect(await repository.reads == 0)
    let paths = await repository.files.keys.filter(ActivitySyncRemotePath.validActivityObject)
    let path = try #require(paths.first)
    await repository.setVersion("updated", at: path)
    try await engine.run(store: store, device: device, repository: repository, now: now)
    #expect(await repository.reads == 1)
    await repository.setVersion(nil, at: path)
    try await engine.run(store: store, device: device, repository: repository, now: now)
    try await engine.run(store: store, device: device, repository: repository, now: now)
    #expect(await repository.reads == 2)
    #expect(await repository.writes == 1)
  }

  @Test func busyDaysRotateEncryptedDevicePartitionsWithoutDroppingFlatHistory() async throws {
    let repository = Shards(key: key)
    let source = UUID()
    let local = UUID()
    let limit = ActivitySyncRemotePath.flatDayThreshold
    let flat = (0..<limit).map { session(source, offset: $0) }
    let partitioned = (0..<limit).map { session(local, offset: limit + $0) }
    for row in flat { _ = try await repository.seed([row]) }
    for row in partitioned { _ = try await repository.seed([row], page: 0) }
    let added = session(local, offset: 2 * limit)
    let store = ActivityStore(url: nil)
    try await store.insert([added])
    try await ActivitySyncEngine(key: key).run(
      store: store, device: local, repository: repository, mode: .manual, now: now)
    let files = await repository.files
    let cipher = try await repository.fixtureCipher()
    let shard = try #require(
      files.first {
        $0.key.count == 4
          && (try? cipher.partitionInfo(
            $0.key[2], in: Array($0.key.prefix(2))
          ).page) == 1
      })
    let remoteShard = try cipher.shard(
      from: shard.key[3], day: ActivitySyncShard.day(of: added.start),
      in: Array(shard.key.dropLast()))
    #expect(try remoteShard.decode(cipher.open(shard.value, at: shard.key)) == [added])
    let folderURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folderURL) }
    let folder = ActivitySyncFolder(root: folderURL)
    #expect(try await folder.create(shard.value, at: shard.key))
    let cloudDirectory = Array(shard.key.dropLast())
    let listing = try await folder.listActivityObjects(cloudDirectory)
    #expect(listing.names == [shard.key[3]])
    #expect(listing.versions[shard.key[3]] != nil)
    #expect(try await folder.read(shard.key) == shard.value)
    let destination = ActivityStore(url: nil)
    try await ActivitySyncEngine(key: key).run(
      store: destination, device: UUID(), repository: repository, mode: .manual, now: now)
    let interval = DateInterval(start: now, duration: Double(2 * limit + 1))
    #expect(try await destination.sessions(in: interval) == flat + partitioned + [added])
  }

  @Test func oneManualSyncImportsAllDiscoveredHistoricalDaysAndShards() async throws {
    let remote = UUID()
    let device = UUID()
    let repository = Shards(key: key)
    let offsets = [-105, -104, -74, -73, -44, -43]
    var rows = offsets.map { session(remote, offset: $0 * 86_400) }
    rows += (1...5).map { session(remote, offset: offsets[0] * 86_400 + $0) }
    for row in rows { _ = try await repository.seed([row]) }

    let interval = DateInterval(start: now.addingTimeInterval(-106 * 86_400), end: now)
    let automaticStore = ActivityStore(url: nil)
    try await ActivitySyncEngine(key: key).run(
      store: automaticStore, device: device, repository: repository, now: now)
    let partial = try await automaticStore.sessions(in: interval)
    #expect(partial.count == 4)

    let manualStore = ActivityStore(url: nil)
    try await ActivitySyncEngine(key: key).run(
      store: manualStore, device: device, repository: repository, mode: .manual, now: now)
    let imported = try await manualStore.sessions(in: interval)
    let reads = await repository.reads
    #expect(imported == rows.sorted { $0.start < $1.start })
    #expect(reads == partial.count + rows.count)
  }

  @Test func manualSyncAttemptsAFailedShardOnceAndStillImportsLaterMonths() async throws {
    let remote = UUID()
    let device = UUID()
    let repository = Shards(key: key)
    let invalid = session(remote, offset: -105 * 86_400)
    let valid = session(remote, offset: -43 * 86_400)
    _ = try await repository.seed([invalid, valid])
    _ = try await repository.seed([valid])
    let store = ActivityStore(url: nil)
    let engine = ActivitySyncEngine(key: key)

    await #expect(throws: ActivitySyncFailure.self) {
      try await engine.run(
        store: store, device: device, repository: repository, mode: .manual, now: now)
    }
    let interval = DateInterval(start: now.addingTimeInterval(-106 * 86_400), end: now)
    let imported = try await store.sessions(in: interval)
    let reads = await repository.reads
    #expect(imported == [valid])
    #expect(reads == 2)
  }

  @Test func rejectsCorruptContentAndMismatchedDeviceOrDay() throws {
    let device = UUID()
    let data = try ActivitySyncShard.encode([session(device, offset: 0)])
    let digest = ActivitySyncShard.checksum(data)
    let shard = ActivitySyncShard(
      day: ActivitySyncShard.day(of: now), device: device, digest: digest)
    #expect(throws: ActivitySyncFailure.self) { try shard.decode(data + Data([32])) }
    #expect(throws: ActivitySyncFailure.self) {
      try ActivitySyncShard(day: "2024-11-14", device: device, digest: digest).decode(data)
    }
    #expect(throws: ActivitySyncFailure.self) {
      try ActivitySyncShard(day: shard.day, device: UUID(), digest: digest).decode(data)
    }
    #expect(!ActivitySyncShard.validDay("2025-02-29"))
  }

  @Test func authenticatesRandomizedCiphertextAndBindsItToTheDatasetAndPath() throws {
    let first = ActivitySyncCipher(key: key)
    let second = ActivitySyncCipher(key: SymmetricKey(size: .bits256))
    let device = UUID()
    let day = ActivitySyncShard.day(of: now)
    let data = try ActivitySyncShard.encode([session(device, offset: 0)])
    let shard = ActivitySyncShard(
      day: day, device: device, digest: ActivitySyncShard.checksum(data))
    let firstPath = try first.path(for: shard)
    let samePath = try first.path(for: shard)
    let secondPath = try second.path(for: shard)
    let firstSeal = try first.seal(data, at: firstPath)
    let secondSeal = try first.seal(data, at: firstPath)
    #expect(firstPath == samePath)
    #expect(firstPath != secondPath)
    #expect(firstSeal.prefix(12) != secondSeal.prefix(12))
    #expect(firstSeal.count == data.count + ActivitySyncCipher.overhead)
    #expect(try first.open(firstSeal, at: firstPath) == data)
    #expect(try first.open(secondSeal, at: firstPath) == data)
    #expect(throws: ActivitySyncFailure.authenticationFailed) {
      try second.open(firstSeal, at: firstPath)
    }
    #expect(throws: ActivitySyncFailure.authenticationFailed) {
      try first.open(firstSeal, at: secondPath)
    }
    #expect(throws: ActivitySyncFailure.authenticationFailed) {
      try first.open(data, at: firstPath)
    }
    var modified = firstSeal
    modified[modified.index(before: modified.endIndex)] ^= 1
    #expect(throws: ActivitySyncFailure.authenticationFailed) {
      try first.open(modified, at: firstPath)
    }
    #expect(throws: ActivitySyncFailure.authenticationFailed) {
      try second.directoryName(from: firstPath[0], in: [])
    }
  }

  @Test func populatedRootWithoutAuthenticatedMarkerIsNeverReinitialized() async throws {
    let repository = Shards(key: key)
    let row = session(UUID(), offset: 0)
    let data = try ActivitySyncShard.encode([row])
    let shard = ActivitySyncShard(
      day: ActivitySyncShard.day(of: now), device: row.deviceID,
      digest: ActivitySyncShard.checksum(data))
    let cipher = ActivitySyncCipher(key: key)
    let path = try cipher.path(for: shard)
    let created = try await repository.create(cipher.seal(data, at: path), at: path)
    #expect(created)

    let store = ActivityStore(url: nil)
    await #expect(throws: ActivitySyncFailure.authenticationFailed) {
      try await ActivitySyncEngine(key: key).run(
        store: store, device: UUID(), repository: repository, now: now)
    }
    let files = await repository.files
    let imported = try await store.sessions(in: DateInterval(start: now, duration: 60))
    #expect(files.count == 1)
    #expect(imported.isEmpty)
  }

  @Test func wrongKeyTamperingAndAuthenticatedWrongIdentityNeverReplaceRemoteMarker() async throws {
    let cipher = ActivitySyncCipher(key: key)
    let otherCipher = ActivitySyncCipher(key: SymmetricKey(size: .bits256))
    var tampered = try cipher.makeMarker()
    tampered[tampered.startIndex] ^= 1
    let markerKey = HKDF<SHA256>.deriveKey(
      inputKeyMaterial: key, salt: Data(), info: Data("XStats.Activity.v2/marker".utf8),
      outputByteCount: 32)
    let wrongIdentity = try AES.GCM.seal(
      Data(repeating: 0, count: 32), using: markerKey,
      authenticating: Data("XStats.Activity.v2/dataset".utf8))
    let wrongIdentityMarker = try #require(wrongIdentity.combined)
    let localDevice = UUID()
    let store = ActivityStore(url: nil)
    let row = session(localDevice, offset: 0)
    try await store.insert([row])
    let markerPath = [ActivitySyncRemotePath.marker]
    for invalidMarker in [try otherCipher.makeMarker(), tampered, wrongIdentityMarker] {
      let repository = Shards(key: key)
      let created = try await repository.create(invalidMarker, at: markerPath)
      #expect(created)
      await #expect(throws: ActivitySyncFailure.authenticationFailed) {
        try await ActivitySyncEngine(key: key).run(
          store: store, device: localDevice, repository: repository, now: now)
      }
      let contents = await repository.files
      #expect(contents == [markerPath: invalidMarker])
      #expect(await repository.writes == 0)
      #expect(await repository.markerCreateAttempts == 1)
    }
    let local = try await store.sessions(in: DateInterval(start: now, duration: 60))
    #expect(local == [row])
  }

  @Test func cloudPlaceholderIsDiscoveredAndRequestedBeforeImport() async throws {
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent(UUID().uuidString)
    let repository = Shards(key: key)
    let device = UUID()
    let object = try await repository.seed([session(device, offset: 0)])
    let path = Array(object.dropLast())
    let name = try #require(object.last)
    let directory = ([ActivitySyncRemotePath.namespace] + path).reduce(root) {
      $0.appendingPathComponent($1, isDirectory: true)
    }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let canonical = directory.appendingPathComponent(name)
    let placeholder = directory.appendingPathComponent(".\(name).icloud")
    try Data().write(to: placeholder)
    let folder = ActivitySyncFolder(root: root)
    let markerPath = [ActivitySyncRemotePath.marker]
    let marker = await repository.read(markerPath)
    let markerBytes = try #require(marker)
    let markerCreated = try await folder.create(markerBytes, at: markerPath)
    #expect(markerCreated)
    try await confirmation("Requested cloud content", expectedCount: 2) { requested in
      let folder = ActivitySyncFolder(root: root, isICloud: true) { url in
        #expect(url.path == canonical.path)
        requested()
      }
      let listed = try await folder.list(path)
      #expect(listed == [name])
      await #expect(throws: ActivitySyncFailure.downloadRequested) { try await folder.read(object) }
      let engine = ActivitySyncEngine(key: key)
      await #expect(throws: ActivitySyncFailure.downloadRequested) {
        try await engine.run(
          store: ActivityStore(url: nil), device: UUID(), repository: folder, now: now)
      }
    }
    try FileManager.default.removeItem(at: placeholder)
    let stored = await repository.read(object)
    let bytes = try #require(stored)
    let created = try await folder.create(bytes, at: object)
    #expect(created)
    let collided = try await folder.create(Data(), at: object)
    #expect(!collided)
    let result = try await folder.read(object)
    #expect(result == bytes)
  }

  @Test(arguments: [false, true])
  func receiptedCloudPlaceholdersDoNotBlockNewUploads(_ ownPartitioned: Bool) async throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    let device = UUID()
    let own = session(device, offset: 0)
    let peer = session(UUID(), offset: 1)
    let repository = Shards(key: key)
    let ownPath = try await repository.seed([own], page: ownPartitioned ? 0 : nil)
    let peerPath = try await repository.seed([peer], page: ownPartitioned ? nil : 0)
    let localFolder = ActivitySyncFolder(root: root)
    for (path, bytes) in await repository.files {
      let created = try await localFolder.create(bytes, at: path)
      #expect(created)
    }
    let store = ActivityStore(url: nil, keyProvider: { [key] in key })
    let engine = ActivitySyncEngine(key: key)
    try await engine.run(
      store: store, device: device, repository: localFolder, mode: .manual, now: now)
    let imported = try await store.sessions(in: DateInterval(start: now, duration: 60))
    #expect(Set(imported.map(\.id)) == [own.id, peer.id])

    for path in [ownPath, peerPath] {
      let canonical = ([ActivitySyncRemotePath.namespace] + path).reduce(root) {
        $0.appendingPathComponent($1)
      }
      let placeholder = canonical.deletingLastPathComponent()
        .appendingPathComponent(".\(canonical.lastPathComponent).icloud")
      try files.removeItem(at: canonical)
      try Data().write(to: placeholder)
    }

    try await confirmation(expectedCount: 0) { requested in
      let folder = ActivitySyncFolder(root: root, isICloud: true) { _ in requested() }
      let parent = Array(ownPath.dropLast())
      var published = try await folder.list(parent)
      for (offset, mode) in [ActivitySyncMode.automatic, .manual].enumerated() {
        let row = session(device, offset: offset + 2)
        try await store.insert([row])
        try await engine.run(store: store, device: device, repository: folder, mode: mode, now: now)
        let uploaded = try await repository.seed([row], page: ownPartitioned ? 0 : nil)
        let name = try #require(uploaded.last)
        published.insert(name)
        let listed = try await folder.list(parent)
        #expect(listed == published)
      }
    }
  }

  @MainActor @Test func recordingAloneDoesNotEnableSync() throws {
    let suite = "ActivitySyncTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = ActivityStore(url: nil)
    let controller = ActivitySyncController(
      store: store, deviceID: UUID(), defaults: defaults, repository: Shards(key: key))
    #expect(controller.provider == .iCloud)
    #expect(controller.enabled == false)
    controller.setSession(available: true, recordsActivity: true)
    controller.syncNow()
    #expect(controller.syncMode == nil)
    #expect(controller.message == nil)
    controller.setSession(available: false, recordsActivity: false)
  }
}
