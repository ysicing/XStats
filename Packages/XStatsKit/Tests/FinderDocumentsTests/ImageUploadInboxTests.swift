// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import FinderDocuments

struct ImageUploadInboxTests {
  @Test func finderUploadRequestIsLocalExpiringAndSingleUse() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = FinderDocumentStore(directory: root)
    let now = Date.now
    let selection = [root.appendingPathComponent("fixture.png")]
    let authorization = ImageUploadInbox.FinderAuthorization(upload: Data([1]), finder: Data([2]))
    let request = ImageUploadInbox.FinderUploadRequest(
      selection: selection, createdAt: now, authorization: authorization)
    let identifier = try store.enqueueImageUpload(request)
    #expect(FinderDocumentStore.imageUploadURL(identifier).path == "/\(identifier.uuidString)")
    #expect(try store.consumeImageUpload(identifier, now: now).selection == selection)
    #expect(throws: (any Error).self) { try store.consumeImageUpload(identifier, now: now) }

    let expired = try store.enqueueImageUpload(request)
    #expect(throws: FinderDocumentError.self) {
      try store.consumeImageUpload(expired, now: now + 121)
    }
    let remote = try #require(URL(string: "https://example.test/fixture.png"))
    #expect(throws: ImageUploadInbox.Failure.self) {
      try store.enqueueImageUpload(
        .init(
          selection: [remote], createdAt: now, authorization: authorization))
    }
  }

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
    try ImageUploadInbox.returnClaims(claimed, in: root)
    #expect(manager.fileExists(atPath: first.path))
    #expect(try ImageUploadInbox.take(upTo: 3, in: root) == claimed)
    #expect(manager.fileExists(atPath: active.path))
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
