// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

enum SyncFailure: Error, Equatable {
  case cloudUnavailable, downloadRequested, folderUnavailable, invalidShard, limit, invalidListing,
    authenticationFailed,
    busy, keyPending, cannotRemoveLocalDevice
}

protocol SyncRepository: Sendable {
  func list(_ directory: [String]) async throws -> Set<String>
  func listObjects(_ directory: [String]) async throws -> SyncListing
  func read(_ path: [String]) async throws -> Data?
  func create(_ data: Data, at path: [String]) async throws -> Bool
  func createWithVersion(_ data: Data, at path: [String]) async throws
    -> (created: Bool, version: String?)
  func replaceMetadata(_ data: Data, at path: [String]) async throws
  func deleteMetadata(at path: [String]) async throws
  /// 在数据集 marker 未变的前提下，协调地读取并合并替换对象。
  func updateGuardedObject<Value: Sendable>(
    at path: [String], marker: Data,
    merge: @escaping @Sendable (Data?) throws -> (data: Data?, value: Value)
  ) async throws -> (value: Value, version: String?)
}

struct SyncListing: Sendable {
  var names: Set<String> = []
  var versions: [String: String] = [:]
  var placeholders: Set<String> = []
}

extension SyncRepository {
  func listObjects(_ directory: [String]) async throws -> SyncListing {
    try await SyncListing(names: list(directory))
  }

  func createWithVersion(_ data: Data, at path: [String]) async throws
    -> (created: Bool, version: String?)
  {
    (try await create(data, at: path), nil)
  }

  func replaceMetadata(_ data: Data, at path: [String]) async throws {
    throw SyncFailure.folderUnavailable
  }

  func deleteMetadata(at path: [String]) async throws {
    throw SyncFailure.folderUnavailable
  }

  func updateGuardedObject<Value: Sendable>(
    at path: [String], marker: Data,
    merge: @escaping @Sendable (Data?) throws -> (data: Data?, value: Value)
  ) async throws -> (value: Value, version: String?) {
    throw SyncFailure.folderUnavailable
  }
}

enum SyncMode: Equatable, Sendable {
  case automatic, manual
}
