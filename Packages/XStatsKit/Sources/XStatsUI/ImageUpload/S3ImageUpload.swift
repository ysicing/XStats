// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Foundation
import Localization
import Network
import Security

struct S3ImageUpload: Sendable {
  var endpoint = ""
  var bucket = ""
  var region = "us-east-1"
  var accessKey = ""
  var secretKey = ""
  var sessionToken = ""
  var publicBaseURL = ""
  var provider: ImageUploadProvider = .s3Compatible

  enum Failure: LocalizedError, Equatable {
    case configuration, invalidTargetName, invalidEndpoint, invalidBucket, invalidRegion
    case invalidPublicAddress, multilinePublicAddress, invalidCredentials
    case credentialsRequiredForDestinationChange
    case insecureEndpoint, insecureSessionToken, r2PublicAddress, targetChanged
    case keychain, image, size, clipboard, network
    case rejected(Int)

    var errorDescription: String? {
      switch self {
      case .configuration: tr("请检查图床配置。")
      case .invalidTargetName: tr("请填写有效的图床名称。")
      case .invalidEndpoint: tr("请输入有效的 S3 API 根地址。")
      case .invalidBucket: tr("请填写有效的存储桶名称。")
      case .invalidRegion: tr("请填写有效的签名区域。")
      case .invalidPublicAddress: tr("请填写有效的公开访问地址。")
      case .multilinePublicAddress: tr("公开访问地址只能填写一行 URL。")
      case .invalidCredentials: tr("请检查 Access Key ID、Secret Access Key 和会话令牌。")
      case .credentialsRequiredForDestinationChange:
        tr("上传地址或存储桶已更改，请重新配置本机凭据。")
      case .insecureEndpoint: tr("HTTP 上传仅支持本机回环地址和 MinIO / RustFS 的内网 IPv4 地址。")
      case .insecureSessionToken: tr("会话令牌需要 HTTPS 上传地址。")
      case .r2PublicAddress: tr("R2 上传目标需要有效的公开访问地址。")
      case .targetChanged: tr("上传目标设置已更改，请重试。")
      case .keychain: tr("无法读取或保存图床配置，请检查钥匙串访问权限。")
      case .image: tr("无法读取此图片。")
      case .size: tr("图片须小于或等于 20 MB。")
      case .clipboard: tr("剪贴板中没有图片。")
      case .network: tr("上传失败，请检查网络和图床配置。")
      case .rejected(let status): tr("图床拒绝上传（HTTP \(status)）。")
      }
    }
  }

  var isValid: Bool {
    (try? validateConfiguration()) != nil
  }

  func validateConfiguration() throws {
    _ = try validatedURLs()
  }

  var requiresPublicBaseURL: Bool {
    provider == .r2 || Self.isR2APIEndpoint(endpoint)
  }

  static func normalizedPublicAddress(_ value: String) throws -> String {
    let address = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard address.rangeOfCharacter(from: .newlines) == nil else {
      throw Failure.multilinePublicAddress
    }
    return address
  }

  private func validatedURLs() throws -> (endpoint: URLComponents, publicBase: URLComponents?) {
    guard let endpoint = Self.webURL(endpoint, allowPath: false), let host = endpoint.host else {
      throw Failure.invalidEndpoint
    }
    guard bucket.utf8.count <= 63, Self.isIdentifier(bucket) else { throw Failure.invalidBucket }
    guard Self.isIdentifier(provider.signingRegion(region)) else { throw Failure.invalidRegion }
    guard isValidAccessKey, !secretKey.isEmpty,
      sessionToken.utf8.allSatisfy({ (33...126).contains($0) })
    else { throw Failure.invalidCredentials }

    if endpoint.scheme == "http", !Self.isLoopback(host) {
      guard provider == .minio, Self.isPrivateIPv4(host) else { throw Failure.insecureEndpoint }
      // 无法判断内网 IPv4 的实际链路是否加密，避免在其中发送可复用的会话令牌。
      guard sessionToken.isEmpty else { throw Failure.insecureSessionToken }
    }

    let publicAddress = try Self.normalizedPublicAddress(publicBaseURL)
    let publicBase = Self.webURL(publicAddress, allowPath: true).flatMap { url in
      url.scheme == "https" || url.host.map(Self.isLoopback) == true ? url : nil
    }
    if requiresPublicBaseURL {
      guard publicBase != nil, !Self.isR2APIEndpoint(publicAddress)
      else { throw Failure.r2PublicAddress }
    } else if !publicAddress.isEmpty && publicBase == nil {
      throw Failure.invalidPublicAddress
    }
    return (endpoint, publicBase)
  }

  private var isValidAccessKey: Bool {
    guard provider == .minio else { return Self.isIdentifier(accessKey) }
    // MinIO 的 SigV4 解析允许 Access Key ID 含斜线，同时保留认证头的分隔符。
    return !accessKey.isEmpty
      && accessKey.utf8.allSatisfy {
        (33...126).contains($0) && $0 != UInt8(ascii: ",") && $0 != UInt8(ascii: "=")
      }
  }

  static func isR2APIEndpoint(_ address: String) -> Bool {
    let host =
      URLComponents(string: address)?.host?.lowercased()
      .trimmingCharacters(in: CharacterSet(charactersIn: ".")) ?? ""
    return host == "r2.cloudflarestorage.com" || host.hasSuffix(".r2.cloudflarestorage.com")
  }

  private static func isLoopback(_ host: String) -> Bool {
    ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host)
  }

  private static func isPrivateIPv4(_ host: String) -> Bool {
    guard let address = IPv4Address(host) else { return false }
    let octets = address.rawValue
    guard octets.map(String.init).joined(separator: ".") == host else { return false }
    // RFC 1918 局域网地址和 Tailscale 默认使用的 100.64.0.0/10。范围与 App 的 ATS 例外一致。
    return octets[0] == 10
      || (octets[0] == 172 && (16...31).contains(octets[1]))
      || (octets[0] == 192 && octets[1] == 168)
      || (octets[0] == 100 && (64...127).contains(octets[1]))
  }

  private static func isIdentifier(_ value: String) -> Bool {
    !value.isEmpty
      && value.utf8.allSatisfy {
        (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
          || $0 == 45 || $0 == 46 || $0 == 95
      } && value != "." && value != ".."
  }

  private static func webURL(_ value: String, allowPath: Bool) -> URLComponents? {
    guard var components = URLComponents(string: value),
      let host = components.host?.lowercased(), !host.isEmpty,
      components.user == nil, components.password == nil, components.query == nil,
      components.fragment == nil, components.url != nil,
      components.port.map({ (1...65_535).contains($0) }) ?? true,
      allowPath || components.percentEncodedPath.isEmpty || components.percentEncodedPath == "/"
    else { return nil }
    let scheme = components.scheme?.lowercased()
    guard scheme == "https" || scheme == "http" else { return nil }
    components.scheme = scheme
    components.host = host
    if components.port == (scheme == "https" ? 443 : 80) { components.port = nil }
    return components
  }

  private static func keychainQuery(service: String, account: String?) -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
    ]
    query[kSecAttrAccount as String] = account
    return query
  }

  static func keychainData(service: String, account: String) throws -> Data? {
    var query = keychainQuery(service: service, account: account)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = result as? Data else { throw Failure.keychain }
    return data
  }

  static func keychainItemIsMissing(service: String, account: String) -> Bool {
    var query = keychainQuery(service: service, account: account)
    // 列表只检查条目是否存在，避免读取密钥或触发凭据访问授权。
    query[kSecReturnAttributes as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var attributes: CFTypeRef?
    return SecItemCopyMatching(query as CFDictionary, &attributes) == errSecItemNotFound
  }

  static func updateKeychain(_ data: Data, service: String, account: String) throws {
    var query = keychainQuery(service: service, account: account)
    let attributes = [kSecValueData as String: data]
    let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if status == errSecSuccess { return }
    guard status == errSecItemNotFound else { throw Failure.keychain }
    query[kSecValueData as String] = data
    guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else { throw Failure.keychain }
  }

  static func removeKeychain(service: String, account: String? = nil) throws {
    let status = SecItemDelete(keychainQuery(service: service, account: account) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain }
  }

  static func encodedObjectPath(_ key: String) throws -> String {
    let segments = key.split(separator: "/", omittingEmptySubsequences: false)
    let unreserved = CharacterSet(
      charactersIn:
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    guard key.utf8.count <= 1024,
      !key.unicodeScalars.contains(where: {
        CharacterSet.controlCharacters.contains($0)
      }), segments.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
    else { throw Failure.configuration }
    return try segments.map { segment in
      guard let encoded = segment.addingPercentEncoding(withAllowedCharacters: unreserved)
      else { throw Failure.configuration }
      return encoded
    }.joined(separator: "/")
  }

  func objectURLs(for key: String, cdnSuffix: String) throws -> (
    upload: URL, share: URL, path: String
  ) {
    let (endpoint, publicBase) = try validatedURLs()
    var target = endpoint
    // S3 签名对路径逐段编码，也不能将对象键中的斜线合并或二次编码。
    let encodedKey = try Self.encodedObjectPath(key)
    target.percentEncodedPath = "/\(bucket)/\(encodedKey)"
    var publicTarget = target
    if var base = publicBase {
      if base.percentEncodedPath.hasSuffix("/") { base.percentEncodedPath.removeLast() }
      // MinIO 的公开域名根路径沿用 S3 访问路径，显式路径则视为已映射到桶根目录。
      if provider == .minio, base.percentEncodedPath.isEmpty {
        base.percentEncodedPath = target.percentEncodedPath
      } else {
        base.percentEncodedPath += "/\(encodedKey)"
      }
      publicTarget = base
    }
    guard let url = target.url, let publicURL = publicTarget.url,
      let link = URL(string: publicURL.absoluteString + cdnSuffix), link.fragment == nil
    else { throw Failure.configuration }
    return (url, link, target.percentEncodedPath)
  }

  func request(
    for key: String, contentType: String, data: Data, date: Date, cdnSuffix: String = "",
    preventsOverwrite: Bool = false
  ) throws -> (URLRequest, URL) {
    let (url, link, path) = try objectURLs(for: key, cdnSuffix: cdnSuffix)
    guard let host = url.host else { throw Failure.configuration }
    let timestamp = DateFormatter()
    timestamp.locale = Locale(identifier: "en_US_POSIX")
    timestamp.timeZone = TimeZone(secondsFromGMT: 0)
    timestamp.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
    let instant = timestamp.string(from: date)
    let day = String(instant.prefix(8))
    let digest = Self.hex(SHA256.hash(data: data))
    let authorityHost = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
    let authority = url.port.map { "\(authorityHost):\($0)" } ?? authorityHost
    var headers = ["host": authority, "x-amz-content-sha256": digest, "x-amz-date": instant]
    if !sessionToken.isEmpty { headers["x-amz-security-token"] = sessionToken }
    if preventsOverwrite { headers["if-none-match"] = "*" }
    let headerNames = headers.keys.sorted()
    let signedHeaders = headerNames.joined(separator: ";")
    let canonicalHeaders = headerNames.map { "\($0):\(headers[$0, default: ""])\n" }.joined()
    let canonical = ["PUT", path, "", canonicalHeaders, signedHeaders, digest]
      .joined(separator: "\n")
    let region = provider.signingRegion(region)
    let scope = "\(day)/\(region)/s3/aws4_request"
    let stringToSign = [
      "AWS4-HMAC-SHA256", instant, scope, Self.hex(SHA256.hash(data: Data(canonical.utf8))),
    ].joined(separator: "\n")
    let signingKey = [day, region, "s3", "aws4_request"].reduce(Data("AWS4\(secretKey)".utf8)) {
      Self.hmac($0, $1)
    }
    let signature = Self.hex(Self.hmac(signingKey, stringToSign))
    var request = URLRequest(url: url)
    request.httpMethod = "PUT"
    for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
    request.setValue(contentType, forHTTPHeaderField: "Content-Type")
    request.setValue(
      "AWS4-HMAC-SHA256 Credential=\(accessKey)/\(scope), SignedHeaders=\(signedHeaders), Signature=\(signature)",
      forHTTPHeaderField: "Authorization")
    return (request, link)
  }

  @concurrent
  func upload(
    key: String, contentType: String, data: Data, cdnSuffix: String = "",
    preventsOverwrite: Bool = false, progress: @escaping @Sendable (Double) -> Void
  ) async throws -> URL {
    var (request, link) = try request(
      for: key, contentType: contentType, data: data, date: .now, cdnSuffix: cdnSuffix,
      preventsOverwrite: preventsOverwrite)
    request.httpBody = data
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpShouldSetCookies = false
    configuration.timeoutIntervalForRequest = 30
    configuration.timeoutIntervalForResource = 120
    let delegate = S3UploadDelegate(progress: progress)
    let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    try Task.checkCancellation()
    // PUT 只需要状态码；不读取或记录服务端正文。
    let (_, response) = try await session.bytes(for: request)
    try Task.checkCancellation()
    guard let response = response as? HTTPURLResponse else { throw Failure.network }
    guard (200..<300).contains(response.statusCode) else {
      throw Failure.rejected(response.statusCode)
    }
    return link
  }

  private static func hmac(_ key: Data, _ message: String) -> Data {
    Data(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: key)))
  }

  private static func hex(_ bytes: some Sequence<UInt8>) -> String {
    bytes.map { String(format: "%02x", $0) }.joined()
  }
}

private final class S3UploadDelegate: NSObject, URLSessionTaskDelegate, Sendable {
  let progress: @Sendable (Double) -> Void

  init(progress: @escaping @Sendable (Double) -> Void) { self.progress = progress }

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    // 含签名的请求及图片只发往用户当前选择的端点。
    completionHandler(nil)
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
    totalBytesSent: Int64, totalBytesExpectedToSend: Int64
  ) {
    guard totalBytesExpectedToSend > 0 else { return }
    progress(min(1, Double(totalBytesSent) / Double(totalBytesExpectedToSend)))
  }
}
