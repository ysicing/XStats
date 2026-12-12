// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import OSLog
import WidgetData

public enum ControlKind {
  public static let keepAwake = "work.12306.xstats.control.keepAwake"
  public static let rest = "work.12306.xstats.control.rest"
  public static let hosts = "work.12306.xstats.control.hosts"
}

public struct ControlRequest: Codable, Equatable, Sendable {
  public enum HostsTarget: Codable, Equatable, Sendable {
    case off, local
    case profile(UUID)
  }

  public enum Action: Codable, Equatable, Sendable {
    case toggleKeepAwake(minutes: Int?)
    case setKeepAwake(Bool)
    case keepAwakeFor(minutes: Int)
    case setRestRunning(Bool)
    case startPause, reset, skip
    case openPage(String)
    case activateHosts(UUID)
    case switchHosts(HostsTarget)
  }

  public enum Rejection: Error, Equatable {
    case version, expired, invalid
  }

  public static let durations = [15, 60, 120, 240]

  public let id: UUID
  public let createdAt: Date
  public let version: Int
  public let action: Action

  public init(_ action: Action, createdAt: Date = .now) {
    id = UUID()
    self.createdAt = createdAt
    version = 1
    self.action = action
  }

  public func validate(at now: Date = .now) throws {
    guard version == 1 else { throw Rejection.version }
    guard createdAt <= now, now.timeIntervalSince(createdAt) <= 10 else { throw Rejection.expired }
    switch action {
    case .toggleKeepAwake(let minutes?) where minutes != 0, .keepAwakeFor(let minutes):
      guard Self.durations.contains(minutes) else { throw Rejection.invalid }
    default: break
    }
  }
}

/// 通知仅唤醒消费者，不信任通知携带的路径或参数。每个请求独占文件，避免快速点击覆盖。
public enum ControlInbox {
  public static let notification = Notification.Name("work.12306.xstats.control-request")
  private static let log = Logger(subsystem: "work.12306.xstats.app", category: "AppControl")

  /// 无 App Group 权限的非沙盒工具可能拿不到系统 URL。解析路径本身不创建目录。
  public static func directory(
    container: URL? = FileManager.default.containerURL(
      forSecurityApplicationGroupIdentifier: WidgetSnapshotStore.appGroup),
    home: URL = FileManager.default.homeDirectoryForCurrentUser
  ) -> URL {
    let root =
      container
      ?? home.appending(
        path: "Library/Group Containers/\(WidgetSnapshotStore.appGroup)",
        directoryHint: .isDirectory)
    return root.appending(path: "ControlRequests", directoryHint: .isDirectory)
  }

  private static func prepareDirectory() throws -> URL {
    let url = directory()
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  public static func send(_ action: ControlRequest.Action) async throws {
    try send(action, in: prepareDirectory())
  }

  public static func postNotification() {
    DistributedNotificationCenter.default().postNotificationName(
      notification, object: nil, userInfo: nil, deliverImmediately: true)
  }

  /// CLI 只向已有收件箱投递，避免主程序未就绪时留下待执行的动作。
  public static func send(
    _ action: ControlRequest.Action, in root: URL,
    notify: () -> Void = postNotification
  ) throws {
    do {
      let request = ControlRequest(action)
      try request.validate()
      try JSONEncoder().encode(request).write(
        to: root.appending(path: request.id.uuidString + ".json"), options: .atomic)
      notify()
    } catch {
      log.error("无法写入控制请求")
      throw error
    }
  }

  public static func drain(
    perform: @MainActor @Sendable (ControlRequest.Action) async -> Void
  ) async {
    do {
      try await drain(in: prepareDirectory(), perform: perform)
    } catch is CancellationError {
      return
    } catch {
      log.error("无法读取控制请求目录")
    }
  }

  static func drain(
    in root: URL, perform: @MainActor @Sendable (ControlRequest.Action) async -> Void
  ) async throws {
    let manager = FileManager.default
    while !Task.isCancelled {
      let pending = try readBatch(in: root)
      for (request, url) in pending {
        try Task.checkCancellation()
        // 前一项可能等待辅助工具授权，执行前重新核对有效期。
        if (try? request.validate()) != nil {
          await perform(request.action)
        } else {
          log.notice("等待期间控制请求已过期")
        }
        do {
          try manager.removeItem(at: url)
        } catch {
          log.error("控制请求清理失败")
          throw error
        }
      }
      guard pending.count == 64 else { return }
    }
  }

  // 目录枚举器不能跨 await，分批返回值类型，执行动作时不占用目录句柄。
  private static func readBatch(in root: URL) throws -> [(ControlRequest, URL)] {
    let manager = FileManager.default
    guard
      let files = manager.enumerator(
        at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
        options: [.skipsSubdirectoryDescendants, .skipsHiddenFiles])
    else { throw CocoaError(.fileReadUnknown) }

    var pending: [(ControlRequest, URL)] = []
    for case let url as URL in files {
      try Task.checkCancellation()
      guard url.pathExtension == "json",
        let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent)
      else { continue }
      do {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { continue }
        guard let size = values.fileSize, size <= 4096 else {
          throw ControlRequest.Rejection.invalid
        }
        let request = try JSONDecoder().decode(ControlRequest.self, from: Data(contentsOf: url))
        guard request.id == id else { throw ControlRequest.Rejection.invalid }
        try request.validate()
        pending.append((request, url))
      } catch {
        log.error("拒绝控制请求，版本不匹配、动作未知、格式错误或已过期")
        try? manager.removeItem(at: url)
      }
      if pending.count == 64 { break }
    }
    return pending.sorted { $0.0.createdAt < $1.0.createdAt }
  }
}
