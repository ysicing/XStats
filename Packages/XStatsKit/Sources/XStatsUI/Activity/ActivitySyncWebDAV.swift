// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import WebDAVSync

actor ActivitySyncWebDAV: ActivityCloudRetentionRepository {
  let configuration: ActivityDAVConfiguration
  private let password: String
  private let httpTransport: ActivityDAVHTTPTransport
  private let httpsSession: URLSession?
  nonisolated var supportsCloudRetention: Bool { httpsSession != nil }

  init(
    configuration: ActivityDAVConfiguration, password: String,
    httpTransport: ActivityDAVHTTPTransport = ActivityDAVHTTPTransport(),
    makeSessionConfiguration: @escaping @Sendable () -> URLSessionConfiguration = { .ephemeral }
  ) {
    self.configuration = configuration
    self.password = password
    self.httpTransport = httpTransport
    if configuration.endpoint.scheme == "https" {
      let options = makeSessionConfiguration()
      options.urlCache = nil
      options.urlCredentialStorage = nil
      options.httpCookieStorage = nil
      options.timeoutIntervalForRequest = 20
      options.timeoutIntervalForResource = 45
      httpsSession = URLSession(configuration: options)
    } else {
      httpsSession = nil
    }
  }

  deinit { httpsSession?.invalidateAndCancel() }

  private var syncRoot: URL {
    let base = configuration.directoryURL
    return directoryURL(
      ActivitySyncRemotePath.defaultRootComponents(for: base.lastPathComponent), under: base)
  }

  func list(_ directory: [String]) async throws -> Set<String> {
    try await listActivityObjects(directory).names
  }

  func listActivityObjects(_ directory: [String]) async throws -> ActivitySyncListing {
    guard ActivitySyncRemotePath.validDirectory(directory) else {
      throw ActivitySyncFailure.invalidListing
    }
    let url = directoryURL(directory, under: syncRoot)
    let response = try await request("PROPFIND", url)
    if response.status == 404 { return ActivitySyncListing() }
    try require(response.status, in: [207])
    return try ActivitySyncDAVListing.objects(in: response.data, directory: url, path: directory)
  }

  func read(_ path: [String]) async throws -> Data? {
    try await readVersioned(path)?.data
  }

  func readVersioned(_ path: [String]) async throws -> ActivitySyncVersionedObject? {
    guard ActivitySyncRemotePath.validObject(path), let name = path.last else {
      throw ActivitySyncFailure.invalidShard
    }
    let url = directoryURL(path.dropLast(), under: syncRoot).appendingPathComponent(name)
    let limit = ActivitySyncRemotePath.objectByteLimit(path)
    let response = try await request("GET", url, limit: limit)
    if response.status == 404 { return nil }
    try require(response.status, in: [200])
    guard response.data.count <= limit else { throw ActivitySyncFailure.limit }
    var date: Date?
    if path == [ActivitySyncRemotePath.marker], let header = response.dateHeader,
      header.utf8.count == 29
    {
      let format = DateFormatter()
      format.locale = Locale(identifier: "en_US_POSIX")
      format.timeZone = .gmt
      format.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss 'GMT'"
      if let parsed = format.date(from: header), format.string(from: parsed) == header {
        date = parsed
      }
    }
    return .init(data: response.data, version: response.version, serverDate: date)
  }

  func verifyRetentionSupport() async throws {
    guard supportsCloudRetention else { throw ActivitySyncFailure.conditionalWritesUnavailable }
    try Task.checkCancellation()
    let url = syncRoot.appendingPathComponent(".retention-probe-\(UUID().uuidString)")
    let sample = Data(UUID().uuidString.utf8)
    var shouldCleanUp = false
    do {
      // PUT 的结果可能在服务器写入后才丢失，传输失败时也尽力清理。
      shouldCleanUp = true
      let created = try await request("PUT", url, body: sample, creating: true)
      shouldCleanUp = [200, 201, 204].contains(created.status)
      try require(created.status, in: [200, 201, 204])
      let probe = try await request("GET", url, limit: sample.count)
      let mismatch = "\"\(UUID().uuidString)\""
      let replacement = Data(UUID().uuidString.utf8)
      guard probe.status == 200, probe.data == sample, let version = probe.version,
        try await request("PUT", url, body: replacement, expectedVersion: mismatch).status == 412,
        try await request("DELETE", url, expectedVersion: mismatch).status == 412
      else { throw ActivitySyncFailure.conditionalWritesUnavailable }
      let updated = try await request("PUT", url, body: replacement, expectedVersion: version)
      guard [200, 204].contains(updated.status) else {
        throw ActivitySyncFailure.conditionalWritesUnavailable
      }
      let current = try await request("GET", url, limit: sample.count)
      guard let currentVersion = current.version, currentVersion != version,
        current.data == replacement,
        [200, 204].contains(
          try await request("DELETE", url, expectedVersion: currentVersion).status),
        try await request("GET", url, limit: sample.count).status == 404
      else { throw ActivitySyncFailure.conditionalWritesUnavailable }
    } catch {
      if shouldCleanUp {
        // 独立任务在取消后仍能发出 DELETE，并沿用连接的请求超时。
        await Task.detached {
          _ = try? await self.request("DELETE", url)
        }.value
      }
      throw error
    }
  }

  func replaceMarker(_ data: Data, ifVersion version: String) async throws -> Bool {
    guard data.count <= ActivitySyncCipher.maximumMarkerLength else {
      throw ActivitySyncFailure.limit
    }
    let url = syncRoot.appendingPathComponent(ActivitySyncRemotePath.marker)
    let response = try await request("PUT", url, body: data, expectedVersion: version)
    if response.status == 412 || response.status == 404 { return false }
    try require(response.status, in: [200, 204])
    return true
  }

  func deleteActivityObject(_ path: [String], ifVersion version: String) async throws -> Bool {
    guard ActivitySyncRemotePath.validActivityObject(path), let name = path.last else {
      throw ActivitySyncFailure.invalidShard
    }
    let url = directoryURL(path.dropLast(), under: syncRoot).appendingPathComponent(name)
    let response = try await request("DELETE", url, expectedVersion: version)
    if response.status == 412 { return false }
    try require(response.status, in: [200, 204, 404])
    return true
  }

  func create(_ data: Data, at path: [String]) async throws -> Bool {
    try await createWithVersion(data, at: path).created
  }

  func createWithVersion(_ data: Data, at path: [String]) async throws
    -> (created: Bool, version: String?)
  {
    guard ActivitySyncRemotePath.validObject(path),
      !ActivitySyncRemotePath.validMetadataObject(path)
    else { throw ActivitySyncFailure.invalidShard }
    return try await write(data, at: path, creating: true)
  }

  func replaceMetadata(_ data: Data, at path: [String]) async throws {
    guard ActivitySyncRemotePath.validMetadataObject(path) else {
      throw ActivitySyncFailure.invalidShard
    }
    _ = try await write(data, at: path, creating: false)
  }

  func deleteMetadata(at path: [String]) async throws {
    guard ActivitySyncRemotePath.validMetadataObject(path), let name = path.last else {
      throw ActivitySyncFailure.invalidShard
    }
    let url = directoryURL(path.dropLast(), under: syncRoot).appendingPathComponent(name)
    let response = try await request("DELETE", url)
    try require(response.status, in: [200, 204, 404])
  }

  private func write(_ data: Data, at path: [String], creating: Bool) async throws
    -> (created: Bool, version: String?)
  {
    guard let name = path.last else {
      throw ActivitySyncFailure.invalidShard
    }
    guard data.count <= ActivitySyncRemotePath.objectByteLimit(path)
    else { throw ActivitySyncFailure.limit }
    let root = syncRoot
    let parent = path.dropLast()
    let destination = directoryURL(parent, under: root).appendingPathComponent(name)
    var response = try await request("PUT", destination, body: data, creating: creating)
    if response.status == 409 || response.status == 404 {
      for depth in 0...parent.count
      where depth > 0 || parent.isEmpty || root != configuration.directoryURL {
        let creation = try await request("MKCOL", directoryURL(parent.prefix(depth), under: root))
        try require(creation.status, in: [201, 405])
      }
      response = try await request("PUT", destination, body: data, creating: creating)
    }
    if creating && response.status == 412 { return (false, nil) }
    try require(response.status, in: [200, 201, 204])
    return (true, response.version)
  }

  private func directoryURL(_ path: some Sequence<String>, under root: URL) -> URL {
    path.reduce(root) { $0.appendingPathComponent($1, isDirectory: true) }
  }

  private func require(_ status: Int, in accepted: [Int]) throws {
    guard !accepted.contains(status) else { return }
    switch status {
    case 300...399: throw WebDAVError.redirect
    case 401: throw WebDAVError.unauthorized
    case 403: throw WebDAVError.forbidden
    case 404, 409: throw WebDAVError.directoryMissing
    case 423: throw WebDAVError.locked
    case 507: throw WebDAVError.insufficientStorage
    default: throw WebDAVError.http(status)
    }
  }

  private func request(
    _ method: String, _ url: URL, body: Data? = nil, creating: Bool = false,
    expectedVersion: String? = nil,
    limit: Int = ActivitySyncRemotePath.maximumBytes
  )
    async throws -> (data: Data, status: Int, version: String?, dateHeader: String?)
  {
    try Task.checkCancellation()
    var request = URLRequest(url: url)
    request.cachePolicy = .reloadIgnoringLocalCacheData
    request.httpMethod = method
    let authorization = Data("\(configuration.username):\(password)".utf8).base64EncodedString()
    request.setValue("Basic " + authorization, forHTTPHeaderField: "Authorization")
    request.httpBody = body
    if let expectedVersion {
      guard supportsCloudRetention, !creating,
        ActivitySyncDAVListing.strongVersion(expectedVersion) == expectedVersion
      else { throw ActivitySyncFailure.conditionalWritesUnavailable }
      request.setValue(expectedVersion, forHTTPHeaderField: "If-Match")
    }
    if method == "PROPFIND" {
      request.setValue("1", forHTTPHeaderField: "Depth")
      request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
      request.httpBody = Data(
        #"<propfind xmlns="DAV:"><prop><resourcetype/><getetag/></prop></propfind>"#.utf8)
    } else if method == "PUT" {
      request.setValue(
        creating ? "application/json" : "application/octet-stream",
        forHTTPHeaderField: "Content-Type")
      if creating { request.setValue("*", forHTTPHeaderField: "If-None-Match") }
    }
    guard let httpsSession else {
      let response = try await httpTransport.send(
        request, endpoint: configuration.endpoint, limit: limit)
      return (response.data, response.status, nil, nil)
    }
    let (bytes, response) = try await httpsSession.bytes(for: request, delegate: NoRedirect())
    defer { bytes.task.cancel() }
    guard let http = response as? HTTPURLResponse, http.url == url else {
      throw WebDAVError.transport
    }
    let status = http.statusCode
    let version = ActivitySyncDAVListing.strongVersion(http.value(forHTTPHeaderField: "ETag"))
    guard (method == "GET" && status == 200) || (method == "PROPFIND" && status == 207) else {
      return (Data(), status, version, nil)
    }
    guard response.expectedContentLength <= limit else { throw ActivitySyncFailure.limit }
    var data = Data()
    for try await byte in bytes {
      guard data.count < limit else { throw ActivitySyncFailure.limit }
      if data.count.isMultiple(of: 8192) { try Task.checkCancellation() }
      data.append(byte)
    }
    return (data, status, version, http.value(forHTTPHeaderField: "Date"))
  }

  final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse,
      newRequest request: URLRequest
    ) async -> URLRequest? { nil }
  }
}

/// href 仅用来提取直属子项的名称；带凭据的请求始终从已配置的根地址重新构造。
final class ActivitySyncDAVListing: NSObject, XMLParserDelegate {
  let directory: URL
  let path: [String]
  var objects = ActivitySyncListing()
  var stack: [String] = []
  var responseCount = 0
  var href = ""
  var status = ""
  var etag = ""
  var propertyStatus = ""
  var version: String?
  var multistatus = false

  init(directory: URL, path: [String]) {
    self.directory = directory
    self.path = path
  }

  static func children(in data: Data, directory: URL, path: [String]) throws -> Set<String> {
    try objects(in: data, directory: directory, path: path).names
  }

  static func objects(in data: Data, directory: URL, path: [String]) throws -> ActivitySyncListing {
    guard data.count <= 1_048_576, let xml = String(data: data, encoding: .utf8),
      !xml.utf8.contains(0), ActivitySyncRemotePath.validDirectory(path),
      !hasProhibitedDeclarations(xml)
    else { throw ActivitySyncFailure.invalidListing }
    let parser = XMLParser(data: data)
    let listing = ActivitySyncDAVListing(directory: directory, path: path)
    parser.shouldProcessNamespaces = true
    parser.shouldResolveExternalEntities = false
    parser.delegate = listing
    guard parser.parse(), listing.multistatus, listing.stack.isEmpty else {
      throw ActivitySyncFailure.invalidListing
    }
    return listing.objects
  }

  private static func hasProhibitedDeclarations(_ xml: String) -> Bool {
    // 声明只在标记上下文中生效，注释、CDATA 和处理指令可以包含同样的字面文本。
    var remaining = xml[...]
    while let markup = remaining.firstIndex(of: "<") {
      remaining = remaining[markup...]
      let closing: String?
      if remaining.hasPrefix("<!--") {
        closing = "-->"
      } else if remaining.hasPrefix("<![CDATA[") {
        closing = "]]>"
      } else if remaining.hasPrefix("<?") {
        closing = "?>"
      } else {
        closing = nil
      }
      if let closing {
        guard let end = remaining.range(of: closing) else { return true }
        remaining = remaining[end.upperBound...]
      } else {
        if remaining.hasPrefix("<!"),
          remaining.range(of: "<!DOCTYPE", options: [.anchored, .caseInsensitive]) != nil
            || remaining.range(of: "<!ENTITY", options: [.anchored, .caseInsensitive]) != nil
        {
          return true
        }
        remaining = remaining.dropFirst()
      }
    }
    return false
  }

  static func strongVersion(_ etag: String?) -> String? {
    guard let candidate = etag?.trimmingCharacters(in: .whitespacesAndNewlines),
      candidate.first == "\"", candidate.last == "\"", candidate.count >= 2,
      candidate.utf8.count <= 1024,
      candidate.utf8.dropFirst().dropLast().allSatisfy({
        $0 == 0x21 || (0x23...0x7E).contains($0) || $0 >= 0x80
      })
    else { return nil }
    return candidate
  }

  func parser(
    _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]
  ) {
    stack.append(namespaceURI == "DAV:" ? elementName : "")
    guard stack.count <= 16 else {
      parser.abortParsing()
      return
    }
    switch stack {
    case ["multistatus"]:
      multistatus = true
    case ["multistatus", "response"]:
      responseCount += 1
      if responseCount > ActivitySyncRemotePath.maximumEntries + 1 { parser.abortParsing() }
      href = ""
      status = ""
      version = nil
    case ["multistatus", "response", "propstat"]:
      etag = ""
      propertyStatus = ""
    default: break
    }
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    switch stack {
    case ["multistatus", "response", "href"]:
      href += string
      if href.utf8.count > 8192 { parser.abortParsing() }
    case ["multistatus", "response", "status"]:
      status += string
      if status.utf8.count > 256 { parser.abortParsing() }
    case ["multistatus", "response", "propstat", "prop", "getetag"]:
      etag += string
      if etag.utf8.count > 1024 { parser.abortParsing() }
    case ["multistatus", "response", "propstat", "status"]:
      propertyStatus += string
      if propertyStatus.utf8.count > 256 { parser.abortParsing() }
    default: break
    }
  }

  func parser(_ parser: XMLParser, foundCDATA data: Data) {
    guard let text = String(data: data, encoding: .utf8) else {
      parser.abortParsing()
      return
    }
    self.parser(parser, foundCharacters: text)
  }

  func parser(
    _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
    qualifiedName qName: String?
  ) {
    if stack == ["multistatus", "response", "propstat"] {
      if propertyStatus.split(separator: " ").dropFirst().first == "200",
        let candidate = Self.strongVersion(etag)
      {
        version = candidate
      }
    } else if stack == ["multistatus", "response"] {
      if !status.isEmpty {
        guard let token = status.split(separator: " ").dropFirst().first, let code = Int(token),
          (200..<300).contains(code)
        else {
          parser.abortParsing()
          return
        }
      }
      if let name = Self.child(href, of: directory, path: path) {
        objects.names.insert(name)
        objects.versions[name] = version
      }
    }
    stack.removeLast()
  }

  static func child(_ href: String, of directory: URL, path: [String]) -> String? {
    let text = href.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !text.contains("\\"),
      !text.lowercased().contains("%2f"), !text.lowercased().contains("%5c"),
      let decoded = text.removingPercentEncoding,
      !decoded.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
      let url = URL(string: text, relativeTo: directory)?.absoluteURL,
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
      let base = URLComponents(url: directory, resolvingAgainstBaseURL: true),
      let origin = ActivityDAVEndpoint(directory), ActivityDAVEndpoint(url) == origin,
      parts.query == nil, parts.fragment == nil
    else { return nil }
    let basePath = base.percentEncodedPath
    let prefix = basePath.hasSuffix("/") ? basePath : basePath + "/"
    let resolvedPath = parts.percentEncodedPath
    guard hasEncodedPrefix(resolvedPath, prefix: prefix) else { return nil }
    var childPath = String(decoding: resolvedPath.utf8.dropFirst(prefix.utf8.count), as: UTF8.self)
    if childPath.hasSuffix("/") {
      childPath.removeLast()
      guard path != [ActivitySyncRemotePath.metadata] else { return nil }
    }
    guard let name = childPath.removingPercentEncoding,
      ActivitySyncRemotePath.validChild(name, in: path)
    else { return nil }
    return name
  }

  private static func hasEncodedPrefix(_ path: String, prefix: String) -> Bool {
    guard path.utf8.count >= prefix.utf8.count else { return false }
    var escapeDigits = 0
    for (actual, expected) in zip(path.utf8, prefix.utf8) {
      if escapeDigits > 0 {
        guard (actual | 0x20) == (expected | 0x20) else { return false }
        escapeDigits -= 1
      } else {
        guard actual == expected else { return false }
        if expected == 0x25 { escapeDigits = 2 }
      }
    }
    return true
  }
}
