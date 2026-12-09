// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Foundation
import os
import Testing
@testable import XStatsUI

struct SyncKeysTests {
  @Test func recoveryCodeChecksVersionLengthAndChecksum() throws {
    let key = SymmetricKey(size: .bits256)
    let code = SyncKeys.recoveryCode(for: key)
    let imported = try SyncKeys.decode("\n\(code)\n")
    #expect(imported == key)
    let replacement = code.last == "A" ? "B" : "A"
    for invalid in [
      String(code.dropLast()), String(code.dropLast()) + replacement,
      "XSA0-" + code.dropFirst(5), String(repeating: "A", count: 500),
    ] {
      #expect(throws: SyncKeys.Failure.self) { try SyncKeys.decode(invalid) }
    }
  }

  @MainActor @Test func importingAnotherMacsRecoveryCodePreservesLocalHistory() async throws {
    let firstSuite = "ActivityKeysTests.\(UUID())"
    let secondSuite = "ActivityKeysTests.\(UUID())"
    let firstDefaults = try #require(UserDefaults(suiteName: firstSuite))
    let secondDefaults = try #require(UserDefaults(suiteName: secondSuite))
    defer {
      firstDefaults.removePersistentDomain(forName: firstSuite)
      secondDefaults.removePersistentDomain(forName: secondSuite)
    }
    let firstSync = SyncService(defaults: firstDefaults)
    let secondSync = SyncService(defaults: secondDefaults)
    let second = ActivityController(defaults: secondDefaults, databaseURL: nil, sync: secondSync)
    let start = Date(timeIntervalSince1970: 1_790_000_000)
    let session = ActivitySession(
      id: UUID(), deviceID: second.deviceID, appID: "test.editor", appName: "Editor",
      category: "work", start: start, end: start + 90)
    try await second.store.insert([session])
    let originalCode = try await secondSync.recoveryCode()
    let importedCode = try await firstSync.recoveryCode()
    #expect(originalCode != importedCode)
    await #expect(throws: SyncKeys.Failure.replacementRequired) {
      try await secondSync.importRecoveryCode(importedCode)
    }
    #expect(try await secondSync.recoveryCode() == originalCode)
    try await secondSync.importRecoveryCode(importedCode, confirmExisting: true)
    try await secondSync.importRecoveryCode(importedCode)
    #expect(try await secondSync.recoveryCode() == importedCode)
    await #expect(throws: SyncKeys.Failure.self) {
      try await secondSync.importRecoveryCode("invalid")
    }
    #expect(try await secondSync.recoveryCode() == importedCode)
    #expect(
      try await second.store.sessions(in: DateInterval(start: start, duration: 90)) == [session])
    let saved = secondDefaults.persistentDomain(forName: secondSuite) ?? [:]
    #expect(!saved.values.contains { ($0 as? String) == importedCode })
  }

  @Test func firstImportRequiresNoReplacementConfirmation() async throws {
    let keys = SyncKeyStore(persistent: false)
    let shared = SymmetricKey(size: .bits256)
    try await keys.replace(with: SyncKeys.recoveryCode(for: shared), confirmExisting: false)
    #expect(try await keys.key() == shared)
  }

  @MainActor @Test func confirmedImportReplacesTheSharedDefaultKey() async throws {
    let suite = "ActivitySharedKeyImportTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let oldKey = SymmetricKey(size: .bits256)
    let newKey = SymmetricKey(size: .bits256)
    let shared = OSAllocatedUnfairLock(initialState: oldKey)
    let keychain = SyncSharedKeys(
      read: { _ in shared.withLock { $0 } },
      insert: { _, _ in shared.withLock { $0 } },
      replace: { account, key in
        #expect(account == "default")
        shared.withLock { $0 = key }
      })
    let controller = SyncService(
      deviceID: UUID(), defaults: defaults, sharedKeys: keychain)
    let code = SyncKeys.recoveryCode(for: newKey)

    await #expect(throws: SyncKeys.Failure.replacementRequired) {
      try await controller.importRecoveryCode(code)
    }
    #expect(shared.withLock { $0 } == oldKey)
    try await controller.importRecoveryCode(code, confirmExisting: true)
    #expect(shared.withLock { $0 } == newKey)
    #expect(try await controller.recoveryCode() == code)
  }

  @MainActor @Test func sharedKeychainWriteFailureKeepsTheImportedLocalKey() async throws {
    let suite = "ActivitySharedKeyImportFailureTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let oldKey = SymmetricKey(size: .bits256)
    let newKey = SymmetricKey(size: .bits256)
    let keychain = SyncSharedKeys(
      read: { _ in oldKey },
      insert: { _, _ in oldKey },
      replace: { account, key in
        #expect(account == "default")
        #expect(key == newKey)
        throw SyncKeys.Failure.unavailable
      })
    let controller = SyncService(
      deviceID: UUID(), defaults: defaults, sharedKeys: keychain)
    let originalCode = try await controller.recoveryCode()
    let code = SyncKeys.recoveryCode(for: newKey)
    #expect(originalCode != code)

    await #expect(throws: SyncKeys.Failure.sharedKeyUnavailable) {
      try await controller.importRecoveryCode(code, confirmExisting: true)
    }
    let localCode = try await controller.recoveryCode()
    #expect(localCode == code)
    let fingerprint = newKey.withUnsafeBytes { SyncCipher.checksum(Data($0)) }
    #expect(defaults.string(forKey: "activity.sync.importedKeyFingerprint") == fingerprint)
    #expect(!controller.changingKey)
  }
}
