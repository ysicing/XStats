// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

struct NetworkDomainRanking: Sendable {
  enum Period: Int, CaseIterable, Sendable {
    case today = 1
    case week = 7
    case month = 30

    func start(at now: Date, calendar: Calendar) -> Date {
      let today = calendar.startOfDay(for: now)
      // 按本地自然日计算，避免夏令时切换时按 24 小时回推跨错日期。
      return calendar.date(byAdding: .day, value: 1 - rawValue, to: today) ?? today
    }
  }

  enum Order: Sendable {
    case download, upload, connections
  }

  struct Query: Equatable, Sendable {
    var period = Period.today
    var order = Order.download
  }

  // 导出只编码此投影，不能把连接元数据或路径带入文件。
  struct Row: Identifiable, Codable, Equatable, Sendable {
    var id: String { domain }
    let domain: String
    let downloadBytes: Double?
    let uploadBytes: Double?
    let connections: Int
    let uncommonPort: Bool
  }

  static let limit = 200
  let query: Query
  let date: Date
  let rows: [Row]
  let truncated: Bool

  init(query: Query, date: Date, rows: [Row]) {
    self.query = query
    self.date = date
    self.rows = Array(rows.prefix(Self.limit))
    truncated = rows.count > Self.limit
  }

  enum Format: String, CaseIterable, Sendable {
    case csv, json
  }

  struct Export: Sendable {
    let data: Data
    let count: Int
    let truncated: Bool
  }

  func filename(_ format: Format) -> String {
    let stamp = date.ISO8601Format().replacingOccurrences(of: ":", with: "-")
    return "XStats-domains-\(query.period.rawValue)d-\(stamp).\(format.rawValue)"
  }

  func export(_ format: Format) throws -> Export {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let header = "domain,downloadBytes,uploadBytes,connections,uncommonPort\r\n"
    var data = Data((format == .csv ? header : "[").utf8)
    let footer = Data((format == .json ? "]" : "").utf8)
    var count = 0
    for row in rows {
      try Task.checkCancellation()
      var record = Data()
      switch format {
      case .csv:
        let escaped = row.domain.replacingOccurrences(of: "\"", with: "\"\"")
        let fields = [
          "\"\(escaped)\"", row.downloadBytes.map { String(format: "%.0f", $0) } ?? "",
          row.uploadBytes.map { String(format: "%.0f", $0) } ?? "",
          String(row.connections), String(row.uncommonPort),
        ]
        record = Data((fields.joined(separator: ",") + "\r\n").utf8)
      case .json:
        if count > 0 { record.append(0x2C) }
        record.append(try encoder.encode(row))
      }
      // 预留闭合符，整条舍弃，避免切断 UTF-8、引号或 JSON 对象。
      guard data.count + record.count + footer.count <= 1_000_000 else { break }
      data.append(record)
      count += 1
    }
    data.append(footer)
    return Export(data: data, count: count, truncated: truncated || count < rows.count)
  }
}
