// SPDX-License-Identifier: AGPL-3.0-or-later

@testable import AppControl
import Foundation
import Testing
import WidgetData

struct ControlRequestTests {
  @Test func inboxPrefersSystemContainerAndFallsBackWithoutCreatingDirectories() {
    let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let group = home.appending(path: "system")
    let fallback = ControlInbox.directory(container: nil, home: home)
    #expect(
      fallback.path == home.path
        + "/Library/Group Containers/group.work.12306.xstats/ControlRequests")
    #expect(
      ControlInbox.directory(container: group, home: home).path == group.path + "/ControlRequests")
    #expect(FileManager.default.fileExists(atPath: home.path) == false)
  }

  @Test func roundTripAndExpiryBoundary() throws {
    let now = Date(timeIntervalSinceReferenceDate: 100)
    for action: ControlRequest.Action in [
      .setRestRunning(true), .setRestRunning(false), .startPause, .skip, .reset,
      .setKeepAwake(true), .toggleKeepAwake(minutes: nil),
      .keepAwakeFor(minutes: 240), .switchHosts(.off), .switchHosts(.local),
      .switchHosts(.profile(UUID())), .toggleKeepAwake(minutes: 0),
      .toggleKeepAwake(minutes: 15), .openPage("settings/general"), .activateHosts(UUID()),
    ] {
      let request = ControlRequest(action, createdAt: now)
      let decoded = try JSONDecoder().decode(
        ControlRequest.self, from: JSONEncoder().encode(request))
      #expect(request == decoded)
      try decoded.validate(at: now.addingTimeInterval(10))
      #expect(throws: ControlRequest.Rejection.expired) {
        try decoded.validate(at: now.addingTimeInterval(10.01))
      }
    }
    #expect(throws: ControlRequest.Rejection.invalid) {
      try ControlRequest(.toggleKeepAwake(minutes: -1), createdAt: now).validate(at: now)
    }
    #expect(throws: ControlRequest.Rejection.invalid) {
      try ControlRequest(.keepAwakeFor(minutes: 0), createdAt: now).validate(at: now)
    }
  }

  @MainActor
  @Test func inboxRejectsUnknownVersionAndActionAndDiscardsExpiredFiles() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let now = Date()
    for index in 0..<5 {
      let request = ControlRequest(
        index == 4 ? .reset : .skip,
        createdAt: now.addingTimeInterval(index == 2 ? -11 : -Double(index)))
      let data = try JSONEncoder().encode(request)
      var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
      if index == 0 { json["version"] = 2 }
      if index == 1 { json["action"] = ["unknown": [String: String]()] }
      try JSONSerialization.data(withJSONObject: json).write(
        to: root.appending(path: request.id.uuidString + ".json"), options: .atomic)
    }
    var received: [ControlRequest.Action] = []
    try await ControlInbox.drain(in: root) { received.append($0) }
    #expect(received == [.reset, .skip])
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
  }

  @Test func hostsRotationAndSnapshotCompatibility() throws {
    let ids = [UUID(), UUID(), UUID()]
    var snapshot = WidgetSnapshot()
    snapshot.hosts = .init(profiles: ids, selection: ids.last)
    snapshot.keepAwakeActive = true
    snapshot.keepAwakeUpdatedAt = Date(timeIntervalSinceReferenceDate: 20)
    snapshot.keepAwakeRemaining = 60
    let data = try JSONEncoder().encode(snapshot)
    let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: data)
    #expect(decoded == snapshot)
    #expect(decoded.hosts?.next == ids.first)
    #expect(WidgetSnapshot.HostsSnapshot(profiles: ids, selection: ids.first).next == ids[1])
    #expect(WidgetSnapshot.HostsSnapshot(profiles: [], selection: nil).next == nil)
    #expect(WidgetSnapshot.HostsSnapshot(profiles: [ids[0]], selection: ids[0]).next == nil)
    #expect(decoded.isKeepingAwake(at: Date(timeIntervalSinceReferenceDate: 79)))
    #expect(!decoded.isKeepingAwake(at: Date(timeIntervalSinceReferenceDate: 80)))

    var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    for key in ["version", "hosts", "keepAwakeActive", "keepAwakeUpdatedAt", "keepAwakeRemaining"] {
      legacy.removeValue(forKey: key)
    }
    let old = try JSONDecoder().decode(
      WidgetSnapshot.self, from: JSONSerialization.data(withJSONObject: legacy))
    #expect(old.version == nil)
    #expect(old.hosts == nil)
    #expect(old.keepAwakeActive == nil)
    #expect(decoded.changedWidgetKinds(from: old) == [WidgetKind.keepAwake])
  }
}
