// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Darwin
import Foundation
import Testing
@testable import XStatsUI

struct ActivitySyncMetadataTests {
  private let key = SymmetricKey(size: .bits256)
  private let directory = [SyncRemotePath.metadata]
  private let marker = [SyncRemotePath.marker]

  @Test func folderUsesOneDatasetRoot() async throws {
    let base = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: base) }
    let canonical = base.appendingPathComponent("XStats", isDirectory: true)
    let device = UUID()
    let folder = SyncFolder(root: base)
    let engine = SyncDataset(key: key)
    #expect(await engine.datasetIdentifier == nil)
    try await engine.exchangeInRound(device: device, repository: folder) { snapshot in
      #expect(snapshot.isEmpty)
      return Data("metadata".utf8)
    }
    let remoteMarker = try await folder.read(marker)
    let authenticatedMarker = try #require(remoteMarker)
    #expect(authenticatedMarker.count == 60)
    #expect(
      await engine.datasetIdentifier
        == (try SyncCipher(key: key).authenticateMarker(authenticatedMarker)))
    let path = try SyncCipher(key: key).metadataPath(for: device)
    let name = try #require(path.last)
    let listing = try await folder.listObjects(directory)
    #expect(listing.names == [name])
    #expect(listing.versions[name] != nil)
    let file = path.reduce(canonical) { $0.appendingPathComponent($1) }
    #expect(FileManager.default.fileExists(atPath: file.path))
    #expect(
      !FileManager.default.fileExists(atPath: canonical.appendingPathComponent("XStats").path))
  }

  @Test(arguments: [ENOTSUP, EINVAL, ENOSYS], [false, true])
  func folderFallsBackFromExclusiveRename(_ error: Int32, _ destinationAppears: Bool)
    async throws
  {
    let base = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: base) }
    let existing = Data([11])
    let incoming = Data([27])
    let repository = SyncFolder(
      root: base,
      exclusiveRename: { directory, _, name in
        if destinationAppears {
          let file = openat(directory, name, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
          guard file >= 0 else { return errno }
          let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
          do {
            try handle.write(contentsOf: existing)
            try handle.close()
          } catch {
            Issue.record("无法创建并发写入的测试文件：\(error)")
            return EIO
          }
        }
        return error
      })
    let result = try await repository.createWithVersion(incoming, at: marker)
    #expect(result.created == !destinationAppears)
    #expect(try await repository.read(marker) == (destinationAppears ? existing : incoming))
    if result.created {
      let listing = try await repository.listObjects([])
      let name = try #require(marker.first)
      #expect(result.version != nil)
      #expect(result.version == listing.versions[name])
    }
  }

  @Test func exchangesAuthenticatedSnapshotsAndOnlyOverwritesTheCallingDevice() async throws {
    let base = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: base) }
    let repository = SyncFolder(root: base)
    let first = UUID()
    let second = UUID()
    let firstEngine = SyncDataset(key: key)
    let secondEngine = SyncDataset(key: key)
    let firstData = Data("first computer metadata".utf8)
    let secondData = Data("second computer metadata".utf8)
    let revised = Data("updated first computer metadata".utf8)
    let cipher = SyncCipher(key: key)
    let firstPath = try cipher.metadataPath(for: first)
    let secondPath = try cipher.metadataPath(for: second)

    try await firstEngine.exchangeInRound(device: first, repository: repository) { _ in firstData }
    try await secondEngine.exchangeInRound(device: second, repository: repository) { snapshot in
      #expect(snapshot == [first: firstData])
      return secondData
    }
    let original = try await repository.read(firstPath)
    let secondCiphertext = try await repository.read(secondPath)
    let verified = try await firstEngine.exchangeInRound(device: first, repository: repository) {
      snapshot in
      #expect(snapshot == [first: firstData, second: secondData])
      return revised
    }
    #expect(verified == [first: revised, second: secondData])
    let names = try await repository.list(directory)
    let ciphertext = try await repository.read(firstPath)
    let stored = try #require(ciphertext)
    #expect(names.count == 2)
    #expect(stored != original)
    #expect(stored.range(of: revised) == nil)
    #expect(try await repository.read(secondPath) == secondCiphertext)
    let skipped = try await secondEngine.exchangeInRound(device: second, repository: repository) {
      snapshot in
      #expect(snapshot == [first: revised, second: secondData])
      return nil
    }
    #expect(skipped == nil)
    #expect(try await repository.read(firstPath) == ciphertext)
    #expect(try await repository.read(secondPath) == secondCiphertext)
    try await firstEngine.withExclusiveAccess {
      let round = try await firstEngine.authenticate(device: first, repository: repository)
      try await ActivitySyncEngine().run(store: ActivityStore(url: nil), round: round)
    }
  }

  @Test func removesOnlyThePeerSlotFromTheAuthenticatedFolder() async throws {
    let base = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: base) }
    let repository = SyncFolder(root: base)
    let engine = SyncDataset(key: key)
    let cipher = SyncCipher(key: key)
    let local = UUID()
    let peer = UUID()
    let localPath = try cipher.metadataPath(for: local)
    let peerPath = try cipher.metadataPath(for: peer)
    try await engine.exchangeInRound(device: local, repository: repository) { _ in Data([1]) }
    try await engine.exchangeInRound(device: peer, repository: repository) { _ in Data([2]) }
    let dataset = try #require(await engine.datasetIdentifier)
    let originalMarker = try await repository.read(marker)
    let localCiphertext = try await repository.read(localPath)

    await #expect(throws: SyncFailure.cannotRemoveLocalDevice) {
      try await engine.removeDevice(
        local, localDeviceID: local, dataset: dataset, repository: repository)
    }
    try await engine.removeDevice(
      peer, localDeviceID: local, dataset: dataset, repository: repository)
    try await engine.removeDevice(
      peer, localDeviceID: local, dataset: dataset, repository: repository)
    #expect(try await repository.read(peerPath) == nil)
    #expect(try await repository.read(localPath) == localCiphertext)
    #expect(try await repository.read(marker) == originalMarker)
    try await engine.exchangeInRound(device: local, repository: repository) { snapshot in
      #expect(snapshot == [local: Data([1])])
      return nil
    }
  }

  @Test func unchangedMetadataVersionsAreNotDownloadedAgain() async throws {
    let repository = VersionedMetadataRepository()
    let first = UUID()
    let second = UUID()
    let firstEngine = SyncDataset(key: key)
    let secondEngine = SyncDataset(key: key)
    let firstData = Data("first computer metadata".utf8)
    let secondData = Data("second computer metadata".utf8)
    let revised = Data("revised second computer metadata".utf8)
    try await secondEngine.exchangeInRound(device: second, repository: repository) { _ in
      secondData
    }
    try await firstEngine.exchangeInRound(device: first, repository: repository) { _ in
      firstData
    }

    await repository.resetMetadataReads()
    let skipped = try await firstEngine.exchangeInRound(device: first, repository: repository) {
      snapshot in
      #expect(snapshot == [first: firstData, second: secondData])
      return nil
    }
    #expect(skipped == nil)
    #expect(await repository.metadataReads == 0)

    try await secondEngine.exchangeInRound(device: second, repository: repository) { _ in
      revised
    }
    await repository.resetMetadataReads()
    try await firstEngine.exchangeInRound(device: first, repository: repository) { snapshot in
      #expect(snapshot == [first: firstData, second: revised])
      return nil
    }
    #expect(await repository.metadataReads == 1)
  }

  @MainActor
  @Test func omittedLocalSlotIsAuthenticatedBeforeItCanBeReplaced() async throws {
    let suite = "OmittedLocalSlotTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    let device = UUID()
    let preferences = SyncPreferences(
      settings: settings, deviceID: device, deviceName: nil, defaults: defaults)
    try preferences.selectDestination("fixture", key: key)
    try preferences.setSelectedFields([.appearance])
    let repository = VersionedMetadataRepository()
    let engine = SyncDataset(key: key)
    let cipher = SyncCipher(key: key)
    let path = try cipher.metadataPath(for: device)
    await repository.omitMetadata(named: try #require(path.last))

    let initial = try await engine.exchangeInRound(device: device, repository: repository) {
      try await preferences.prepare($0, syncedAt: nil)
    }
    let verified = try #require(initial)
    try preferences.didPublish(verified)
    let own = try #require(verified[device])
    var document = try #require(JSONSerialization.jsonObject(with: own) as? [String: Any])
    document["publication"] = UUID().uuidString
    let replacement = try JSONSerialization.data(withJSONObject: document)
    let ciphertext = try cipher.sealMetadata(replacement, at: path)
    try await (repository as any SyncRepository).replaceMetadata(ciphertext, at: path)

    await #expect(throws: SyncPreferences.Failure.incompleteSnapshot) {
      try await engine.exchangeInRound(device: device, repository: repository) {
        try await preferences.prepare($0, syncedAt: nil)
      }
    }
    #expect(await repository.read(path) == ciphertext)
  }

  @MainActor
  @Test func removedMacRegistersAgainAndResumesSettingsSync() async throws {
    let base = try temporaryFolder()
    let localSuite = "RemovedMacTests.local.\(UUID())"
    let peerSuite = "RemovedMacTests.peer.\(UUID())"
    let localDefaults = try #require(UserDefaults(suiteName: localSuite))
    let peerDefaults = try #require(UserDefaults(suiteName: peerSuite))
    defer {
      try? FileManager.default.removeItem(at: base)
      localDefaults.removePersistentDomain(forName: localSuite)
      peerDefaults.removePersistentDomain(forName: peerSuite)
    }
    let repository = SyncFolder(root: base)
    let localEngine = SyncDataset(key: key)
    let peerEngine = SyncDataset(key: key)
    let localSettings = AppSettings(defaults: localDefaults)
    let peerSettings = AppSettings(defaults: peerDefaults)
    localSettings.appearance = .light
    peerSettings.appearance = .light
    let local = SyncPreferences(
      settings: localSettings, deviceID: UUID(), deviceName: "Mac A", defaults: localDefaults)
    let peer = SyncPreferences(
      settings: peerSettings, deviceID: UUID(), deviceName: "Mac B", defaults: peerDefaults)
    for preferences in [local, peer] {
      try preferences.selectDestination("fixture", key: key)
      try preferences.setSelectedFields([.appearance])
    }
    let first = try await localEngine.exchangeInRound(
      device: local.deviceID, repository: repository
    ) { try await local.prepare($0, syncedAt: nil) }
    try local.didPublish(#require(first))
    let joined = try await peerEngine.exchangeInRound(
      device: peer.deviceID, repository: repository
    ) {
      try await peer.prepare($0, syncedAt: nil)
    }
    let peerSnapshot = try #require(joined)
    try peer.didPublish(peerSnapshot)

    peerSettings.appearance = .dark
    let staleUpload = try #require(try peer.prepare(peerSnapshot, syncedAt: nil))
    peer.discardPrepared()
    let dataset = try #require(await localEngine.datasetIdentifier)
    try await localEngine.removeDevice(
      peer.deviceID, localDeviceID: local.deviceID, dataset: dataset, repository: repository)
    let peerPath = try SyncCipher(key: key).metadataPath(for: peer.deviceID)
    #expect(try await repository.read(peerPath) == nil)

    let restarted = SyncPreferences(
      settings: peerSettings, deviceID: peer.deviceID, deviceName: "Mac B", defaults: peerDefaults)
    try restarted.selectDestination("fixture", key: key)
    let registered = try await peerEngine.exchangeInRound(
      device: restarted.deviceID, repository: repository
    ) { try await restarted.prepare($0, syncedAt: nil) }
    let verified = try #require(registered)
    let newSlot = try #require(verified[peer.deviceID])
    #expect(newSlot != staleUpload)
    try restarted.didPublish(verified)
    #expect(restarted.lastSettingsSyncAt != nil)
    #expect(restarted.conflicts.isEmpty)

    let updated = try await localEngine.exchangeInRound(
      device: local.deviceID, repository: repository
    ) { try await local.prepare($0, syncedAt: nil) }
    try local.didPublish(#require(updated))
    #expect(localSettings.appearance == .dark)
  }

  @Test func rejectsMissingOrForeignMarkerAndMetadataMovedToAnotherDevice() async throws {
    let base = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: base) }
    let repository = SyncFolder(root: base)
    let device = UUID()
    let cipher = SyncCipher(key: key)
    let path = try cipher.metadataPath(for: device)
    let other = try cipher.metadataPath(for: UUID())
    let data = try cipher.sealMetadata(Data([12]), at: path)
    try await repository.replaceMetadata(data, at: path)
    let engine = SyncDataset(key: key)
    let unexpectedTransform: @Sendable ([UUID: Data]) async throws -> Data? = { _ in
      Issue.record("Unauthenticated metadata must never reach the transform")
      return nil
    }
    await #expect(throws: SyncFailure.authenticationFailed) {
      try await engine.exchangeInRound(
        device: device, repository: repository, transform: unexpectedTransform)
    }
    #expect(try await repository.read(marker) == nil)

    #expect(try await repository.create(cipher.makeMarker(), at: marker))
    let foreign = SyncDataset(key: SymmetricKey(size: .bits256))
    await #expect(throws: SyncFailure.authenticationFailed) {
      try await foreign.exchangeInRound(
        device: device, repository: repository, transform: unexpectedTransform)
    }
    try await repository.replaceMetadata(data, at: other)
    await #expect(throws: SyncFailure.authenticationFailed) {
      try await engine.exchangeInRound(
        device: device, repository: repository, transform: unexpectedTransform)
    }
    #expect(try await repository.read(path) == data)
  }

  @Test func boundsMetadataAndRefusesToReplaceTheMarkerOrFollowSymlinks() async throws {
    let base = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: base) }
    let repository = SyncFolder(root: base)
    let engine = SyncDataset(key: key)
    let device = UUID()
    let path = try SyncCipher(key: key).metadataPath(for: device)
    let oversized = Data(count: SyncRemotePath.maximumMetadataBytes + 1)
    await #expect(throws: SyncFailure.limit) {
      try await engine.exchangeInRound(device: device, repository: repository) { _ in oversized }
    }
    #expect(try await repository.list(directory).isEmpty)
    await #expect(throws: SyncFailure.invalidListing) {
      try await repository.replaceMetadata(Data(), at: marker)
    }
    let root = base.appendingPathComponent("XStats")
    let file = path.reduce(root) { $0.appendingPathComponent($1) }
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: false)
    try oversized.write(to: file)
    await #expect(throws: SyncFailure.limit) { try await repository.read(path) }
    try FileManager.default.removeItem(at: file)
    let dataset = root.appendingPathComponent("dataset")
    let original = try Data(contentsOf: dataset)
    try FileManager.default.createSymbolicLink(at: file, withDestinationURL: dataset)
    await #expect(throws: SyncFailure.invalidListing) {
      try await repository.replaceMetadata(Data(), at: path)
    }
    #expect(try Data(contentsOf: dataset) == original)
  }

  @Test(arguments: [false, true])
  func rejectsOverlappingWorkAndReauthenticatesAfterTransform(_ replaceMarker: Bool) async throws {
    let base = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: base) }
    let repository = SyncFolder(root: base)
    let engine = SyncDataset(key: key)
    let device = UUID()
    let dataset = base.appendingPathComponent("XStats").appendingPathComponent("dataset")
    let differentMarker = try SyncCipher(key: key).makeMarker()
    let transform: @Sendable ([UUID: Data]) async throws -> Data? = { _ in
      await #expect(throws: SyncFailure.busy) {
        try await engine.exchangeInRound(device: device, repository: repository) { _ in nil }
      }
      if replaceMarker {
        try differentMarker.write(to: dataset, options: .atomic)
      } else {
        try FileManager.default.removeItem(at: dataset)
      }
      return Data([42])
    }
    await #expect(throws: SyncFailure.authenticationFailed) {
      try await engine.exchangeInRound(
        device: device, repository: repository, transform: transform)
    }
    #expect(try await repository.list(directory).isEmpty)
  }

  @Test(arguments: [false, true])
  func writeAcknowledgmentRequiresTheNewLocalBytesAndAnAuthenticatedPeer(_ corruptPeer: Bool)
    async throws
  {
    let device = UUID()
    let cipher = SyncCipher(key: key)
    let own = try cipher.metadataPath(for: device)
    let peer = try cipher.metadataPath(for: UUID())
    let previous = Data([1])
    let prepared = Data([2])
    let repository = MetadataReadbackFixture(
      files: [
        marker: try cipher.makeMarker(),
        own: try cipher.sealMetadata(previous, at: own),
        peer: try cipher.sealMetadata(Data([3]), at: peer),
      ],
      corruptPeer: corruptPeer ? peer : nil)
    await #expect(throws: SyncFailure.authenticationFailed) {
      try await SyncDataset(key: key).exchangeInRound(
        device: device, repository: repository
      ) { snapshot in
        #expect(snapshot.count == 2)
        #expect(snapshot[device] == previous)
        return prepared
      }
    }
    #expect(await repository.replaced == [own])
  }

  private func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent("ActivitySyncMetadata-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    return url
  }
}

/// 模拟带强 ETag 的远端：每次写入都会产生新版本。
private actor VersionedMetadataRepository: SyncRepository {
  private var files: [[String]: (data: Data, version: Int)] = [:]
  private var nextVersion = 0
  private var omittedMetadata: String?
  private(set) var metadataReads = 0

  func resetMetadataReads() { metadataReads = 0 }
  func omitMetadata(named name: String) { omittedMetadata = name }

  func list(_ directory: [String]) -> Set<String> {
    listObjects(directory).names
  }

  func listObjects(_ directory: [String]) -> SyncListing {
    var listing = SyncListing()
    for (path, file) in files where path.count > directory.count && path.starts(with: directory) {
      let name = path[directory.count]
      if directory == [SyncRemotePath.metadata], name == omittedMetadata { continue }
      listing.names.insert(name)
      if path.count == directory.count + 1 { listing.versions[name] = "\"\(file.version)\"" }
    }
    return listing
  }

  func read(_ path: [String]) -> Data? {
    if SyncRemotePath.validMetadataObject(path) { metadataReads += 1 }
    return files[path]?.data
  }

  func create(_ data: Data, at path: [String]) -> Bool {
    guard files[path] == nil else { return false }
    store(data, at: path)
    return true
  }

  func replaceMetadata(_ data: Data, at path: [String]) {
    store(data, at: path)
  }

  private func store(_ data: Data, at path: [String]) {
    nextVersion += 1
    files[path] = (data, nextVersion)
  }
}

private actor MetadataReadbackFixture: SyncRepository {
  private var files: [[String]: Data]
  private let corruptPeer: [String]?
  private(set) var replaced: [[String]] = []

  init(files: [[String]: Data], corruptPeer: [String]?) {
    self.files = files
    self.corruptPeer = corruptPeer
  }

  func list(_ directory: [String]) -> Set<String> {
    Set(
      files.keys.compactMap {
        $0.count > directory.count && $0.starts(with: directory) ? $0[directory.count] : nil
      })
  }

  func read(_ path: [String]) -> Data? { files[path] }

  func create(_ data: Data, at path: [String]) -> Bool {
    Issue.record("The existing dataset marker must not be recreated")
    return false
  }

  func replaceMetadata(_ data: Data, at path: [String]) {
    replaced.append(path)
    guard let corruptPeer else { return }
    files[path] = data
    files[corruptPeer] = Data([0])
  }
}

extension SyncDataset {
  @discardableResult
  func exchangeInRound(
    device: UUID, repository: any SyncRepository,
    transform: @escaping @Sendable ([UUID: Data]) async throws -> Data?
  ) async throws -> [UUID: Data]? {
    try await withExclusiveAccess {
      try await self.exchangeMetadata(device: device, repository: repository) { documents, _ in
        try await transform(documents)
      }
    }
  }
}
