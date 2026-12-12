// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Foundation
import Testing
@testable import XStatsUI

struct ImageUploadSyncTests {
  @Test func twoDevicesUseTheExistingAuthenticatedDatasetForImageUploads() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let repository = SyncFolder(root: root)
    let sharedKey = SymmetricKey(size: .bits256)
    let firstDevice = UUID()
    let secondDevice = UUID()
    let target = Data("image upload target".utf8)
    let record = ImageUploadSyncSnapshot(profiles: [UUID(): .init(revision: Date(), data: target)])

    let first = SyncDataset(key: sharedKey)
    let settings = Data("existing encrypted settings".utf8)
    let existing = try await first.exchangeInRound(device: firstDevice, repository: repository) {
      _ in settings
    }
    #expect(existing?[firstDevice] == settings)
    let markerBefore = try await repository.read([SyncRemotePath.marker])
    let uploaded = try await first.synchronizeImageUploads(
      device: firstDevice, repository: repository
    ) { _ in record }
    #expect(uploaded == record)
    let dataset = try #require(await first.datasetIdentifier)
    let directory = [
      SyncRemotePath.metadata, SyncRemotePath.guardedObjects, dataset,
    ]
    let names = try await repository.list(directory)
    let snapshotName = try #require(names.first)
    #expect(names.count == 1)
    #expect(!snapshotName.contains(firstDevice.uuidString.lowercased()))
    let saved = try await repository.read(directory + [snapshotName])
    let encrypted = try #require(saved)
    #expect(encrypted.range(of: target.base64EncodedData()) == nil)

    let second = SyncDataset(key: sharedKey)
    let received = try await second.synchronizeImageUploads(
      device: secondDevice, repository: repository
    ) { _ in .init() }
    #expect(received == record)
    let markerAfter = try await repository.read([SyncRemotePath.marker])
    #expect(markerAfter == markerBefore)
    try await second.exchangeInRound(device: secondDevice, repository: repository) { documents in
      #expect(documents[firstDevice] == settings)
      return nil
    }
    let otherKey = SymmetricKey(size: .bits256)
    await #expect(throws: SyncFailure.authenticationFailed) {
      try await SyncDataset(key: otherKey).synchronizeImageUploads(
        device: secondDevice, repository: repository
      ) { _ in .init() }
    }
  }

  @Test func unchangedSlotsSkipReadsAndChangedVersionsAreAuthenticated() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let repository = CountingImageRepository(folder: SyncFolder(root: root))
    let engine = SyncDataset(key: SymmetricKey(size: .bits256))
    let first = try await engine.authenticate(device: UUID(), repository: repository)
    let second = try await engine.authenticate(device: UUID(), repository: repository)
    let local = ImageUploadSyncSnapshot(profiles: [UUID(): .init(revision: .now, data: Data([1]))])
    _ = try await ImageUploadSyncClient.synchronize(local, in: first)
    let checkpoint = try await ImageUploadSyncClient.synchronize(.init(), in: second)
    #expect(checkpoint.versions.count == 2)
    #expect(await repository.imageReads == 1)
    #expect(await repository.guardedAccesses == 2)
    let idle = try await ImageUploadSyncClient.synchronize(local, in: second, previous: checkpoint)
    #expect(idle.snapshot == local)
    #expect(await repository.imageReads == 1)
    #expect(await repository.guardedAccesses == 2)
    // 手动轮不传入上轮记录，仍应完整检查本机与远端。
    _ = try await ImageUploadSyncClient.synchronize(local, in: second)
    #expect(await repository.imageReads == 2)
    #expect(await repository.guardedAccesses == 3)
    var updated = local
    updated.profiles[UUID()] = .init(revision: .now, data: Data([2]))
    _ = try await ImageUploadSyncClient.synchronize(updated, in: first)
    let merged = try await ImageUploadSyncClient.synchronize(local, in: second, previous: idle)
    #expect(merged.snapshot == updated)
    #expect(await repository.imageReads == 4)
    let marker = root.appendingPathComponent(SyncRemotePath.namespace).appendingPathComponent(
      SyncRemotePath.marker)
    try FileManager.default.removeItem(at: marker)
    await #expect(throws: SyncFailure.authenticationFailed) {
      try await ImageUploadSyncClient.synchronize(merged.snapshot, in: second, previous: merged)
    }
  }

  @Test func freshEngineDoesNotRecreateMissingMarkerWhenOnlyImageSnapshotsExist() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let repository = SyncFolder(root: root)
    let key = SymmetricKey(size: .bits256)
    let writer = SyncDataset(key: key)
    let device = UUID()
    let snapshot = ImageUploadSyncSnapshot(
      profiles: [UUID(): .init(revision: Date(), data: Data("upload target".utf8))])
    _ = try await writer.synchronizeImageUploads(device: device, repository: repository) {
      _ in snapshot
    }
    let dataset = try #require(await writer.datasetIdentifier)
    let snapshotDirectory = [
      SyncRemotePath.metadata, SyncRemotePath.guardedObjects, dataset,
    ]
    #expect(try await repository.list(snapshotDirectory).count == 1)
    #expect(try await repository.list([SyncRemotePath.metadata]).isEmpty)

    let marker = root.appendingPathComponent(SyncRemotePath.namespace)
      .appendingPathComponent(SyncRemotePath.marker)
    try FileManager.default.removeItem(at: marker)
    #expect(try await repository.list([]) == [SyncRemotePath.metadata])

    let fresh = SyncDataset(key: key)
    await #expect(throws: SyncFailure.authenticationFailed) {
      try await fresh.exchangeInRound(device: UUID(), repository: repository) { _ in nil }
    }
    #expect(try await repository.read([SyncRemotePath.marker]) == nil)
  }

  @Test func preservesUnknownPreferenceKeysWhenDecodingAndMerging() throws {
    let key = ImageUploadSyncSnapshot.Preference(rawValue: "futureSetting")
    let item = ImageUploadSyncSnapshot.Item(revision: .now, data: Data("true".utf8))
    let incoming = ImageUploadSyncSnapshot(preferences: [key: item])
    let encoded = try JSONEncoder().encode(incoming)
    let decoded = try JSONDecoder().decode(ImageUploadSyncSnapshot.self, from: encoded)
    #expect(ImageUploadSyncSnapshot().merged(with: decoded).preferences[key] == item)
  }

  @Test func markerRemovalDuringImageSyncDoesNotRecreateTheNamespace() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let repository = SyncFolder(root: root)
    let engine = SyncDataset(key: SymmetricKey(size: .bits256))
    let namespace = root.appendingPathComponent(SyncRemotePath.namespace)
    let snapshot = ImageUploadSyncSnapshot(
      profiles: [UUID(): .init(revision: .now, data: Data("fixture".utf8))])
    await #expect(throws: SyncFailure.authenticationFailed) {
      try await engine.synchronizeImageUploads(device: UUID(), repository: repository) { _ in
        try FileManager.default.removeItem(at: namespace)
        return snapshot
      }
    }
    #expect(!FileManager.default.fileExists(atPath: namespace.path))
  }

  @MainActor @Test func switchingDatasetsKeepsTheirLocalUploadSnapshotsSeparate() throws {
    let suite = "ImageUploadSync.dataset.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = ImageUploadLibrary(defaults: defaults)
    let target = ImageUploadTarget(
      name: "Fixture", endpoint: "https://storage.example.test", bucket: "images")
    try library.save(target, baseline: nil, credentials: nil)
    #expect(library.snapshot(for: "A").profiles[target.id]?.data != nil)
    let startedIn = library.datasetID
    #expect(library.snapshot(for: "B") == .init())
    #expect(library.targets.isEmpty)
    let record = ImageUploadRecord(
      id: UUID(), targetID: target.id, targetName: target.name, name: "fixture.png",
      link: try #require(URL(string: "https://cdn.example.test/fixture.png")), date: .now)
    library.add(record, in: startedIn)
    #expect(library.history.isEmpty)
    library.changePreferences { $0.showMenuBar = true }

    let reopened = ImageUploadLibrary(defaults: defaults)
    reopened.start()
    #expect(reopened.preferences.showMenuBar)
    #expect(reopened.targets.isEmpty)
    #expect(reopened.snapshot(for: "A").profiles[target.id]?.data != nil)
    #expect(reopened.targets == [target])
    #expect(reopened.history.map(\.id) == [record.id])
    #expect(!reopened.preferences.showMenuBar)
  }

  @MainActor @Test func firstBindingMovesTheUnboundSnapshotAndKeepsLateUploadsWithIt() throws {
    let suite = "ImageUploadSync.firstBinding.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = ImageUploadLibrary(defaults: defaults)
    let target = ImageUploadTarget(
      name: "Fixture", endpoint: "https://storage.example.test", bucket: "images")
    try library.save(target, baseline: nil, credentials: nil)
    let uploadDataset = library.datasetID
    #expect(uploadDataset == nil)
    #expect(defaults.data(forKey: "imageUpload.library") != nil)

    let first = library.snapshot(for: "A")
    #expect(first.profiles[target.id]?.data != nil)
    #expect(defaults.data(forKey: "imageUpload.library.A") != nil)
    #expect(defaults.object(forKey: "imageUpload.library") == nil)
    #expect(library.snapshot(for: "B") == .init())
    let record = ImageUploadRecord(
      id: UUID(), targetID: target.id, targetName: target.name, name: "fixture.png",
      link: try #require(URL(string: "https://cdn.example.test/fixture.png")), date: .now)
    library.add(record, in: uploadDataset)
    #expect(library.history.isEmpty)
    #expect(defaults.object(forKey: "imageUpload.library") == nil)
    #expect(library.snapshot(for: "A").history[record.id]?.data != nil)
    #expect(library.targets == [target])
  }

  @Test func deprecatedCopyFieldsAreIgnoredAndOmittedWhenResaved() throws {
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    let record = ImageUploadRecord(
      id: UUID(), targetID: nil, targetName: "Fixture", name: "fixture.png",
      link: try #require(URL(string: "https://cdn.example.test/fixture.png")),
      date: .now, visibleLinkFormats: [.html])
    var recordFields = try #require(
      JSONSerialization.jsonObject(with: encoder.encode(record)) as? [String: Any])
    let obsoleteRecordFields = ["primaryFormat", "alternateFormat", "linkTemplate"]
    for key in obsoleteRecordFields { recordFields[key] = "custom" }
    let decodedRecord = try decoder.decode(
      ImageUploadRecord.self, from: JSONSerialization.data(withJSONObject: recordFields))
    #expect(decodedRecord.id == record.id)
    #expect(decodedRecord.link == record.link)
    #expect(decodedRecord.visibleLinkFormats == [.html])
    let resavedRecord = try #require(
      JSONSerialization.jsonObject(with: encoder.encode(decodedRecord)) as? [String: Any])
    #expect(obsoleteRecordFields.allSatisfy { resavedRecord[$0] == nil })

    var target = ImageUploadTarget(visibleLinkFormats: [.url, .html])
    target.defaultCopyFormat = .html
    var targetFields = try #require(
      JSONSerialization.jsonObject(with: encoder.encode(target)) as? [String: Any])
    targetFields["alternateLink"] = "custom"
    targetFields["linkTemplate"] = "{url}"
    let decodedTarget = try decoder.decode(
      ImageUploadTarget.self, from: JSONSerialization.data(withJSONObject: targetFields))
    #expect(decodedTarget.defaultCopyFormat == .html)
    let resavedTarget = try #require(
      JSONSerialization.jsonObject(with: encoder.encode(decodedTarget)) as? [String: Any])
    #expect(resavedTarget["primaryLink"] as? String == "html")
    #expect(resavedTarget["alternateLink"] == nil)
    #expect(resavedTarget["linkTemplate"] == nil)
  }

  @Test func concurrentEditsAndProfileDeletionConvergeInEitherOrder() {
    let deleted = UUID()
    let edited = UUID()
    let upload = UUID()
    let earlier = Date(timeIntervalSinceReferenceDate: 100)
    let later = earlier.addingTimeInterval(1)
    let first = ImageUploadSyncSnapshot.Item(revision: earlier, data: Data("1".utf8))
    let second = ImageUploadSyncSnapshot.Item(revision: earlier, data: Data("2".utf8))
    let latest = ImageUploadSyncSnapshot.Item(revision: later, data: Data("0".utf8))
    let tombstone = ImageUploadSyncSnapshot.Item(revision: earlier, data: nil)
    let local = ImageUploadSyncSnapshot(
      profiles: [deleted: first, edited: latest], history: [upload: first],
      preferences: [.showMenuBar: latest])
    let remote = ImageUploadSyncSnapshot(
      profiles: [deleted: tombstone, edited: tombstone], history: [upload: second],
      preferences: [.showMenuBar: second])

    let merged = local.merged(with: remote)
    #expect(merged == remote.merged(with: local))
    #expect(merged == merged.merged(with: local))
    #expect(merged.profiles[deleted] == tombstone)
    #expect(merged.profiles[edited] == latest)
    #expect(merged.history[upload] == second)
    #expect(merged.preferences[.showMenuBar] == latest)
  }

  @Test func preferencesMergeIndependentChangesAndPreserveShortcutRemoval() throws {
    let earlier = Date(timeIntervalSinceReferenceDate: 100)
    let later = earlier.addingTimeInterval(1)
    let enabled = ImageUploadSyncSnapshot.Item(revision: earlier, data: Data("true".utf8))
    let saved = ImageUploadSyncSnapshot.Item(revision: earlier, data: Data("{}".utf8))
    let cleared = ImageUploadSyncSnapshot.Item(revision: later, data: Data("null".utf8))
    let local = ImageUploadSyncSnapshot(preferences: [
      .showMenuBar: enabled, .openImageUpload: cleared,
    ])
    let remote = ImageUploadSyncSnapshot(preferences: [
      .showFinderAction: enabled, .openImageUpload: saved, .uploadClipboardImage: saved,
    ])

    let merged = local.merged(with: remote)
    #expect(merged == remote.merged(with: local))
    #expect(merged.preferences[.showMenuBar] == enabled)
    #expect(merged.preferences[.showFinderAction] == enabled)
    #expect(merged.preferences[.openImageUpload] == cleared)
    #expect(merged.preferences[.uploadClipboardImage] == saved)
    let encoded = try JSONEncoder().encode(merged)
    #expect(try JSONDecoder().decode(ImageUploadSyncSnapshot.self, from: encoded) == merged)
  }

  @Test func editsSupersedeTheRevisionSeenFromAFasterClock() throws {
    let localTime = Date(timeIntervalSinceReferenceDate: 100)
    let remoteTime = localTime.addingTimeInterval(120)
    let original = ImageUploadSyncSnapshot.Item(revision: remoteTime, data: Data("true".utf8))
    let replacement = ImageUploadSyncSnapshot.Item(
      revision: original.nextRevision(at: localTime), data: Data("false".utf8))
    let remote = ImageUploadSyncSnapshot(preferences: [.showMenuBar: original])
    let updated = ImageUploadSyncSnapshot(preferences: [.showMenuBar: replacement])
    let persisted = try JSONDecoder().decode(
      ImageUploadSyncSnapshot.self, from: JSONEncoder().encode(updated))
    #expect(remote.merged(with: persisted).preferences[.showMenuBar] == replacement)
  }

  @MainActor @Test func syncingDeletionOfTheSelectedTargetDoesNotSelectAnotherTarget() throws {
    let suite = "ImageUploadSync.selectedTarget.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = ImageUploadLibrary(defaults: defaults)
    let selected = ImageUploadTarget(
      name: "Private", endpoint: "https://minio.example.test", bucket: "private")
    let other = ImageUploadTarget(
      name: "Public", endpoint: "https://s3.example.test", bucket: "public")
    try library.save(selected, baseline: nil, credentials: nil)
    try library.save(other, baseline: nil, credentials: nil)
    #expect(library.selected?.id == selected.id)

    let original = try #require(library.snapshot.profiles[selected.id])
    library.applySyncedSnapshot(
      .init(profiles: [
        selected.id: .init(revision: original.nextRevision(at: .now), data: nil)
      ]))
    #expect(library.targets.map(\.id) == [other.id])
    #expect(library.selected == nil)

    library.changePreferences { $0.targetID = other.id }
    #expect(library.selected?.id == other.id)
  }

  @MainActor @Test func onlyNewlySyncedLocalDeletionClearsItsCredentialService() throws {
    let suite = "ImageUploadSync.deletedCredentials.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var removed: [String] = []
    let library = ImageUploadLibrary(
      defaults: defaults,
      removeCredentials: { service, account in
        #expect(account == nil)
        removed.append(service)
        throw S3ImageUpload.Failure.keychain
      })
    let target = ImageUploadTarget(
      name: "Fixture", endpoint: "https://storage.example.test", bucket: "images")
    try library.save(target, baseline: nil, credentials: nil)
    let existing = try #require(library.snapshot.profiles[target.id])
    let earlier = ImageUploadSyncSnapshot.Item(revision: existing.revision - 1, data: nil)
    library.applySyncedSnapshot(.init(profiles: [target.id: earlier, UUID(): earlier]))
    #expect(removed.isEmpty)
    #expect(library.targets == [target])

    let deletion = ImageUploadSyncSnapshot(profiles: [
      target.id: .init(revision: existing.nextRevision(at: .now), data: nil)
    ])
    library.applySyncedSnapshot(deletion)
    library.applySyncedSnapshot(deletion)
    #expect(removed == ["work.12306.xstats.image-upload." + target.id.uuidString])
    #expect(library.targets.isEmpty)
    #expect(library.snapshot.profiles[target.id] == deletion.profiles[target.id])
  }

  @MainActor @Test func aStaleDraftCannotOverwriteOrRemoveASyncedTarget() throws {
    let suite = "ImageUploadSync.provider.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = ImageUploadLibrary(defaults: defaults)
    let original = ImageUploadTarget(
      name: "Fixture", provider: .s3Compatible, endpoint: "https://storage.example.test",
      bucket: "images", region: "test-region", publicBaseURL: "https://cdn.example.test")
    try library.save(original, baseline: nil, credentials: nil)
    var synced = original
    synced.provider = .r2
    let revision = try #require(library.snapshot.profiles[original.id]).nextRevision(at: .now)
    library.applySyncedSnapshot(
      .init(profiles: [
        original.id: .init(revision: revision, data: try JSONEncoder().encode(synced))
      ]))
    #expect(original.signingRegion == "test-region")
    #expect(synced.signingRegion == "auto")

    var staleDraft = original
    staleDraft.directory = "screenshots"
    #expect(throws: S3ImageUpload.Failure.targetChanged) {
      try library.save(staleDraft, baseline: original, credentials: nil)
    }
    #expect(throws: S3ImageUpload.Failure.targetChanged) {
      try library.remove(original)
    }
    #expect(library.targets == [synced])

    var updated = synced
    updated.directory = staleDraft.directory
    try library.save(updated, baseline: synced, credentials: nil)
    #expect(library.targets.first?.region == "auto")
    #expect(library.targets.first?.directory == "screenshots")
  }

  @Test func boundedHistoryKeepsTheSameEntriesAcrossDifferentPairwiseMerges() throws {
    let earlier = Date(timeIntervalSinceReferenceDate: 100)
    let later = earlier.addingTimeInterval(1)
    let recent = ImageUploadSyncSnapshot.Item(revision: later, data: Data("1".utf8))
    let boundary = ImageUploadSyncSnapshot.Item(revision: earlier, data: Data("0".utf8))
    let firstID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
    let secondID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000002"))
    var base = ImageUploadSyncSnapshot()
    for _ in 0..<49 {
      base.history[UUID()] = recent
    }
    let first = ImageUploadSyncSnapshot(history: [firstID: boundary])
    let second = ImageUploadSyncSnapshot(history: [secondID: boundary])

    let merged = base.merged(with: second).merged(with: first)
    #expect(merged == base.merged(with: first).merged(with: second))
    #expect(merged == base.merged(with: first.merged(with: second)))
    #expect(merged.history.count == 50)
    #expect(merged.history[firstID] == boundary)
    #expect(merged.history[secondID] == nil)
  }
}

extension SyncDataset {
  fileprivate func synchronizeImageUploads(
    device: UUID, repository: any SyncRepository,
    snapshot: @escaping @Sendable (String) throws -> ImageUploadSyncSnapshot
  ) async throws -> ImageUploadSyncSnapshot {
    try await withExclusiveAccess {
      let round = try await self.authenticate(device: device, repository: repository)
      let local = try snapshot(round.datasetIdentifier)
      return try await ImageUploadSyncClient.synchronize(local, in: round).snapshot
    }
  }
}

actor CountingImageRepository: SyncRepository {
  let folder: SyncFolder
  private(set) var imageReads = 0
  private(set) var guardedAccesses = 0

  init(folder: SyncFolder) { self.folder = folder }

  func list(_ path: [String]) async throws -> Set<String> { try await folder.list(path) }

  func listObjects(_ path: [String]) async throws -> SyncListing {
    try await folder.listObjects(path)
  }

  func read(_ path: [String]) async throws -> Data? {
    if SyncRemotePath.validGuardedObject(path) { imageReads += 1 }
    return try await folder.read(path)
  }

  func create(_ data: Data, at path: [String]) async throws -> Bool {
    try await folder.create(data, at: path)
  }

  func updateGuardedObject<Value: Sendable>(
    at path: [String], marker: Data,
    merge: @escaping @Sendable (Data?) throws -> (data: Data?, value: Value)
  ) async throws -> (value: Value, version: String?) {
    guardedAccesses += 1
    return try await folder.updateGuardedObject(at: path, marker: marker, merge: merge)
  }
}
