// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import FinderDocuments

struct ImageUploadInboxTests {
  @Test func claimsOnlyWholeBatchesAndKeepsOlderClaimsAvailableForRetry() throws {
    let manager = FileManager.default
    let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try manager.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? manager.removeItem(at: root) }

    let first = try makeBatch(in: root, count: 3, state: "ready", modified: .now - 10)
    let second = try makeBatch(in: root, count: 1, state: "ready", modified: .now)
    let active = try makeBatch(in: root, count: 1, state: "taken", modified: .now - 172_800)
    #expect(try ImageUploadInbox.take(upTo: 2, in: root).isEmpty)
    #expect(manager.fileExists(atPath: first.path))
    #expect(manager.fileExists(atPath: second.path))

    let claimed = try ImageUploadInbox.take(upTo: 3, in: root)
    #expect(claimed.count == 3)
    #expect(claimed.allSatisfy { manager.fileExists(atPath: $0.path) })
    #expect(!manager.fileExists(atPath: first.path))
    #expect(manager.fileExists(atPath: second.path))
    #expect(manager.fileExists(atPath: active.path))
    #expect(try ImageUploadInbox.take(upTo: 1, in: root).count == 1)
    #expect(try ImageUploadInbox.take(upTo: 1, in: root).isEmpty)
  }

  private func makeBatch(in root: URL, count: Int, state: String, modified: Date) throws -> URL {
    let batch = root.appendingPathComponent("\(UUID()).\(state)", isDirectory: true)
    let manager = FileManager.default
    try manager.createDirectory(at: batch, withIntermediateDirectories: false)
    for index in 1...count {
      try Data([1]).write(to: batch.appendingPathComponent("0\(index)-fixture.png"))
    }
    try manager.setAttributes([.modificationDate: modified], ofItemAtPath: batch.path)
    return batch
  }
}
