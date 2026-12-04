// SPDX-License-Identifier: AGPL-3.0-or-later

import Darwin
import Foundation
import Localization

/// 原始值是 Helper 协议的一部分。仅传错误类别，主程序按当前语言显示。
public enum HostsFileError: Int, LocalizedError, Sendable {
  case invalidEntry = 1
  case invalidBlock = 2
  case tooLarge = 3
  case changed = 4
  case conflictingMapping = 5
  case unsafeFile = 6
  case readFailed = 7
  case writeFailed = 8
  case helperUnavailable = 9
  case helperOutdated = 10
  case connectionFailed = 11
  case writeUncertain = 12
  case timeout = 13

  public var errorDescription: String? {
    switch self {
    case .invalidEntry: tr("Hosts 条目无效，请检查 IP 地址和主机名。")
    case .invalidBlock: tr("Hosts 托管块格式无效，请检查起止标记和正文。")
    case .tooLarge: tr("Hosts 文件或托管块超过大小限制。")
    case .changed: tr("Hosts 文件已更改，请重新读取后再试。")
    case .conflictingMapping: tr("托管块与系统 Hosts 中已有的主机名映射冲突。")
    case .unsafeFile: tr("系统 Hosts 文件无法安全访问。")
    case .readFailed: tr("无法读取系统 Hosts 文件。")
    case .writeFailed: tr("无法写入系统 Hosts 文件。")
    case .helperUnavailable: tr("辅助工具未启用")
    case .helperOutdated: tr("辅助工具版本比应用旧，部分功能可能无法使用，请重新安装一次（需要管理员授权）。")
    case .connectionFailed: tr("无法连接辅助工具")
    case .writeUncertain: tr("尚未确认 Hosts 写入结果，请重新载入。")
    case .timeout: tr("等待 Hosts 辅助工具响应超时，请重试。")
    }
  }
}

public enum HostsFile {
  static let beginMarker = "# BEGIN XStats Hosts"
  static let endMarker = "# END XStats Hosts"
  private static let managedComment = "# Managed by XStats, "
  private static let adjacentManagedComment = "# Managed by XStats | "
  private static let libraryField = "library="
  package static let managedOwnershipPrefix = managedComment + libraryField
  static let systemByteLimit = 1024 * 1024
  // 每个无效的原始字节最多展开成三个 UTF-8 字节（U+FFFD）。磁盘仍按原始字节限流。
  private static let displayByteLimit = 3 * systemByteLimit
  public static let managedByteLimit = 256 * 1024

  private enum BlockLayout {
    case unformatted, spacedOpening, adjacentOpening
  }

  private struct Block {
    let range: Range<Int>
    let content: Range<Int>
    let separator: [UInt8]
    let body: String
    let layout: BlockLayout
  }

  /// 同一次读取的正文和字节范围，只在本轮核验中复用。
  package struct Snapshot: Sendable {
    private let bytes: [UInt8]
    private let managedRange: Range<Int>?
    package let managedBlock: String?

    package init(_ system: String) throws {
      guard system.utf8.count <= displayByteLimit else { throw HostsFileError.tooLarge }
      bytes = Array(system.utf8)
      let managed = try block(in: bytes)
      managedRange = managed?.range
      managedBlock = managed?.body
    }

    package func validateExternalMappings(for candidate: String) throws {
      try HostsFile.validateExternalMappings(
        in: bytes, excluding: managedRange, candidate: candidate)
    }
  }

  // 已有空行属于系统文件。把复用的位置记在同一条注释中，停用时只移除 XStats 新增的空行。
  private enum ExistingBlankLines: String, CaseIterable {
    case neither = ""
    case above = "keeping the blank line above, "
    case below = "keeping the blank line below, "
    case both = "keeping the surrounding blank lines, "

    init(above: Bool, below: Bool) {
      switch (above, below) {
      case (false, false): self = .neither
      case (true, false): self = .above
      case (false, true): self = .below
      case (true, true): self = .both
      }
    }

    var keepsAbove: Bool { self == .above || self == .both }
    var keepsBelow: Bool { self == .below || self == .both }
  }

  /// nil 表示没有托管块。剥离区块标记、留白和空行归属说明，保留正文原有字节。
  public static func managedBlock(in system: String) throws -> String? {
    try Snapshot(system).managedBlock
  }

  static func systemText(from bytes: [UInt8]) throws -> String {
    guard bytes.count <= systemByteLimit else { throw HostsFileError.tooLarge }
    if let text = String(bytes: bytes, encoding: .utf8) { return text }
    // 系统区的旧编码注释可以有损显示，但不能用替代字符掩盖托管正文的损坏。
    // Helper 始终重新读取原始字节并只拼接托管块，不会把显示文本写回磁盘。
    _ = try block(in: bytes)
    return String(decoding: bytes, as: UTF8.self)
  }

  /// 严格解析配置正文。键为小写主机名；每个地址列表去重并按字符串排序。
  public static func mappings(in text: String) throws -> [String: [String]] {
    guard text.utf8.count <= managedByteLimit else { throw HostsFileError.tooLarge }
    return try parseMappings([Array(text.utf8)[...]]).mapValues { $0.sorted() }
  }

  /// 验证候选正文和托管块外的同名同族地址是否一致。停用时无需消除外部映射冲突。
  public static func validateExternalMappings(in system: String, block candidate: String?) throws {
    guard let candidate else { return }
    try Snapshot(system).validateExternalMappings(for: candidate)
  }

  private static func validateExternalMappings(
    in bytes: [UInt8], excluding managed: Range<Int>?, candidate: String
  ) throws {
    guard candidate.utf8.count <= managedByteLimit else { throw HostsFileError.tooLarge }
    let mappings = try parseMappings([Array(candidate.utf8)[...]])
    guard !mappings.isEmpty else { return }
    let external =
      managed.map { [bytes[..<$0.lowerBound], bytes[$0.upperBound...]] } ?? [bytes[...]]
    let outside = try parseMappings(external, matching: mappings)
    for (host, addresses) in mappings {
      guard let other = outside[host] else { continue }
      for ipv6 in [false, true] {
        let insideFamily = addresses.filter { $0.contains(":") == ipv6 }
        let outsideFamily = other.filter { $0.contains(":") == ipv6 }
        if !insideFamily.isEmpty && !outsideFamily.isEmpty && insideFamily != outsideFamily {
          throw HostsFileError.conflictingMapping
        }
      }
    }
  }

  package static func replacing(in bytes: [UInt8], expected: String?, with replacement: String?)
    throws
    -> [UInt8]
  {
    guard bytes.count <= systemByteLimit, (expected?.utf8.count ?? 0) <= managedByteLimit,
      (replacement?.utf8.count ?? 0) <= managedByteLimit
    else { throw HostsFileError.tooLarge }
    let existing = try block(in: bytes)
    // Swift String 的相等比较会归一化 Unicode，而此处必须发现任何字节变化。
    guard existing.map({ Array($0.body.utf8) }) == expected.map({ Array($0.utf8) }) else {
      throw HostsFileError.changed
    }
    // 原文件末行没有换行时，从文件头插入完整块。删除后可逐字节还原原文件。
    let insertion = bytes.last == 10 ? bytes.endIndex : bytes.startIndex
    let range = existing?.range ?? insertion..<insertion
    var result = bytes
    if let replacement {
      try validateExternalMappings(in: bytes, excluding: existing?.range, candidate: replacement)
      let layout: BlockLayout =
        replacement.utf8.starts(with: managedOwnershipPrefix.utf8) ? .adjacentOpening : .unformatted
      if let existing, existing.layout == layout,
        existing.body.utf8.elementsEqual(replacement.utf8)
      {
        return bytes
      }
      // 正文末尾即便已有换行，也要再写一个标记分隔符，以便无损取回该换行。
      let separator =
        existing?.separator ?? (bytes.suffix(2).elementsEqual([13, 10]) ? [13, 10] : [10])
      var content = Array(replacement.utf8)
      if !content.isEmpty {
        // 裸 CR 属于正文。另加完整的 CRLF，读回时才不会把正文的 CR 当作分隔符剥离。
        content += content.last == 13 ? [13, 10] : separator
      }
      if layout == .adjacentOpening {
        let before = bytes[..<range.lowerBound]
        let after = bytes[range.upperBound...]
        let spacing = ExistingBlankLines(
          above: before.last == 10
            && before.dropLast().reversed().prefix(while: { $0 != 10 }).allSatisfy(isBlankSpace),
          below: after.firstIndex(of: 10).map { after[..<$0].allSatisfy(isBlankSpace) } ?? false)
        content.replaceSubrange(
          ..<managedComment.utf8.count, with: (adjacentManagedComment + spacing.rawValue).utf8)
        var frame: [UInt8] = spacing.keepsAbove ? [] : separator
        frame += beginMarker.utf8
        frame += separator
        frame += content
        frame += separator
        frame += endMarker.utf8
        frame += spacing.keepsBelow ? separator : separator + separator
        result.replaceSubrange(range, with: frame)
      } else if let existing, existing.layout == .unformatted {
        result.replaceSubrange(existing.content, with: content)
      } else {
        let framed =
          Array(beginMarker.utf8) + separator + content + Array(endMarker.utf8) + separator
        result.replaceSubrange(range, with: framed)
      }
    } else {
      result.removeSubrange(range)
    }
    guard result.count <= systemByteLimit else { throw HostsFileError.tooLarge }
    // 排版前缀也可能出现在普通正文中，写入前确认读取器会逐字节还原正文。
    let recovered: String?
    do {
      recovered = try block(in: result)?.body
    } catch {
      throw HostsFileError.invalidBlock
    }
    guard recovered.map({ Array($0.utf8) }) == replacement.map({ Array($0.utf8) }) else {
      throw HostsFileError.invalidBlock
    }
    return result
  }

  private static func block(in bytes: [UInt8]) throws -> Block? {
    var opening: Range<Int>?
    var found: Block?
    var start = 0
    while start < bytes.count {
      let lf = bytes[start...].firstIndex(of: 10) ?? bytes.endIndex
      let next = lf < bytes.endIndex ? lf + 1 : lf
      let crlf = lf < bytes.endIndex && lf > start && bytes[lf - 1] == 13
      let line = bytes[start..<(crlf ? lf - 1 : lf)]
      if let marker = try marker(in: line) {
        if marker == beginMarker {
          guard opening == nil, found == nil else { throw HostsFileError.invalidBlock }
          opening = start..<next
        } else {
          guard let begin = opening else { throw HostsFileError.invalidBlock }
          let content = begin.upperBound..<start
          let separator: [UInt8] =
            bytes[begin].suffix(2).elementsEqual([13, 10]) ? [13, 10] : [10]
          var body = bytes[content]
          // 磁盘注释的分隔符区分紧接 BEGIN 的排版与旧 Helper 写出的原始正文。
          let spacedOpening = body.starts(with: separator)
          let storedComment = spacedOpening ? managedComment : adjacentManagedComment
          let candidate = spacedOpening ? body.dropFirst(separator.count) : body
          let spacing = ExistingBlankLines.allCases.first {
            candidate.starts(with: (storedComment + $0.rawValue + libraryField).utf8)
          }
          var lowerBound = begin.lowerBound
          var upperBound = next
          var layout = BlockLayout.unformatted
          if let spacing {
            guard candidate.suffix(separator.count).elementsEqual(separator) else {
              throw HostsFileError.invalidBlock
            }
            layout = spacedOpening ? .spacedOpening : .adjacentOpening
            body = candidate.dropLast(separator.count)
            let preceding = lowerBound - separator.count
            // 外侧空行可能已被手动删掉。只有完整空行才属于托管块。
            if !spacing.keepsAbove,
              bytes[..<lowerBound].suffix(separator.count).elementsEqual(separator),
              preceding == 0 || bytes[preceding - 1] == 10
            {
              lowerBound = preceding
            }
            if !spacing.keepsBelow, bytes[upperBound...].starts(with: separator) {
              upperBound += separator.count
            }
          }
          if body.last == 10 {
            body = body.dropLast()
            if body.last == 13 { body = body.dropLast() }
          }
          if let spacing, storedComment != managedComment || spacing != .neither {
            let prefixEnd = body.startIndex + storedComment.utf8.count + spacing.rawValue.utf8.count
            body.replaceSubrange(body.startIndex..<prefixEnd, with: managedComment.utf8)
          }
          guard body.count <= managedByteLimit else { throw HostsFileError.tooLarge }
          guard let text = String(bytes: body, encoding: .utf8) else {
            throw HostsFileError.invalidBlock
          }
          _ = try parseMappings([body])
          found = Block(
            range: lowerBound..<upperBound, content: content, separator: separator, body: text,
            layout: layout)
          opening = nil
        }
      }
      start = next
    }
    guard opening == nil else { throw HostsFileError.invalidBlock }
    return found
  }

  private static func isBlankSpace(_ byte: UInt8) -> Bool {
    byte == 32 || byte == 9 || byte == 13
  }

  private static func marker(in line: ArraySlice<UInt8>) throws -> String? {
    var trimmed = line.drop(while: { $0 == 32 || $0 == 9 })
    guard trimmed.first == 35 else { return nil }
    while trimmed.last == 32 || trimmed.last == 9 { trimmed = trimmed.dropLast() }
    for marker in [beginMarker, endMarker] where trimmed.elementsEqual(marker.utf8) {
      guard trimmed.count == line.count else { throw HostsFileError.invalidBlock }
      return marker
    }
    return nil
  }

  private static func parseMappings(
    _ parts: [ArraySlice<UInt8>], matching candidates: [String: Set<String>]? = nil
  ) throws -> [String: Set<String>] {
    let strict = candidates == nil
    var result: [String: Set<String>] = [:]
    for raw in parts.lazy.flatMap({ $0.split(separator: 10) }) {
      let line = raw.last == 13 ? raw.dropLast() : raw
      if strict {
        guard !line.contains(where: { ($0 < 32 && $0 != 9) || $0 == 127 }) else {
          throw HostsFileError.invalidEntry
        }
        guard try marker(in: line) == nil else { throw HostsFileError.invalidBlock }
      }
      let fields = line.prefix(while: { $0 != 35 }).split { $0 == 32 || (9...13).contains($0) }
      guard let address = fields.first else { continue }
      var ip: String?
      if strict {
        guard fields.count > 1, let numeric = numericAddress(address) else {
          throw HostsFileError.invalidEntry
        }
        ip = numeric
      }
      for field in fields.dropFirst() {
        guard let host = hostname(field) else {
          if strict { throw HostsFileError.invalidEntry }
          continue
        }
        // 系统区只比较候选域名，避免为其他行转换地址和分配字典条目。
        if let candidates, candidates[host] == nil { continue }
        if ip == nil { ip = numericAddress(address) }
        guard let ip else { break }
        result[host, default: []].insert(ip)
      }
    }
    return result
  }

  private static func hostname(_ field: ArraySlice<UInt8>) -> String? {
    // 绝对域名的末尾点与不带点的主机名指向同一名称。
    let name = field.last == 46 ? field.dropLast() : field
    guard (1...253).contains(name.count) else { return nil }
    for label in name.split(separator: 46, omittingEmptySubsequences: false) {
      guard (1...63).contains(label.count), label.first != 45, label.last != 45,
        label.allSatisfy({
          (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0)
            || $0 == 45 || $0 == 95
        })
      else { return nil }
    }
    return String(decoding: name, as: UTF8.self).lowercased()
  }

  private static func numericAddress(_ field: ArraySlice<UInt8>) -> String? {
    guard field.count < INET6_ADDRSTRLEN, !field.contains(0) else { return nil }
    let text = String(decoding: field, as: UTF8.self)
    let family = field.contains(58) ? AF_INET6 : AF_INET
    // in6_addr 的容量同时足以容纳 AF_INET 的四个网络序字节。
    var address = in6_addr()
    var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
    guard inet_pton(family, text, &address) == 1,
      inet_ntop(family, &address, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil
    else { return nil }
    let digits = buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
    return String(decoding: digits, as: UTF8.self)
  }
}
