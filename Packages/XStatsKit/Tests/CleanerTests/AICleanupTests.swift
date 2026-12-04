// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import Cleaner

struct AICleanupTests {
  @Test func toolScansCanShareTheFullEntryBudget() throws {
    let shared = AIScanBudget.toolScan(entries: AICleanupEnvironment().toolScanEntryLimit)
    let firstTool = AIScanBudget(entries: 60_000, parent: shared)
    let nextTool = AIScanBudget(entries: 60_001, parent: shared)
    for _ in 0..<60_000 { try firstTool.check() }
    for _ in 0..<60_000 { try nextTool.check() }
    #expect(throws: AIScanError.limit) { try nextTool.check() }
  }

  @Test func desktopDetectionStopsWhenItsDeadlineHasExpired() throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let result = try AIAgentCleanup.desktopApplications(
      in: [fixture.home], budget: AIScanBudget(deadline: .distantPast))
    #expect(result.incomplete)
    #expect(result.applications.isEmpty)
  }

  @Test func truncatedDesktopDetectionMarksScanIncomplete() async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let applications = fixture.home.appendingPathComponent("Applications")
    try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
    for index in 0..<1_001 {
      try Data().write(to: applications.appendingPathComponent("entry-\(index)"))
    }
    var environment = fixture.environment
    environment.applicationDirectories = [applications]
    let result = try await AIAgentCleanup.scan(environment: environment)
    #expect(result.incomplete)
  }

  @Test func largeToolCatalogReportsIncompleteMeasurement() async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let seed = fixture.home.appendingPathComponent("seed")
    try Data(repeating: 1, count: 4096).write(to: seed)
    // 三个目录各自在单目录上限以内。降低本次总预算即可触发截断，避免扩大夹具。
    for name in [".codex", ".claude", ".grok"] {
      let root = fixture.home.appendingPathComponent(name)
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      for index in 0..<25_000 {
        try FileManager.default.linkItem(at: seed, to: root.appendingPathComponent("file-\(index)"))
        // 大目录夹具分批让出执行器，避免挤占并行进程用例的启动与取消检查。
        if index.isMultiple(of: 128) { await Task.yield() }
      }
    }
    var environment = fixture.environment
    environment.toolScanEntryLimit = 60_000
    environment.executable = {
      ["codex", "claude", "grok"].contains($0) ? URL(fileURLWithPath: "/fixture/" + $0) : nil
    }
    let result = try await AIAgentCleanup.scan(environment: environment)
    #expect(result.incomplete)
    #expect(result.tools.contains { !$0.dataDirectories.isEmpty && $0.bytes == nil })
  }

  @Test func desktopDetectionUsesBundleIdentityAndRequiresAnExecutable() async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let applications = fixture.home.appendingPathComponent("Applications")
    let bundles = [
      ("Renamed Codex", "com.openai.codex", true),
      ("Renamed Editor", "com.microsoft.VSCode", true),
      ("Assistant", "com.anthropic.claudefordesktop", true),
      ("Harness", "com.deepseek.dsh", true),
      ("Cindy", "unrelated.cindy", true),
      ("Buddy", "com.tencent.codebuddycn", true),
      ("International Buddy", "com.workbuddy.workbuddy", true),
      ("Incomplete", "com.tencent.workbuddy.mac", false),
    ]
    for (name, identifier, runnable) in bundles {
      try fixture.makeApplication(named: name, identifier: identifier, runnable: runnable)
    }
    var environment = fixture.environment
    environment.applicationDirectories = [applications]
    let result = try await AIAgentCleanup.scan(environment: environment)
    #expect(
      Set(result.tools.map(\.id)) == [
        "codex", "vscode", "claude-desktop", "deepseek", "codebuddy", "workbuddy",
      ])
    #expect(!result.tools.contains { $0.id == "claude" })
    #expect(!result.tools.contains { $0.id == "cindy" })
    #expect(
      result.tools.first { $0.id == "codex" }?.applicationURL?.resolvingSymlinksInPath().path
        == applications.appendingPathComponent("Renamed Codex.app").resolvingSymlinksInPath().path)
    #expect(
      result.tools.first { $0.id == "vscode" }?.applicationURL?.resolvingSymlinksInPath().path
        == applications.appendingPathComponent("Renamed Editor.app").resolvingSymlinksInPath().path)
    #expect(
      result.tools.first { $0.id == "workbuddy" }?.applicationURL?.resolvingSymlinksInPath().path
        == applications.appendingPathComponent("International Buddy.app").resolvingSymlinksInPath()
        .path)
  }

  @Test func addedCLIsRecognizeKimiAliasAndCustomDirectories() async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let kimi = fixture.home.appendingPathComponent("kimi-custom")
    let qwen = fixture.home.appendingPathComponent("qwen-custom")
    let copilot = fixture.home.appendingPathComponent("copilot-custom")
    for directory in [kimi, qwen, copilot] {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try Data(repeating: 1, count: 4096).write(to: directory.appendingPathComponent("state"))
    }
    var environment = fixture.environment
    environment.variables = [
      "KIMI_CODE_HOME": kimi.path, "KIMI_SHARE_DIR": kimi.path,
      "QWEN_HOME": qwen.path, "COPILOT_HOME": copilot.path,
    ]
    environment.executable = { name in
      ["kimi-cli", "qwen", "copilot", "code"].contains(name)
        ? URL(fileURLWithPath: "/fixture/" + name) : nil
    }
    let scan = try await AIAgentCleanup.scan(environment: environment)
    let tools = Dictionary(uniqueKeysWithValues: scan.tools.map { ($0.id, $0) })
    #expect(Set(tools.keys) == ["kimi", "qwen", "copilot", "vscode"])
    #expect(tools["kimi"]?.executable?.lastPathComponent == "kimi-cli")
    for (id, path) in [("kimi", kimi), ("qwen", qwen), ("copilot", copilot)] {
      #expect(tools[id]?.dataDirectories.map(\.path) == [path.path])
      #expect((tools[id]?.bytes ?? 0) > 0)
    }
    #expect(!scan.incomplete)
  }

  @Test(arguments: [false, true])
  func kimiNestedDataDirectoriesAreMeasuredOnce(childFirst: Bool) async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let parent = fixture.home.appendingPathComponent("kimi-custom")
    let child = parent.appendingPathComponent("legacy")
    try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
    var expected: UInt64 = 0
    for directory in [parent, child] {
      let file = directory.appendingPathComponent("state")
      try Data(repeating: 1, count: 4096).write(to: file)
      let bytes = try #require(
        file.resourceValues(forKeys: [.fileAllocatedSizeKey]).fileAllocatedSize)
      expected += UInt64(bytes)
    }
    let (first, second) = childFirst ? (child, parent) : (parent, child)
    var environment = fixture.environment
    environment.variables = ["KIMI_CODE_HOME": first.path, "KIMI_SHARE_DIR": second.path]
    environment.executable = { $0 == "kimi" ? URL(fileURLWithPath: "/fixture/kimi") : nil }

    let scan = try await AIAgentCleanup.scan(environment: environment)
    let kimi = try #require(scan.tools.first { $0.id == "kimi" })
    #expect(kimi.dataDirectories.map(\.path) == [first.path, second.path])
    #expect(kimi.bytes == expected)
    #expect(!scan.incomplete)
  }

  @Test func antigravityProductsKeepTheirUsageSeparateFromGemini() async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    try fixture.makeApplication(named: "Renamed Antigravity", identifier: "com.google.antigravity")
    try fixture.makeApplication(named: "Renamed IDE", identifier: "com.google.antigravity-ide")
    let paths = [
      ("gemini", ".gemini"),
      ("antigravity", ".gemini/antigravity"),
      ("antigravity", ".gemini/antigravity-backup"),
      ("antigravity-ide", ".gemini/antigravity-ide"),
      ("antigravity-cli", ".gemini/antigravity-cli"),
      ("antigravity", "Library/Application Support/Antigravity"),
      ("antigravity-ide", "Library/Application Support/Antigravity IDE"),
      ("antigravity-ide", ".antigravity-ide"),
    ]
    var expected: [String: UInt64] = [:]
    for (index, (id, relative)) in paths.enumerated() {
      let directory = fixture.home.appendingPathComponent(relative)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let file = directory.appendingPathComponent("state")
      try Data(repeating: 1, count: (index + 1) * 4096).write(to: file)
      let bytes = try #require(
        file.resourceValues(forKeys: [.fileAllocatedSizeKey]).fileAllocatedSize)
      expected[id, default: 0] += UInt64(bytes)
    }
    let sharedConfig = fixture.home.appendingPathComponent(".gemini/config")
    try FileManager.default.createDirectory(at: sharedConfig, withIntermediateDirectories: true)
    try Data(repeating: 1, count: 4096).write(to: sharedConfig.appendingPathComponent("settings"))
    var environment = fixture.environment
    environment.applicationDirectories = [fixture.home.appendingPathComponent("Applications")]
    environment.executable = { name in
      ["gemini", "agy"].contains(name) ? URL(fileURLWithPath: "/fixture/" + name) : nil
    }
    let scan = try await AIAgentCleanup.scan(environment: environment)
    let tools = Dictionary(uniqueKeysWithValues: scan.tools.map { ($0.id, $0) })
    #expect(Set(tools.keys) == Set(expected.keys))
    for (id, bytes) in expected {
      #expect(tools[id]?.bytes == bytes)
    }
    #expect(tools["antigravity"]?.applicationURL?.lastPathComponent == "Renamed Antigravity.app")
    #expect(tools["antigravity-ide"]?.applicationURL?.lastPathComponent == "Renamed IDE.app")
    #expect(tools["antigravity-cli"]?.executable?.lastPathComponent == "agy")
    #expect(!scan.incomplete)
  }

  @Test func additionalToolDataIsReadOnlyAndVSCodeScopeExcludesSharedEditorData() async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let relatives = [
      ".grok", ".dsh", ".pi/agent", ".cindy", ".codebuddy", ".codebuddycn", ".workbuddy",
      "Library/Application Support/Claude", "Library/Application Support/CindyGlobal",
      "Library/Application Support/com.workbuddy.workbuddy",
      "Library/Application Support/Code/User/globalStorage/github.copilot-chat",
      "Library/Application Support/Code/User/workspaceStorage",
    ]
    for relative in relatives {
      let directory = fixture.home.appendingPathComponent(relative)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try Data(repeating: 1, count: 4096).write(
        to: directory.appendingPathComponent("session.json"))
    }
    var environment = fixture.environment
    environment.executable = {
      ["grok", "dsh", "pi", "codebuddy", "code"].contains($0)
        ? URL(fileURLWithPath: "/fixture/" + $0) : nil
    }
    let result = try await AIAgentCleanup.scan(environment: environment)
    #expect(Set(result.tools.map(\.id)) == ["grok", "deepseek", "pi", "codebuddy", "vscode"])
    for id in ["grok", "deepseek", "pi", "codebuddy", "vscode"] {
      let tool = try #require(result.tools.first { $0.id == id })
      #expect(tool.installation == .installed)
      #expect((tool.bytes ?? 0) > 0)
    }
    let vscode = try #require(result.tools.first { $0.id == "vscode" })
    #expect(vscode.dataDirectories.count == 1)
    #expect(vscode.dataDirectories.first?.lastPathComponent == "github.copilot-chat")
    #expect(!result.incomplete)
  }

  @Test func additionalCustomHomesAndCrossToolOverlapDoNotDoubleCount() async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let shared = fixture.home.appendingPathComponent("shared")
    let pi = fixture.home.appendingPathComponent("pi-custom")
    for root in [shared, pi] {
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      try Data(repeating: 1, count: 4096).write(to: root.appendingPathComponent("state"))
    }
    var environment = fixture.environment
    environment.variables = [
      "GROK_HOME": shared.path, "DSH_HOME": shared.path, "PI_CODING_AGENT_DIR": pi.path,
    ]
    environment.executable = {
      ["grok", "dsh", "pi"].contains($0) ? URL(fileURLWithPath: "/fixture/" + $0) : nil
    }
    let result = try await AIAgentCleanup.scan(environment: environment)
    #expect(result.installedCount == 3)
    #expect(result.tools.first { $0.id == "grok" }?.dataDirectories.map(\.path) == [shared.path])
    #expect((result.tools.first { $0.id == "grok" }?.bytes ?? 0) > 0)
    #expect(result.tools.first { $0.id == "deepseek" }?.bytes == nil)
    #expect(result.tools.first { $0.id == "pi" }?.dataDirectories.map(\.path) == [pi.path])
    #expect(result.incomplete)
  }

  @Test func listsOnlyInstalledToolsAndHonorsCustomHome() async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let custom = fixture.home.appendingPathComponent("custom-codex")
    try FileManager.default.createDirectory(at: custom, withIntermediateDirectories: true)
    try Data(repeating: 1, count: 4096).write(to: custom.appendingPathComponent("session"))
    try FileManager.default.createDirectory(
      at: fixture.home.appendingPathComponent(".gemini"), withIntermediateDirectories: true)
    var environment = fixture.environment
    environment.variables = ["CODEX_HOME": custom.path]
    // 残留目录不代表仍安装工具，未使用过的已安装工具仍应列出。
    environment.executable = { $0 == "claude" ? URL(fileURLWithPath: "/fixture/claude") : nil }
    let result = try await AIAgentCleanup.scan(environment: environment)
    #expect(result.installedCount == 1)
    #expect(result.tools.map(\.id) == ["claude"])
    #expect(result.tools.first?.dataDirectories.isEmpty == true)
    #expect(result.tools.first?.bytes == 0)
    #expect(result.tools.first?.applicationURL == nil)
    environment.executable = { $0 == "codex" ? URL(fileURLWithPath: "/fixture/codex") : nil }
    let updated = try await AIAgentCleanup.scan(environment: environment)
    #expect(updated.tools.map(\.id) == ["codex"])
    #expect(updated.tools.first?.dataDirectories.map(\.path) == [custom.path])
    #expect((updated.tools.first?.bytes ?? 0) > 0)
  }

  @Test func scanDoesNotFollowLinksAndMarksBudgetExhaustion() throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let directory = fixture.home.appendingPathComponent("data")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try Data(repeating: 1, count: 4096).write(to: directory.appendingPathComponent("file"))
    let link = fixture.home.appendingPathComponent("link")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: directory)
    #expect(throws: AIScanError.self) { try AIScanBudget().size(link) }
    #expect(throws: AIScanError.self) { try AIScanBudget(entries: 0).size(directory) }
    #expect(throws: AIScanError.limit) {
      try AIScanBudget(deadline: .distantPast).size(directory)
    }
    #expect(throws: AIScanError.limit) {
      try AIScanBudget(parent: AIScanBudget(entries: 0)).size(directory)
    }
  }

  @Test func codexDataWithMoreThanTenThousandEntriesIsFullyMeasured() async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let directory = fixture.home.appendingPathComponent(".codex/.tmp")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let payload = Data(repeating: 1, count: 4096)
    var expectedBytes: UInt64 = 0
    // Codex 的临时文件和插件会轻易超过旧条目上限，但仍可在时间预算内完成计量。
    for index in 0..<10_001 {
      let file = directory.appendingPathComponent("file-\(index)")
      try payload.write(to: file)
      expectedBytes += UInt64(
        try file.resourceValues(forKeys: [.fileAllocatedSizeKey]).fileAllocatedSize ?? 0)
      if index.isMultiple(of: 128) { await Task.yield() }
    }
    var environment = fixture.environment
    environment.codexDesktopInstalled = { true }
    let scan = try await AIAgentCleanup.scan(environment: environment)
    let codex = try #require(scan.tools.first { $0.id == "codex" })
    #expect(codex.bytes == expectedBytes)
    #expect(!scan.incomplete)
  }

  @Test func workBuddyMeasuresLargeDataAndApplicationSupport() async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let applications = fixture.home.appendingPathComponent("Applications")
    let contents = applications.appendingPathComponent("WorkBuddy.app/Contents")
    let executable = contents.appendingPathComponent("MacOS/fixture")
    let fm = FileManager.default
    try fm.createDirectory(
      at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
    let plist = [
      "CFBundleIdentifier": "com.tencent.workbuddy.mac",
      "CFBundleExecutable": "fixture",
      "CFBundlePackageType": "APPL",
    ]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
      .write(to: contents.appendingPathComponent("Info.plist"))
    try Data("fixture".utf8).write(to: executable)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

    let support = fixture.home.appendingPathComponent("Library/Application Support/WorkBuddy")
    try fm.createDirectory(at: support, withIntermediateDirectories: true)
    let seed = support.appendingPathComponent("state")
    try Data(repeating: 1, count: 4096).write(to: seed)
    let allocated = try #require(
      seed.resourceValues(forKeys: [.fileAllocatedSizeKey]).fileAllocatedSize)
    let entriesPerDirectory = 20_000
    for component in ["binaries", "plugins", "connectors-marketplace-sources"] {
      let directory = fixture.home.appendingPathComponent(".workbuddy/" + component)
      try fm.createDirectory(at: directory, withIntermediateDirectories: true)
      for index in 0..<entriesPerDirectory {
        try fm.linkItem(at: seed, to: directory.appendingPathComponent("file-\(index)"))
        if index.isMultiple(of: 128) { await Task.yield() }
      }
    }

    var environment = fixture.environment
    environment.applicationDirectories = [applications]
    let scan = try await AIAgentCleanup.scan(environment: environment)
    let workBuddy = try #require(scan.tools.first { $0.id == "workbuddy" })
    #expect(workBuddy.bytes == UInt64(allocated * (3 * entriesPerDirectory + 1)))
    #expect(!scan.incomplete)
  }

  @Test func measurementExcludesOnlyTopLevelWorktreesAndDoesNotFollowLinks() throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let root = fixture.home.appendingPathComponent(".codex")
    var expectedBytes: UInt64 = 0
    for relative in ["worktrees/managed", "plugins/worktrees/data", "worktrees-backup/data"] {
      let file = root.appendingPathComponent(relative)
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(repeating: 1, count: 4096).write(to: file)
      if relative != "worktrees/managed" {
        expectedBytes += UInt64(
          try file.resourceValues(forKeys: [.fileAllocatedSizeKey]).fileAllocatedSize ?? 0)
      }
    }
    try FileManager.default.createSymbolicLink(
      at: root.appendingPathComponent("linked"),
      withDestinationURL: root.appendingPathComponent("worktrees-backup"))
    #expect(try AIScanBudget().size(root, excludingDirectories: ["worktrees"]) == expectedBytes)
    #expect(try AIScanBudget().size(root) > expectedBytes)
  }

  @Test func measurementKeepsFilesBesideSymbolicLinks() throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let fm = FileManager.default
    let root = fixture.home.appendingPathComponent("data")
    let nested = root.appendingPathComponent("nested")
    try fm.createDirectory(at: nested, withIntermediateDirectories: true)
    let outside = fixture.home.appendingPathComponent("outside")
    try Data(repeating: 1, count: 8192).write(to: outside)
    try fm.createSymbolicLink(
      at: nested.appendingPathComponent("a-link"), withDestinationURL: outside)
    let file = nested.appendingPathComponent("z-file")
    try Data(repeating: 1, count: 4096).write(to: file)
    let allocated = try #require(
      file.resourceValues(forKeys: [.fileAllocatedSizeKey]).fileAllocatedSize)
    #expect(try AIScanBudget().size(root) == UInt64(allocated))
    #expect(try AIScanBudget(entries: 4).size(root) == UInt64(allocated))
    #expect(throws: AIScanError.limit) { try AIScanBudget(entries: 3).size(root) }
  }

  @Test func toolInventoryPreservesDataAndLogPathsAreNotCleanable() async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let roots = [".codex/log", ".claude/debug", ".local/share/opencode/log"]
    let names = ["old.log", "recent.log", "auth.json", "state.sqlite", "session.jsonl"]
    let payload = Data(repeating: 1, count: 4096)
    let oldDate = Date(timeIntervalSince1970: 1_600_000_000)
    for relative in roots {
      let root = fixture.home.appendingPathComponent(relative)
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      for name in names {
        let file = root.appendingPathComponent(name)
        try payload.write(to: file)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: file.path)
      }
    }
    var environment = fixture.environment
    environment.executable = {
      ["codex", "claude", "opencode"].contains($0) ? URL(fileURLWithPath: "/fixture/" + $0) : nil
    }
    let scan = try await AIAgentCleanup.scan(environment: environment)
    #expect(Set(scan.tools.map(\.id)) == ["codex", "claude", "opencode"])
    for relative in roots {
      let root = fixture.home.appendingPathComponent(relative)
      #expect(Set(try FileManager.default.contentsOfDirectory(atPath: root.path)) == Set(names))
      for name in names {
        let file = root.appendingPathComponent(name)
        #expect(try Data(contentsOf: file) == payload)
        #expect(
          try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            == oldDate)
        #expect(throws: SafetyError.self) {
          try SafetyGuard(home: fixture.home.path).validate(file)
        }
      }
    }
  }

  @Test func cancelledScanDoesNotPublishAnInventory() async throws {
    let fixture = try AICleanupFixture()
    defer { fixture.dispose() }
    let task = Task { try await AIAgentCleanup.scan(environment: fixture.environment) }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }
}

private struct AICleanupFixture {
  let home: URL
  var environment: AICleanupEnvironment {
    AICleanupEnvironment(
      home: home.path, variables: [:], executable: { _ in nil },
      codexDesktopInstalled: { false }, applicationDirectories: [])
  }
  init() throws {
    home = FileManager.default.temporaryDirectory.appendingPathComponent(
      "xstats-ai-test-" + UUID().uuidString
    ).resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
  }
  func dispose() { try? FileManager.default.removeItem(at: home) }

  func makeApplication(named name: String, identifier: String, runnable: Bool = true) throws {
    let contents = home.appendingPathComponent("Applications/\(name).app/Contents")
    try FileManager.default.createDirectory(
      at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
    let plist = [
      "CFBundleIdentifier": identifier, "CFBundleExecutable": "fixture",
      "CFBundlePackageType": "APPL",
    ]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
      .write(to: contents.appendingPathComponent("Info.plist"))
    if runnable {
      let executable = contents.appendingPathComponent("MacOS/fixture")
      try Data("fixture".utf8).write(to: executable)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: executable.path)
    }
  }
}
