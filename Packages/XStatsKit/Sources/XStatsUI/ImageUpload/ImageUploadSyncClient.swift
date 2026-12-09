// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Localization
import Observation
import OSLog

@MainActor @Observable
final class ImageUploadSyncClient: SyncClient {
  let syncID = "imageUpload"
  let reportsFailureSeparately = true
  var participatesInSync: Bool { imageUploadsEnabled && library != nil }
  private(set) var imageUploadsEnabled: Bool
  private var imageUploadSyncFailure: SyncService.SyncMessage?
  private(set) var lastImageUploadSync: Date? {
    didSet { imageUploadSyncFailure = nil }
  }
  var imageUploadSyncMessage: String? {
    imageUploadSyncFailure?.description(automaticRetry: (sync?.intervalMinutes ?? 0) > 0)
  }
  @ObservationIgnored private weak var sync: SyncService?
  @ObservationIgnored private var library: ImageUploadLibrary?
  @ObservationIgnored private var imageUploadTask: Task<ImageUploadSyncSnapshot, any Error>?
  private let defaults: UserDefaults
  private let logger = Logger(subsystem: "work.12306.xstats", category: "ImageUploadSync")

  init(sync: SyncService, defaults: UserDefaults) {
    self.sync = sync
    self.defaults = defaults
    imageUploadsEnabled = defaults.bool(forKey: "sync.imageUploadsEnabled")
  }

  func setImageUploadsEnabled(_ value: Bool) {
    guard imageUploadsEnabled != value else { return }
    imageUploadsEnabled = value
    defaults.set(value, forKey: "sync.imageUploadsEnabled")
    lastImageUploadSync = nil
    if value {
      sync?.clientDidRequestSync()
    } else {
      imageUploadTask?.cancel()
    }
  }

  func setImageUploadLibrary(_ library: ImageUploadLibrary?) {
    guard self.library !== library else { return }
    self.library = library
    guard imageUploadsEnabled else { return }
    lastImageUploadSync = nil
    if library != nil {
      sync?.clientDidRequestSync()
    } else {
      imageUploadTask?.cancel()
    }
  }

  func syncDatasetDidChange() {
    imageUploadTask?.cancel()
    lastImageUploadSync = nil
  }

  func synchronize(
    mode: SyncMode, ticket: UUID, authenticate: @escaping @Sendable () async throws -> SyncRound
  ) async throws {
    guard let sync, imageUploadsEnabled, let library else { return }
    let task = Task {
      let round = try await authenticate()
      try sync.checkRound(ticket)
      guard imageUploadsEnabled, self.library === library else { throw CancellationError() }
      return try await Self.synchronize(library.snapshot(for: round.datasetIdentifier), in: round)
    }
    imageUploadTask = task
    // 整轮取消时向下传播，并等待图床任务退出后才让数据集释放互斥。
    let result = await withTaskCancellationHandler {
      await task.result
    } onCancel: {
      task.cancel()
    }
    imageUploadTask = nil
    try sync.checkRound(ticket)
    guard !task.isCancelled, imageUploadsEnabled, self.library === library else { return }
    switch result {
    case .success(let merged):
      library.applySyncedSnapshot(merged)
      if imageUploadSyncFailure != nil { logger.info("Image upload synchronization recovered") }
      lastImageUploadSync = .now
    case .failure(let error):
      if imageUploadSyncFailure == nil { logger.notice("Image upload synchronization pending") }
      imageUploadSyncFailure = sync.troubleshootingMessage(for: error) ?? .text(tr("同步失败"))
    }
  }

  @concurrent nonisolated static func synchronize(
    _ snapshot: ImageUploadSyncSnapshot, in round: SyncRound
  ) async throws -> ImageUploadSyncSnapshot {
    let result = try await ImageUploadSync.synchronize(
      snapshot, deviceID: round.deviceID, datasetID: round.datasetIdentifier, marker: round.marker,
      key: round.key, repository: round.repository)
    try await round.verifyMarker()
    return result
  }
}
