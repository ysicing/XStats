// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import CryptoKit
import Foundation
import Localization
import SwiftUI
import Testing
@testable import XStatsUI

@MainActor
struct SyncScheduleTests {
  @Test(arguments: ["webDAV", "googleDrive", "iCloud", nil] as [String?], [false, true])
  func openingSavedDestination(savedProvider: String?, wasEnabled: Bool) throws {
    let suite = "ActivitySyncFeatureTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(savedProvider, forKey: "activity.sync.provider")
    defaults.set(wasEnabled, forKey: "sync.enabled")
    defaults.set("previous-address", forKey: "activity.sync.address")
    defaults.set("existing-iCloud-dataset", forKey: "sync.marker.iCloud")
    let deviceID = UUID()
    let controller = SyncService(deviceID: deviceID, defaults: defaults)

    let wasLegacy = savedProvider == "webDAV" || savedProvider == "googleDrive"
    #expect(controller.destinationID == "iCloud")
    #expect(controller.enabled == (wasEnabled && !wasLegacy))
    #expect(defaults.bool(forKey: "sync.enabled") == controller.enabled)
    #expect(defaults.string(forKey: "activity.sync.provider") == (wasLegacy ? nil : savedProvider))
    #expect(defaults.string(forKey: "activity.sync.address") == "previous-address")
    #expect(defaults.string(forKey: "sync.marker.iCloud") == "existing-iCloud-dataset")
    #expect(controller.message == nil)
    #expect(controller.syncMode == nil)

    controller.setEnabled(true)
    let reopened = SyncService(deviceID: deviceID, defaults: defaults)
    #expect(reopened.enabled)
  }

  @Test(arguments: [5, 10, 30, 60, 0])
  func configuredIntervalPersists(minutes: Int) throws {
    let suite = "ActivitySyncIntervalTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let deviceID = UUID()
    let controller = SyncService(deviceID: deviceID, defaults: defaults)
    controller.setIntervalMinutes(minutes == 5 ? 10 : 5)
    controller.setIntervalMinutes(minutes)

    #expect(controller.intervalMinutes == minutes)
    let reopened = SyncService(deviceID: deviceID, defaults: defaults)
    #expect(reopened.intervalMinutes == minutes)
  }

  @Test(arguments: [SyncFailure.cloudUnavailable, .downloadRequested])
  func cloudHintReflectsFailureAndCurrentSchedule(failure: SyncFailure) async throws {
    let suite = "ActivitySyncCloudHintTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let controller = SyncService(
      deviceID: UUID(), defaults: defaults,
      repository: ScheduleRepository(readFailure: failure))
    let activity = ActivitySyncClient(store: ActivityStore(url: nil), defaults: defaults)
    controller.register(activity)
    controller.setIntervalMinutes(0)
    controller.setEnabled(true)
    setActivitySyncSession(controller, activity: activity, available: true, recording: true)
    defer {
      setActivitySyncSession(controller, activity: activity, available: false, recording: false)
    }
    controller.syncNow()
    try await waitUntilIdle(controller)
    #expect(controller.lastResultAt != nil)

    let unavailable = tr("暂时无法访问 iCloud 云盘，请在系统设置中确认已开启“同步此 Mac”。")
    #expect(
      controller.message == (failure == .cloudUnavailable ? unavailable : tr("已请求下载同步文件，请稍后重试。")))
    controller.setIntervalMinutes(5)
    #expect(
      controller.message
        == (failure == .cloudUnavailable ? unavailable : tr("已请求下载同步文件，XStats 会自动重试。")))
  }

  @Test func optionalFeatureRegistersThisMacWithoutOptingIntoActivityOrPreferences() async throws {
    let suite = "ActivitySyncEmptyQueueTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let repository = ScheduleRepository()
    let controller = SyncService(
      deviceID: UUID(), defaults: defaults,
      repository: repository, settings: AppSettings(defaults: defaults),
      deviceName: "Lab (Mac mini)")
    defer { controller.setSessionAvailable(false) }

    controller.setIntervalMinutes(5)
    controller.setSessionAvailable(true)
    try await waitUntilIdle(controller)

    #expect(await repository.accessCount == 0)
    controller.setEnabled(true)
    try #require(controller.syncMode == .automatic)
    try await waitUntilIdle(controller)
    let preferences = try #require(controller.preferences)
    #expect(!preferences.isEnabled)
    #expect(preferences.devices.map(\.name) == ["Lab (Mac mini)"])
    #expect(preferences.lastSettingsSyncAt == nil)
    #expect(await repository.publishedActivityCount == 0)
    #expect(await repository.publishedSettingsCount == 1)
    controller.setEnabled(false)
    let accesses = await repository.accessCount
    controller.syncNow()
    #expect(controller.syncMode == nil)
    #expect(await repository.accessCount == accesses)
  }

  @Test(arguments: [false, true])
  func recordingOnANewMacRegistersEvenIfActivityImportFails(corruptActivity: Bool) async throws {
    let suite = "ActivitySyncNewMacTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let repository = ScheduleRepository()
    let source = ActivityStore(url: nil)
    let destination = ActivityStore(url: nil)
    let sourceID = UUID()
    let destinationID = UUID()
    let start = Date(timeIntervalSince1970: 1_750_000_000)
    let row = ActivitySession(
      id: UUID(), deviceID: sourceID, appID: "demo.editor", appName: "Editor", category: "work",
      start: start, end: start.addingTimeInterval(60))
    let controller = SyncService(
      deviceID: destinationID, defaults: defaults, repository: repository,
      settings: AppSettings(defaults: defaults))
    let activity = ActivitySyncClient(store: destination, defaults: defaults)
    controller.register(activity)
    defer {
      setActivitySyncSession(controller, activity: activity, available: false, recording: false)
    }
    let recoveryCode = try await controller.recoveryCode()
    let key = try SyncKeys.decode(recoveryCode)
    try await source.insert([row])
    try await ActivitySyncFixture(key: key).run(
      store: source, device: sourceID, repository: repository, mode: .manual)
    try #require(await repository.publishedActivityCount == 1)
    await repository.setCorruptActivity(corruptActivity)

    let interval = DateInterval(start: start, duration: 120)
    #expect(try await destination.sessions(in: interval).isEmpty)
    setActivitySyncSession(controller, activity: activity, available: true, recording: true)
    controller.setEnabled(true)
    try #require(controller.syncMode == .automatic)
    try await waitUntilIdle(controller)

    let preferences = try #require(controller.preferences)
    #expect(!preferences.isEnabled)
    #expect(await repository.publishedSettingsCount == 1)
    let device = try #require(preferences.devices.first { $0.id == destinationID })
    if corruptActivity {
      #expect(device.lastSyncAt == nil)
      let failure = try #require(controller.message)
      #expect(try await destination.sessions(in: interval).isEmpty)
      await repository.setCorruptActivity(false)
      controller.syncNow()
      try await waitUntilIdle(controller)
      #expect(controller.message != failure)
    }

    #expect(try await destination.sessions(in: interval) == [row])
    #expect(preferences.devices.first { $0.id == destinationID }?.lastSyncAt != nil)
  }

  @Test func preferencesOnlySyncInitializesAndWaitsForTheSecondMacsChoice() async throws {
    let firstSuite = "ActivitySyncFirstMac.\(UUID())"
    let secondSuite = "ActivitySyncSecondMac.\(UUID())"
    let firstDefaults = try #require(UserDefaults(suiteName: firstSuite))
    let secondDefaults = try #require(UserDefaults(suiteName: secondSuite))
    defer {
      firstDefaults.removePersistentDomain(forName: firstSuite)
      secondDefaults.removePersistentDomain(forName: secondSuite)
    }

    let firstSettings = AppSettings(defaults: firstDefaults)
    let secondSettings = AppSettings(defaults: secondDefaults)
    firstSettings.appearance = .dark
    secondSettings.appearance = .light
    firstSettings.restEnabled = true
    secondSettings.restEnabled = false
    let firstID = UUID()
    let secondID = UUID()
    let repository = ScheduleRepository()
    let first = SyncService(
      deviceID: firstID, defaults: firstDefaults,
      repository: repository, settings: firstSettings)
    let second = SyncService(
      deviceID: secondID, defaults: secondDefaults,
      repository: repository, settings: secondSettings)
    defer {
      second.setSessionAvailable(false)
      first.setSessionAvailable(false)
    }

    first.setEnabled(true)
    await first.preparePreferences()
    let firstPreferences = try #require(first.preferences)
    #expect(await repository.accessCount == 0)
    try firstPreferences.setSelectedFields([.appearance, .restEnabled])
    first.setSessionAvailable(true)
    try await waitUntilIdle(first)
    try #require(firstPreferences.lastSettingsSyncAt != nil)
    #expect(firstPreferences.firstChoice == nil)
    #expect(await repository.publishedSettingsCount == 1)
    #expect(firstPreferences.devices.first { $0.id == firstID }?.lastSyncAt != nil)

    let recoveryCode = try await first.recoveryCode()
    try await second.importRecoveryCode(recoveryCode)
    second.setEnabled(true)
    await second.preparePreferences()
    let secondPreferences = try #require(second.preferences)
    second.setIntervalMinutes(0)
    second.setSessionAvailable(true)
    #expect(second.syncMode == nil)
    try secondPreferences.setSelectedFields([.appearance])
    #expect(second.syncMode == .manual)
    try await waitUntilIdle(second)

    let choice = try #require(secondPreferences.firstChoice)
    #expect(choice.fields.map(\.field) == [.appearance])
    #expect(secondSettings.appearance == .light)
    #expect(secondPreferences.lastSettingsSyncAt == nil)
    #expect(second.needsSettingsReview)
    #expect(second.lastResultAt != nil)
    #expect(await repository.publishedSettingsCount == 2)
    #expect(secondPreferences.devices.contains { $0.id == secondID })
    #expect(secondPreferences.devices.first { $0.id == secondID }?.lastSyncAt != nil)
    try secondPreferences.acceptFirst(choice, selections: [.appearance: .device(firstID)])
    try await waitUntilIdle(second)

    #expect(secondSettings.appearance == .dark)
    #expect(!secondSettings.restEnabled)
    #expect(secondPreferences.firstChoice == nil)
    #expect(!second.needsSettingsReview)
    #expect(secondPreferences.lastSettingsSyncAt != nil)
    #expect(await repository.publishedSettingsCount == 2)
    #expect(await repository.publishedActivityCount == 0)

    let marker = try await repository.read([SyncRemotePath.marker])
    let originalMarker = try #require(marker)
    let cipher = SyncCipher(key: try SyncKeys.decode(recoveryCode))
    let replacement = try cipher.makeMarker()
    try #require(replacement != originalMarker)
    await repository.replaceMarker(replacement)

    firstSettings.appearance = .light
    first.syncNow()
    try await waitUntilIdle(first)
    try #require(firstPreferences.isEnabled)
    #expect(secondSettings.appearance == .dark)

    second.syncNow()
    try await waitUntilIdle(second)
    #expect(secondPreferences.isEnabled)
    #expect(secondPreferences.firstChoice == nil)
    #expect(secondPreferences.conflicts.isEmpty)
    #expect(secondSettings.appearance == .light)
  }

  @Test(arguments: [false, true])
  func settingsExchangeUpdatesDeviceTimeAndKeepsActivityIncremental(recording: Bool) async throws {
    let suite = "SyncSettingsRoundTimeTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let repository = ScheduleRepository()
    let controller = SyncService(
      defaults: defaults, repository: repository, settings: AppSettings(defaults: defaults))
    defer { controller.setSessionAvailable(false) }
    let store = ActivityStore(url: nil)
    let activity = ActivitySyncClient(store: store, defaults: defaults)
    controller.register(activity)
    let history = [1_750_000_000.0, 1_747_000_000.0].map { timestamp in
      let start = Date(timeIntervalSince1970: timestamp)
      return ActivitySession(
        id: UUID(), deviceID: controller.deviceID, appID: "demo.editor", appName: "Editor",
        category: "work", start: start, end: start.addingTimeInterval(60))
    }
    try await store.insert(history)

    controller.setIntervalMinutes(0)
    controller.setEnabled(true)
    await controller.preparePreferences()
    let preferences = try #require(controller.preferences)
    setActivitySyncSession(controller, activity: activity, available: true, recording: recording)
    try #require(controller.syncMode == nil)
    try preferences.setSelectedFields([.appearance])
    try #require(controller.syncMode == .manual)
    try await waitUntilIdle(controller)

    let device = try #require(preferences.devices.first { $0.id == controller.deviceID })
    let deviceTime = try #require(device.lastSyncAt)
    #expect(preferences.lastSettingsSyncAt != nil)
    #expect(await repository.publishedActivityCount == (recording ? 1 : 0))
    if recording {
      let activityTime = try #require(activity.lastSyncAt)
      #expect(activityTime <= deviceTime)
    } else {
      #expect(activity.lastSyncAt == nil)
    }
  }

  @Test func activityLastSyncTimePersistsUntilDatasetChanges() async throws {
    let suite = "ActivityLastSyncTimeTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let controller = SyncService(defaults: defaults, repository: ScheduleRepository())
    defer { controller.setSessionAvailable(false) }
    let store = ActivityStore(url: nil)
    let activity = ActivitySyncClient(store: store, defaults: defaults)
    controller.register(activity)
    controller.setIntervalMinutes(0)
    controller.setEnabled(true)
    setActivitySyncSession(controller, activity: activity, available: true, recording: true)

    controller.syncNow()
    try #require(controller.syncMode == .manual)
    try await waitUntilIdle(controller)
    let lastSyncAt = try #require(activity.lastSyncAt)
    let lastSyncAtKey = "sync.activity.lastSyncAt"
    #expect(defaults.object(forKey: lastSyncAtKey) as? Date == lastSyncAt)

    let reopened = ActivitySyncClient(store: store, defaults: defaults)
    #expect(reopened.lastSyncAt == lastSyncAt)
    reopened.syncDatasetDidChange()
    #expect(reopened.lastSyncAt == nil)
    #expect(defaults.object(forKey: lastSyncAtKey) == nil)
  }

  @Test func failedActivityPreservesTheLastSuccessfulDeviceAndActivityTimes() async throws {
    let suite = "SyncFailedActivityRoundTimeTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let repository = ScheduleRepository()
    let controller = SyncService(
      defaults: defaults, repository: repository, settings: AppSettings(defaults: defaults))
    defer { controller.setSessionAvailable(false) }
    let activity = ActivitySyncClient(store: ActivityStore(url: nil), defaults: defaults)
    controller.register(activity)
    controller.setIntervalMinutes(0)
    controller.setEnabled(true)
    setActivitySyncSession(controller, activity: activity, available: true, recording: true)
    controller.syncNow()
    try await waitUntilIdle(controller)
    let preferences = try #require(controller.preferences)
    let previousDeviceTime = try #require(preferences.devices.first?.lastSyncAt)
    let previousActivityTime = try #require(activity.lastSyncAt)

    await repository.failActivityListing()
    controller.syncNow()
    try await waitUntilIdle(controller)

    #expect(preferences.devices.first?.lastSyncAt == previousDeviceTime)
    #expect(activity.lastSyncAt == previousActivityTime)
    #expect(controller.message == tr("同步失败"))
  }

  @Test func reEnablingSyncRechecksTheImageSnapshot() async throws {
    let suite = "ImageUploadSync.restart.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: root)
    }
    let repository = CountingImageRepository(folder: SyncFolder(root: root))
    let controller = SyncService(defaults: defaults, repository: repository)
    defer { controller.setSessionAvailable(false) }
    let images = ImageUploadSyncClient(sync: controller, defaults: defaults)
    controller.register(images)
    let library = ImageUploadLibrary(defaults: defaults)
    library.changePreferences { $0.showMenuBar = true }
    images.setImageUploadLibrary(library)
    images.setImageUploadsEnabled(true)
    controller.setSessionAvailable(true)
    controller.setEnabled(true)
    try await waitUntilIdle(controller)
    try #require(images.lastImageUploadSync != nil)
    #expect(await repository.guardedAccesses == 1)
    controller.clientDidRequestSync()
    try await waitUntilIdle(controller)
    #expect(await repository.guardedAccesses == 1)
    controller.setEnabled(false)
    controller.setEnabled(true)
    try await waitUntilIdle(controller)
    #expect(await repository.guardedAccesses == 2)
  }

  @Test func imageUploadFailurePrecedesMetadataAndDoesNotFailTheRound() async throws {
    let suite = "SyncImageUploadRoundTimeTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let repository = ScheduleRepository(failsImageUploadListing: true)
    let controller = SyncService(
      defaults: defaults, repository: repository, settings: AppSettings(defaults: defaults))
    defer { controller.setSessionAvailable(false) }
    let images = ImageUploadSyncClient(sync: controller, defaults: defaults)
    controller.register(images)
    images.setImageUploadLibrary(ImageUploadLibrary(defaults: defaults))
    images.setImageUploadsEnabled(true)
    controller.setIntervalMinutes(0)
    controller.setEnabled(true)
    await controller.preparePreferences()
    let preferences = try #require(controller.preferences)
    controller.setSessionAvailable(true)
    try preferences.setSelectedFields([.appearance])
    try #require(controller.syncMode == .manual)
    try await waitUntilIdle(controller)

    #expect(await repository.imageUploadFailuresAtMetadataWrite == 1)
    #expect(images.lastImageUploadSync == nil)
    #expect(images.imageUploadSyncMessage != nil)
    #expect(preferences.devices.first?.lastSyncAt != nil)
    #expect(controller.message == tr("本轮同步完成"))
  }

  @Test func removingRemoteDeviceRefreshesTheListInManualOnlyMode() async throws {
    let suite = "SyncDeviceRemovalTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(true, forKey: "sync.enabled")
    defaults.set(0, forKey: "sync.intervalMinutes")
    let repository = ScheduleRepository()
    let local = UUID()
    let peer = UUID()
    let settings = AppSettings(defaults: defaults)
    let controller = SyncService(
      deviceID: local, defaults: defaults, repository: repository,
      settings: settings)
    controller.setSessionAvailable(true)
    controller.syncNow()
    try await waitUntilIdle(controller)
    let preferences = try #require(controller.preferences)
    let code = try await controller.recoveryCode()
    let key = try SyncKeys.decode(code)
    let cipher = SyncCipher(key: key)
    let peerPath = try cipher.metadataPath(for: peer)
    let localPath = try cipher.metadataPath(for: local)
    let marker = try #require(try await repository.read([SyncRemotePath.marker]))
    let peerPreferences = SyncPreferences(
      settings: AppSettings(defaults: defaults), deviceID: peer, deviceName: "Mac mini",
      defaults: defaults)
    try peerPreferences.selectDestination("fixture", key: key)
    let document = try #require(try peerPreferences.prepare([:], syncedAt: nil))
    let peerEngine = SyncDataset(key: key)
    try await peerEngine.exchangeInRound(device: peer, repository: repository) { _ in
      document
    }
    controller.syncNow()
    try await waitUntilIdle(controller)
    #expect(Set(preferences.devices.map(\.id)) == [local, peer])
    let resultAt = try #require(controller.lastResultAt)
    // 仅同步设置也会更新本机设备的同步时间，因此以第二轮同步后的槽位内容为基准。
    let localMetadata = try #require(try await repository.read(localPath))

    let foreignCipher = SyncCipher(key: SymmetricKey(size: .bits256))
    await repository.replaceMarker(try foreignCipher.makeMarker())
    await #expect(throws: SyncFailure.authenticationFailed) {
      try await controller.removeDevice(peer)
    }
    #expect(try await repository.read(peerPath) != nil)
    #expect(Set(preferences.devices.map(\.id)) == [local, peer])
    await repository.replaceMarker(marker)

    try await controller.removeDevice(peer)
    #expect(preferences.devices.map(\.id) == [local])
    #expect(try await repository.read(peerPath) == nil)
    #expect(try await repository.read(localPath) == localMetadata)
    #expect(try await repository.read([SyncRemotePath.marker]) == marker)
    #expect(controller.lastResultAt == resultAt)
    #expect(controller.syncMode == nil)

    controller.syncNow()
    try await waitUntilIdle(controller)
    #expect(preferences.devices.map(\.id) == [local])
  }

  @Test func refusesToRemoveLocalDeviceBeforeAccessingTheRepository() async throws {
    let suite = "SyncLocalDeviceRemovalTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(true, forKey: "sync.enabled")
    defaults.set(0, forKey: "sync.intervalMinutes")
    let repository = ScheduleRepository()
    let local = UUID()
    let controller = SyncService(
      deviceID: local, defaults: defaults, repository: repository,
      settings: AppSettings(defaults: defaults))
    controller.setSessionAvailable(true)
    controller.syncNow()
    try await waitUntilIdle(controller)
    let preferences = try #require(controller.preferences)
    let accesses = await repository.accessCount

    await #expect(throws: SyncFailure.cannotRemoveLocalDevice) {
      try await controller.removeDevice(local)
    }
    #expect(await repository.accessCount == accesses)
    #expect(preferences.devices.map(\.id) == [local])
    #expect(await repository.publishedSettingsCount == 1)
  }

  @Test func resumingWithinTheIntervalWaitsInsteadOfSyncingAgain() async throws {
    let suite = "ActivitySyncResumeTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let repository = ScheduleRepository()
    let controller = SyncService(
      deviceID: UUID(), defaults: defaults,
      repository: repository)
    let activity = ActivitySyncClient(store: ActivityStore(url: nil), defaults: defaults)
    controller.register(activity)
    defer {
      setActivitySyncSession(controller, activity: activity, available: false, recording: false)
    }
    controller.setIntervalMinutes(10)
    controller.setEnabled(true)
    setActivitySyncSession(controller, activity: activity, available: true, recording: true)
    try #require(controller.syncMode == .automatic)
    try await waitUntilIdle(controller)
    let accesses = await repository.accessCount
    #expect(accesses > 0)

    // 锁屏或休眠后恢复：未到间隔时不立即同步。
    setActivitySyncSession(controller, activity: activity, available: false, recording: true)
    setActivitySyncSession(controller, activity: activity, available: true, recording: true)
    #expect(controller.syncMode == nil)
    #expect(await repository.accessCount == accesses)

    // 重新开启同步仍立即执行一轮。
    controller.setEnabled(false)
    controller.setEnabled(true)
    #expect(controller.syncMode == .automatic)
    try await waitUntilIdle(controller)
  }

  @Test func manualOnlySyncRespectsTheToggleAndSessionBeforePublishing() async throws {
    let suite = "ActivitySyncManualScheduleTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let repository = ScheduleRepository()
    let store = ActivityStore(url: nil)
    let deviceID = UUID()
    let start = Date(timeIntervalSince1970: 1_750_000_000)
    let row = ActivitySession(
      id: UUID(), deviceID: deviceID, appID: "demo.editor", appName: "Editor", category: "work",
      start: start, end: start.addingTimeInterval(60))
    try await store.insert([row])
    let controller = SyncService(
      deviceID: deviceID, defaults: defaults, repository: repository)
    let activity = ActivitySyncClient(store: store, defaults: defaults)
    controller.register(activity)
    defer {
      setActivitySyncSession(controller, activity: activity, available: false, recording: false)
    }

    controller.setIntervalMinutes(0)
    controller.setEnabled(false)
    setActivitySyncSession(controller, activity: activity, available: true, recording: true)
    controller.syncNow()
    #expect(controller.syncMode == nil)

    setActivitySyncSession(controller, activity: activity, available: false, recording: true)
    controller.setEnabled(true)
    controller.syncNow()
    #expect(controller.syncMode == nil)

    setActivitySyncSession(controller, activity: activity, available: true, recording: true)
    #expect(controller.syncMode == nil)
    #expect(await repository.accessCount == 0)

    controller.syncNow()
    try #require(controller.syncMode == .manual)
    try await waitUntilIdle(controller)
    #expect(await repository.publishedActivityCount == 1)
  }

  @Test(arguments: [false, true])
  func disablingImageUploadKeepsTheManualSettingsSyncRunning(disableFeature: Bool) async throws {
    let suite = "ImageUploadManualScheduleTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let repository = ScheduleRepository()
    let controller = SyncService(
      deviceID: UUID(), defaults: defaults,
      repository: repository, settings: AppSettings(defaults: defaults))
    defer { controller.setSessionAvailable(false) }
    controller.setIntervalMinutes(0)
    controller.setEnabled(true)
    controller.setSessionAvailable(true)
    let images = ImageUploadSyncClient(sync: controller, defaults: defaults)
    controller.register(images)
    images.setImageUploadLibrary(ImageUploadLibrary())
    images.setImageUploadsEnabled(true)

    controller.syncNow()
    try #require(controller.syncMode == .manual)
    if disableFeature {
      images.setImageUploadLibrary(nil)
    } else {
      images.setImageUploadsEnabled(false)
    }
    try await waitUntilIdle(controller)
    #expect(await repository.publishedSettingsCount == 1)
    #expect(images.lastImageUploadSync == nil)
    #expect(controller.lastResultAt != nil)
  }

  @Test(arguments: ["zh_CN", "de_DE", "ar_SA"])
  func nativeSyncSettingsRenderWithIsolatedPreferences(localeID: String) async throws {
    _ = NSApplication.shared
    let suite = "ActivitySyncPreviewTests.\(UUID())"
    let remoteSuite = "ActivitySyncPreviewRemoteTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let remoteDefaults = try #require(UserDefaults(suiteName: remoteSuite))
    defer {
      defaults.removePersistentDomain(forName: suite)
      remoteDefaults.removePersistentDomain(forName: remoteSuite)
    }
    let localName = "书房 (MacBook Air)"
    let settings = AppSettings(defaults: defaults)
    settings.appearance = .light
    settings.menuBarLayout = .separate
    settings.restSound = .rain
    settings.restEnabled = false
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: nil, networkCacheDefaults: defaults,
      fanControl: nil, activityDeviceName: localName)
    let controller = model.sync
    controller.setEnabled(true)
    await controller.preparePreferences()
    let preferences = try #require(controller.preferences)
    #expect(model.activity.deviceName == localName)
    #expect(controller.intervalMinutes == 10)
    #expect(preferences.isEnabled == false)

    let remoteSettings = AppSettings(defaults: remoteDefaults)
    remoteSettings.appearance = .dark
    remoteSettings.menuBarLayout = .combined
    remoteSettings.restSound = .stream
    remoteSettings.restEnabled = true
    let remoteName =
      switch localeID {
      case "de_DE": "Gemeinsames Arbeitszimmer und Familiencomputer (Mac mini)"
      case "ar_SA": "غرفة المعيشة والمكتب المنزلي المشترك (Mac mini)"
      default: "客厅 (Mac mini)"
      }
    let remote = SyncPreferences(
      settings: remoteSettings, deviceID: UUID(), deviceName: remoteName, defaults: remoteDefaults)
    try remote.selectDestination("sync-preview", key: SymmetricKey(size: .bits256))
    try remote.setEnabled(true)
    let remoteSyncTime = Date(timeIntervalSince1970: 1_750_000_000)
    let prepared = try remote.prepare([:], syncedAt: remoteSyncTime)
    let document = try #require(prepared)
    var documents = [remote.deviceID: document]
    try remote.didPublish(documents)
    let registration = try preferences.prepare(documents, syncedAt: nil)
    let registrationBytes = try #require(registration)
    documents[preferences.deviceID] = registrationBytes
    try preferences.didPublish(documents)
    let devices = SyncSettingsPage.devices(
      preferences.devices, localID: model.activity.deviceID, localName: model.activity.deviceName,
      lastSettingsSyncAt: preferences.lastSettingsSyncAt)
    #expect(devices.map(\.name) == [localName, remoteName])
    #expect(devices.last?.lastSyncAt == remoteSyncTime)

    let page = SyncSettingsPage().environment(model)
    let locale = Locale(identifier: localeID)
    let layoutDirection: LayoutDirection = localeID == "ar_SA" ? .rightToLeft : .leftToRight
    let pageName = localeID == "zh_CN" ? "sync-settings-automatic" : "sync-settings-\(localeID)"
    try renderSyncPreview(
      page, locale: locale, layoutDirection: layoutDirection, name: pageName)

    if localeID == "zh_CN" {
      model.featureSettingsTab = .optional
      try renderSyncPreview(
        FeatureSettings().environment(model), locale: locale, layoutDirection: layoutDirection,
        name: "sync-optional-features")
      controller.setIntervalMinutes(0)
      try renderSyncPreview(
        page, locale: locale, layoutDirection: layoutDirection, name: "sync-settings-manual")
      controller.setEnabled(false)
      controller.setIntervalMinutes(10)
      try renderSyncPreview(
        page, locale: locale, layoutDirection: layoutDirection, name: "sync-settings-disabled")
      controller.setEnabled(true)
    }

    try preferences.setSelectedFields([.appearance, .restEnabled])
    try renderSyncPreview(
      SyncPreferenceSettings(preferences: preferences, sync: controller, settings: settings),
      locale: locale, layoutDirection: layoutDirection,
      name: "sync-preferences-checklist-\(localeID)", size: NSSize(width: 460, height: 340))
    let pendingUpload = try preferences.prepare(documents, syncedAt: nil)
    #expect(pendingUpload == nil)
    let choice = try #require(preferences.firstChoice)
    #expect(Set(choice.fields.map(\.field)) == [.appearance, .restEnabled])
    #expect(controller.syncMode == nil)
    try renderSyncPreview(
      SyncPreferenceSettings(preferences: preferences, sync: controller, settings: settings),
      locale: locale, layoutDirection: layoutDirection,
      name: "sync-settings-first-choice-\(localeID)")
  }

  private func renderSyncPreview<Content: View>(
    _ content: Content, locale: Locale, layoutDirection: LayoutDirection, name: String,
    size: NSSize = NSSize(width: 640, height: 580)
  ) throws {
    let host = NSHostingView(
      rootView:
        content
        .environment(\.locale, locale)
        .environment(\.layoutDirection, layoutDirection)
        .environment(\.isSnapshot, true)
        .environment(\.colorScheme, .light)
        .frame(width: size.width, height: size.height)
        .background(DS.Palette.background))
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered,
      defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = host
    defer {
      window.contentView = nil
      window.close()
    }
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    #expect(bitmap.pixelsWide >= Int(size.width))
    #expect(bitmap.pixelsHigh >= Int(size.height))

    if let path = ProcessInfo.processInfo.environment["XSTATS_ACTIVITY_PREVIEW_DIR"],
      !path.isEmpty
    {
      let folder = URL(fileURLWithPath: path, isDirectory: true)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let png = try #require(bitmap.representation(using: .png, properties: [:]))
      try png.write(
        to: folder.appendingPathComponent("\(name).png"), options: .atomic)
    }
  }

  private func waitUntilIdle(_ controller: SyncService) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while controller.syncing, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    try #require(controller.syncing == false)
  }
}

private actor ScheduleRepository: SyncRepository {
  private let readFailure: SyncFailure?
  private let failsImageUploadListing: Bool
  init(readFailure: SyncFailure? = nil, failsImageUploadListing: Bool = false) {
    self.readFailure = readFailure
    self.failsImageUploadListing = failsImageUploadListing
  }
  private var files: [[String]: Data] = [:]
  private var corruptActivity = false
  private var failsActivityListing = false
  private var imageUploadListingFailures = 0
  private(set) var imageUploadFailuresAtMetadataWrite = 0
  private(set) var accessCount = 0
  var publishedActivityCount: Int { files.keys.filter { $0.count == 3 }.count }
  var publishedSettingsCount: Int {
    files.keys.filter(SyncRemotePath.validMetadataObject).count
  }

  func list(_ path: [String]) throws -> Set<String> {
    accessCount += 1
    if failsActivityListing, path.isEmpty { throw SyncFailure.invalidListing }
    if failsImageUploadListing, SyncRemotePath.validGuardedDirectory(path) {
      imageUploadListingFailures += 1
      throw SyncFailure.folderUnavailable
    }
    return Set(
      files.keys.compactMap { key in
        key.count > path.count && key.starts(with: path) ? key[path.count] : nil
      })
  }

  func read(_ path: [String]) throws -> Data? {
    accessCount += 1
    if let readFailure { throw readFailure }
    if corruptActivity, path.count == 3, files[path] != nil { return Data() }
    return files[path]
  }

  func setCorruptActivity(_ value: Bool) {
    corruptActivity = value
  }

  func failActivityListing() {
    failsActivityListing = true
  }

  func replaceMarker(_ data: Data) {
    files[[SyncRemotePath.marker]] = data
  }

  func create(_ data: Data, at path: [String]) -> Bool {
    accessCount += 1
    guard files[path] == nil else { return false }
    files[path] = data
    return true
  }

  func replaceMetadata(_ data: Data, at path: [String]) {
    accessCount += 1
    imageUploadFailuresAtMetadataWrite = imageUploadListingFailures
    files[path] = data
  }

  func deleteMetadata(at path: [String]) {
    accessCount += 1
    files[path] = nil
  }
}
