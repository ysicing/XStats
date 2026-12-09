// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Foundation

struct SyncCipher: Sendable {
  static let overhead = 28
  private static let datasetLength = 32
  static let markerLength = datasetLength + overhead
  private static let markerContext = Data("XStats.Activity.v2/dataset".utf8)
  private let datasetIdentity: Data
  private let markerKey: SymmetricKey
  let encryptionKey: SymmetricKey
  private let metadataKey: SymmetricKey
  private let nameKey: SymmetricKey

  init(key: SymmetricKey) {
    // 两台设备可在离线目录独立初始化。同一恢复密钥必须始终产生同一数据集身份。
    let identity = Self.derive(key, salt: Data(), info: "XStats.Activity.v2/dataset-identity")
      .withUnsafeBytes { Data($0) }
    datasetIdentity = identity
    markerKey = Self.derive(key, salt: Data(), info: "XStats.Activity.v2/marker")
    encryptionKey = Self.derive(key, salt: identity, info: "XStats.Activity.v2/payload")
    metadataKey = Self.derive(key, salt: identity, info: "XStats.Activity.v2/metadata")
    nameKey = Self.derive(key, salt: identity, info: "XStats.Activity.v2/name")
  }

  func makeMarker() throws -> Data {
    try Self.seal(datasetIdentity, key: markerKey, context: Self.markerContext)
  }

  @discardableResult
  func authenticateMarker(_ bytes: Data) throws -> String {
    guard bytes.count == Self.markerLength,
      try Self.open(bytes, key: markerKey, context: Self.markerContext) == datasetIdentity
    else { throw SyncFailure.authenticationFailed }
    return Self.checksum(datasetIdentity)
  }

  func metadataPath(for device: UUID) throws -> [String] {
    let directory = [SyncRemotePath.metadata]
    let bytes = withUnsafeBytes(of: device.uuid) { Data($0) }
    let name = try wrap(bytes, tag: 4, length: 24, parent: directory)
    return directory + [name]
  }

  func sealMetadata(_ plaintext: Data, at path: [String]) throws -> Data {
    guard SyncRemotePath.validMetadataObject(path) else {
      throw SyncFailure.invalidListing
    }
    guard plaintext.count <= SyncRemotePath.maximumMetadataBytes - Self.overhead else {
      throw SyncFailure.limit
    }
    return try Self.seal(plaintext, key: metadataKey, context: metadataContext(for: path))
  }

  func openMetadata(_ ciphertext: Data, at path: [String]) throws -> (device: UUID, data: Data) {
    guard SyncRemotePath.validMetadataObject(path) else {
      throw SyncFailure.invalidListing
    }
    guard ciphertext.count <= SyncRemotePath.maximumMetadataBytes else {
      throw SyncFailure.limit
    }
    let owner = try unwrap(path[1], tag: 4, length: 16, parent: [SyncRemotePath.metadata])
    let plaintext = try Self.open(ciphertext, key: metadataKey, context: metadataContext(for: path))
    return (Self.device(from: owner), plaintext)
  }

  private func metadataContext(for path: [String]) -> Data {
    Data(("XStats.Activity.v2/" + path.joined(separator: "/")).utf8)
  }

  static func device(from bytes: Data) -> UUID {
    UUID(
      uuid: (
        bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
        bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
      ))
  }

  // RFC 3394 的封装结果可逆且确定。域标签、定长填充和父目录派生密钥绑定对象位置。
  func wrap(_ bytes: Data, tag: UInt8, length: Int, parent: [String]) throws -> String {
    var padded = Data([tag])
    padded.append(bytes)
    padded.append(Data(count: length - padded.count))
    let wrapped = try AES.KeyWrap.wrap(SymmetricKey(data: padded), using: wrappingKey(for: parent))
    return Self.hex(wrapped)
  }

  func unwrap(_ name: String, tag: UInt8, length: Int, parent: [String]) throws -> Data {
    guard SyncRemotePath.validChild(name, in: parent),
      name != SyncRemotePath.marker,
      let wrapped = Self.unhex(name)
    else { throw SyncFailure.invalidListing }
    let padded: Data
    do {
      let unwrapped = try AES.KeyWrap.unwrap(wrapped, using: wrappingKey(for: parent))
      padded = unwrapped.withUnsafeBytes { Data($0) }
    } catch {
      throw SyncFailure.authenticationFailed
    }
    guard padded.count > length, padded.first == tag,
      padded.dropFirst(length + 1).allSatisfy({ $0 == 0 })
    else { throw SyncFailure.authenticationFailed }
    return Data(padded.dropFirst().prefix(length))
  }

  private func wrappingKey(for parent: [String]) -> SymmetricKey {
    Self.derive(
      nameKey, salt: Data(), info: "XStats.Activity.v2/directory/" + parent.joined(separator: "/"))
  }

  static func derive(_ key: SymmetricKey, salt: Data, info: String) -> SymmetricKey {
    HKDF<SHA256>.deriveKey(
      inputKeyMaterial: key, salt: salt, info: Data(info.utf8), outputByteCount: 32)
  }

  static func seal(_ data: Data, key: SymmetricKey, context: Data) throws -> Data {
    // CryptoKit 在省略 nonce 时生成随机的 96 位 nonce，并将它与密文和认证标签一起编码。
    guard let combined = try AES.GCM.seal(data, using: key, authenticating: context).combined
    else { throw SyncFailure.authenticationFailed }
    return combined
  }

  static func open(_ data: Data, key: SymmetricKey, context: Data) throws -> Data {
    do {
      return try AES.GCM.open(
        AES.GCM.SealedBox(combined: data), using: key, authenticating: context)
    } catch {
      throw SyncFailure.authenticationFailed
    }
  }

  static func checksum(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  static func hex(_ bytes: Data) -> String {
    let alphabet = Array("0123456789abcdef".utf8)
    return String(
      decoding: bytes.flatMap { [alphabet[Int($0 >> 4)], alphabet[Int($0 & 15)]] }, as: UTF8.self)
  }

  static func unhex(_ text: String) -> Data? {
    var result = Data()
    var high: UInt8?
    for byte in text.utf8 {
      let value: UInt8
      switch byte {
      case 48...57: value = byte - 48
      case 97...102: value = byte - 87
      default: return nil
      }
      if let upper = high {
        result.append((upper << 4) | value)
        high = nil
      } else {
        high = value
      }
    }
    return high == nil ? result : nil
  }
}
