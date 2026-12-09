// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

enum SyncRemotePath {
  static let namespace = "XStats"
  static let marker = "dataset"
  static let metadata = "metadata"
  // 此目录沿用首个使用者（图床）的历史名称，属于不可改动的远端格式。
  // 每台设备一份快照，合并写入由 marker 守卫。
  static let guardedObjects = "image-uploads"
  static let guardedObjectSuffix = ".snapshot"
  static let maximumGuardedObjectBytes = 4 * 1024 * 1024
  static let maximumGuardedObjects = 512
  static let maximumBytes = 1_048_576
  static let maximumEntries = 2048
  static let flatDayThreshold = 256
  static let maximumMetadataBytes = 64 * 1024
  static let maximumMetadataEntries = 128

  static func validDirectory(_ path: [String]) -> Bool {
    path == [metadata] || validGuardedDirectory(path) || validShardDirectory(path)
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

  static func validShardObject(_ path: [String]) -> Bool {
    path.count >= 3 && validShardDirectory(Array(path.dropLast())) && validObject(path)
  }

  static func isPartition(_ name: String) -> Bool { isHex(name, count: 64) }

  static func validMetadataObject(_ path: [String]) -> Bool {
    path.count == 2 && path[0] == metadata && validChild(path[1], in: [metadata])
  }

  static func objectByteLimit(_ path: [String]) -> Int {
    if path == [marker] { return SyncCipher.markerLength }
    if validGuardedObject(path) { return maximumGuardedObjectBytes }
    return validMetadataObject(path) ? maximumMetadataBytes : maximumBytes
  }

  static func validGuardedDirectory(_ path: [String]) -> Bool {
    path.count == 3 && path[0] == metadata && path[1] == guardedObjects
      && isHex(path[2], count: 64)
  }

  static func validGuardedObject(_ path: [String]) -> Bool {
    path.count == 4 && validGuardedDirectory(Array(path.dropLast()))
      && validChild(path[3], in: Array(path.dropLast()))
  }

  static func validChild(_ name: String, in directory: [String]) -> Bool {
    if directory == [metadata] { return isHex(name, count: 64) }
    if validGuardedDirectory(directory) {
      return name.hasSuffix(guardedObjectSuffix)
        && isHex(String(name.dropLast(guardedObjectSuffix.count)), count: 64)
    }
    // 根目录仅报告原协议对象，保持既有分片枚举和数据集认证行为。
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
