// SPDX-License-Identifier: AGPL-3.0-or-later

import Darwin
import Foundation
import Localization
import os

public struct AIAgentTool: Identifiable, Sendable {
  public enum Installation: Sendable { case installed, dataOnly, absent }
  public let id: String
  public let name: String
  public let installation: Installation
  public let executable: URL?
  public let dataDirectories: [URL]
  /// nil 表示未能完整计量，不把读取失败解释为零占用。
  public let bytes: UInt64?
  /// 扫描时确认的桌面应用安装位置；仅有 CLI 时为 nil。
  public let applicationURL: URL?

  public init(
    id: String, name: String, installation: Installation, executable: URL?,
    dataDirectories: [URL], bytes: UInt64?, applicationURL: URL? = nil
  ) {
    self.id = id
    self.name = name
    self.installation = installation
    self.executable = executable
    self.dataDirectories = dataDirectories
    self.bytes = bytes
    self.applicationURL = applicationURL
  }
}

public struct AICleanupScan: Sendable {
  public var tools: [AIAgentTool] = []
  public var incomplete = false
  public init() {}
  public var installedCount: Int { tools.filter { $0.installation == .installed }.count }
}

public struct AICleanupEnvironment: Sendable {
  public var home: String
  public var variables: [String: String]
  public var executable: @Sendable (String) -> URL?
  public var codexDesktopInstalled: @Sendable () -> Bool
  public var applicationDirectories: [URL]
  var toolScanEntryLimit = 120_000

  public init(
    home: String = NSHomeDirectory(),
    variables: [String: String] = ProcessInfo.processInfo.environment,
    executable: (@Sendable (String) -> URL?)? = nil,
    codexDesktopInstalled: (@Sendable () -> Bool)? = nil,
    applicationDirectories: [URL]? = nil
  ) {
    self.home = home
    self.variables = variables
    self.applicationDirectories =
      applicationDirectories ?? [
        URL(fileURLWithPath: "/Applications"),
        URL(fileURLWithPath: home).appendingPathComponent("Applications"),
      ]
    self.executable = executable ?? { DeveloperToolRunner.executable(named: $0, home: home) }
    self.codexDesktopInstalled =
      codexDesktopInstalled ?? {
        AIAgentCleanup.codexDesktopInstalled(home: URL(fileURLWithPath: home))
      }
  }
}

public enum AIAgentCleanup {
  private static let logger = Logger(subsystem: "work.12306.xstats", category: "ai-cleanup")

  private struct Definition {
    let id: String
    let name: String
    var commands: [String] = []
    let paths: [URL]
    var bundles: [String] = []
    var excludedDirectories: Set<String> = []
  }

  private struct MeasurementScope {
    let directory: URL
    let excludedDirectories: Set<String>

    var root: String { directory.path }

    func contains(_ path: String) -> Bool {
      if path == root { return true }
      let prefix = root == "/" ? root : root + "/"
      guard path.hasPrefix(prefix) else { return false }
      if excludedDirectories.isEmpty { return true }
      let child = path.dropFirst(prefix.count).prefix { $0 != "/" }
      return !excludedDirectories.contains(String(child))
    }

    func covers(_ nested: Self) -> Bool {
      // 遍历不进入符号链接或其他挂载卷，不能仅凭路径前缀省略子目录。
      guard root != nested.root, contains(nested.root),
        nested.root == nested.directory.resolvingSymlinksInPath().path
      else { return false }
      var parentInfo = stat()
      var nestedInfo = stat()
      return lstat(root, &parentInfo) == 0 && lstat(nested.root, &nestedInfo) == 0
        && (nestedInfo.st_mode & S_IFMT) == S_IFDIR && parentInfo.st_dev == nestedInfo.st_dev
    }
  }

  /// 单次扫描的遍历总量与时间均有上限；只在页面打开或手动刷新时调用。
  @concurrent
  public static func scan(environment: AICleanupEnvironment) async throws -> AICleanupScan {
    let toolBudget = AIScanBudget.toolScan(entries: environment.toolScanEntryLimit)
    let home = URL(fileURLWithPath: environment.home).standardizedFileURL
    let codex = configured(
      "CODEX_HOME", fallback: home.appendingPathComponent(".codex"), environment)
    let claude = configured(
      "CLAUDE_CONFIG_DIR", fallback: home.appendingPathComponent(".claude"), environment)
    let result = try scanTools(
      environment: environment, home: home, codex: codex, claude: claude, budget: toolBudget)
    try Task.checkCancellation()
    return result
  }

  private static func scanTools(
    environment: AICleanupEnvironment, home: URL, codex: URL, claude: URL,
    budget toolBudget: AIScanBudget
  ) throws -> AICleanupScan {
    let data = configured(
      "XDG_DATA_HOME", fallback: home.appendingPathComponent(".local/share"), environment)
    let cache = configured(
      "XDG_CACHE_HOME", fallback: home.appendingPathComponent(".cache"), environment)
    let config = configured(
      "XDG_CONFIG_HOME", fallback: home.appendingPathComponent(".config"), environment)
    let support = home.appendingPathComponent("Library/Application Support")
    let gemini = home.appendingPathComponent(".gemini")
    let antigravity = "antigravity"
    let antigravityIDE = "antigravity-ide"
    let antigravityCLI = "antigravity-cli"
    let antigravityBackup = "antigravity-backup"
    let definitions = [
      Definition(
        id: "codex", name: "Codex", commands: ["codex"], paths: [codex],
        bundles: ["com.openai.codex"], excludedDirectories: ["worktrees"]),
      Definition(
        id: "claude", name: "Claude Code", commands: ["claude"], paths: [claude],
        excludedDirectories: ["worktrees"]),
      // Antigravity 的产品数据、迁移备份与共享配置不归入 Gemini CLI。
      Definition(
        id: "gemini", name: "Gemini CLI", commands: ["gemini"], paths: [gemini],
        excludedDirectories: [
          antigravity, antigravityIDE, antigravityCLI, antigravityBackup, "config",
        ]),
      Definition(
        id: "opencode", name: "OpenCode", commands: ["opencode"],
        paths: [
          data.appendingPathComponent("opencode"), cache.appendingPathComponent("opencode"),
          config.appendingPathComponent("opencode"),
        ]),
      Definition(
        id: "cursor", name: "Cursor Agent", commands: ["cursor-agent"],
        paths: [home.appendingPathComponent(".cursor")]),
      Definition(
        id: "aider", name: "Aider", commands: ["aider"],
        paths: [home.appendingPathComponent(".aider")]
      ),
      // VS Code 的共享配置、扩展与工作区存储不能整体归入 Agent 数据。
      Definition(
        id: "vscode", name: "VS Code (Copilot)", commands: ["code"],
        paths: ["Code", "Code - Insiders"].flatMap { edition in
          ["github.copilot-chat", "emptyWindowChatSessions"].map {
            support.appendingPathComponent("\(edition)/User/globalStorage/\($0)")
          }
        }, bundles: ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]),
      Definition(
        id: "grok", name: "Grok Build", commands: ["grok"],
        paths: [
          configured("GROK_HOME", fallback: home.appendingPathComponent(".grok"), environment)
        ]),
      Definition(
        id: "claude-desktop", name: "Claude Desktop",
        paths: [support.appendingPathComponent("Claude")],
        bundles: ["com.anthropic.claudefordesktop"]),
      Definition(
        id: "deepseek", name: "DeepSeek Harness", commands: ["dsh"],
        paths: [
          configured("DSH_HOME", fallback: home.appendingPathComponent(".dsh"), environment),
          support.appendingPathComponent("@deepseek-ai/dsh-desktop"),
        ], bundles: ["com.deepseek.dsh"]),
      Definition(
        id: "pi", name: "Pi", commands: ["pi"],
        paths: [
          configured(
            "PI_CODING_AGENT_DIR", fallback: home.appendingPathComponent(".pi/agent"), environment)
        ]),
      Definition(
        id: "cindy", name: "Cindy",
        paths: [home.appendingPathComponent(".cindy")]
          + ["Cindy", "CindyGlobal"].map { support.appendingPathComponent($0) },
        bundles: ["com.xd.cindy", "com.xd.cindycn"]),
      Definition(
        id: "codebuddy", name: "CodeBuddy", commands: ["codebuddy"],
        paths: [".codebuddy", ".codebuddycn"].map { home.appendingPathComponent($0) }
          + ["CodeBuddy", "CodeBuddy CN", "CodeBuddyExtension"].map {
            support.appendingPathComponent($0)
          }, bundles: ["com.tencent.codebuddy", "com.tencent.codebuddycn"]),
      Definition(
        id: "workbuddy", name: "WorkBuddy",
        paths: [home.appendingPathComponent(".workbuddy")]
          + ["WorkBuddy", "com.tencent.workbuddy.mac", "com.workbuddy.workbuddy"].map {
            support.appendingPathComponent($0)
          },
        bundles: ["com.tencent.workbuddy.mac", "com.workbuddy.workbuddy"]),
      Definition(
        id: "kimi", name: "Kimi CLI", commands: ["kimi", "kimi-cli"],
        paths: [
          configured(
            "KIMI_CODE_HOME", fallback: home.appendingPathComponent(".kimi-code"), environment),
          configured("KIMI_SHARE_DIR", fallback: home.appendingPathComponent(".kimi"), environment),
        ]),
      Definition(
        id: "qwen", name: "Qwen Code", commands: ["qwen"],
        paths: [
          configured("QWEN_HOME", fallback: home.appendingPathComponent(".qwen"), environment)
        ]),
      Definition(
        id: "copilot", name: "GitHub Copilot CLI", commands: ["copilot"],
        paths: [
          configured(
            "COPILOT_HOME", fallback: home.appendingPathComponent(".copilot"), environment),
          home.appendingPathComponent("Library/Caches/copilot"),
        ]),
      Definition(
        id: antigravity, name: "Antigravity App",
        paths: [
          gemini.appendingPathComponent(antigravity),
          gemini.appendingPathComponent(antigravityBackup),
          home.appendingPathComponent(".antigravity"),
          support.appendingPathComponent("Antigravity"),
        ], bundles: ["com.google.antigravity"]),
      Definition(
        id: antigravityIDE, name: "Antigravity IDE",
        paths: [
          gemini.appendingPathComponent(antigravityIDE),
          home.appendingPathComponent(".antigravity-ide"),
          support.appendingPathComponent("Antigravity IDE"),
        ], bundles: ["com.google.antigravity-ide"]),
      Definition(
        id: antigravityCLI, name: "Antigravity CLI", commands: ["agy"],
        paths: [gemini.appendingPathComponent(antigravityCLI)]),
    ]
    let desktopDetection = try desktopApplications(
      in: environment.applicationDirectories,
      budget: AIScanBudget(seconds: 2, entries: 1_000, parent: toolBudget))
    var result = AICleanupScan()
    result.incomplete = desktopDetection.incomplete
    var measured: [MeasurementScope] = []
    for definition in definitions {
      try Task.checkCancellation()
      let executable = definition.commands.lazy.compactMap(environment.executable).first
      // 数据目录可能在卸载后保留；只盘点仍有命令或桌面应用的工具。
      guard
        executable != nil
          || definition.bundles.contains(where: { desktopDetection.applications[$0] != nil })
          || (definition.id == "codex" && environment.codexDesktopInstalled())
      else { continue }
      var seen = Set<String>()
      let paths = definition.paths.filter {
        FileManager.default.fileExists(atPath: $0.path)
          && seen.insert($0.standardizedFileURL.path).inserted
      }
      let scopes = paths.map {
        MeasurementScope(
          directory: $0.standardizedFileURL, excludedDirectories: definition.excludedDirectories)
      }
      // WorkBuddy 的二进制、插件和连接器目录条目较多，给它独立的条目预算，但仍受整轮时限约束。
      let workBuddyBudget =
        definition.id == "workbuddy"
        ? AIScanBudget(seconds: 4, entries: 100_000, deadline: toolBudget.deadline) : nil
      var total: UInt64 = 0
      var complete = true
      for scope in scopes {
        if scopes.contains(where: { $0.covers(scope) }) { continue }
        // 自定义数据位置与其他工具重叠时，不重复计量，也不宣称完整占用。
        guard !measured.contains(where: { scope.contains($0.root) || $0.contains(scope.root) })
        else {
          complete = false
          result.incomplete = true
          continue
        }
        measured.append(scope)
        let started = Date()
        do {
          let directoryBudget =
            workBuddyBudget
            ?? AIScanBudget(
              seconds: 2, entries: 30_000, deadline: toolBudget.deadline, parent: toolBudget
            )
          total += try directoryBudget.size(
            scope.directory, excludingDirectories: scope.excludedDirectories)
        } catch is CancellationError { throw CancellationError() } catch {
          let failure = error as NSError
          logger.warning(
            "Tool data measurement incomplete: tool=\(definition.id, privacy: .public) elapsed=\(Date().timeIntervalSince(started), privacy: .public) error=\(failure.domain, privacy: .public):\(failure.code, privacy: .public) detail=\(String(failure.localizedDescription.prefix(256)), privacy: .private)"
          )
          complete = false
          result.incomplete = true
        }
      }
      result.tools.append(
        AIAgentTool(
          id: definition.id, name: definition.name,
          installation: .installed,
          executable: executable, dataDirectories: paths, bytes: complete ? total : nil,
          applicationURL: definition.bundles.compactMap { desktopDetection.applications[$0] }.first)
      )
    }
    return result
  }

  static func codexDesktopInstalled(home: URL) -> Bool {
    [
      URL(fileURLWithPath: "/Applications/Codex.app"),
      home.appendingPathComponent("Applications/Codex.app"),
    ].contains { url in
      guard let bundle = Bundle(url: url), bundle.bundleIdentifier == "com.openai.codex",
        let executable = bundle.executableURL
      else { return false }
      return FileManager.default.isExecutableFile(atPath: executable.path)
    }
  }

  /// 只检查两个标准应用目录的直接子项；不启动应用，不进行 Spotlight 或全盘搜索。
  static func desktopApplications(in directories: [URL], budget: AIScanBudget) throws
    -> (applications: [String: URL], incomplete: Bool)
  {
    var applications: [String: URL] = [:]
    var incomplete = false
    do {
      for directory in directories {
        try budget.check()
        guard FileManager.default.fileExists(atPath: directory.path) else { continue }
        // 惰性读取直接子项，给关联目录的占用统计留出预算。
        guard
          let entries = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants, .skipsPackageDescendants],
            errorHandler: { _, _ in
              incomplete = true
              return false
            })
        else { throw AIScanError.limit }
        for case let url as URL in entries {
          try budget.check()
          guard url.pathExtension == "app",
            let bundle = Bundle(url: url), let identifier = bundle.bundleIdentifier,
            let executable = bundle.executableURL,
            FileManager.default.isExecutableFile(atPath: executable.path)
          else { continue }
          // 直接复用检测到的安装位置，避免界面再按应用名称猜路径或重新扫描。
          if applications[identifier] == nil { applications[identifier] = url }
        }
      }
    } catch is CancellationError { throw CancellationError() } catch {
      incomplete = true
    }
    return (applications, incomplete)
  }

  private static func configured(_ key: String, fallback: URL, _ environment: AICleanupEnvironment)
    -> URL
  {
    guard let value = environment.variables[key], value.hasPrefix("/"), !value.isEmpty else {
      return fallback
    }
    return URL(fileURLWithPath: value).standardizedFileURL
  }
}

enum AIScanError: Error { case limit }

/// 每个扫描任务独享，不跨任务共享可变计数。达到预算后保留已发现项，并明确标为不完整。
final class AIScanBudget {
  static func toolScan(entries: Int) -> AIScanBudget {
    AIScanBudget(seconds: 10, entries: entries)
  }

  let deadline: Date
  private var remaining: Int
  private let parent: AIScanBudget?
  init(
    seconds: TimeInterval = 25, entries: Int = 60_000, deadline: Date = .distantFuture,
    parent: AIScanBudget? = nil
  ) {
    self.deadline = min(deadline, Date().addingTimeInterval(seconds))
    remaining = entries
    self.parent = parent
  }
  func check() throws {
    try Task.checkCancellation()
    try parent?.check()
    remaining -= 1
    guard remaining >= 0, Date() < deadline else { throw AIScanError.limit }
  }
  func size(_ root: URL, excludingDirectories: Set<String> = []) throws -> UInt64 {
    try check()
    let root = root.standardizedFileURL
    guard root.path == root.resolvingSymlinksInPath().path else {
      throw AIScanError.limit
    }
    var bytes: UInt64 = 0
    try FileTreeTraversal.walk(root) { entry in
      let info = Int32(entry.pointee.fts_info)
      let level = entry.pointee.fts_level
      // 目录离开时 fts 会再次返回该项，预算只计入首次访问。
      if info == FTS_DP { return .descend }
      if info == FTS_ERR || info == FTS_DNR || info == FTS_NS || info == FTS_DC {
        throw POSIXError(POSIXErrorCode(rawValue: entry.pointee.fts_errno) ?? .EIO)
      }
      if level == 0 {
        guard info == FTS_D else { throw POSIXError(.ENOTDIR) }
        return .descend
      }
      try check()
      switch info {
      case FTS_D
      where !excludingDirectories.isEmpty && level == 1
        && excludingDirectories.contains(
          (String(cString: entry.pointee.fts_path) as NSString).lastPathComponent):
        return .skipDescendants
      case FTS_F:
        bytes += FileTreeTraversal.allocatedFileBytes(entry.pointee.fts_statp.pointee)
      default:
        break
      }
      return .descend
    }
    try Task.checkCancellation()
    return bytes
  }
}
