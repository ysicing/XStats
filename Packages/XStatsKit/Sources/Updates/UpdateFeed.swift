import Foundation

/// 从签名更新清单提取的版本信息，也用于缓存已确认的网络组件更新。
public struct UpdateRelease: Codable, Sendable, Equatable {
  public enum NoteCategory: String, Codable, Sendable, CaseIterable {
    case added, improved, fixed, deprecated, removed
  }

  public struct HistoryVersion: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
      let category: NoteCategory
      let zh: String
      let en: String?
    }
    let version: String
    let entries: [Entry]
  }

  public struct NoteGroup: Sendable {
    public let category: NoteCategory
    public let items: [(version: String, text: String)]
  }

  public let history: [HistoryVersion]?
  public let newestOmittedVersion: String?
  /// 包内网络扩展独立版本；只从已签名更新清单读取。
  public struct NetworkExtension: Codable, Sendable, Equatable {
    public let version: String
    public let build: String
    public init(version: String, build: String) {
      self.version = version
      self.build = build
    }
  }
  public let networkExtension: NetworkExtension?
  public let version: String
  public let build: String
  public let date: String
  public let minimumSystem: String
  /// 应用内升级下载的 zip（已公证、已装订的 XStats.app）
  public let url: URL
  public let sha256: String
  public let size: Int64
  /// 手动安装用的 DMG
  public let dmg: URL?
  /// 最近更新的摘要，每条一句
  public let notes: [String]
  /// 已签名 XML 中的英文摘要；旧清单没有该字段时继续使用 notes。
  public let englishNotes: [String]?
  public let changelog: URL?

  public init(
    version: String, build: String, date: String, minimumSystem: String, url: URL, sha256: String,
    size: Int64, dmg: URL?, notes: [String], changelog: URL?,
    englishNotes: [String]? = nil, networkExtension: NetworkExtension? = nil,
    history: [HistoryVersion]? = nil, newestOmittedVersion: String? = nil
  ) {
    self.version = version
    self.build = build
    self.date = date
    self.minimumSystem = minimumSystem
    self.url = url
    self.sha256 = sha256
    self.size = size
    self.dmg = dmg
    self.notes = notes
    self.englishNotes = englishNotes
    self.history = history
    self.newestOmittedVersion = newestOmittedVersion
    self.changelog = changelog
    self.networkExtension = networkExtension
  }

  /// 中文语言统一显示中文，其余语言显示英文；旧清单没有英文时保留原摘要。
  public func notes(for languageCode: String) -> [String] {
    if languageCode == "zh" || languageCode.hasPrefix("zh-") { return notes }
    guard let englishNotes, !englishNotes.isEmpty else { return notes }
    return englishNotes
  }

  public func historyLimit(since current: String) -> Int? {
    guard let newestOmittedVersion, UpdateFeed.isNewer(newestOmittedVersion, than: current) else {
      return nil
    }
    return history?.count
  }

  /// 只有实际跨过多个发布版本时才合并；单版本或旧清单仍显示原发布摘要。
  public func noteGroups(since current: String, languageCode: String) -> [NoteGroup] {
    guard let history else { return [] }
    let releases = history.filter {
      !$0.entries.isEmpty && UpdateFeed.isNewer($0.version, than: current)
        && !UpdateFeed.isNewer($0.version, than: version)
    }.sorted { UpdateFeed.isNewer($0.version, than: $1.version) }
    guard releases.count > 1, releases.first?.version == version else { return [] }
    let chinese = languageCode == "zh" || languageCode.hasPrefix("zh-")
    var items: [NoteCategory: [(version: String, text: String)]] = [:]
    for release in releases {
      for entry in release.entries {
        items[entry.category, default: []].append(
          (release.version, chinese ? entry.zh : entry.en ?? entry.zh))
      }
    }
    return NoteCategory.allCases.compactMap { category in
      items[category].map { NoteGroup(category: category, items: $0) }
    }
  }
}

public enum UpdateFeed {
  /// XStats 的多应用 API 入口原样返回签名 XML，同时记录检查；JSON POST 协议保持可用。
  public static func sparkleURLs(prefersChina: Bool, applicationID: String = "xstats") -> [URL] {
    checkURLs(prefersChina: prefersChina).map {
      var parts = URLComponents(url: $0, resolvingAgainstBaseURL: false)!
      parts.path = "/api/v1/apps/\(applicationID)/update/appcast.xml"
      return parts.url!
    }
  }

  private static let globalURL = URL(
    string: "https://apps.12306.work/api/v1/apps/xstats/update/check")!
  private static let globalBackupURL = URL(
    string: "https://apps-api.xiai.me/api/v1/apps/xstats/update/check")!
  private static let chinaURL = URL(
    string: "https://apps.china.12306.work/api/v1/apps/xstats/update/check")!

  public static func prefersChinaEndpoint(locale: Locale = .autoupdatingCurrent) -> Bool {
    locale.region?.identifier.uppercased() == "CN"
  }

  /// 只串行请求：成功后不再访问剩余入口，避免同一次检查跨区域或别名重复统计。
  public static func checkURLs(prefersChina: Bool) -> [URL] {
    prefersChina ? [chinaURL, globalURL, globalBackupURL] : [globalURL, globalBackupURL, chinaURL]
  }

  /// 区域 API 沿用相同的应用与系统版本标识，不启用 Sparkle 系统分析。
  public static func userAgent(
    currentVersion: String,
    operatingSystemVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
  ) -> String {
    var components = [operatingSystemVersion.majorVersion, operatingSystemVersion.minorVersion]
    if operatingSystemVersion.patchVersion > 0 {
      components.append(operatingSystemVersion.patchVersion)
    }
    return "XStats/\(currentVersion) (macOS \(components.map(String.init).joined(separator: ".")))"
  }

  /// 按数字逐段比较版本号：“0.10.0” 比 “0.9.3” 新，“1.0” 与 “1.0.0” 相同
  public static func isNewer(_ candidate: String, than current: String) -> Bool {
    let lhs = components(candidate)
    let rhs = components(current)
    for index in 0..<max(lhs.count, rhs.count) {
      let a = index < lhs.count ? lhs[index] : 0
      let b = index < rhs.count ? rhs[index] : 0
      if a != b { return a > b }
    }
    return false
  }

  /// 当前系统是否满足清单要求的最低版本
  public static func systemSatisfies(
    _ minimum: String,
    current: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
  ) -> Bool {
    let running = "\(current.majorVersion).\(current.minorVersion).\(current.patchVersion)"
    return !isNewer(minimum, than: running)
  }

  private static func components(_ version: String) -> [Int] {
    version.split(whereSeparator: { !$0.isNumber }).map { Int($0) ?? 0 }
  }
}
