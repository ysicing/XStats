// SPDX-License-Identifier: AGPL-3.0-or-later

import Cleaner
import Foundation
import Localization
import Observation

@MainActor
@Observable
public final class SystemCheckController {
  public private(set) var findings: [SystemCheckFinding] = []
  public private(set) var checkedAt: Date?
  public private(set) var isChecking = false
  private(set) var reportMarkdown: String?
  private(set) var reportError: String?
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private(set) var deadlineTask: Task<Void, Never>?
  @ObservationIgnored private let timeout: Duration
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var paused = false
  @ObservationIgnored private let collect: @Sendable () async throws -> [SystemCheckFinding]

  init(
    timeout: Duration = .seconds(60),
    collect: @escaping @Sendable () async throws -> [SystemCheckFinding] =
      SystemCheckController.collect
  ) {
    self.timeout = timeout
    self.collect = collect
  }

  @discardableResult
  func start(report probe: SystemCheckReport.Probe? = nil) -> Task<Void, Never>? {
    guard !paused, !isChecking else { return nil }
    generation += 1
    let current = generation
    let isReport = probe != nil
    if isReport {
      reportMarkdown = nil
      reportError = nil
    }
    isChecking = true
    Log.app.notice("System check started report=\(isReport)")
    let collect = collect
    let work = Task { [weak self] in
      defer {
        if let self, current == self.generation { self.finish() }
      }
      do {
        // 清理页独立保留上次 Homebrew 预览，不能把命令输出带进可分享的报告。
        if let probe {
          let report = try await SystemCheckReport.collect(probe: probe)
          guard let self, !Task.isCancelled, current == generation else { return }
          reportMarkdown = DiagnosticsExporter.markdown(report, at: Date())
          Log.app.notice("System report completed findings=\(report.findings.count)")
        } else {
          let results = try await collect()
          guard let self, !Task.isCancelled, current == generation else { return }
          findings = results
          checkedAt = Date()
          Log.app.notice("System check completed findings=\(results.count)")
        }
      } catch {
        guard let self, !Task.isCancelled, current == generation else { return }
        recordFailure(isReport: isReport, timedOut: false)
        Log.app.error("System check failed")
      }
    }
    task = work
    let timeout = timeout
    deadlineTask = Task { [weak self] in
      do { try await Task.sleep(for: timeout) } catch { return }
      guard let self, current == generation, isChecking else { return }
      cancel()
      recordFailure(isReport: isReport, timedOut: true)
      Log.app.notice("System check timed out")
    }
    return work
  }

  private func recordFailure(isReport: Bool, timedOut: Bool) {
    let message = timedOut ? tr("已达到扫描时间上限") : tr("无法完成检查，请稍后重试。")
    if isReport {
      reportError = message
      return
    }
    findings = [
      SystemCheckFinding(
        id: timedOut ? "timeout" : "failed", title: tr("Homebrew 依赖预览"),
        status: .unchecked, isComplete: false, detail: message)
    ]
    checkedAt = Date()
  }

  private func finish() {
    task = nil
    deadlineTask?.cancel()
    deadlineTask = nil
    isChecking = false
  }

  func cancel() {
    guard isChecking else { return }
    generation += 1
    task?.cancel()
    finish()
    Log.app.notice("System check cancelled")
  }

  func setPaused(_ value: Bool) {
    paused = value
    if value { cancel() }
  }

  @concurrent
  private static func collect() async throws -> [SystemCheckFinding] {
    [
      try await SystemCheck.homebrew(
        environment: CleanEnvironment(runningBundleIdentifiers: { [] }))
    ]
  }
}
