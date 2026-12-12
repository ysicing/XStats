// SPDX-License-Identifier: AGPL-3.0-or-later

import Cleaner
import Foundation
import Localization
@testable import Metrics
import Testing
@testable import XStatsUI

@Suite(.timeLimit(.minutes(1)))
struct SystemCheckReportTests {
  private typealias Report = SystemCheckReport

  @Test func diskThresholdsAndSMARTWarnings() throws {
    let limit: UInt64 = 10_000_000_000
    var disk = DiskUsage(volumeName: "private", total: 10 * limit, available: limit)
    #expect(Report.capacity(disk).finding.status == .normal)
    disk.total += 1
    #expect(Report.capacity(disk).finding.status == .attention)
    disk.total = 2 * limit
    disk.available -= 1
    #expect(Report.capacity(disk).finding.status == .attention)
    disk.total = 0
    #expect(Report.capacity(disk).finding.status == .unchecked)

    var bytes = [UInt8](repeating: 0, count: 512)
    bytes[3] = 10
    bytes[4] = 10
    bytes[5] = 80
    let health = try #require(DiskHealthReader.parse(bytes, model: "fixture"))
    #expect(Report.smart(health).finding.status == .normal)
    for (offset, value) in [(0, 1), (3, 9), (5, 81), (160, 1)] {
      var changed = bytes
      changed[offset] = UInt8(value)
      let sample = DiskHealthReader.parse(changed, model: "fixture")
      #expect(Report.smart(sample).finding.status == .attention)
    }
    #expect(Report.smart(nil).finding.isComplete == false)
  }

  @Test func batteryMemoryTemperatureAndLatencyBoundaries() {
    #expect(Report.battery(health: 0.8, cycles: 999).finding.status == .normal)
    #expect(Report.battery(health: 0.799, cycles: 999).finding.status == .attention)
    #expect(Report.battery(health: 1, cycles: 1000).finding.status == .attention)
    #expect(Report.battery(health: nil, cycles: 20).finding.status == .unchecked)
    #expect(!Report.battery(health: 0.7, cycles: nil).finding.isComplete)
    #expect(Report.noBattery.finding.status == .notApplicable)
    #expect(Report.memory(pressure: .normal, swap: 0).finding.status == .normal)
    #expect(Report.memory(pressure: .warning, swap: 1).finding.status == .attention)
    #expect(Report.memory(pressure: .critical, swap: nil).finding.status == .attention)
    #expect(Report.memory(pressure: .normal, swap: nil).finding.status == .unchecked)
    #expect(Report.memory(pressure: nil, swap: 0).finding.status == .unchecked)
    #expect(Report.temperature(89.9, threshold: 90, fahrenheit: false).finding.status == .normal)
    #expect(Report.temperature(90, threshold: 90, fahrenheit: true).finding.status == .attention)
    #expect(Report.temperature(nil, threshold: 90, fahrenheit: false).finding.status == .unchecked)
    #expect(Report.fans(.init(temperatures: [], fans: [])).finding.status == .unchecked)
    #expect(
      Report.fans(.init(temperatures: [], fans: [], fanCount: 0)).finding.status == .notApplicable)
    #expect(Report.connectivity(199.9).finding.status == .normal)
    #expect(Report.connectivity(200).finding.status == .attention)
    #expect(Report.connectivity(nil).finding.status == .unchecked)
  }

  @Test func missingDataAndPermissions() {
    #expect(Report.updates(count: nil).finding.status == .unchecked)
    #expect(Report.updates(count: 0).finding.status == .normal)
    #expect(Report.updates(count: 1).finding.status == .attention)
    #expect(Report.dns([]).finding.status == .unchecked)
    #expect(Report.publicIP(PublicAddresses()).finding.status == .unchecked)
    #expect(Report.helper(.requiresApproval).finding.status == .attention)
    #expect(Report.screenRecording(allowed: false).finding.status == .optional)
    #expect(
      Report.networkExtension(.idle, needsApproval: false, filterEnabled: nil).finding.status
        == .unchecked)
    #expect(
      Report.networkExtension(.idle, needsApproval: true, filterEnabled: false).finding.status
        == .attention)
  }

  @Test func markdownOmitsIdentifiersFromAllInputChannels() async throws {
    let secrets = [
      "C02XTEST42A1", "192.0.2.73", "2001:db8::23", "aa:bb:cc:dd:ee:ff", "work-mac.local",
    ]
    let raw = secrets.joined(separator: " ") + "\n# injected"
    let report = try await Report.collect { item in
      switch item {
      case .capacity:
        return Report.capacity(DiskUsage(volumeName: raw, total: 100, available: 9))
      case .smart:
        return Report.smart(DiskHealthReader.parse([UInt8](repeating: 0, count: 512), model: raw))
      case .startup:
        return try Report.startup([
          LaunchItem(
            label: raw, plist: URL(fileURLWithPath: "/tmp/fixture"), scope: .user,
            program: raw, runAtLoad: true, keepAlive: false, disabledInPlist: false)
        ])
      case .helper: return Report.helper(.unavailable(raw))
      case .dns: return Report.dns([secrets[1], secrets[2]])
      case .publicIP:
        var addresses = PublicAddresses(ipv4: secrets[1], ipv6: secrets[2])
        addresses.hostname = secrets[4]
        return Report.publicIP(addresses)
      default: return item.unavailable
      }
    }
    let time = Date(timeIntervalSince1970: 1_700_000_000)
    let markdown = DiagnosticsExporter.markdown(report, at: time, version: "1.9.0")
    #expect(report.findings.map(\.id) == Report.Item.allCases.map(\.rawValue))
    #expect(markdown.hasPrefix("# XStats"))
    #expect(markdown.contains("1.9.0"))
    #expect(markdown.contains("IPv4 / IPv6"))
    #expect(markdown.contains(tr("需要注意")))
    #expect(
      markdown
        != DiagnosticsExporter.markdown(report, at: time.addingTimeInterval(60), version: "1.9.0"))
    let invalidVersion = DiagnosticsExporter.markdown(report, at: time, version: raw)
    for value in secrets + ["# injected"] {
      #expect(!markdown.contains(value))
      #expect(!invalidVersion.contains(value))
    }
  }

  @Test func timeoutAndFailureDoNotBlockLaterChecks() async throws {
    let gate = Gate()
    let report = try await Report.collect(
      items: [.smart, .memory, .updates], timeout: .milliseconds(100)
    ) { item in
      await gate.record(item)
      switch item {
      case .smart:
        await gate.wait()
        return Report.smart(nil)
      case .memory: throw CocoaError(.fileReadUnknown)
      default: return Report.updates(count: 0)
      }
    }
    await gate.release()
    #expect(await gate.items == [.smart, .memory, .updates])
    #expect(report.findings.map(\.status) == [.unchecked, .unchecked, .normal])
    #expect(report.findings.first?.detail == tr("超时"))
  }

  @MainActor
  @Test func cancelledReportCannotOverwriteHomebrewOrRestartedReport() async throws {
    let controller = SystemCheckController {
      [SystemCheckFinding(id: "brew", title: "private", status: .optional, detail: "private")]
    }
    let preview = try #require(controller.start())
    await preview.value
    let gate = Gate()
    // #require 会重写带闭包参数的调用，导致 @Sendable 诊断误报；先构造 Probe 再断言任务存在。
    let probe: Report.Probe = { item in
      await gate.record(item)
      await gate.wait()
      return item.unavailable
    }
    let old = controller.start(report: probe)
    try #require(old != nil)
    for await _ in gate.started { break }
    controller.cancel()
    await old?.value
    #expect(controller.reportMarkdown == nil)
    #expect(await gate.items == [.capacity])
    let fresh = controller.start(report: { $0.disabled })
    try #require(fresh != nil)
    await fresh?.value
    await gate.release()
    let markdown = try #require(controller.reportMarkdown)
    #expect(!markdown.contains("private"))
    #expect(controller.findings.map(\.id) == ["brew"])
    #expect(controller.deadlineTask == nil)
    #expect(!controller.isChecking)
  }

  private actor Gate {
    private(set) var items: [Report.Item] = []
    nonisolated let started: AsyncStream<Void>
    private let startContinuation: AsyncStream<Void>.Continuation
    private var waiter: CheckedContinuation<Void, Never>?

    init() {
      (started, startContinuation) = AsyncStream<Void>.makeStream()
    }

    func record(_ item: Report.Item) {
      items.append(item)
    }

    func wait() async {
      await withCheckedContinuation {
        waiter = $0
        startContinuation.yield(())
      }
    }

    func release() {
      waiter?.resume()
      waiter = nil
      startContinuation.finish()
    }
  }
}
