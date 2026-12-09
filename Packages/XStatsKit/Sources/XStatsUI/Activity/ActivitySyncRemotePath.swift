// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

enum ActivitySyncRemotePath {
  static let namespace = "XStats"
  static let marker = "dataset"
  static let metadata = "metadata"
  static let imageUploads = "image-uploads"
  static let imageUploadSuffix = ".snapshot"
  static let maximumImageUploadBytes = 4 * 1024 * 1024
  static let maximumImageUploadEntries = 512
  static let maximumBytes = 1_048_576
  static let maximumEntries = 2048
  static let flatDayThreshold = 256
  static let maximumMetadataBytes = 64 * 1024
  static let maximumMetadataEntries = 128

  static func validDirectory(_ path: [String]) -> Bool {
    path == [metadata] || validImageUploadDirectory(path) || validShardDirectory(path)
  }

  static func validShardDirectory(_ path: [String]) -> Bool {
    path.count <= 3 && path.prefix(2).allSatisfy { isHex($0, count: 48) }
      && (path.count < 3 || isHex(path[2], count: 64))
  }

  static func validObject(_ path: [String]) -> Bool {
    switch path.count {
    case 1: return path[0] == marker
    case 2: return validMetadataObject(path)
    case 3, 4: return validChild(path.last!, in: Array(path.dropLast())) && !validDirectory(path)
    default: return false
    }
  }

  static func validActivityObject(_ path: [String]) -> Bool {
    path.count >= 3 && validShardDirectory(Array(path.dropLast())) && validObject(path)
  }

  static func isPartition(_ name: String) -> Bool { isHex(name, count: 64) }

  static func validMetadataObject(_ path: [String]) -> Bool {
    path.count == 2 && path[0] == metadata && validChild(path[1], in: [metadata])
  }

  static func objectByteLimit(_ path: [String]) -> Int {
    if path == [marker] { return ActivitySyncCipher.markerLength }
    if validImageUploadObject(path) { return maximumImageUploadBytes }
    return validMetadataObject(path) ? maximumMetadataBytes : maximumBytes
  }

  static func validImageUploadDirectory(_ path: [String]) -> Bool {
    path.count == 3 && path[0] == metadata && path[1] == imageUploads
      && isHex(path[2], count: 64)
  }

  static func validImageUploadObject(_ path: [String]) -> Bool {
    path.count == 4 && validImageUploadDirectory(Array(path.dropLast()))
      && validChild(path[3], in: Array(path.dropLast()))
  }

  static func validChild(_ name: String, in directory: [String]) -> Bool {
    if directory == [metadata] { return isHex(name, count: 64) }
    if validImageUploadDirectory(directory) {
      guard name.hasSuffix(imageUploadSuffix),
        let id = UUID(uuidString: String(name.dropLast(imageUploadSuffix.count)))
      else { return false }
      return name == id.uuidString.lowercased() + imageUploadSuffix
    }
    // 根目录仅报告原协议对象，保持活动分片枚举和现有数据集认证行为。
    guard validShardDirectory(directory) else { return false }
    switch directory.count {
    case 0: return name == marker || name == metadata || isHex(name, count: 48)
    case 1: return isHex(name, count: 48)
    case 2: return isHex(name, count: 128) || isPartition(name)
    case 3: return isHex(name, count: 128)
    default: return false
    }
  }

  private static func isHex(_ name: String, count: Int) -> Bool {
    name.utf8.prefix(count + 1).count == count
      && name.utf8.allSatisfy {
        (48...57).contains($0) || (97...102).contains($0)
      }
  }
}
