// SPDX-License-Identifier: AGPL-3.0-or-later

import Darwin
import Foundation
import Testing
@testable import HelperShared

@Suite struct HostsSystemFileTests {
  private func withDirectory(_ body: (URL, URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory, directory.appendingPathComponent("hosts"))
  }

  @Test func atomicReplacementRetainsOwnershipPermissionsAndExtendedAttribute() throws {
    try withDirectory { directory, file in
      let bytes = Data("# original without newline".utf8)
      try bytes.write(to: file)
      try #require(chmod(file.path, 0o640) == 0)
      try addTestACL("everyone allow readattr", to: file)
      let acl = try accessControlList(at: file)
      // 新建的临时文件会继承这一项，已存在的 hosts 则没有。
      try addTestACL("everyone allow readextattr,file_inherit", to: directory)
      let attribute = "work.12306.xstats.test"
      var value: UInt8 = 37
      try #require(setxattr(file.path, attribute, &value, 1, 0, 0) == 0)
      try FileManager.default.setAttributes(
        [.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)], ofItemAtPath: file.path)
      let previous = try FileHandle(forReadingFrom: file)
      defer { try? previous.close() }
      var before = stat()
      try #require(fstat(previous.fileDescriptor, &before) == 0)
      let body = "# Managed by XStats, library=test configuration=common\n::1 demo"
      try HostsFileSnapshot.withFile(in: directory.path, writing: true) {
        try $0.replace(expected: nil, with: body)
      }
      var after = stat()
      try #require(lstat(file.path, &after) == 0)
      #expect(after.st_ino != before.st_ino)
      #expect(after.st_mode == before.st_mode)
      #expect(after.st_uid == before.st_uid && after.st_gid == before.st_gid)
      #expect(after.st_flags == before.st_flags)
      let copiedACL = try accessControlList(at: file)
      #expect(copiedACL == acl)
      #expect(after.st_mtimespec.tv_sec > before.st_mtimespec.tv_sec)
      #expect(try previous.readToEnd() == bytes)
      var copied: UInt8 = 0
      #expect(getxattr(file.path, attribute, &copied, 1, 0, 0) == 1)
      #expect(copied == value)
      let written = try String(contentsOf: file, encoding: .utf8)
      #expect(written.hasPrefix("\n# BEGIN XStats Hosts\n# Managed by XStats | "))
      #expect(written.hasSuffix("\n\n# END XStats Hosts\n\n# original without newline"))
      #expect(try HostsFile.managedBlock(in: written) == body)

      try HostsFileSnapshot.withFile(in: directory.path, writing: true) {
        try $0.replace(expected: body, with: body)
      }
      var unchanged = stat()
      try #require(lstat(file.path, &unchanged) == 0)
      #expect(unchanged.st_ino == after.st_ino)
      #expect(unchanged.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec)
      #expect(unchanged.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec)
      try HostsFileSnapshot.withFile(in: directory.path, writing: true) {
        try $0.replace(expected: body, with: nil)
      }
      #expect(try Data(contentsOf: file) == bytes)
      #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["hosts"])
    }
  }

  private func accessControlList(at file: URL) throws -> Data {
    let acl = try #require(acl_get_file(file.path, ACL_TYPE_EXTENDED))
    defer { acl_free(UnsafeMutableRawPointer(acl)) }
    var length = 0
    let text = try #require(acl_to_text(acl, &length))
    defer { acl_free(text) }
    return Data(bytes: text, count: length)
  }

  private func addTestACL(_ entry: String, to file: URL) throws {
    let chmod = Process()
    chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
    chmod.arguments = ["+a", entry, file.path]
    try chmod.run()
    chmod.waitUntilExit()
    try #require(chmod.terminationStatus == 0)
  }

  @Test(arguments: [true, false])
  func concurrentEditorWinsBeforeCommit(rename: Bool) throws {
    try withDirectory { directory, file in
      let original = Data("# old".utf8)
      let external = Data("# new".utf8)
      try original.write(to: file)
      try HostsFileSnapshot.withFile(in: directory.path, writing: true) { snapshot in
        if rename {
          try external.write(to: file, options: .atomic)
        } else {
          let editor = try FileHandle(forWritingTo: file)
          defer { try? editor.close() }
          try editor.write(contentsOf: external)
        }
        #expect(throws: HostsFileError.changed) {
          try snapshot.replace(expected: nil, with: "::1 mine")
        }
      }
      #expect(try Data(contentsOf: file) == external)
      #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["hosts"])
    }
  }

  @Test func refusesSymlinksHardLinksAndFIFOWithoutOpeningThemForWriting() throws {
    try withDirectory { directory, file in
      let sibling = directory.appendingPathComponent("other")
      let original = Data("untouched".utf8)
      try original.write(to: sibling)
      try FileManager.default.createSymbolicLink(at: file, withDestinationURL: sibling)
      for writing in [true, false] {
        #expect(throws: HostsFileError.unsafeFile) {
          try HostsFileSnapshot.withFile(in: directory.path, writing: writing) { _ in }
        }
      }
      try FileManager.default.removeItem(at: file)
      try #require(link(sibling.path, file.path) == 0)
      #expect(throws: HostsFileError.unsafeFile) {
        try HostsFileSnapshot.withFile(in: directory.path, writing: true) { _ in }
      }
      try FileManager.default.removeItem(at: file)
      try #require(mkfifo(file.path, 0o600) == 0)
      #expect(throws: HostsFileError.unsafeFile) {
        try HostsFileSnapshot.withFile(in: directory.path, writing: true) { _ in }
      }
      #expect(try Data(contentsOf: sibling) == original)
    }
  }

  @Test(arguments: [true, false])
  func swapRestoresActualFileChangedAfterFinalCheck(rename: Bool) throws {
    try withDirectory { directory, file in
      let original = Data("# old".utf8)
      let external = Data("# new".utf8)
      try original.write(to: file)
      try HostsFileSnapshot.withFile(in: directory.path, writing: true) { snapshot -> Void in
        #expect(throws: HostsFileError.changed) {
          try snapshot.replace(expected: nil, with: "::1 managed") { point in
            guard point == .beforeCommit else { return }
            if rename {
              try external.write(to: file, options: .atomic)
            } else {
              let editor = try FileHandle(forWritingTo: file)
              defer { try? editor.close() }
              try editor.write(contentsOf: external)
            }
          }
        }
      }
      #expect(try Data(contentsOf: file) == external)
      #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["hosts"])
    }
  }

  @Test func detectsLateWriteThroughOriginalDescriptorAfterSwap() throws {
    try withDirectory { directory, file in
      try Data("# old".utf8).write(to: file)
      let editor = try FileHandle(forWritingTo: file)
      defer { try? editor.close() }
      let external = Data("# new".utf8)
      try HostsFileSnapshot.withFile(in: directory.path, writing: true) { snapshot -> Void in
        #expect(throws: HostsFileError.changed) {
          try snapshot.replace(expected: nil, with: "::1 managed") { point in
            if point == .afterCommit { try editor.write(contentsOf: external) }
          }
        }
      }
      #expect(try Data(contentsOf: file) == external)
    }
  }

  @Test func publishedInodeRemainsLockedUntilExchangeIsVerified() throws {
    try withDirectory { directory, file in
      try Data("# original".utf8).write(to: file)
      try HostsFileSnapshot.withFile(in: directory.path, writing: true) { snapshot in
        try snapshot.replace(expected: nil, with: "::1 managed") { point in
          guard point == .afterCommit else { return }
          #expect(throws: HostsFileError.changed) {
            try HostsFileSnapshot.withFile(in: directory.path, writing: true) { _ in }
          }
        }
      }
      #expect(
        try HostsFile.managedBlock(in: String(contentsOf: file, encoding: .utf8)) == "::1 managed")
    }
  }

  @Test(arguments: [true, false])
  func secondWriterDuringConflictRecoveryLeavesBothExternalVersionsRecoverable(duringRestore: Bool)
    throws
  {
    try withDirectory { directory, file in
      try Data("# original".utf8).write(to: file)
      let first = Data("# external one".utf8)
      let second = Data("# external two".utf8)
      try HostsFileSnapshot.withFile(in: directory.path, writing: true) { snapshot -> Void in
        #expect(throws: HostsFileError.writeUncertain) {
          try snapshot.replace(expected: nil, with: "::1 managed") { point in
            if point == .beforeCommit { try first.write(to: file, options: .atomic) }
            if point == (duringRestore ? .beforeRestore : .afterCommit) {
              try second.write(to: file, options: .atomic)
            }
          }
        }
      }
      let recovery = try #require(
        FileManager.default.contentsOfDirectory(atPath: directory.path)
          .first { $0.hasPrefix(".xstats-hosts-") })
      let displaced = directory.appendingPathComponent(recovery).appendingPathComponent("hosts")
      #expect(try Data(contentsOf: file) == (duringRestore ? first : second))
      #expect(try Data(contentsOf: displaced) == (duringRestore ? second : first))
    }
  }

  @Test func competingWriterAndOversizedSourceFailClosed() throws {
    try withDirectory { directory, file in
      try Data("# existing".utf8).write(to: file)
      try HostsFileSnapshot.withFile(in: directory.path, writing: true) { _ -> Void in
        #expect(throws: HostsFileError.changed) {
          try HostsFileSnapshot.withFile(in: directory.path, writing: true) { _ in }
        }
      }
      let limit = HostsFile.systemByteLimit
      try Data(repeating: 35, count: limit + 1).write(to: file)
      #expect(throws: HostsFileError.tooLarge) {
        try HostsFileSnapshot.withFile(in: directory.path, writing: true) { _ in }
      }
      #expect(try Data(contentsOf: file).count == limit + 1)
    }
  }
}
