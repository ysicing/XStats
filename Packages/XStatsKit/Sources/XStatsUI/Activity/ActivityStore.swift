// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Darwin
import Foundation
import OSLog
import SQLite3

enum ActivityRetention: Int, CaseIterable, Sendable {
  case forever = 0
  case ninetyDays = 90
  case thirtyDays = 30

  func cutoff(at now: Date, calendar: Calendar = .current) -> Date? {
    guard self != .forever else { return nil }
    return calendar.date(byAdding: .day, value: -rawValue, to: now)
      .map { calendar.startOfDay(for: $0) }
  }

  func includes(_ previous: ActivityRetention) -> Bool {
    self == .forever || (previous != .forever && rawValue >= previous.rawValue)
  }
}

struct ActivitySession: Codable, Sendable, Identifiable, Equatable {
  let id: UUID
  let deviceID: UUID
  let appID: String
  let appName: String
  let category: String
  let start: Date
  var end: Date
  var deviceName: String?
  var subcategory: String?
}

private struct StoredActivitySession: Codable {
  let session: ActivitySession

  init(_ session: ActivitySession) { self.session = session }

  init(from decoder: any Decoder) throws {
    var fields = try decoder.unkeyedContainer()
    session = try ActivitySession(
      id: fields.decode(UUID.self), deviceID: fields.decode(UUID.self),
      appID: fields.decode(String.self), appName: fields.decode(String.self),
      category: fields.decode(String.self), start: fields.decode(Date.self),
      end: fields.decode(Date.self),
      deviceName: fields.isAtEnd ? nil : fields.decodeIfPresent(String.self),
      subcategory: fields.isAtEnd ? nil : fields.decodeIfPresent(String.self))
  }

  func encode(to encoder: any Encoder) throws {
    var fields = encoder.unkeyedContainer()
    try fields.encode(session.id)
    try fields.encode(session.deviceID)
    try fields.encode(session.appID)
    try fields.encode(session.appName)
    try fields.encode(session.category)
    try fields.encode(session.start)
    try fields.encode(session.end)
    if session.deviceName != nil || session.subcategory != nil {
      try fields.encode(session.deviceName)
    }
    if let subcategory = session.subcategory { try fields.encode(subcategory) }
  }
}

actor ActivityStore {
  enum Failure: Error, Equatable {
    case batchTooLarge
    case invalidSession
    case invalidInterval
    case invalidDay
    case unsupportedSchema
    case authentication
    case database(Int32)
  }

  static let maximumBatchSize = 10_000
  private static let maximumAppFieldBytes = 1024
  private static let categories: Set<String> = [
    "work", "entertainment", "communication", "browsing", "other",
  ]
  private static let columns = "s.record_key, s.device_key, s.day_key, s.ciphertext"
  private static let tokenBytes = 32
  private static let sealedOverhead = 28
  private static let maximumCiphertextBytes = 16 * 1024
  private static let secondsPerDay: TimeInterval = 86_400
  private static let maximumIndexedDays = 32
  private static let maximumQueryDays = 128
  private static let utc = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
  private static let unixEpochOffset = Date.timeIntervalBetween1970AndReferenceDate
  private static let firstSupportedDay = -62_135_596_800.0 - unixEpochOffset
  private static let afterLastSupportedDay = 253_402_300_800.0 - unixEpochOffset
  private static let logger = Logger(subsystem: "work.12306.xstats", category: "AppActivity")

  private let url: URL?
  private let localKey: @Sendable (Bool) throws -> SymmetricKey
  private let retention: (@MainActor @Sendable () -> ActivityRetention)?
  // 句柄仅由 actor 方法访问，析构时没有在途操作。
  nonisolated(unsafe) private var db: OpaquePointer?
  private var keys: Keys?
  private var revision: UInt64 = 0
  private var revisionFloor: UInt64 = 0
  private var dayRevisions: [Int: UInt64] = [:]
  private var lastPrunedCutoff: Date?
  private var lastWritePruneAttempt: Date?
  /// 写入后增量补充，清理后失效，避免每轮同步逐天解密。
  private var localDayCache: (device: UUID, days: Set<Int>)?

  init(
    url: URL?, retention: (@MainActor @Sendable () -> ActivityRetention)? = nil,
    keyProvider: (@Sendable () throws -> SymmetricKey)? = nil
  ) {
    self.url = url
    self.retention = retention
    if let keyProvider {
      localKey = { _ in try keyProvider() }
    } else {
      localKey = { try ActivityKeys.localKey(createIfMissing: $0) }
    }
  }

  init(url: URL?, localKey: @escaping @Sendable (Bool) throws -> SymmetricKey) {
    self.url = url
    retention = nil
    self.localKey = localKey
  }

  deinit {
    if let db { sqlite3_close(db) }
  }

  struct SyncReceipt: Sendable {
    let dataset: String
    let path: [String]
    let ownRecords: [UUID]
    var version: String?
  }

  struct ReceiptContents: Codable, Sendable {
    let ownRecords: [UUID]
    let version: String?
  }

  @discardableResult
  func insert(_ sessions: [ActivitySession], receipt: SyncReceipt? = nil) async throws -> Bool {
    guard sessions.count <= Self.maximumBatchSize else { throw Failure.batchTooLarge }
    guard !sessions.isEmpty || receipt != nil else { return false }
    for session in sessions {
      try Task.checkCancellation()
      guard validSession(session) else { throw Failure.invalidSession }
    }

    let policy = await retention?() ?? .forever
    let cutoff = policy.cutoff(at: .now)
    var pruned = false
    if let cutoff {
      if lastWritePruneAttempt != cutoff, lastPrunedCutoff != cutoff {
        do {
          pruned = try pruneExpired(before: cutoff, policy: policy)
          lastWritePruneAttempt = cutoff
        } catch {
          try Task.checkCancellation()
          lastWritePruneAttempt = cutoff
          Self.logger.error("清理过期应用活动失败")
        }
      }
    } else {
      lastPrunedCutoff = nil
      lastWritePruneAttempt = nil
    }
    // 回执覆盖当前保留期，过滤掉的云端记录可在保留期延长后重新导入。
    let retained = cutoff.map { date in sessions.filter { $0.end > date } } ?? sessions
    guard !retained.isEmpty || receipt != nil else { return pruned }
    try Task.checkCancellation()
    guard let (handle, keys) = try open(createIfMissing: true) else {
      throw Failure.database(SQLITE_CANTOPEN)
    }
    let encoder = JSONEncoder()
    var daysChanged = Set<Int>()
    var allDaysChanged = false
    var insertedLocalDays = Set<Int>()
    try execute("BEGIN IMMEDIATE", on: handle)
    do {
      let insertRecord = """
        INSERT INTO activity_records (record_key, device_key, day_key, ciphertext) VALUES (?, ?, ?, ?)
        ON CONFLICT(record_key) DO NOTHING
        """
      let insertRange = """
        INSERT INTO activity_ranges (bucket, device_key, record_key) VALUES (?, ?, ?)
        """
      var latestNamed: [UUID: ActivitySession] = [:]
      try statement(insertRecord, on: handle) { recordQuery in
        try statement(insertRange, on: handle) { rangeQuery in
          var dayTokens: [Int: Data] = [:]
          let overflow = keys.token("range-overflow", "")
          for session in retained {
            try Task.checkCancellation()
            let indexes = keys.indexes(for: session)
            let ciphertext = try keys.seal(
              encoder.encode(StoredActivitySession(session)), authenticating: indexes.aad)
            guard ciphertext.count <= Self.maximumCiphertextBytes else {
              throw Failure.invalidSession
            }
            try bind(indexes.record, at: 1, in: recordQuery)
            try bind(indexes.device, at: 2, in: recordQuery)
            try bind(indexes.day, at: 3, in: recordQuery)
            try bind(ciphertext, at: 4, in: recordQuery)
            try check(sqlite3_step(recordQuery), expected: SQLITE_DONE)
            let inserted = sqlite3_changes(handle) != 0
            try check(sqlite3_reset(recordQuery))
            guard inserted else {
              if receipt != nil {
                try verifyExisting(session, on: handle, keys: keys, indexes: indexes)
              }
              continue
            }
            if session.deviceID == localDayCache?.device {
              insertedLocalDays.insert(Self.dayIndex(session.start))
            }
            if session.deviceName != nil,
              latestNamed[session.deviceID].map({ $0.end < session.end }) ?? true
            {
              latestNamed[session.deviceID] = session
            }

            let days = Self.days(start: session.start, end: session.end)
            if days.count > Self.maximumIndexedDays {
              allDaysChanged = true
            } else if !allDaysChanged {
              daysChanged.formUnion(days)
              allDaysChanged = daysChanged.count > Self.maximumQueryDays
            }
            let tokens: [Data]
            if days.count > Self.maximumIndexedDays {
              tokens = [overflow]
            } else {
              tokens = days.map { day in
                if let token = dayTokens[day] { return token }
                let token = keys.token("range-day", String(day))
                if dayTokens.count < Self.maximumQueryDays { dayTokens[day] = token }
                return token
              }
            }
            for token in tokens {
              try bind(token, at: 1, in: rangeQuery)
              try bind(indexes.device, at: 2, in: rangeQuery)
              try bind(indexes.record, at: 3, in: rangeQuery)
              try check(sqlite3_step(rangeQuery), expected: SQLITE_DONE)
              try check(sqlite3_reset(rangeQuery))
            }
          }
        }
      }
      for session in latestNamed.values {
        try updateDeviceNameIndex(session, on: handle, keys: keys)
      }
      if let receipt {
        try writeReceipt(receipt, policy: policy, on: handle, keys: keys)
      }
      try Task.checkCancellation()
      try execute("COMMIT", on: handle)
    } catch {
      sqlite3_exec(handle, "ROLLBACK", nil, nil, nil)
      throw error
    }
    if receipt != nil { receiptsAvailable = true }
    localDayCache?.days.formUnion(insertedLocalDays)
    guard allDaysChanged || !daysChanged.isEmpty else { return pruned }
    revision &+= 1
    if allDaysChanged || dayRevisions.count + daysChanged.count > Self.maximumQueryDays {
      revisionFloor = revision
      dayRevisions.removeAll(keepingCapacity: true)
    } else {
      for day in daysChanged { dayRevisions[day] = revision }
    }
    return true
  }

  func pruneExpired() async throws {
    let policy = await retention?() ?? .forever
    guard let cutoff = policy.cutoff(at: .now) else {
      lastPrunedCutoff = nil
      lastWritePruneAttempt = nil
      return
    }
    try pruneExpired(before: cutoff, policy: policy)
  }

  @discardableResult
  func pruneExpired(before cutoff: Date, policy: ActivityRetention? = nil) throws -> Bool {
    guard lastPrunedCutoff != cutoff, let (handle, keys) = try open() else { return false }
    let decoder = JSONDecoder()
    let cutoffDay = Self.dayIndex(cutoff)
    // 日期索引为 HMAC，在写事务外只解密每个日桶的一条记录。
    // SQLite 的复合键比较可能先落入上一桶，再逐条比较。分开查找同设备的下一天与下一台设备。
    let representatives = """
      SELECT \(Self.columns) FROM activity_records AS s WHERE s.record_key = coalesce(
        (SELECT record_key FROM activity_records
         WHERE device_key = ?1 AND day_key > ?2 ORDER BY day_key LIMIT 1),
        (SELECT record_key FROM activity_records
         WHERE device_key > ?1 ORDER BY device_key, day_key LIMIT 1)
      )
      """
    var expiredDays: [(device: Data, day: Data)] = []
    try statement(representatives, on: handle) { query in
      // 空 BLOB 排在所有有效标记之前，首次定位也沿用同一预编译语句。
      try check(sqlite3_bind_zeroblob(query, 1, 0))
      try check(sqlite3_bind_zeroblob(query, 2, 0))
      while true {
        try Task.checkCancellation()
        let status = sqlite3_step(query)
        if status == SQLITE_DONE { break }
        try check(status, expected: SQLITE_ROW)
        let session = try decodeSession(query, keys: keys, decoder: decoder)
        let device = try token(at: 1, in: query)
        let day = try token(at: 2, in: query)
        if Self.dayIndex(session.start) <= cutoffDay {
          expiredDays.append((device, day))
        }
        try check(sqlite3_reset(query))
        try bind(device, at: 1, in: query)
        try bind(day, at: 2, in: query)
      }
    }
    guard !expiredDays.isEmpty else {
      lastPrunedCutoff = cutoff
      return false
    }

    var writing = false
    do {
      let removeRange = """
        DELETE FROM activity_ranges WHERE bucket = ? AND device_key = ? AND record_key = ?
        """
      try statement(removeRange, on: handle) { rangeQuery in
        try statement("DELETE FROM activity_records WHERE record_key = ?", on: handle) {
          recordQuery in
          for (device, day) in expiredDays {
            var lastRecord: Data?
            repeat {
              let lowerBound = lastRecord == nil ? "X''" : "?3"
              let sql = """
                SELECT \(Self.columns) FROM activity_records AS s
                WHERE s.device_key = ?1 AND s.day_key = ?2 AND s.record_key > \(lowerBound)
                ORDER BY s.record_key LIMIT 256
                """
              let previous = lastRecord
              lastRecord = nil
              var expired: [(record: Data, days: ClosedRange<Int>)] = []
              try scan(
                sql, on: handle,
                bind: { query in
                  try bind(device, at: 1, in: query)
                  try bind(day, at: 2, in: query)
                  if let previous { try bind(previous, at: 3, in: query) }
                }
              ) { query in
                let record = try token(at: 0, in: query)
                lastRecord = record
                let session = try decodeSession(query, keys: keys, decoder: decoder)
                if session.end <= cutoff {
                  expired.append((record, Self.days(start: session.start, end: session.end)))
                }
              }
              for (record, days) in expired {
                try Task.checkCancellation()
                // 候选日桶可能只含跨截止点的时段，找到实际过期记录后才需要写锁。
                if !writing {
                  try execute("BEGIN IMMEDIATE", on: handle)
                  writing = true
                }
                var buckets =
                  days.count > Self.maximumIndexedDays
                  ? [keys.token("range-overflow", "")]
                  : days.map { keys.token("range-day", String($0)) }
                buckets.append(keys.token("device-name", ""))
                for bucket in buckets {
                  try bind(bucket, at: 1, in: rangeQuery)
                  try bind(device, at: 2, in: rangeQuery)
                  try bind(record, at: 3, in: rangeQuery)
                  try check(sqlite3_step(rangeQuery), expected: SQLITE_DONE)
                  try check(sqlite3_reset(rangeQuery))
                }
                try bind(record, at: 1, in: recordQuery)
                try check(sqlite3_step(recordQuery), expected: SQLITE_DONE)
                try check(sqlite3_reset(recordQuery))
              }
            } while lastRecord != nil
          }
        }
      }
      if writing, let policy, receiptsAvailable {
        try updateReceiptRetention(policy, on: handle, keys: keys)
      }
      try Task.checkCancellation()
      if writing { try execute("COMMIT", on: handle) }
    } catch {
      if writing { sqlite3_exec(handle, "ROLLBACK", nil, nil, nil) }
      throw error
    }
    lastPrunedCutoff = cutoff
    if writing {
      localDayCache = nil
      revision &+= 1
      revisionFloor = revision
      dayRevisions.removeAll(keepingCapacity: true)
    }
    return writing
  }

  func reportRevisions(in intervals: [DateInterval]) -> [UInt64] {
    intervals.map { interval in
      guard interval.start < interval.end else { return 0 }
      let days = Self.days(start: interval.start, end: interval.end)
      guard days.count <= Self.maximumQueryDays else { return revision }
      return days.reduce(revisionFloor) { max($0, dayRevisions[$1, default: 0]) }
    }
  }

  /// 使用半开区间，恰好在查询起点结束或在查询终点开始的记录不相交。
  func sessions(
    in interval: DateInterval, deviceID: UUID? = nil, including recent: [ActivitySession] = []
  ) throws -> [ActivitySession] {
    let start = interval.start.timeIntervalSinceReferenceDate
    let end = interval.end.timeIntervalSinceReferenceDate
    guard start.isFinite, end.isFinite else { throw Failure.invalidInterval }
    guard start < end else { return [] }
    guard recent.count <= Self.maximumBatchSize else { throw Failure.batchTooLarge }

    var recentByID: [UUID: ActivitySession] = [:]
    for session in recent {
      try Task.checkCancellation()
      let sessionStart = session.start.timeIntervalSinceReferenceDate
      let sessionEnd = session.end.timeIntervalSinceReferenceDate
      guard deviceID == nil || session.deviceID == deviceID,
        sessionStart >= Self.firstSupportedDay, sessionEnd <= Self.afterLastSupportedDay,
        sessionStart < sessionEnd, sessionStart < end, sessionEnd > start,
        lastPrunedCutoff.map({ session.end > $0 }) ?? true,
        recentByID[session.id] == nil
      else { continue }
      recentByID[session.id] = session
    }

    var sessions: [ActivitySession] = []
    let clippedStart = max(start, Self.firstSupportedDay)
    let clippedEnd = min(end, Self.afterLastSupportedDay)
    if clippedStart < clippedEnd, let (handle, keys) = try open() {
      let days = Self.days(
        start: Date(timeIntervalSinceReferenceDate: clippedStart),
        end: Date(timeIntervalSinceReferenceDate: clippedEnd))
      try readCandidates(days: days, deviceID: deviceID, on: handle, keys: keys) { session in
        guard session.start < interval.end, session.end > interval.start else { return }
        recentByID.removeValue(forKey: session.id)
        sessions.append(session)
      }
    }

    sessions.append(contentsOf: recentByID.values)
    try sort(&sessions)
    return sessions
  }

  func deviceIDs() throws -> [UUID] {
    guard let (handle, keys) = try open() else { return [] }
    var devices: [UUID] = []
    try scan(
      """
      WITH RECURSIVE devices(token) AS (
        SELECT min(device_key) FROM activity_records
        UNION ALL
        SELECT (SELECT min(device_key) FROM activity_records WHERE device_key > devices.token)
        FROM devices WHERE token IS NOT NULL
      )
      SELECT \(Self.columns) FROM devices JOIN activity_records AS s ON s.record_key = (
        SELECT record_key FROM activity_records WHERE device_key = devices.token LIMIT 1
      )
      """, on: handle
    ) { query in
      devices.append(try decodeSession(query, keys: keys).deviceID)
    }
    return devices.sorted { $0.uuidString < $1.uuidString }
  }

  // 每台设备只索引最新一条有名称的密文记录。单独的 HMAC 域与日期索引隔离，旧库也可直接使用。
  private static let namedDevicesSQL = """
    SELECT \(columns) FROM activity_ranges AS r JOIN activity_records AS s
    ON s.record_key = r.record_key AND s.device_key = r.device_key WHERE r.bucket = ?
    """

  func deviceNames() throws -> [UUID: String] {
    guard let (handle, keys) = try open() else { return [:] }
    let bucket = keys.token("device-name", "")
    var names: [UUID: String] = [:]
    try scan(Self.namedDevicesSQL, on: handle, bind: { try bind(bucket, at: 1, in: $0) }) {
      let session = try decodeSession($0, keys: keys)
      names[session.deviceID] = session.deviceName
    }
    return names
  }

  private func updateDeviceNameIndex(
    _ session: ActivitySession, on handle: OpaquePointer, keys: Keys
  ) throws {
    let bucket = keys.token("device-name", "")
    let indexes = keys.indexes(for: session)
    let bindDevice: (OpaquePointer) throws -> Void = { [self] query in
      try bind(bucket, at: 1, in: query)
      try bind(indexes.device, at: 2, in: query)
    }
    var latestEnd: Date?
    try scan(Self.namedDevicesSQL + " AND r.device_key = ?", on: handle, bind: bindDevice) {
      latestEnd = try decodeSession($0, keys: keys).end
    }
    if let latestEnd, latestEnd >= session.end { return }
    try statement("DELETE FROM activity_ranges WHERE bucket = ? AND device_key = ?", on: handle) {
      try bindDevice($0)
      try check(sqlite3_step($0), expected: SQLITE_DONE)
    }
    try statement(
      "INSERT INTO activity_ranges (bucket,device_key,record_key) VALUES (?,?,?)", on: handle
    ) {
      try bindDevice($0)
      try bind(indexes.record, at: 3, in: $0)
      try check(sqlite3_step($0), expected: SQLITE_DONE)
    }
  }

  func localDays(deviceID: UUID) throws -> [String] {
    let format = { (day: Int) in
      Date(timeIntervalSinceReferenceDate: Double(day) * Self.secondsPerDay).formatted(Self.utc)
    }
    if let cached = localDayCache, cached.device == deviceID {
      return cached.days.sorted().map(format)
    }
    guard let (handle, keys) = try open() else { return [] }
    let sql = """
      WITH RECURSIVE days(token) AS (
        SELECT min(day_key) FROM activity_records WHERE device_key = ?1
        UNION ALL
        SELECT (SELECT min(day_key) FROM activity_records
                WHERE device_key = ?1 AND day_key > days.token)
        FROM days WHERE token IS NOT NULL
      )
      SELECT \(Self.columns) FROM days JOIN activity_records AS s ON s.record_key = (
        SELECT record_key FROM activity_records WHERE device_key = ?1 AND day_key = days.token
        LIMIT 1
      )
      """
    let decoder = JSONDecoder()
    var days = Set<Int>()
    try scan(sql, on: handle, bind: { try bind(keys.device(deviceID), at: 1, in: $0) }) { query in
      let session = try decodeSession(query, keys: keys, decoder: decoder)
      days.insert(Self.dayIndex(session.start))
    }
    localDayCache = (deviceID, days)
    return days.sorted().map(format)
  }

  func unpublishedSessions(
    on day: String, deviceID: UUID, excluding published: Set<UUID>, endingAfter cutoff: Date? = nil,
    limit: Int?
  ) throws -> [ActivitySession] {
    let index = try Self.exportDayIndex(day)
    guard let (handle, keys) = try open() else { return [] }
    var publishedTokens = Set<Data>()
    for id in published {
      try Task.checkCancellation()
      publishedTokens.insert(keys.token("record", id.uuidString))
    }
    let decoder = JSONDecoder()
    var rows: [ActivitySession] = []
    let cutoffDay: Int? = cutoff.flatMap {
      let seconds = $0.timeIntervalSinceReferenceDate
      return seconds >= Self.firstSupportedDay && seconds < Self.afterLastSupportedDay
        ? Self.dayIndex($0) : nil
    }
    let crossingDay = cutoffDay.flatMap { index < $0 ? $0 : nil }
    var sql = "SELECT record_key FROM activity_records WHERE device_key = ?1 AND day_key = ?2"
    if crossingDay != nil {
      // 更早开始的会话必须覆盖截止日，或因跨度过长被放入溢出桶。
      sql += """

        AND record_key IN (
          SELECT record_key FROM activity_ranges WHERE bucket IN (?3, ?4) AND device_key = ?1
        )
        """
    }
    try statement(sql, on: handle) { indexQuery in
      try bind(keys.device(deviceID), at: 1, in: indexQuery)
      try bind(keys.startDay(index, deviceID: deviceID), at: 2, in: indexQuery)
      if let crossingDay {
        try bind(keys.token("range-day", String(crossingDay)), at: 3, in: indexQuery)
        try bind(keys.token("range-overflow", ""), at: 4, in: indexQuery)
      }
      try statement(
        "SELECT \(Self.columns) FROM activity_records AS s WHERE record_key = ?", on: handle
      ) { recordQuery in
        while limit.map({ rows.count < $0 }) ?? true {
          try Task.checkCancellation()
          let status = sqlite3_step(indexQuery)
          if status == SQLITE_DONE { break }
          try check(status, expected: SQLITE_ROW)
          let record = try token(at: 0, in: indexQuery)
          guard !publishedTokens.contains(record) else { continue }
          try bind(record, at: 1, in: recordQuery)
          try check(sqlite3_step(recordQuery), expected: SQLITE_ROW)
          let session = try decodeSession(recordQuery, keys: keys, decoder: decoder)
          try check(sqlite3_reset(recordQuery))
          if cutoff.map({ session.end > $0 }) ?? true { rows.append(session) }
        }
      }
    }
    try sort(&rows)
    return rows
  }

  private static func exportDayIndex(_ day: String) throws -> Int {
    guard day.utf8.prefix(11).count == 10, day >= "0001-01-01",
      let date = try? utc.parse(day), date.formatted(utc) == day
    else { throw Failure.invalidDay }
    return dayIndex(date)
  }

  func syncReceipts(dataset: String, paths: [[String]]) async throws -> [[String]: ReceiptContents]
  {
    guard !paths.isEmpty else { return [:] }
    let policy = await retention?() ?? .forever
    guard let (handle, keys) = try open() else { return [:] }
    if !receiptsAvailable { receiptsAvailable = try hasReceiptTable(on: handle) }
    guard receiptsAvailable, let previous = try receiptRetention(on: handle, keys: keys),
      previous.includes(policy)
    else { return [:] }
    let decoder = JSONDecoder()
    var receipts: [[String]: ReceiptContents] = [:]
    try statement("SELECT ciphertext FROM activity_sync_receipts WHERE object_key = ?", on: handle)
    {
      query in
      for path in paths {
        try Task.checkCancellation()
        let token = keys.receipt(dataset, path: path)
        try bind(token, at: 1, in: query)
        let status = sqlite3_step(query)
        if status == SQLITE_ROW {
          let ciphertext = try blob(
            at: 0, in: query, length: Self.sealedOverhead...Self.maximumCiphertextBytes)
          // 本机回执只是优化，可重新从已认证的远端分片恢复。
          if let bytes = try? keys.unseal(ciphertext, authenticating: token),
            let receipt = try? decoder.decode(ReceiptContents.self, from: bytes)
          {
            receipts[path] = receipt
          }
        } else {
          try check(status, expected: SQLITE_DONE)
        }
        try check(sqlite3_reset(query))
      }
    }
    return receipts
  }

  private var receiptsAvailable = false
  private static let receiptSchema = """
    CREATE TABLE IF NOT EXISTS activity_sync_receipts (
      object_key BLOB PRIMARY KEY NOT NULL CHECK (length(object_key) = 32),
      ciphertext BLOB NOT NULL CHECK (length(ciphertext) BETWEEN 28 AND 16384)
    ) WITHOUT ROWID
    """

  private func writeReceipt(
    _ receipt: SyncReceipt, policy: ActivityRetention, on handle: OpaquePointer, keys: Keys
  ) throws {
    if !receiptsAvailable { try execute(Self.receiptSchema, on: handle) }
    try updateReceiptRetention(policy, on: handle, keys: keys)
    let token = keys.receipt(receipt.dataset, path: receipt.path)
    let contents = ReceiptContents(ownRecords: receipt.ownRecords, version: receipt.version)
    let data = try keys.seal(JSONEncoder().encode(contents), authenticating: token)
    try statement(
      "INSERT OR REPLACE INTO activity_sync_receipts VALUES (?, ?)", on: handle
    ) {
      try bind(token, at: 1, in: $0)
      try bind(data, at: 2, in: $0)
      try check(sqlite3_step($0), expected: SQLITE_DONE)
    }
  }

  private func receiptRetention(on handle: OpaquePointer, keys: Keys) throws -> ActivityRetention? {
    let token = keys.token("receipt-retention", "")
    return try statement(
      "SELECT ciphertext FROM activity_sync_receipts WHERE object_key = ?", on: handle
    ) { query in
      try bind(token, at: 1, in: query)
      let status = sqlite3_step(query)
      // 旧版未写入保留期时，分片回执覆盖完整历史。
      if status == SQLITE_DONE { return .forever }
      try check(status, expected: SQLITE_ROW)
      let ciphertext = try blob(
        at: 0, in: query, length: Self.sealedOverhead...Self.maximumCiphertextBytes)
      guard let bytes = try? keys.unseal(ciphertext, authenticating: token), bytes.count == 1,
        let days = bytes.first
      else { return nil }
      return ActivityRetention(rawValue: Int(days))
    }
  }

  private func updateReceiptRetention(
    _ policy: ActivityRetention, on handle: OpaquePointer, keys: Keys
  ) throws {
    let previous = try receiptRetention(on: handle, keys: keys)
    guard previous != policy else { return }
    // 延长保留期时重新认证曾过滤或清理的分片。无法认证的覆盖范围也在此重建。
    // 与导入或清理一起提交，避免在失败时留下不完整的回执覆盖范围。
    if previous?.includes(policy) != true {
      try execute("DELETE FROM activity_sync_receipts", on: handle)
    }
    let token = keys.token("receipt-retention", "")
    let ciphertext = try keys.seal(Data([UInt8(policy.rawValue)]), authenticating: token)
    try statement("INSERT OR REPLACE INTO activity_sync_receipts VALUES (?, ?)", on: handle) {
      try bind(token, at: 1, in: $0)
      try bind(ciphertext, at: 2, in: $0)
      try check(sqlite3_step($0), expected: SQLITE_DONE)
    }
  }

  private func verifyExisting(
    _ session: ActivitySession, on handle: OpaquePointer, keys: Keys, indexes: RecordIndexes
  ) throws {
    try statement(
      "SELECT \(Self.columns) FROM activity_records AS s WHERE record_key = ?", on: handle
    ) { query in
      try bind(indexes.record, at: 1, in: query)
      try check(sqlite3_step(query), expected: SQLITE_ROW)
      var previous = try decodeSession(query, keys: keys)
      var incoming = session
      if previous.deviceName == nil || incoming.deviceName == nil {
        previous.deviceName = nil
        incoming.deviceName = nil
      }
      if previous.subcategory == nil || incoming.subcategory == nil {
        previous.subcategory = nil
        incoming.subcategory = nil
      }
      guard previous == incoming else { throw Failure.authentication }
    }
  }

  private func readCandidates(
    days: ClosedRange<Int>, deviceID: UUID?, on handle: OpaquePointer, keys: Keys,
    visit: (ActivitySession) throws -> Void
  ) throws {
    let device = deviceID.map { keys.device($0) }
    let decoder = JSONDecoder()
    // 普通查询只读取相交的 UTC 日桶。极长记录使用单独的桶，以限制每条记录的索引大小。
    // 大范围查询直接遍历匹配设备的记录，以限制 SQL 参数数量。
    guard days.count <= Self.maximumQueryDays else {
      let condition = device == nil ? "" : " WHERE s.device_key = ?"
      let sql = "SELECT \(Self.columns) FROM activity_records AS s\(condition)"
      try scan(
        sql, on: handle, bind: { if let device { try bind(device, at: 1, in: $0) } }
      ) { query in
        try visit(decodeSession(query, keys: keys, decoder: decoder))
      }
      return
    }

    let buckets = Dictionary(
      uniqueKeysWithValues: days.map { (keys.token("range-day", String($0)), $0) })
    let overflow = keys.token("range-overflow", "")
    let tokens = Array(buckets.keys) + [overflow]
    let parameters = Array(repeating: "?", count: tokens.count).joined(separator: ",")
    let condition = device == nil ? "" : " AND r.device_key = ?"
    let sql = """
      SELECT \(Self.columns), r.bucket, r.device_key FROM activity_ranges AS r
      LEFT JOIN activity_records AS s ON s.record_key = r.record_key
      WHERE r.bucket IN (\(parameters))\(condition) ORDER BY r.record_key
      """
    var last: (record: Data, device: Data, days: ClosedRange<Int>)?
    try scan(
      sql, on: handle,
      bind: { query in
        for (offset, token) in tokens.enumerated() {
          try bind(token, at: Int32(offset + 1), in: query)
        }
        if let device { try bind(device, at: Int32(tokens.count + 1), in: query) }
      }
    ) { query in
      let record = try token(at: 0, in: query)
      let bucket = try token(at: 4, in: query)
      let rangeDevice = try token(at: 5, in: query)
      let entry: (record: Data, device: Data, days: ClosedRange<Int>)
      let session: ActivitySession?
      if let last, last.record == record {
        entry = last
        session = nil
      } else {
        let decoded = try decodeSession(query, keys: keys, decoder: decoder)
        entry = (
          record, try token(at: 1, in: query), Self.days(start: decoded.start, end: decoded.end)
        )
        session = decoded
      }
      let validBucket =
        entry.days.count > Self.maximumIndexedDays
        ? bucket == overflow : buckets[bucket].map { entry.days.contains($0) } == true
      guard validBucket, rangeDevice == entry.device else { throw Failure.authentication }
      last = entry
      if let session { try visit(session) }
    }
  }

  private static func dayIndex(_ date: Date) -> Int {
    Int(floor(floor(date.timeIntervalSinceReferenceDate) / secondsPerDay))
  }

  private static func days(start: Date, end: Date) -> ClosedRange<Int> {
    let last = dayIndex(end)
    let midnight = Double(last) * secondsPerDay
    return dayIndex(start)...(end.timeIntervalSinceReferenceDate == midnight ? last - 1 : last)
  }

  private func sort(_ sessions: inout [ActivitySession]) throws {
    try sessions.sort {
      try Task.checkCancellation()
      return $0.start == $1.start ? $0.id.uuidString < $1.id.uuidString : $0.start < $1.start
    }
  }

  private func validSession(_ session: ActivitySession) -> Bool {
    if let detail = session.subcategory {
      let bytes = detail.utf8
      guard !bytes.isEmpty, bytes.prefix(33).count <= 32,
        bytes.allSatisfy({ (97...122).contains($0) })
      else { return false }
    }
    let start = session.start.timeIntervalSinceReferenceDate
    let end = session.end.timeIntervalSinceReferenceDate
    return start >= Self.firstSupportedDay && end <= Self.afterLastSupportedDay && start < end
      && validAppField(session.appID) && validAppField(session.appName)
      && (session.deviceName.map(validAppField) ?? true)
      && session.category.utf8.prefix(14).count <= 13 && Self.categories.contains(session.category)
  }

  private func validAppField(_ value: String) -> Bool {
    let bytes = value.utf8
    let byteCount = bytes.prefix(Self.maximumAppFieldBytes + 1).count
    return byteCount > 0 && byteCount <= Self.maximumAppFieldBytes && !bytes.contains(0)
  }

  private func open(createIfMissing: Bool = false) throws -> (OpaquePointer, Keys)? {
    if let db, let keys { return (db, keys) }
    guard createIfMissing || url != nil else { return nil }

    let path = url?.path ?? ":memory:"
    let file: stat?
    let existing: Metadata?
    if let url {
      guard url.isFileURL else { throw Failure.database(SQLITE_CANTOPEN) }
      file = try fileInfo(path)
      if let file {
        let readOnly = try connect(path, flags: SQLITE_OPEN_READONLY)
        defer { sqlite3_close(readOnly) }
        existing = try metadata(on: readOnly)
        if existing == nil {
          guard file.st_size == 0 else { throw Failure.unsupportedSchema }
          guard createIfMissing else { return nil }
        }
      } else {
        for suffix in ["-wal", "-journal", "-shm"] where try fileInfo(path + suffix) != nil {
          throw Failure.database(SQLITE_CANTOPEN)
        }
        guard createIfMissing else { return nil }
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
          attributes: [.posixPermissions: 0o700])
        existing = nil
      }
    } else {
      file = nil
      existing = nil
    }

    let master: SymmetricKey
    if url == nil {
      master = SymmetricKey(size: .bits256)
    } else {
      // 首次创建中断可能只留下空文件；非空文件必须使用原有密钥。
      master = try localKey(file == nil || (file?.st_size == 0 && existing == nil))
    }
    guard master.bitCount >= 128 else { throw Failure.authentication }

    let verified = try existing.map { try $0.unlock(with: master) }
    let flags = SQLITE_OPEN_READWRITE | (file == nil ? SQLITE_OPEN_CREATE : 0)
    let handle = try connect(path, flags: flags)
    do {
      let unlocked: Keys
      if let existing, let verified {
        guard try metadata(on: handle) == existing else { throw Failure.authentication }
        unlocked = verified
      } else {
        try execute("BEGIN IMMEDIATE", on: handle)
        do {
          if let current = try metadata(on: handle) {
            unlocked = try current.unlock(with: master)
          } else {
            unlocked = try initialize(handle, master: master)
          }
          try execute("COMMIT", on: handle)
        } catch {
          sqlite3_exec(handle, "ROLLBACK", nil, nil, nil)
          throw error
        }
        try execute("PRAGMA journal_mode=WAL", on: handle)
      }
      // WAL 下 NORMAL 只在断电时可能丢失最后几次提交，不会损坏数据库；避免每次切换应用都 fsync。
      // 该设置按连接生效，每次打开都要执行。
      try execute("PRAGMA synchronous=NORMAL", on: handle)
      receiptsAvailable = try hasReceiptTable(on: handle)
      db = handle
      keys = unlocked
      return (handle, unlocked)
    } catch {
      sqlite3_close(handle)
      throw error
    }
  }

  private func fileInfo(_ path: String) throws -> stat? {
    var info = stat()
    if lstat(path, &info) == 0 { return info }
    guard errno == ENOENT else { throw Failure.database(SQLITE_CANTOPEN) }
    return nil
  }

  private func connect(_ path: String, flags: Int32) throws -> OpaquePointer {
    var handle: OpaquePointer?
    let status = sqlite3_open_v2(path, &handle, flags | SQLITE_OPEN_FULLMUTEX, nil)
    guard status == SQLITE_OK, let handle else {
      sqlite3_close(handle)
      throw Failure.database(status)
    }
    do {
      try check(sqlite3_busy_timeout(handle, 1000))
      return handle
    } catch {
      sqlite3_close(handle)
      throw error
    }
  }

  private func metadata(on handle: OpaquePointer) throws -> Metadata? {
    var tables: Set<String> = []
    try scan(
      "SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT GLOB 'sqlite_*'",
      on: handle
    ) { query in
      guard let name = sqlite3_column_text(query, 0) else { throw Failure.unsupportedSchema }
      tables.insert(String(cString: name))
      guard tables.count <= 4 else { throw Failure.unsupportedSchema }
    }
    if tables.isEmpty { return nil }
    tables.remove("activity_sync_receipts")
    guard tables == ["activity_metadata", "activity_records", "activity_ranges"] else {
      throw Failure.unsupportedSchema
    }
    return try statement("SELECT salt, key_check FROM activity_metadata", on: handle) { query in
      guard sqlite3_step(query) == SQLITE_ROW else { throw Failure.authentication }
      let salt = try token(at: 0, in: query)
      let check = try blob(at: 1, in: query, length: Self.sealedOverhead...Self.sealedOverhead)
      guard sqlite3_step(query) == SQLITE_DONE else { throw Failure.authentication }
      return Metadata(salt: salt, keyCheck: check)
    }
  }

  private func hasReceiptTable(on handle: OpaquePointer) throws -> Bool {
    try statement(
      "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = 'activity_sync_receipts'",
      on: handle
    ) { query in
      let status = sqlite3_step(query)
      if status == SQLITE_ROW { return true }
      try check(status, expected: SQLITE_DONE)
      return false
    }
  }

  private func initialize(_ handle: OpaquePointer, master: SymmetricKey) throws -> Keys {
    let schema = """
      CREATE TABLE activity_metadata (
        salt BLOB NOT NULL CHECK (length(salt) = 32),
        key_check BLOB NOT NULL CHECK (length(key_check) = 28)
      );
      CREATE TABLE activity_records (
        record_key BLOB PRIMARY KEY NOT NULL CHECK (length(record_key) = 32),
        device_key BLOB NOT NULL CHECK (length(device_key) = 32),
        day_key BLOB NOT NULL CHECK (length(day_key) = 32),
        ciphertext BLOB NOT NULL CHECK (length(ciphertext) BETWEEN 28 AND 16384)
      ) WITHOUT ROWID;
      CREATE INDEX activity_records_device_day ON activity_records (device_key, day_key);
      CREATE TABLE activity_ranges (
        bucket BLOB NOT NULL CHECK (length(bucket) = 32),
        device_key BLOB NOT NULL CHECK (length(device_key) = 32),
        record_key BLOB NOT NULL CHECK (length(record_key) = 32),
        PRIMARY KEY (bucket, device_key, record_key)
      ) WITHOUT ROWID;
      """
    let salt = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    let keys = Keys(master: master, salt: salt)
    let keyCheck = try keys.seal(Data(), authenticating: Metadata.aad)
    try execute(schema, on: handle)
    let insertMetadata = "INSERT INTO activity_metadata (salt, key_check) VALUES (?, ?)"
    try statement(insertMetadata, on: handle) { query in
      try bind(salt, at: 1, in: query)
      try bind(keyCheck, at: 2, in: query)
      try check(sqlite3_step(query), expected: SQLITE_DONE)
    }
    return keys
  }

  private func execute(_ sql: String, on handle: OpaquePointer) throws {
    try check(sqlite3_exec(handle, sql, nil, nil, nil))
  }

  private func statement<T>(
    _ sql: String, on handle: OpaquePointer, body: (OpaquePointer) throws -> T
  ) throws -> T {
    var query: OpaquePointer?
    try check(sqlite3_prepare_v2(handle, sql, -1, &query, nil))
    guard let query else { throw Failure.database(SQLITE_ERROR) }
    defer { sqlite3_finalize(query) }
    return try body(query)
  }

  private func scan(
    _ sql: String, on handle: OpaquePointer, bind: (OpaquePointer) throws -> Void = { _ in },
    visit: (OpaquePointer) throws -> Void
  ) throws {
    try statement(sql, on: handle) { query in
      try Task.checkCancellation()
      sqlite3_progress_handler(handle, 4096, { _ in Task.isCancelled ? 1 : 0 }, nil)
      defer { sqlite3_progress_handler(handle, 0, nil, nil) }
      try bind(query)
      var status = sqlite3_step(query)
      while status == SQLITE_ROW {
        try Task.checkCancellation()
        try visit(query)
        status = sqlite3_step(query)
      }
      try Task.checkCancellation()
      try check(status, expected: SQLITE_DONE)
    }
  }

  private func decodeSession(
    _ query: OpaquePointer, keys: Keys, decoder: JSONDecoder = JSONDecoder()
  ) throws -> ActivitySession {
    let indexes = RecordIndexes(
      record: try token(at: 0, in: query), device: try token(at: 1, in: query),
      day: try token(at: 2, in: query))
    let ciphertext = try blob(
      at: 3, in: query, length: Self.sealedOverhead...Self.maximumCiphertextBytes)
    let plaintext = try keys.unseal(ciphertext, authenticating: indexes.aad)
    let session =
      plaintext.first == UInt8(ascii: "[")
      ? (try? decoder.decode(StoredActivitySession.self, from: plaintext).session)
      : (try? decoder.decode(ActivitySession.self, from: plaintext))
    guard let session,
      validSession(session), keys.indexes(for: session) == indexes
    else { throw Failure.authentication }
    return session
  }

  private func token(at index: Int32, in query: OpaquePointer) throws -> Data {
    try blob(at: index, in: query, length: Self.tokenBytes...Self.tokenBytes)
  }

  private func blob(
    at index: Int32, in query: OpaquePointer, length: ClosedRange<Int>
  ) throws -> Data {
    guard sqlite3_column_type(query, index) == SQLITE_BLOB else { throw Failure.authentication }
    let count = Int(sqlite3_column_bytes(query, index))
    guard length.contains(count), let bytes = sqlite3_column_blob(query, index) else {
      throw Failure.authentication
    }
    return Data(bytes: bytes, count: count)
  }

  private func bind(_ value: Data, at index: Int32, in query: OpaquePointer) throws {
    let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    let status = value.withUnsafeBytes {
      sqlite3_bind_blob(query, index, $0.baseAddress, Int32($0.count), transient)
    }
    try check(status)
  }

  private func check(_ status: Int32, expected: Int32 = SQLITE_OK) throws {
    guard status == expected else { throw Failure.database(status) }
  }

  private struct Metadata: Equatable {
    static let aad = Data("XStats.ActivityStore.v1.key-check".utf8)
    let salt: Data
    let keyCheck: Data

    func unlock(with master: SymmetricKey) throws -> Keys {
      let keys = Keys(master: master, salt: salt)
      guard try keys.unseal(keyCheck, authenticating: Self.aad).isEmpty else {
        throw Failure.authentication
      }
      return keys
    }
  }

  private struct RecordIndexes: Equatable {
    let record: Data
    let device: Data
    let day: Data

    var aad: Data { Data("XStats.ActivityStore.v1.record".utf8) + record + device + day }
  }

  private struct Keys {
    let encryption: SymmetricKey
    let indexing: SymmetricKey

    init(master: SymmetricKey, salt: Data) {
      encryption = HKDF<SHA256>.deriveKey(
        inputKeyMaterial: master, salt: salt, info: Data("XStats.ActivityStore.v1.encryption".utf8),
        outputByteCount: 32)
      indexing = HKDF<SHA256>.deriveKey(
        inputKeyMaterial: master, salt: salt, info: Data("XStats.ActivityStore.v1.indexes".utf8),
        outputByteCount: 32)
    }

    func indexes(for session: ActivitySession) -> RecordIndexes {
      RecordIndexes(
        record: token("record", session.id.uuidString), device: device(session.deviceID),
        day: startDay(ActivityStore.dayIndex(session.start), deviceID: session.deviceID))
    }

    func device(_ id: UUID) -> Data {
      token("device", id.uuidString)
    }

    func startDay(_ day: Int, deviceID: UUID) -> Data {
      token("start-day", "\(deviceID.uuidString):\(day)")
    }

    func receipt(_ dataset: String, path: [String]) -> Data {
      token("sync-receipt", dataset + "/" + path.joined(separator: "/"))
    }

    func token(_ domain: String, _ value: String) -> Data {
      Data(HMAC<SHA256>.authenticationCode(for: Data("\(domain):\(value)".utf8), using: indexing))
    }

    func seal(_ plaintext: Data, authenticating aad: Data) throws -> Data {
      let box = try AES.GCM.seal(plaintext, using: encryption, authenticating: aad)
      guard let combined = box.combined else { throw Failure.authentication }
      return combined
    }

    func unseal(_ ciphertext: Data, authenticating aad: Data) throws -> Data {
      do {
        let box = try AES.GCM.SealedBox(combined: ciphertext)
        return try AES.GCM.open(box, using: encryption, authenticating: aad)
      } catch {
        throw Failure.authentication
      }
    }
  }
}
