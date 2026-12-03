// SPDX-License-Identifier: AGPL-3.0-or-later

import Cleaner
import Foundation
import Localization
import Observation
import os

@MainActor @Observable
final class AICleanupController {
  private(set) var isBusy = false
  private(set) var scan: AICleanupScan?
  private(set) var isPaused = false
  private(set) var message: String?
  private var generation = 0
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private let environment: AICleanupEnvironment
  @ObservationIgnored private let scanner:
    @Sendable (AICleanupEnvironment) async throws -> AICleanupScan
  private static let logger = Logger(subsystem: "work.12306.xstats", category: "ai-cleanup")

  init(
    environment: AICleanupEnvironment? = nil,
    scanner: @escaping @Sendable (AICleanupEnvironment) async throws -> AICleanupScan = {
      try await AIAgentCleanup.scan(environment: $0)
    }
  ) {
    self.environment = environment ?? AICleanupEnvironment()
    self.scanner = scanner
  }

  func setPaused(_ value: Bool) {
    guard isPaused != value else { return }
    isPaused = value
    if value { cancel() }
  }

  func showPreview(_ result: AICleanupScan) {
    invalidate()
    scan = result
  }

  func loadIfNeeded() {
    guard scan == nil else { return }
    refresh()
  }

  func invalidate() {
    cancel()
    scan = nil
    message = nil
  }

  func refresh() {
    guard !isPaused, !isBusy else { return }
    cancel()
    message = nil
    let token = generation
    isBusy = true
    task = Task {
      do {
        let result = try await scanner(environment)
        guard !Task.isCancelled, generation == token else { return }
        scan = result
      } catch {
        guard !Task.isCancelled, generation == token else { return }
        message = tr("扫描未完成，请重试")
        Self.logger.error("AI cleanup scan failed")
      }
      guard generation == token else { return }
      isBusy = false
      task = nil
    }
  }

  func cancel() {
    generation += 1
    task?.cancel()
    task = nil
    isBusy = false
  }
}
