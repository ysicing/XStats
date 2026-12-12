// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import CryptoKit
import Localization
import OSLog

enum ImageUploadProvider: String, CaseIterable, Codable, Sendable {
  case minio
  case r2
  case s3Compatible

  static let defaultSigningRegion = "us-east-1"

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
    if self == .r2 { return "auto" }
    return configuredRegion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      ? Self.defaultSigningRegion : configuredRegion
  }
}

struct ImageUploadTarget: Codable, Equatable, Identifiable, Sendable {
  enum DateGrouping: String, Codable, Sendable {
    case yearMonth, yearMonthDay

    fileprivate var pathFormat: String {
      switch self {
      case .yearMonth: "yyyy/MM"
      case .yearMonthDay: "yyyy/MM/dd"
      }
    }
  }

  var id = UUID()
  var name = ""
  var provider = ImageUploadProvider.minio
  var endpoint = ""
  var bucket = ""
  var region = ImageUploadProvider.defaultSigningRegion
  var publicBaseURL = ""
  var directory = ""
  var dateGrouping: DateGrouping?
  var filenameTemplate = "{shortid}"
  var cdnSuffix = ""
  var processing = ImageUploadProcessingOptions()
  // 保存上传成功后使用的默认复制格式。
  var primaryLink = ImageUploadLinkFormat.markdown
  var visibleLinkFormats: [ImageUploadLinkFormat]?

  struct CredentialScope: Codable, Equatable, Sendable {
    let endpoint: String
    let bucket: String

    var keychainAccount: String {
      SHA256.hash(data: Data("\(endpoint.utf8.count):\(endpoint)\(bucket)".utf8))
        .map { String(format: "%02x", $0) }.joined()
    }
  }

  var credentialScope: CredentialScope {
    CredentialScope(endpoint: endpoint, bucket: bucket)
  }

  fileprivate var credentialService: String { Self.credentialService(for: id) }

  fileprivate static func credentialService(for id: UUID) -> String {
    "work.12306.xstats.image-upload." + id.uuidString
  }

  var signingRegion: String { provider.signingRegion(region) }

  var displayedLinkFormats: [ImageUploadLinkFormat] {
    ImageUploadLinkFormat.displayedFormats(visibleLinkFormats)
  }

  var defaultCopyFormat: ImageUploadLinkFormat? {
    get {
      let formats = displayedLinkFormats
      return formats.contains(primaryLink) ? primaryLink : formats.first
    }
    set {
      if let newValue, displayedLinkFormats.contains(newValue) { primaryLink = newValue }
    }
  }

  mutating func setLinkFormat(_ format: ImageUploadLinkFormat, visible: Bool) {
    let displayed = displayedLinkFormats
    let formats = ImageUploadLinkFormat.allCases.filter {
      $0 == format ? visible : displayed.contains($0)
    }
    visibleLinkFormats = formats == ImageUploadLinkFormat.allCases ? nil : formats
    if let defaultCopyFormat { primaryLink = defaultCopyFormat }
  }

  func transport(credentials: ImageUploadCredentials) -> S3ImageUpload {
    S3ImageUpload(
      endpoint: endpoint, bucket: bucket, region: region, accessKey: credentials.accessKey,
      secretKey: credentials.secretKey, sessionToken: credentials.sessionToken,
      publicBaseURL: publicBaseURL, provider: provider)
  }

  func objectKey(for image: ImageUploadEncodedImage, id: UUID, date: Date) throws -> String {
    let directory = directory.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let filename = filenameTemplate.isEmpty ? "{shortid}" : filenameTemplate
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    let timestamp = formatter.string(from: date)
    var components = directory.isEmpty ? [] : [directory]
    if let dateGrouping {
      formatter.dateFormat = dateGrouping.pathFormat
      components.append(formatter.string(from: date))
    }
    components.append(filename)
    let template = components.joined(separator: "/")
    var key = template.replacingOccurrences(
      of: "{shortid}",
      with: String(id.uuidString.replacingOccurrences(of: "-", with: "").prefix(12)).lowercased()
    ).replacingOccurrences(of: "{timestamp}", with: timestamp)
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
    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.utf8.count <= 200
    else { throw S3ImageUpload.Failure.invalidTargetName }
    guard endpoint.utf8.count <= 1024, publicBaseURL.utf8.count <= 2048,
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

  @concurrent static func fetch(for target: ImageUploadTarget) async throws -> Self? {
    try Task.checkCancellation()
    return try load(for: target)
  }

  static func load(for target: ImageUploadTarget) throws -> Self? {
    guard
      let data = try S3ImageUpload.keychainData(
        service: target.credentialService, account: target.credentialScope.keychainAccount)
    else {
      return nil
    }
    let saved = try JSONDecoder().decode(Self.self, from: data)
    return saved.scope == target.credentialScope ? saved : nil
  }

  static func isMissing(for target: ImageUploadTarget) -> Bool {
    S3ImageUpload.keychainItemIsMissing(
      service: target.credentialService, account: target.credentialScope.keychainAccount)
  }

  func save(for target: ImageUploadTarget) throws {
    if isEmpty {
      try S3ImageUpload.removeKeychain(
        service: target.credentialService, account: target.credentialScope.keychainAccount)
      return
    }
    guard scope == nil || scope == target.credentialScope else {
      throw S3ImageUpload.Failure.configuration
    }
    try target.transport(credentials: self).validateConfiguration()
    var saved = self
    saved.scope = target.credentialScope
    try S3ImageUpload.updateKeychain(
      JSONEncoder().encode(saved), service: target.credentialService,
      account: target.credentialScope.keychainAccount)
  }
}

enum ImageUploadLinkFormat: String, CaseIterable, Codable, Sendable {
  case url, html, markdown, bbcode

  static func displayedFormats(_ selection: [Self]?) -> [Self] {
    guard let selection else { return allCases }
    return allCases.filter(selection.contains)
  }

  var title: String {
    switch self {
    case .url: "URL"
    case .html: "HTML"
    case .markdown: "Markdown"
    case .bbcode: "BBCode"
    }
  }

  func render(_ link: URL) -> String {
    let address = link.absoluteString
    switch self {
    case .url: return address
    case .html:
      let escaped = address.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "\"", with: "&quot;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
      return "<img src=\"\(escaped)\" alt=\"\">"
    case .markdown: return "![](<\(address)>)"
    case .bbcode: return "[img]\(address)[/img]"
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
  var visibleLinkFormats: [ImageUploadLinkFormat]?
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
  private static let logger = Logger(subsystem: Log.subsystem, category: "image-upload")
  private let defaults: UserDefaults
  @ObservationIgnored private(set) var credentialVersions: [UUID: UUID] = [:]
  private let writeCredentials: (ImageUploadCredentials, ImageUploadTarget) throws -> Void
  private let removeCredentials: (String, String?) throws -> Void
  @ObservationIgnored private(set) var datasetID: String?
  @ObservationIgnored private var firstDatasetID: String?
  @ObservationIgnored private(set) var snapshot = ImageUploadSyncSnapshot()
  private(set) var targets: [ImageUploadTarget] = []
  private(set) var history: [ImageUploadRecord] = []
  private(set) var preferences = ImageUploadPreferences()
  var selected: ImageUploadTarget? {
    targets.first { $0.id == preferences.targetID }
  }
  func isCurrentSelection(_ target: ImageUploadTarget?, dataset: String?) -> Bool {
    dataset == datasetID && target == selected
  }

  @ObservationIgnored var onPreferencesChange: (ImageUploadPreferences) -> Void = { _ in }

  init(
    defaults: UserDefaults = .standard,
    saveCredentials: @escaping (ImageUploadCredentials, ImageUploadTarget) throws -> Void = {
      try $0.save(for: $1)
    },
    removeCredentials: @escaping (String, String?) throws -> Void = S3ImageUpload.removeKeychain
  ) {
    self.defaults = defaults
    self.writeCredentials = saveCredentials
    self.removeCredentials = removeCredentials
  }

  func start() {
    datasetID = defaults.string(forKey: "imageUpload.dataset")
    snapshot = readSnapshot()
    refresh()
  }

  func snapshot(for dataset: String) -> ImageUploadSyncSnapshot {
    guard datasetID != dataset else { return snapshot }
    let firstDataset = datasetID == nil
    datasetID = dataset
    // 首次同步可发布本机数据。更换恢复密钥后只读取新数据集对应的副本。
    if firstDataset {
      firstDatasetID = dataset
    } else {
      snapshot = readSnapshot()
    }
    if persist() {
      defaults.set(dataset, forKey: "imageUpload.dataset")
      if firstDataset {
        defaults.removeObject(forKey: Self.snapshotKey(for: nil))
      }
    }
    return snapshot
  }

  private var snapshotKey: String {
    Self.snapshotKey(for: datasetID)
  }

  private static func snapshotKey(for dataset: String?) -> String {
    dataset.map { "imageUpload.library." + $0 } ?? "imageUpload.library"
  }

  private func readSnapshot(key: String? = nil) -> ImageUploadSyncSnapshot {
    guard let data = defaults.data(forKey: key ?? snapshotKey),
      let saved = try? JSONDecoder().decode(ImageUploadSyncSnapshot.self, from: data)
    else { return .init() }
    return saved
  }

  private func saveCredentials(_ credentials: ImageUploadCredentials, _ target: ImageUploadTarget)
    throws
  {
    try writeCredentials(credentials, target)
    // 单独更新或清空凭据不会改变目标配置，也要使在途读取失效。
    credentialVersions[target.id] = UUID()
  }

  func save(
    _ draft: ImageUploadTarget, baseline: ImageUploadTarget?, credentials: ImageUploadCredentials?
  ) throws {
    var target = draft
    target.publicBaseURL = try S3ImageUpload.normalizedPublicAddress(draft.publicBaseURL)
    let current = targets.first { $0.id == target.id }
    if let baseline {
      guard baseline.id == target.id, let current,
        current.credentialScope == baseline.credentialScope
      else { throw S3ImageUpload.Failure.targetChanged }
      // 用打开表单时的配置判断是否修改了目标，避免仅更新凭据时覆盖同步进来的配置。
      if target == baseline {
        try current.validate()
        if let credentials { try saveCredentials(credentials, current) }
        return
      }
      guard current == baseline else { throw S3ImageUpload.Failure.targetChanged }
      guard target.credentialScope == baseline.credentialScope || credentials?.isEmpty == false
      else { throw S3ImageUpload.Failure.credentialsRequiredForDestinationChange }
    } else if current != nil || targets.count >= 32 {
      throw S3ImageUpload.Failure.configuration
    }
    var saved = target
    saved.region = target.signingRegion
    try saved.validate()
    let data = try JSONEncoder().encode(saved)
    if let credentials { try saveCredentials(credentials, saved) }
    snapshot.profiles[target.id] = .init(
      revision: snapshot.profiles[target.id]?.nextRevision(at: .now) ?? .now, data: data)
    if targets.isEmpty, preferences.targetID != target.id {
      changePreferences { $0.targetID = target.id }
      return
    }
    // 新凭据和新目标都已保存后才能清理旧账户。
    guard persist(), let baseline, baseline.credentialScope != saved.credentialScope else {
      return
    }
    do {
      try removeCredentials(saved.credentialService, baseline.credentialScope.keychainAccount)
    } catch {
      Self.logger.error("Unable to remove credentials for previous image upload destination")
    }
  }

  func remove(_ baseline: ImageUploadTarget) throws {
    guard targets.contains(baseline) else { throw S3ImageUpload.Failure.targetChanged }
    try removeCredentials(baseline.credentialService, nil)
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

  func add(_ record: ImageUploadRecord, in sourceDataset: String?) {
    guard let data = try? JSONEncoder().encode(record),
      data.count <= ImageUploadSync.historyItemByteLimit
    else { return }
    let owner = sourceDataset ?? firstDatasetID
    let item = ImageUploadSyncSnapshot.Item(revision: record.date, data: data)
    // 请求发出后可能切换恢复密钥。历史记录仍归发起上传的库。
    if owner != datasetID {
      let key = Self.snapshotKey(for: owner)
      let updated = readSnapshot(key: key).merged(with: .init(history: [record.id: item]))
      if let encoded = try? JSONEncoder().encode(updated) { defaults.set(encoded, forKey: key) }
      return
    }
    snapshot.history[record.id] = item
    persist()
  }

  func displayedLinkFormats(for record: ImageUploadRecord) -> [ImageUploadLinkFormat] {
    if let target = targets.first(where: { $0.id == record.targetID }) {
      return target.displayedLinkFormats
    }
    return ImageUploadLinkFormat.displayedFormats(record.visibleLinkFormats)
  }

  func applySyncedSnapshot(_ incoming: ImageUploadSyncSnapshot) {
    guard incoming != snapshot else { return }
    let merged = snapshot.merged(with: incoming)
    guard merged != snapshot else { return }
    // 只清理合并后实际删除的本机目标，避免旧删除标记影响较新的配置。
    for (id, item) in snapshot.profiles where item.data != nil && merged.profiles[id]?.data == nil {
      do {
        try removeCredentials(ImageUploadTarget.credentialService(for: id), nil)
      } catch {
        Self.logger.error("Unable to remove credentials for deleted image upload target")
      }
    }
    snapshot = merged
    persist()
  }

  @discardableResult
  private func persist() -> Bool {
    refresh()
    guard let data = try? JSONEncoder().encode(snapshot) else { return false }
    defaults.set(data, forKey: snapshotKey)
    return true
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
    credentialVersions = credentialVersions.filter { snapshot.profiles[$0.key]?.data != nil }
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
