// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import CryptoKit
import Localization

enum ImageUploadProvider: String, CaseIterable, Codable, Sendable {
  case minio
  case r2
  case s3Compatible

  var title: String {
    switch self {
    case .minio: "MinIO / RustFS"
    case .r2: "Cloudflare R2"
    case .s3Compatible: tr("S3 兼容")
    }
  }

  var endpointExample: String {
    switch self {
    case .minio: "http://100.90.80.31:9000"
    case .r2: "https://<account-id>.r2.cloudflarestorage.com"
    case .s3Compatible: "https://s3.us-east-1.amazonaws.com"
    }
  }

  func signingRegion(_ configuredRegion: String) -> String {
    self == .r2 ? "auto" : configuredRegion
  }
}

struct ImageUploadTarget: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var name = ""
  var provider: ImageUploadProvider?
  var endpoint = ""
  var bucket = ""
  var region = "us-east-1"
  var publicBaseURL = ""
  var directory = ""
  var filenameTemplate = "{shortid}"
  var cdnSuffix = ""
  var linkTemplate = "![]({url})"
  var processing = ImageUploadProcessingOptions()
  var primaryLink = ImageUploadLinkFormat.markdown
  var alternateLink = ImageUploadLinkFormat.url

  struct CredentialScope: Codable, Equatable, Sendable {
    let endpoint: String
    let bucket: String
  }

  var credentialScope: CredentialScope {
    CredentialScope(endpoint: endpoint, bucket: bucket)
  }

  var providerPreset: ImageUploadProvider {
    provider ?? (S3ImageUpload.isR2APIEndpoint(endpoint) ? .r2 : .s3Compatible)
  }

  var signingRegion: String { providerPreset.signingRegion(region) }

  func transport(credentials: ImageUploadCredentials) -> S3ImageUpload {
    S3ImageUpload(
      endpoint: endpoint, bucket: bucket, region: region, accessKey: credentials.accessKey,
      secretKey: credentials.secretKey, sessionToken: credentials.sessionToken,
      publicBaseURL: publicBaseURL, provider: providerPreset)
  }

  func objectKey(for image: ImageUploadEncodedImage, id: UUID, date: Date) throws -> String {
    let directory = directory.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let filename = filenameTemplate.isEmpty ? "{shortid}" : filenameTemplate
    let template = (directory.isEmpty ? "" : "\(directory)/") + filename
    let timestamp = DateFormatter()
    timestamp.locale = Locale(identifier: "en_US_POSIX")
    timestamp.timeZone = TimeZone(secondsFromGMT: 0)
    timestamp.dateFormat = "yyyyMMdd-HHmmss"
    var key = template.replacingOccurrences(
      of: "{shortid}",
      with: String(id.uuidString.replacingOccurrences(of: "-", with: "").prefix(12)).lowercased()
    ).replacingOccurrences(of: "{timestamp}", with: timestamp.string(from: date))
    if key.contains("{md5}") {
      // 散列指向最终要写入对象存储的字节，包括格式转换与元数据选择。
      let digest = Insecure.MD5.hash(data: image.data).map { String(format: "%02x", $0) }.joined()
      key = key.replacingOccurrences(of: "{md5}", with: digest)
    }
    guard !filename.contains("/"), !key.contains("{"), !key.contains("}"),
      key.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({
        !$0.isEmpty && $0 != "." && $0 != ".."
      })
    else { throw S3ImageUpload.Failure.configuration }
    let objectKey = key + "." + image.fileExtension
    _ = try S3ImageUpload.encodedObjectPath(objectKey)
    return objectKey
  }

  func validate() throws {
    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.utf8.count <= 200,
      linkTemplate.contains("{url}"), linkTemplate.utf8.count <= 1024,
      endpoint.utf8.count <= 1024, publicBaseURL.utf8.count <= 2048,
      directory.utf8.count <= 1024, filenameTemplate.utf8.count <= 1024,
      cdnSuffix.utf8.count <= 512, (0...1).contains(processing.quality)
    else { throw S3ImageUpload.Failure.configuration }
    _ = try exampleLink()
  }

  func exampleLink() throws -> URL {
    let ext = processing.format == .original ? "png" : processing.format.rawValue
    let example = ImageUploadEncodedImage(
      data: Data(), contentType: "image/\(ext)", fileExtension: ext)
    let validator = transport(
      credentials: ImageUploadCredentials(accessKey: "validation", secretKey: "validation"))
    let created = Date.now
    let id = UUID(uuid: (0x1a, 0x2b, 0x3c, 0x4d, 0x5e, 0x6f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    let key = try objectKey(for: example, id: id, date: created)
    return try validator.objectURLs(for: key, cdnSuffix: cdnSuffix).share
  }
}

struct ImageUploadCredentials: Codable, Equatable, Sendable {
  var accessKey = ""
  var secretKey = ""
  var sessionToken = ""
  // 同步可以修改端点或存储桶，本机凭据只对保存时的目标有效。
  private var scope: ImageUploadTarget.CredentialScope?

  var isEmpty: Bool { accessKey.isEmpty && secretKey.isEmpty && sessionToken.isEmpty }

  init(accessKey: String = "", secretKey: String = "", sessionToken: String = "") {
    self.accessKey = accessKey
    self.secretKey = secretKey
    self.sessionToken = sessionToken
  }

  static func load(for target: ImageUploadTarget) throws -> Self? {
    guard let data = try S3ImageUpload.keychainData(account: target.id.uuidString) else {
      return nil
    }
    let saved = try JSONDecoder().decode(Self.self, from: data)
    return saved.scope == target.credentialScope ? saved : nil
  }

  func save(for target: ImageUploadTarget) throws {
    if isEmpty {
      try S3ImageUpload.removeKeychain(account: target.id.uuidString)
      return
    }
    guard scope == nil || scope == target.credentialScope else {
      throw S3ImageUpload.Failure.configuration
    }
    try target.transport(credentials: self).validateConfiguration()
    var saved = self
    saved.scope = target.credentialScope
    try S3ImageUpload.updateKeychain(JSONEncoder().encode(saved), account: target.id.uuidString)
  }
}

enum ImageUploadLinkFormat: String, CaseIterable, Codable, Sendable {
  case url, markdown, custom

  var title: String {
    switch self {
    case .url: "URL"
    case .markdown: "Markdown"
    case .custom: tr("自定义格式")
    }
  }

  func render(_ link: URL, template: String) -> String {
    let address = link.absoluteString
    switch self {
    case .url: return address
    case .markdown: return "![](<\(address)>)"
    case .custom: return template.replacingOccurrences(of: "{url}", with: address)
    }
  }
}

struct ImageUploadRecord: Codable, Identifiable, Sendable {
  let id: UUID
  let targetID: UUID?
  let targetName: String
  let name: String
  let link: URL
  let date: Date
  let primaryFormat: ImageUploadLinkFormat
  let alternateFormat: ImageUploadLinkFormat
  let linkTemplate: String
  var thumbnail: Data? = nil
}

struct ImageUploadPreferences: Equatable, Sendable {
  var targetID: UUID?
  var showMenuBar = false
  var showFinderAction = false
  var shortcuts: [HotKeyAction: HotKey] = [:]
}

@MainActor @Observable final class ImageUploadLibrary {
  private static let historyLimit = 50
  private let defaults: UserDefaults
  @ObservationIgnored private(set) var snapshot = ImageUploadSyncSnapshot()
  private(set) var targets: [ImageUploadTarget] = []
  private(set) var history: [ImageUploadRecord] = []
  private(set) var preferences = ImageUploadPreferences()
  var selected: ImageUploadTarget? {
    targets.first { $0.id == preferences.targetID }
  }
  @ObservationIgnored var onPreferencesChange: (ImageUploadPreferences) -> Void = { _ in }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  func start() {
    if let data = defaults.data(forKey: "imageUpload.library"),
      let saved = try? JSONDecoder().decode(ImageUploadSyncSnapshot.self, from: data)
    {
      snapshot = saved
    }
    refresh()
  }

  func save(
    _ target: ImageUploadTarget, baseline: ImageUploadTarget?, credentials: ImageUploadCredentials?
  ) throws {
    let current = targets.first { $0.id == target.id }
    if let baseline {
      guard baseline.id == target.id, let current,
        current.credentialScope == baseline.credentialScope
      else { throw S3ImageUpload.Failure.targetChanged }
      // 用打开表单时的配置判断是否修改了目标，避免仅更新凭据时覆盖同步进来的配置。
      if target == baseline {
        try current.validate()
        try credentials?.save(for: current)
        return
      }
      guard current == baseline else { throw S3ImageUpload.Failure.targetChanged }
      guard target.credentialScope == baseline.credentialScope || credentials?.isEmpty == false
      else { throw S3ImageUpload.Failure.configuration }
    } else if current != nil || targets.count >= 32 {
      throw S3ImageUpload.Failure.configuration
    }
    var saved = target
    saved.region = target.signingRegion
    try saved.validate()
    let data = try JSONEncoder().encode(saved)
    try credentials?.save(for: saved)
    snapshot.profiles[target.id] = .init(
      revision: snapshot.profiles[target.id]?.nextRevision(at: .now) ?? .now, data: data)
    if targets.isEmpty, preferences.targetID != target.id {
      changePreferences { $0.targetID = target.id }
    } else {
      persist()
    }
  }

  func remove(_ baseline: ImageUploadTarget) throws {
    guard targets.contains(baseline) else { throw S3ImageUpload.Failure.targetChanged }
    try S3ImageUpload.removeKeychain(account: baseline.id.uuidString)
    snapshot.profiles[baseline.id] = .init(
      revision: snapshot.profiles[baseline.id]?.nextRevision(at: .now) ?? .now, data: nil)
    persist()
  }

  func changePreferences(_ change: (inout ImageUploadPreferences) -> Void) {
    var updated = preferences
    change(&updated)
    guard updated != preferences else { return }
    let revision = Date.now
    let encoder = JSONEncoder()
    // 只给修改过的字段写入新版本，避免不同 Mac 的独立修改互相覆盖。
    func store<Value: Encodable & Equatable>(
      _ key: ImageUploadSyncSnapshot.Preference, _ previous: Value, _ current: Value
    ) {
      guard previous != current, let data = try? encoder.encode(current) else { return }
      snapshot.preferences[key] = .init(
        revision: snapshot.preferences[key]?.nextRevision(at: revision) ?? revision, data: data)
    }
    store(.targetID, preferences.targetID, updated.targetID)
    store(.showMenuBar, preferences.showMenuBar, updated.showMenuBar)
    store(.showFinderAction, preferences.showFinderAction, updated.showFinderAction)
    store(
      .openImageUpload, preferences.shortcuts[.openImageUpload], updated.shortcuts[.openImageUpload]
    )
    store(
      .uploadClipboardImage, preferences.shortcuts[.uploadClipboardImage],
      updated.shortcuts[.uploadClipboardImage])
    persist()
  }

  func add(_ record: ImageUploadRecord) {
    guard let data = try? JSONEncoder().encode(record),
      data.count <= ImageUploadSync.historyItemByteLimit
    else { return }
    snapshot.history[record.id] = .init(revision: record.date, data: data)
    persist()
  }

  func applySyncedSnapshot(_ incoming: ImageUploadSyncSnapshot) {
    let merged = snapshot.merged(with: incoming)
    guard merged != snapshot else { return }
    snapshot = merged
    persist()
  }

  private func persist() {
    refresh()
    if let data = try? JSONEncoder().encode(snapshot) {
      defaults.set(data, forKey: "imageUpload.library")
    }
  }

  private func refresh() {
    let decoder = JSONDecoder()
    targets = snapshot.profiles.values.compactMap { item in
      item.data.flatMap { try? decoder.decode(ImageUploadTarget.self, from: $0) }
    }.sorted {
      let order = $0.name.localizedStandardCompare($1.name)
      return order == .orderedSame
        ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
    }
    history = Array(
      snapshot.history.values.compactMap { item in
        item.data.flatMap { try? decoder.decode(ImageUploadRecord.self, from: $0) }
      }.sorted {
        $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date > $1.date
      }.prefix(Self.historyLimit))
    let recent = Set(history.map(\.id))
    snapshot.history = snapshot.history.filter { recent.contains($0.key) }
    func value<Value: Decodable>(
      _ key: ImageUploadSyncSnapshot.Preference, as type: Value.Type = Value.self
    ) -> Value? {
      snapshot.preferences[key]?.data.flatMap { try? decoder.decode(type, from: $0) }
    }
    var saved = ImageUploadPreferences()
    saved.targetID = value(.targetID)
    saved.showMenuBar = value(.showMenuBar) ?? false
    saved.showFinderAction = value(.showFinderAction) ?? false
    saved.shortcuts[.openImageUpload] = value(.openImageUpload)
    saved.shortcuts[.uploadClipboardImage] = value(.uploadClipboardImage)
    if preferences != saved { preferences = saved }
    onPreferencesChange(saved)
  }
}
