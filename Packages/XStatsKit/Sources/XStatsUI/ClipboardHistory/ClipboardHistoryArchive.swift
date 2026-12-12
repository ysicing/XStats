// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Foundation
import SQLite3

actor ClipboardHistoryArchive {
  enum Failure: Error {
    case database(Int32)
    case invalidRecord
  }

  private let directory: URL
  private let loadKey: @Sendable (Bool) throws -> SymmetricKey
  private var cached: ClipboardHistoryLibrary?
  private var cachedKey: SymmetricKey?
  private static let foldersKey = "folders"

  init(directory: URL, loadKey: @escaping @Sendable (Bool) throws -> SymmetricKey) {
    self.directory = directory
    self.loadKey = loadKey
  }

  func unload() {
    cached = nil
    cachedKey = nil
  }

  func load() throws -> ClipboardHistoryLibrary {
    if let cached { return cached }
    var library = ClipboardHistoryLibrary()
    var hasInlineImages = false
    try withDatabase { db, key in
      try withStatement(db, "SELECT id, data FROM history") { statement in
        var bytes = 0
        while true {
          try Task.checkCancellation()
          let code = sqlite3_step(statement)
          if code == SQLITE_DONE { break }
          guard code == SQLITE_ROW else { throw Failure.database(code) }
          guard let idPointer = sqlite3_column_text(statement, 0),
            let blob = sqlite3_column_blob(statement, 1)
          else { throw Failure.invalidRecord }
          let id = String(cString: idPointer)
          let size = Int(sqlite3_column_bytes(statement, 1))
          bytes += size
          guard bytes <= ClipboardHistoryLibrary.byteLimit + 12 * 1024 * 1024,
            size <= 9 * 1024 * 1024
          else { throw Failure.invalidRecord }
          let clear = try AES.GCM.open(
            AES.GCM.SealedBox(combined: Data(bytes: blob, count: size)),
            using: key, authenticating: Data(id.utf8))
          if id == Self.foldersKey {
            library.folders = try PropertyListDecoder().decode(
              [ClipboardHistoryFolder].self, from: clear)
          } else {
            let item = try PropertyListDecoder().decode(ClipboardHistoryItem.self, from: clear)
            guard item.id.uuidString == id, library.items.count < ClipboardHistoryLibrary.itemLimit
            else { throw Failure.invalidRecord }
            if case .image = item.payload { hasInlineImages = true }
            if case .storedImage(_, let size, let digest) = item.payload {
              guard (1...8 * 1024 * 1024).contains(size), digest.count == SHA256.Digest.byteCount
              else {
                throw Failure.invalidRecord
              }
            }
            library.items.append(item)
          }
        }
      }
    }
    // 旧版将原图和备注封在同一条记录中。仅首次读取旧图片时拆分，事务失败可原样重试。
    if hasInlineImages {
      try persist(&library, previous: library)
    }
    library.items.sort {
      $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date > $1.date
    }
    cached = library
    return library
  }

  func update(_ mutate: @Sendable (inout ClipboardHistoryLibrary) -> Void) throws
    -> ClipboardHistoryLibrary
  {
    let previous = try load()
    var next = previous
    mutate(&next)
    guard next != previous else { return previous }
    try persist(&next, previous: previous)
    cached = next
    return next
  }

  private func persist(_ next: inout ClipboardHistoryLibrary, previous: ClipboardHistoryLibrary)
    throws
  {
    let old = Dictionary(uniqueKeysWithValues: previous.items.map { ($0.id, $0) })
    let remaining = Set(next.items.map(\.id))
    try withDatabase { db, key in
      try execute(db, "BEGIN IMMEDIATE")
      do {
        for index in next.items.indices {
          var item = next.items[index]
          if case .image(_, let data) = item.payload {
            item.payload = item.payload.indexed
            try writeEncrypted(data, id: item.id.uuidString, db: db, key: key, image: true)
            next.items[index] = item
          }
          if old[item.id] != item {
            try write(item, id: item.id.uuidString, db: db, key: key)
          }
        }
        for item in previous.items where !remaining.contains(item.id) {
          if item.payload.kind == .image {
            try withStatement(db, "DELETE FROM images WHERE id = ?") { statement in
              try bind(item.id.uuidString, to: statement)
              try check(sqlite3_step(statement), equals: SQLITE_DONE)
            }
          }
          try withStatement(db, "DELETE FROM history WHERE id = ?") { statement in
            try bind(item.id.uuidString, to: statement)
            try check(sqlite3_step(statement), equals: SQLITE_DONE)
          }
        }
        if next.folders != previous.folders {
          try write(next.folders, id: Self.foldersKey, db: db, key: key)
        }
        try execute(db, "COMMIT")
      } catch {
        try? execute(db, "ROLLBACK")
        throw error
      }
    }
  }

  func imageData(for item: ClipboardHistoryItem) throws -> Data {
    try Task.checkCancellation()
    guard case .storedImage(let type, let size, _) = item.payload,
      cached?.items.contains(where: { $0.id == item.id && $0.payload == item.payload }) == true
    else { throw Failure.invalidRecord }
    return try withDatabase { db, key in
      try withStatement(db, "SELECT data FROM images WHERE id = ?") { statement in
        let id = item.id.uuidString
        try bind(id, to: statement)
        try check(sqlite3_step(statement), equals: SQLITE_ROW)
        let count = Int(sqlite3_column_bytes(statement, 0))
        // CryptoKit 的 combined 格式包含 12 字节 nonce 和 16 字节认证标签。
        guard count == size + 12 + 16, let blob = sqlite3_column_blob(statement, 0)
        else { throw Failure.invalidRecord }
        let data = try AES.GCM.open(
          AES.GCM.SealedBox(combined: Data(bytes: blob, count: count)),
          using: key, authenticating: Data(("image:" + id).utf8))
        guard ClipboardHistoryPayload.image(type: type, data: data).indexed == item.payload
        else { throw Failure.invalidRecord }
        return data
      }
    }
  }

  private func withDatabase<T>(_ body: (OpaquePointer, SymmetricKey) throws -> T) throws -> T {
    // SQLite 接收文件系统路径，Application Support 中的空格不能保留为 URL 转义。
    let path = directory.appendingPathComponent("history.sqlite").path(percentEncoded: false)
    let key: SymmetricKey
    if let cachedKey {
      key = cachedKey
    } else {
      key = try loadKey(!FileManager.default.fileExists(atPath: path))
      try FileManager.default.createDirectory(
        at: directory, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
      // 剪贴板历史只保留在这台 Mac，不进入 XStats 设置同步或系统备份。
      var localDirectory = directory
      var attributes = URLResourceValues()
      attributes.isExcludedFromBackup = true
      try localDirectory.setResourceValues(attributes)
      cachedKey = key
    }

    var handle: OpaquePointer?
    let result = sqlite3_open_v2(
      path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
    defer { sqlite3_close(handle) }
    try check(result)
    guard let handle else { throw Failure.invalidRecord }
    sqlite3_busy_timeout(handle, 1500)
    try execute(handle, "PRAGMA secure_delete = ON")
    try execute(
      handle, "CREATE TABLE IF NOT EXISTS history(id TEXT PRIMARY KEY, data BLOB NOT NULL)")
    try execute(
      handle, "CREATE TABLE IF NOT EXISTS images(id TEXT PRIMARY KEY, data BLOB NOT NULL)")
    return try body(handle, key)
  }

  private func write(
    _ value: some Encodable, id: String, db: OpaquePointer, key: SymmetricKey
  ) throws {
    try writeEncrypted(PropertyListEncoder().encode(value), id: id, db: db, key: key, image: false)
  }

  private func writeEncrypted(
    _ clear: Data, id: String, db: OpaquePointer, key: SymmetricKey, image: Bool
  ) throws {
    let context = image ? "image:" + id : id
    guard
      let encrypted = try AES.GCM.seal(
        clear, using: key, authenticating: Data(context.utf8)
      ).combined
    else { throw Failure.invalidRecord }
    let sql =
      image
      ? "INSERT OR REPLACE INTO images (id, data) VALUES (?, ?)"
      : "INSERT OR REPLACE INTO history (id, data) VALUES (?, ?)"
    try withStatement(db, sql) { statement in
      try bind(id, to: statement)
      try encrypted.withUnsafeBytes { bytes in
        try check(
          sqlite3_bind_blob(statement, 2, bytes.baseAddress, Int32(bytes.count), Self.transient))
      }
      try check(sqlite3_step(statement), equals: SQLITE_DONE)
    }
  }

  private static var transient: sqlite3_destructor_type {
    unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  }

  private func bind(_ value: String, to statement: OpaquePointer) throws {
    try check(sqlite3_bind_text(statement, 1, value, -1, Self.transient))
  }

  private func withStatement<T>(
    _ db: OpaquePointer, _ sql: String, _ body: (OpaquePointer) throws -> T
  ) throws -> T {
    var statement: OpaquePointer?
    defer { sqlite3_finalize(statement) }
    try check(sqlite3_prepare_v2(db, sql, -1, &statement, nil))
    guard let statement else { throw Failure.invalidRecord }
    return try body(statement)
  }

  private func execute(_ db: OpaquePointer, _ sql: String) throws {
    try check(sqlite3_exec(db, sql, nil, nil, nil))
  }

  private func check(_ result: Int32, equals expected: Int32 = SQLITE_OK) throws {
    guard result == expected else { throw Failure.database(result) }
  }
}
