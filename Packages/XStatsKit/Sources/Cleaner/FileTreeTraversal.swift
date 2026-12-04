// SPDX-License-Identifier: AGPL-3.0-or-later

import Darwin
import Foundation

/// 以物理路径只读遍历，符号链接和子挂载点只作为条目出现。各调用方决定如何处理无法读取的条目。
/// `fts_read` 进入目录时会先读取该目录的全部直接子项。预算与取消检查只能在回调之间生效，
/// 无法中断这一步，单个子项密集的目录可能暂时超出预算。
enum FileTreeTraversal {
  enum Action { case descend, skipDescendants }

  /// 条目及其元数据指针仅在本次回调内有效。
  static func walk(
    _ root: URL, visit: (UnsafePointer<FTSENT>) throws -> Action
  ) throws {
    guard let rootPath = strdup(root.path) else { throw POSIXError(.ENOMEM) }
    defer { free(rootPath) }
    var paths: [UnsafeMutablePointer<CChar>?] = [rootPath, nil]
    guard let tree = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    defer { fts_close(tree) }

    while true {
      errno = 0
      guard let entry = fts_read(tree) else {
        if errno != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return
      }
      if try visit(UnsafePointer(entry)) == .skipDescendants, fts_set(tree, entry, FTS_SKIP) != 0 {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
    }
  }

  static func allocatedFileBytes(_ metadata: stat) -> UInt64 {
    UInt64(max(0, metadata.st_blocks)) * UInt64(DEV_BSIZE)
  }
}
