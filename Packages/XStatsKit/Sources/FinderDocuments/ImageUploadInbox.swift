// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Darwin
import Foundation
import ImageIO
import OSLog
import UniformTypeIdentifiers

public enum ImageUploadInbox {
  public static let changedNotification = Notification.Name("work.12306.xstats.image-upload.inbox")
  public static let finderConfigurationChanged = Notification.Name(
    "work.12306.xstats.image-upload.finder-configuration")
  public static let maximumCount = 10
  public static let maximumBatchBytes = 50_000_000

  private static let maximumFileBytes = 20_000_000
  private static let maximumBatches = 8
  private static let lifetime: TimeInterval = 24 * 60 * 60
  private static let logger = Logger(
    subsystem: "work.12306.xstats.app", category: "ImageUploadInbox")

  public enum Failure: Error {
    case unavailable, disabled, invalidSelection, unreadableSelection, full, size
  }

  struct FinderAuthorization: Codable, Equatable, Sendable {
    let upload: Data
    let finder: Data
  }

  public struct FinderUploadRequest: Codable, Sendable {
    let selection: [URL]
    let createdAt: Date
    let authorization: FinderAuthorization

    var hasImageSelection: Bool {
      (1...ImageUploadInbox.maximumCount).contains(selection.count)
        && selection.allSatisfy {
          $0.isFileURL && ($0.host == nil || $0.host == "" || $0.host == "localhost")
            && $0.query == nil && $0.fragment == nil && !$0.hasDirectoryPath
            && UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true
        }
    }
  }

  private enum BatchState: String {
    case staging, ready, taken
  }

  public static var enabled: Bool {
    guard let container = FinderDocumentStore.sharedContainer() else { return false }
    return FileManager.default.fileExists(atPath: enabledFlag(in: container).path)
  }

  public static var finderEnabled: Bool {
    guard let container = FinderDocumentStore.sharedContainer() else { return false }
    let manager = FileManager.default
    return manager.fileExists(atPath: enabledFlag(in: container).path)
      && manager.fileExists(atPath: finderFlag(in: container).path)
  }

  public static func setAvailability(enabled: Bool, finderEnabled: Bool) {
    guard let container = FinderDocumentStore.sharedContainer() else { return }
    let featureFlag = enabledFlag(in: container)
    let finderFlag = Self.finderFlag(in: container)
    let manager = FileManager.default
    let finderWanted = enabled && finderEnabled
    guard
      manager.fileExists(atPath: featureFlag.path) != enabled
        || manager.fileExists(atPath: finderFlag.path) != finderWanted
    else { return }
    do {
      try withInbox { root in
        for (flag, wanted) in [(featureFlag, enabled), (finderFlag, finderWanted)] {
          guard manager.fileExists(atPath: flag.path) != wanted else { continue }
          if wanted {
            try Data(UUID().uuidString.utf8).write(to: flag, options: .atomic)
          } else {
            try manager.removeItem(at: flag)
          }
        }
        // 已发布但尚未领取的临时副本不应在下一次开启时自动上传。
        if !enabled {
          for ready in try batches(in: root) where ready.pathExtension == BatchState.ready.rawValue
          {
            try manager.removeItem(at: ready)
          }
        }
      }
      DistributedNotificationCenter.default().postNotificationName(
        finderConfigurationChanged, object: nil, userInfo: nil, deliverImmediately: true)
    } catch {
      logger.error(
        "Unable to persist Finder image upload setting: \(String(error.localizedDescription.prefix(256)), privacy: .private)"
      )
    }
  }

  /// 领取后，调用方必须在不再访问文件时逐个调用 remove。并发领取不会返回同一个批次。
  public static func take(upTo capacity: Int) throws -> [URL] {
    guard capacity > 0 else { return [] }
    return try withInbox { root in
      guard enabled else { return [] }
      return try take(upTo: capacity, in: root)
    }
  }

  static func take(upTo capacity: Int, in root: URL) throws -> [URL] {
    var taken: [(ready: URL, claimed: URL)] = []
    var result: [URL] = []
    do {
      for ready in try batches(in: root) where ready.pathExtension == BatchState.ready.rawValue {
        let files = try assets(in: ready)
        guard !files.isEmpty else {
          try FileManager.default.removeItem(at: ready)
          continue
        }
        // 保留放不下的整批图片，等主程序腾出空间后按交接顺序领取。
        guard files.count <= capacity - result.count else { break }
        let claimed = ready.deletingPathExtension().appendingPathExtension(
          BatchState.taken.rawValue)
        try FileManager.default.moveItem(at: ready, to: claimed)
        taken.append((ready, claimed))
        result += files.map { claimed.appendingPathComponent($0.lastPathComponent) }
      }
    } catch {
      for batch in taken.reversed() {
        try? FileManager.default.moveItem(at: batch.claimed, to: batch.ready)
      }
      throw error
    }
    return result
  }

  /// 只有已获取应用单实例锁的主程序可以回收上一次进程遗留的领取批次。
  public static func removeAbandonedClaims() throws {
    try withInbox { root in
      for batch in try batches(in: root) where batch.pathExtension == BatchState.taken.rawValue {
        try FileManager.default.removeItem(at: batch)
      }
    }
  }

  /// 主程序领取后尚未入队时，可按批次归还，供下次解锁或队列腾出空间后领取。
  public static func returnClaims(_ urls: [URL]) {
    do {
      try withInbox { try returnClaims(urls, in: $0) }
    } catch {
      logger.error("Unable to return claimed image upload batch")
    }
  }

  static func returnClaims(_ urls: [URL], in root: URL) throws {
    let batches = Set(urls.map { $0.standardizedFileURL.deletingLastPathComponent() })
    for batch in batches
    where batch.deletingLastPathComponent().path == root.path
      && batch.pathExtension == BatchState.taken.rawValue && isBatchDirectory(batch)
    {
      let ready = batch.deletingPathExtension().appendingPathExtension(BatchState.ready.rawValue)
      try FileManager.default.moveItem(at: batch, to: ready)
    }
  }

  public static func remove(_ url: URL) {
    guard url.isFileURL else { return }
    do {
      try withInbox { root in
        let file = url.standardizedFileURL
        let batch = file.deletingLastPathComponent()
        guard batch.deletingLastPathComponent().path == root.path,
          batch.pathExtension == BatchState.taken.rawValue, isBatchDirectory(batch),
          isAsset(file)
        else { return }
        try FileManager.default.removeItem(at: file)
        // rmdir 保留仍含其他待处理文件的批次。
        _ = rmdir(batch.path)
      }
    } catch {
      logger.error(
        "Unable to remove staged image: \(String(error.localizedDescription.prefix(256)), privacy: .private)"
      )
    }
  }

  public static func displayName(for url: URL) -> String {
    String(url.lastPathComponent.dropFirst(3))
  }

  /// 已运行的主程序通过入队通知领取。冷启动定向打开包含此扩展的应用副本。
  @MainActor public static func openContainingApplicationIfNeeded() async throws {
    let applicationURL = Bundle.main.bundleURL.deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    let path = applicationURL.resolvingSymlinksInPath().path
    guard
      !NSWorkspace.shared.runningApplications.contains(where: {
        $0.bundleURL?.resolvingSymlinksInPath().path == path
      })
    else { return }
    let options = NSWorkspace.OpenConfiguration()
    options.activates = false
    options.addsToRecentItems = false
    options.promptsUserIfNeeded = false
    options.allowsRunningApplicationSubstitution = false
    _ = try await NSWorkspace.shared.openApplication(at: applicationURL, configuration: options)
  }

  static func makeFinderUploadRequest(_ selection: [URL]) throws -> FinderUploadRequest {
    try withInbox { root in
      guard let authorization = finderAuthorization(in: root.deletingLastPathComponent())
      else { throw Failure.disabled }
      return FinderUploadRequest(
        selection: selection, createdAt: .now, authorization: authorization)
    }
  }

  @concurrent public static func stageFinderUpload(_ request: FinderUploadRequest) async throws {
    guard request.hasImageSelection else { throw Failure.invalidSelection }
    try Task.checkCancellation()
    let staging = try Staging(finderAuthorization: request.authorization)
    var remaining = maximumBatchBytes
    for (index, file) in request.selection.enumerated() {
      try Task.checkCancellation()
      remaining -= try staging.stage(file, index: index, remainingBytes: remaining)
    }
    try Task.checkCancellation()
    try staging.publish(requiresFinder: true)
  }

  /// Share 的 NSItemProvider 临时 URL 只能在回调中读取；批次在所有附件落盘后一次发布。
  public final class Staging: Sendable {
    private let directory: URL
    private let activation: Data
    private let finderAuthorization: FinderAuthorization?

    public convenience init() throws {
      try self.init(finderAuthorization: nil)
    }

    fileprivate init(finderAuthorization: FinderAuthorization?) throws {
      self.finderAuthorization = finderAuthorization
      (directory, activation) = try ImageUploadInbox.withInbox { root in
        let container = root.deletingLastPathComponent()
        let flag = ImageUploadInbox.enabledFlag(in: container)
        guard let activation = try? Data(contentsOf: flag) else { throw Failure.disabled }
        if let finderAuthorization,
          ImageUploadInbox.finderAuthorization(in: container) != finderAuthorization
        {
          throw Failure.disabled
        }
        guard try ImageUploadInbox.batches(in: root).count < ImageUploadInbox.maximumBatches else {
          throw Failure.full
        }
        let directory = root.appendingPathComponent(
          "\(UUID().uuidString).\(BatchState.staging.rawValue)", isDirectory: true)
        try FileManager.default.createDirectory(
          at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return (directory, activation)
      }
    }

    deinit {
      // 枚举和删除批次使用同一把锁，避免另一个进程读到已移除的目录。
      guard FileManager.default.fileExists(atPath: directory.path) else { return }
      try? ImageUploadInbox.withInbox { _ in
        try FileManager.default.removeItem(at: directory)
      }
    }

    public func stage(
      _ file: URL, index: Int, remainingBytes: Int, suggestedName: String? = nil
    ) throws -> Int {
      guard file.isFileURL, file.host == nil || file.host == "" || file.host == "localhost",
        file.query == nil, file.fragment == nil,
        (0..<ImageUploadInbox.maximumCount).contains(index)
      else { throw Failure.invalidSelection }
      let limit = min(ImageUploadInbox.maximumFileBytes, remainingBytes)
      guard limit > 0 else { throw Failure.size }
      let scoped = file.startAccessingSecurityScopedResource()
      defer { if scoped { file.stopAccessingSecurityScopedResource() } }
      let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
      guard descriptor >= 0 else {
        if errno == EPERM || errno == EACCES { throw Failure.unreadableSelection }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
      let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
      defer { try? input.close() }
      var info = stat()
      guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size > 0 else {
        throw Failure.invalidSelection
      }
      guard info.st_size <= limit else { throw Failure.size }

      let scratch = directory.appendingPathComponent("\(UUID().uuidString).partial")
      let outputDescriptor = open(
        scratch.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
      guard outputDescriptor >= 0 else { throw Failure.unavailable }
      let output = FileHandle(fileDescriptor: outputDescriptor, closeOnDealloc: true)
      defer {
        try? output.close()
        try? FileManager.default.removeItem(at: scratch)
      }
      var copied = 0
      while let chunk = try input.read(upToCount: min(64 * 1024, limit - copied + 1)),
        !chunk.isEmpty
      {
        try Task.checkCancellation()
        copied += chunk.count
        guard copied <= limit else { throw Failure.size }
        try output.write(contentsOf: chunk)
      }
      try output.close()

      guard let image = CGImageSourceCreateWithURL(scratch as CFURL, nil),
        CGImageSourceGetCount(image) > 0, let identifier = CGImageSourceGetType(image),
        let type = UTType(identifier as String), type.conforms(to: .image),
        type.preferredMIMEType != nil, let suffix = type.preferredFilenameExtension,
        suffix.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) })
      else { throw Failure.invalidSelection }
      let name = ((suggestedName ?? file.lastPathComponent) as NSString).deletingPathExtension
      let allowed = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:"))
      let stem = String(
        String.UnicodeScalarView(
          name.unicodeScalars.prefix(40).filter {
            !allowed.contains($0)
          }))
      let filename = String(format: "%02d", index + 1) + "-\(stem).\(suffix)"
      try FileManager.default.moveItem(at: scratch, to: directory.appendingPathComponent(filename))
      return copied
    }

    public func publish(requiresFinder: Bool = false) throws {
      try ImageUploadInbox.withInbox { root in
        let container = root.deletingLastPathComponent()
        let flag = ImageUploadInbox.enabledFlag(in: container)
        // 快速关闭再开启时，旧的分享交接也不能进入新队列。
        guard (try? Data(contentsOf: flag)) == activation,
          !requiresFinder || ImageUploadInbox.finderEnabled
        else { throw Failure.disabled }
        if let finderAuthorization,
          ImageUploadInbox.finderAuthorization(in: container) != finderAuthorization
        {
          throw Failure.disabled
        }
        let files = try ImageUploadInbox.assets(in: directory)
        guard (1...ImageUploadInbox.maximumCount).contains(files.count) else {
          throw Failure.invalidSelection
        }
        let ready = directory.deletingPathExtension().appendingPathExtension(
          BatchState.ready.rawValue)
        try FileManager.default.moveItem(at: directory, to: ready)
      }
      DistributedNotificationCenter.default().postNotificationName(
        ImageUploadInbox.changedNotification, object: nil, userInfo: nil, deliverImmediately: true)
    }
  }

  private static func finderAuthorization(in container: URL) -> FinderAuthorization? {
    guard let upload = try? Data(contentsOf: enabledFlag(in: container)),
      let finder = try? Data(contentsOf: finderFlag(in: container))
    else { return nil }
    return FinderAuthorization(upload: upload, finder: finder)
  }

  private static func finderFlag(in container: URL) -> URL {
    container.appendingPathComponent("FinderImageUploadEnabled")
  }

  private static func enabledFlag(in container: URL) -> URL {
    container.appendingPathComponent("ImageUploadEnabled")
  }

  private static func withInbox<T>(_ operation: (URL) throws -> T) throws -> T {
    guard let container = FinderDocumentStore.sharedContainer() else { throw Failure.unavailable }
    let root = container.appendingPathComponent("ImageUploadInbox-v1", isDirectory: true)
      .standardizedFileURL
    let manager = FileManager.default
    try manager.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    guard values.isDirectory == true, values.isSymbolicLink == false else {
      throw Failure.unavailable
    }
    let lock = open(
      root.appendingPathComponent(".lock").path,
      O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
    guard lock >= 0 else { throw Failure.unavailable }
    defer { close(lock) }
    var info = stat()
    guard fstat(lock, &info) == 0, info.st_mode & S_IFMT == S_IFREG, flock(lock, LOCK_EX) == 0
    else {
      throw Failure.unavailable
    }
    return try operation(root)
  }

  private static func isBatchDirectory(_ url: URL) -> Bool {
    guard BatchState(rawValue: url.pathExtension) != nil,
      UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil
    else { return false }
    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    return values?.isDirectory == true && values?.isSymbolicLink == false
  }

  private static func batches(in root: URL) throws -> [URL] {
    let manager = FileManager.default
    let directories = try manager.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
    let expiry = Date().addingTimeInterval(-lifetime)
    var fresh: [(url: URL, modified: Date)] = []
    for directory in directories where isBatchDirectory(directory) {
      let modified =
        try directory.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate ?? .distantPast
      if modified < expiry && directory.pathExtension != BatchState.taken.rawValue {
        try manager.removeItem(at: directory)
      } else {
        fresh.append((directory, modified))
      }
    }
    return fresh.sorted { $0.modified < $1.modified }.map(\.url)
  }

  private static func isAsset(_ url: URL) -> Bool {
    let label = url.lastPathComponent.prefix(3)
    guard label.last == "-", let index = Int(label.dropLast()), (1...maximumCount).contains(index),
      UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    else { return false }
    var info = stat()
    return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
      && info.st_nlink == 1 && (1...maximumFileBytes).contains(Int(info.st_size))
  }

  private static func assets(in directory: URL) throws -> [URL] {
    try FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
    ).filter(isAsset).sorted { $0.lastPathComponent < $1.lastPathComponent }
  }
}
