// SPDX-License-Identifier: AGPL-3.0-or-later

import AppControl
@testable import CLIKit
import Foundation
import Testing

struct CLITests {
  @Test func parsesQueriesAndControlsWithJSON() throws {
    let id = UUID()
    for metric in Metric.allCases {
      #expect(try CommandParser.parse(["get", metric.rawValue, "--json"]) == .get([metric]))
    }
    #expect(try CommandParser.parse(["--json", "get", "all"]) == .get(Metric.allCases))
    #expect(try CommandParser.parse(["--help"]) == .help)
    let commands: [([String], ControlRequest.Action)] = [
      (["keepawake", "on"], .setKeepAwake(true)),
      (["keepawake", "off"], .setKeepAwake(false)),
      (["rest", "start"], .startPause), (["rest", "pause"], .startPause),
      (["rest", "reset"], .reset), (["rest", "skip"], .skip),
      (["hosts", "switch", "off"], .switchHosts(.off)),
      (["hosts", "switch", "local"], .switchHosts(.local)),
      (["hosts", "switch", id.uuidString], .switchHosts(.profile(id))),
      (["page", "settings/automation"], .openPage("settings/automation")),
    ]
    for (args, expected) in commands {
      #expect(try CommandParser.parse(args + ["--json"]) == .control(expected))
    }
    for minutes in [15, 60, 120, 240] {
      let args = ["keepawake", "on", "--minutes", String(minutes)]
      #expect(try CommandParser.parse(args) == .control(.keepAwakeFor(minutes: minutes)))
    }
  }

  @Test(arguments: [
    [], ["get"], ["get", "gpu"], ["get", "cpu", "--json", "--json"],
    ["keepawake", "on", "--minutes", "0"], ["keepawake", "on", "--minutes", "300"],
    ["keepawake", "off", "--minutes", "15"], ["rest", "toggle"], ["rest", "skip", "extra"],
    ["hosts", "switch", "unknown"], ["page", "settings/account"], ["page", "../cpu"],
  ])
  func rejectsInvalidArguments(_ args: [String]) {
    #expect(throws: CLIError.invalidArguments) { try CommandParser.parse(args) }
  }

  @Test func deliveryRequiresRunningAppAndExistingInbox() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let client = ControlClient(isRunning: true) { root }
    let stopped = ControlClient(isRunning: false) { root }
    #expect(throws: CLIError.controlUnavailable) {
      try client.send(.reset) { Issue.record("unexpected notification") }
    }
    #expect(FileManager.default.fileExists(atPath: root.path) == false)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(throws: CLIError.controlUnavailable) {
      try stopped.send(.reset) { Issue.record("unexpected notification") }
    }
    var notified = 0
    try client.send(.keepAwakeFor(minutes: 15)) {
      notified += 1
      #expect((try? FileManager.default.contentsOfDirectory(atPath: root.path).count) == 1)
    }
    #expect(notified == 1)
    let files = try FileManager.default.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil)
    let file = try #require(files.first)
    let request = try JSONDecoder().decode(ControlRequest.self, from: Data(contentsOf: file))
    #expect(file.lastPathComponent == request.id.uuidString + ".json")
    #expect(request.action == .keepAwakeFor(minutes: 15))
    try request.validate()
  }

  @Test func snapshotStatusesAndSchema() throws {
    let output = CLIOutput.sample([.cpu, .disk, .battery], enabled: ["cpu", "battery"]) { metrics in
      #expect(metrics == [.cpu, .battery])
      return [.cpu: .live(["usagePercent": 12.5]), .battery: .unavailable]
    }
    let json = try output.render(json: true)
    let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    #expect(object["schema"] as? String == "xstats.cli/1")
    #expect(object["status"] as? String == "live")
    let timestamp = try #require(object["timestamp"] as? String)
    #expect(ISO8601DateFormatter().date(from: timestamp) != nil)
    let readings = try #require(object["metrics"] as? [String: [String: Any]])
    #expect(readings["disk"]?["status"] as? String == "paused")
    #expect(readings["battery"]?["values"] == nil)
    #expect((readings["cpu"]?["values"] as? [String: Double])?["usagePercent"] == 12.5)
    #expect(output.exitCode == 0)
    #expect(try output.render(json: false).contains("usagePercent"))
    let paused = CLIOutput.sample([.cpu], enabled: []) { _ in [:] }
    #expect(paused.status == "paused")
    let missing = CLIOutput.sample([.battery], enabled: nil) { _ in [.battery: .unavailable] }
    #expect(missing.status == "unavailable")
  }

  @Test func deadlineAndExitCodes() throws {
    let timeout = CLIOutput.sample([.cpu], enabled: nil, timeout: .milliseconds(5)) { _ in
      Thread.sleep(forTimeInterval: 0.05)
      return [.cpu: .live(["usagePercent": 20])]
    }
    #expect(timeout.exitCode == 4)
    #expect(timeout.metrics == nil)
    #expect(try timeout.render(json: true).contains("sampleTimeout"))
    #expect(CLIOutput.failure(.invalidArguments).exitCode == 2)
    #expect(CLIOutput.failure(.controlUnavailable).exitCode == 3)
    #expect(CLIOutput.submitted.exitCode == 0)
    #expect(CLIOutput.submitted.status == "submitted")
    #expect(CLIOutput.usage.exitCode == 0)
  }
}
