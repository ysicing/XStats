// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

@MainActor
protocol SyncClient: AnyObject {
  var syncID: String { get }
  var participatesInSync: Bool { get }
  // 独立同步项自行呈现失败，不影响设备同步时间、整体结果和退避。
  var reportsFailureSeparately: Bool { get }

  // 各阶段独立认证，使前一阶段失败或独立同步项取消时仍保留原有处理边界。
  func synchronize(
    mode: SyncMode, ticket: UUID, authenticate: @escaping @Sendable () async throws -> SyncRound
  ) async throws
  func syncDatasetDidChange()
  func syncDidDisable()
}

extension SyncClient {
  func syncDidDisable() {}
}
