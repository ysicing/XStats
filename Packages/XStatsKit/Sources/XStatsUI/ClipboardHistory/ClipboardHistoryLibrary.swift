// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Foundation

enum ClipboardHistoryKind: String, CaseIterable, Codable, Sendable {
  case text, image, file
}

enum ClipboardHistoryForm: String, CaseIterable, Sendable {
  case plainText, formattedText, link, code
}

enum ClipboardHistoryPayload: Codable, Equatable, Sendable {
  case text(String, [String: Data])
  case image(type: String, data: Data)
  case files([String])
  case storedImage(type: String, size: Int, digest: Data)

  var indexed: Self {
    guard case .image(let type, let data) = self else { return self }
    return .storedImage(type: type, size: data.count, digest: Data(SHA256.hash(data: data)))
  }

  var kind: ClipboardHistoryKind {
    switch self {
    case .text: .text
    case .image, .storedImage: .image
    case .files: .file
    }
  }

  var form: ClipboardHistoryForm? {
    guard case .text(let string, let formats) = self else { return nil }
    let prefix = String(string.prefix(2048)).trimmingCharacters(in: .whitespacesAndNewlines)
    if !prefix.contains(where: \.isWhitespace), let components = URLComponents(string: prefix),
      ["http", "https"].contains(components.scheme?.lowercased() ?? ""), components.host != nil
    {
      return .link
    }
    if prefix.hasPrefix("```") || prefix.hasPrefix("#!/") || prefix.hasPrefix("{")
      || prefix.hasPrefix("[{") || prefix.hasPrefix("import ") || prefix.hasPrefix("func ")
    {
      return .code
    }
    return formats.isEmpty ? .plainText : .formattedText
  }

  var byteCount: Int {
    switch self {
    case .text(let text, let formats): text.utf8.count + formats.values.reduce(0) { $0 + $1.count }
    case .image(_, let data): data.count
    case .storedImage(_, let size, _): size
    case .files(let paths): paths.reduce(0) { $0 + $1.utf8.count }
    }
  }

  var searchableText: String {
    switch self {
    case .text(let text, _): text
    case .files(let paths): paths.joined(separator: "\n")
    case .image, .storedImage: ""
    }
  }
}

struct ClipboardHistorySource: Codable, Equatable, Sendable {
  let id: String
  let name: String
}

struct ClipboardHistoryFolder: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var name: String
}

struct ClipboardHistoryItem: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var payload: ClipboardHistoryPayload
  var source: ClipboardHistorySource?
  var date = Date.now
  var note = ""
  var favorite = false
  var folders: Set<UUID> = []
  // nil 表示尚未识别。空字符串表示识别已结束，避免每次打开面板反复处理同一张图。
  var recognizedText: String?

  func ocrExcerpt(for query: String) -> String? {
    guard let recognizedText else { return nil }
    let terms = ClipboardHistoryFilters.terms(in: query)
    guard !terms.isEmpty else { return nil }
    return recognizedText.split(whereSeparator: \.isNewline).first { line in
      terms.contains { ClipboardHistoryFilters.contains($0, in: String(line)) }
    }.map(String.init)
  }
}

struct ClipboardHistoryFilters: Equatable, Sendable {
  var kind: ClipboardHistoryKind?
  var form: ClipboardHistoryForm?
  var source: String?
  var folder: UUID?
  var favoritesOnly = false

  static func terms(in query: String) -> [String] {
    String(query.prefix(256)).split(whereSeparator: \.isWhitespace).map(String.init)
  }

  static func contains(_ term: String, in field: String) -> Bool {
    field.range(
      of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil
  }

  func matches(_ item: ClipboardHistoryItem, query: String) -> Bool {
    matches(item, terms: Self.terms(in: query))
  }

  func matches(_ item: ClipboardHistoryItem, terms: [String]) -> Bool {
    guard kind == nil || item.payload.kind == kind,
      form == nil || item.payload.form == form,
      source == nil || item.source?.id == source,
      folder.map(item.folders.contains) ?? true,
      !favoritesOnly || item.favorite || !item.folders.isEmpty
    else { return false }
    guard !terms.isEmpty else { return true }
    let fields = [
      item.note, item.source?.name ?? "", item.source?.id ?? "", item.recognizedText ?? "",
      item.payload.searchableText,
    ]
    return terms.allSatisfy { term in fields.contains { Self.contains(term, in: $0) } }
  }
}

struct ClipboardHistoryLibrary: Equatable, Sendable {
  static let itemLimit = 200
  static let byteLimit = 32 * 1024 * 1024
  static let folderLimit = 32

  var items: [ClipboardHistoryItem] = []
  var folders: [ClipboardHistoryFolder] = []

  mutating func record(_ candidate: ClipboardHistoryItem) {
    // 只有遇到同类型、同大小的已存图片才需要计算去重摘要。
    lazy var indexed = candidate.payload.indexed
    if let index = items.firstIndex(where: { item in
      if case .image(let type, let data) = candidate.payload,
        case .storedImage(let storedType, let size, _) = item.payload
      {
        return type == storedType && data.count == size && indexed == item.payload
      }
      return item.payload == candidate.payload
    }) {
      var item = items.remove(at: index)
      item.date = candidate.date
      item.source = candidate.source ?? item.source
      items.insert(item, at: 0)
      return
    }
    var next = items
    next.insert(candidate, at: 0)
    var bytes = next.reduce(0) { $0 + $1.payload.byteCount }
    while next.count > Self.itemLimit || bytes > Self.byteLimit {
      guard
        let oldest = next.lastIndex(where: {
          $0.id != candidate.id && !$0.favorite && $0.folders.isEmpty
        })
      else { return }
      bytes -= next.remove(at: oldest).payload.byteCount
    }
    items = next
  }

  mutating func edit(_ id: UUID, _ change: (inout ClipboardHistoryItem) -> Void) {
    guard let index = items.firstIndex(where: { $0.id == id }) else { return }
    change(&items[index])
  }

  mutating func removeFolder(_ id: UUID) {
    folders.removeAll { $0.id == id }
    for index in items.indices { items[index].folders.remove(id) }
  }
}
