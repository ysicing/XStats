// SPDX-License-Identifier: AGPL-3.0-or-later

import Darwin
import Foundation

extension HostsFile {
  /// 同步、有界读取。界面应在后台调用，避免在主线程进行磁盘 I/O。
  public static func readSystem() throws -> String {
    try HostsFileSnapshot.withFile(in: "/private/etc", writing: false) { snapshot in
      try systemText(from: snapshot.bytes)
    }
  }

  @_spi(PrivilegedHelper)
  public static func replaceSystem(expected: String?, with replacement: String?) throws {
    try HostsFileSnapshot.withFile(in: "/private/etc", writing: true) { snapshot in
      try snapshot.replace(expected: expected, with: replacement)
    }
  }
}

/// 目录和源文件描述符只在 withFile 的闭包内有效。测试只替换目录，文件名始终固定。
struct HostsFileSnapshot {
  private let directory: Int32
  private let source: Int32
  private let original: stat
  fileprivate let bytes: [UInt8]

  static func withFile<T>(
    in directoryPath: String, writing: Bool, _ operation: (Self) throws -> T
  ) throws -> T {
    let directory = open(directoryPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard directory >= 0 else { throw HostsFileError.unsafeFile }
    defer { close(directory) }
    if writing {
      var parent = stat()
      guard fstat(directory, &parent) == 0, parent.st_uid == geteuid(), parent.st_mode & 0o022 == 0
      else { throw HostsFileError.unsafeFile }
    }
    var named = stat()
    guard fstatat(directory, "hosts", &named, AT_SYMLINK_NOFOLLOW) == 0 else {
      throw HostsFileError.readFailed
    }
    guard named.st_mode & S_IFMT == S_IFREG, named.st_nlink == 1 else {
      throw HostsFileError.unsafeFile
    }
    let flags = O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW | (writing ? O_EXLOCK : 0)
    let source = openat(directory, "hosts", flags)
    guard source >= 0 else {
      if errno == EWOULDBLOCK { throw HostsFileError.changed }
      throw HostsFileError.readFailed
    }
    defer { close(source) }
    var original = stat()
    guard fstat(source, &original) == 0, sameVersion(original, named) else {
      throw HostsFileError.changed
    }
    guard original.st_size >= 0, original.st_size <= HostsFile.systemByteLimit else {
      throw HostsFileError.tooLarge
    }
    if writing {
      // 这些标志既禁止替换，也可能让失败后的临时文件无法删除。
      let protectedFlags = UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND)
      guard original.st_flags & protectedFlags == 0 else { throw HostsFileError.unsafeFile }
    }
    let bytes = try readBytes(source, count: Int(original.st_size))
    let snapshot = Self(directory: directory, source: source, original: original, bytes: bytes)
    try snapshot.checkVersion()
    return try operation(snapshot)
  }

  enum SwapPoint {
    case beforeCommit, afterCommit, beforeRestore, afterRestore
  }

  func replace(
    expected: String?, with replacement: String?, atSwapPoint: (SwapPoint) throws -> Void = { _ in }
  ) throws {
    try checkVersion()
    let updated = try HostsFile.replacing(in: bytes, expected: expected, with: replacement)
    if bytes == updated {
      try checkVersion()
      return
    }
    // 交换后此目录保存实际被换下来的对象。清理仅删除确认可丢弃的文件，绝不递归清理。
    let recovery = ".xstats-hosts-" + UUID().uuidString
    guard mkdirat(directory, recovery, 0o700) == 0 else { throw HostsFileError.writeFailed }
    defer { unlinkat(directory, recovery, AT_REMOVEDIR) }
    let staging = openat(directory, recovery, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
    guard staging >= 0 else { throw HostsFileError.writeFailed }
    defer { close(staging) }
    // 另一个协作写入方也不能在交换后的核对或恢复期间抢占新 inode。
    let target = openat(
      staging, "hosts", O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK,
      0o600)
    guard target >= 0 else { throw HostsFileError.writeFailed }
    var disposable: Int32? = target
    defer {
      // 只清理本次已经核实、仍指向同一描述符的目录项；未知对象保留在恢复目录中。
      var named = stat()
      var opened = stat()
      if let disposable, fstat(disposable, &opened) == 0,
        fstatat(staging, "hosts", &named, AT_SYMLINK_NOFOLLOW) == 0,
        opened.st_dev == named.st_dev, opened.st_ino == named.st_ino
      {
        unlinkat(staging, "hosts", 0)
      }
      close(target)
    }
    let handle = FileHandle(fileDescriptor: target, closeOnDealloc: false)
    do {
      try handle.write(contentsOf: Data(updated))
    } catch {
      throw HostsFileError.writeFailed
    }
    // fcopyfile 用已经打开的描述符复制 ACL、扩展属性、权限及文件标志。
    // 所有权显式设定并复核，复制失败时原文件仍在原位。
    guard fchown(target, original.st_uid, original.st_gid) == 0,
      fcopyfile(source, target, nil, copyfile_flags_t(COPYFILE_METADATA)) == 0
    else { throw HostsFileError.writeFailed }
    // copyfile 会合并目标目录当前的继承项。使用源文件的完整 ACL（含继承项和顺序），
    // 防止目录 ACL 自原文件创建以来发生变化，导致新文件获得不同的访问权限。
    if let acl = acl_get_fd(source) {
      defer { acl_free(UnsafeMutableRawPointer(acl)) }
      guard acl_set_fd(target, acl) == 0 else { throw HostsFileError.writeFailed }
    } else {
      guard errno == ENOENT else { throw HostsFileError.readFailed }
      if let inherited = acl_get_fd(target) {
        acl_free(UnsafeMutableRawPointer(inherited))
        throw HostsFileError.unsafeFile
      }
      guard errno == ENOENT else { throw HostsFileError.writeFailed }
    }
    // 复制元数据也会带回旧 mtime。保留 atime，让依赖修改时间的读取方看到新内容。
    let times = [
      timespec(tv_sec: 0, tv_nsec: Int(UTIME_OMIT)), timespec(tv_sec: 0, tv_nsec: Int(UTIME_NOW)),
    ]
    guard futimens(target, times) == 0 else { throw HostsFileError.writeFailed }
    var written = stat()
    guard fstat(target, &written) == 0, written.st_mode == original.st_mode,
      written.st_uid == original.st_uid, written.st_gid == original.st_gid,
      written.st_flags == original.st_flags, written.st_size == updated.count, fsync(target) == 0
    else { throw HostsFileError.writeFailed }

    // 尽早发现协作锁以外的写入；最终提交以交换实际换下来的 inode 和内容为准。
    guard try Self.readBytes(source, count: bytes.count) == bytes else {
      throw HostsFileError.changed
    }
    try checkVersion()
    try atSwapPoint(.beforeCommit)
    guard renameatx_np(staging, "hosts", directory, "hosts", UInt32(RENAME_SWAP)) == 0 else {
      throw HostsFileError.writeFailed
    }
    disposable = nil
    do {
      try atSwapPoint(.afterCommit)
      // 新的外部编辑已经占据系统路径时，保留现场，不再覆盖系统路径。
      guard
        Self.matches(directory: directory, descriptor: target, snapshot: written, bytes: updated)
      else { throw HostsFileError.writeUncertain }
      if Self.matches(directory: staging, descriptor: source, snapshot: original, bytes: bytes) {
        disposable = source
        return
      }

      // 交换前的最后一次核对与交换之间发生了修改。把实际换下来的对象原子换回。
      var displaced = stat()
      guard fstatat(staging, "hosts", &displaced, AT_SYMLINK_NOFOLLOW) == 0,
        Self.matches(directory: directory, descriptor: target, snapshot: written, bytes: updated)
      else { throw HostsFileError.writeUncertain }
      try atSwapPoint(.beforeRestore)
      guard renameatx_np(staging, "hosts", directory, "hosts", UInt32(RENAME_SWAP)) == 0 else {
        throw HostsFileError.writeUncertain
      }
      try atSwapPoint(.afterRestore)
      var restored = stat()
      guard fstatat(directory, "hosts", &restored, AT_SYMLINK_NOFOLLOW) == 0,
        restored.st_dev == displaced.st_dev, restored.st_ino == displaced.st_ino,
        Self.matches(directory: staging, descriptor: target, snapshot: written, bytes: updated)
      else { throw HostsFileError.writeUncertain }
      disposable = target
    } catch {
      // 此时可能已经交换过系统文件。未知副本留在专用目录供管理员恢复。
      throw HostsFileError.writeUncertain
    }
    throw HostsFileError.changed
  }

  /// 交换可能改变 ctime。跨交换比较身份、权限、mtime 和原始字节；读期间则连 ctime 一起核对。
  private static func matches(directory: Int32, descriptor: Int32, snapshot: stat, bytes: [UInt8])
    -> Bool
  {
    var before = stat()
    var after = stat()
    guard fstatat(directory, "hosts", &before, AT_SYMLINK_NOFOLLOW) == 0,
      before.st_dev == snapshot.st_dev, before.st_ino == snapshot.st_ino,
      before.st_size == snapshot.st_size, before.st_mode == snapshot.st_mode,
      before.st_nlink == snapshot.st_nlink, before.st_flags == snapshot.st_flags,
      before.st_uid == snapshot.st_uid, before.st_gid == snapshot.st_gid,
      before.st_mtimespec.tv_sec == snapshot.st_mtimespec.tv_sec,
      before.st_mtimespec.tv_nsec == snapshot.st_mtimespec.tv_nsec,
      (try? readBytes(descriptor, count: bytes.count)) == bytes,
      fstatat(directory, "hosts", &after, AT_SYMLINK_NOFOLLOW) == 0
    else { return false }
    return sameVersion(before, after)
  }

  private func checkVersion() throws {
    var current = stat()
    guard fstatat(directory, "hosts", &current, AT_SYMLINK_NOFOLLOW) == 0,
      Self.sameVersion(original, current)
    else { throw HostsFileError.changed }
  }

  private static func sameVersion(_ lhs: stat, _ rhs: stat) -> Bool {
    lhs.st_dev == rhs.st_dev && lhs.st_ino == rhs.st_ino && lhs.st_size == rhs.st_size
      && lhs.st_mode == rhs.st_mode && lhs.st_nlink == rhs.st_nlink
      && lhs.st_mtimespec.tv_sec == rhs.st_mtimespec.tv_sec
      && lhs.st_mtimespec.tv_nsec == rhs.st_mtimespec.tv_nsec
      && lhs.st_ctimespec.tv_sec == rhs.st_ctimespec.tv_sec
      && lhs.st_ctimespec.tv_nsec == rhs.st_ctimespec.tv_nsec
  }

  private static func readBytes(_ descriptor: Int32, count: Int) throws -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: count)
    try bytes.withUnsafeMutableBytes { buffer in
      guard let base = buffer.baseAddress else { return }
      var offset = 0
      while offset < count {
        let n = pread(descriptor, base + offset, count - offset, off_t(offset))
        if n < 0 && errno == EINTR { continue }
        guard n >= 0 else { throw HostsFileError.readFailed }
        guard n > 0 else { throw HostsFileError.changed }
        offset += n
      }
    }
    return bytes
  }
}
