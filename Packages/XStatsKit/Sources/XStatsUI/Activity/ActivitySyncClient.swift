// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Observation

@MainActor @Observable
final class ActivitySyncClient: SyncClient {
  private static let lastSyncAtKey = "sync.activity.lastSyncAt"
  let syncID = "activity"
  let reportsFailureSeparately = false
  var participatesInSync = false
  private(set) var lastSyncAt: Date?
  private let store: ActivityStore
  private let defaults: UserDefaults
  @ObservationIgnored private var engine = ActivitySyncEngine()

  init(store: ActivityStore, defaults: UserDefaults) {
    self.store = store
    self.defaults = defaults
    // 在本机持久化最近成功时间，应用重启后仍能显示上次成功时间。
    lastSyncAt = defaults.object(forKey: Self.lastSyncAtKey) as? Date
  }

  func synchronize(
    mode: SyncMode, ticket: UUID, authenticate: @escaping @Sendable () async throws -> SyncRound
  ) async throws {
    let now = Date()
    let round = try await authenticate()
    try await engine.run(store: store, round: round, mode: mode, now: now)
    // 核心废弃轮次时会取消任务，晚到的结果不能更新本机同步时间。
    try Task.checkCancellation()
    let completedAt = Date.now
    defaults.set(completedAt, forKey: Self.lastSyncAtKey)
    lastSyncAt = completedAt
  }

  func syncDatasetDidChange() {
    engine = ActivitySyncEngine()
    lastSyncAt = nil
    defaults.removeObject(forKey: Self.lastSyncAtKey)
  }
}
