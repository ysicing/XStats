// Copyright (c) 2026 GiantAccel, LLC
// XStats modifications Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later AND MIT
// See LICENSE, LICENSING.md and LICENSES/OpenStats-MIT.txt.

import AIUsage
import AudioControl
import AppKit
import Cleaner
import Darwin
import HelperShared
import Localization
import Metrics
import NetworkObservation
import SMC
import SwiftUI
import Updates

/// `XStats --snapshot <目录>`：用本机实时数据渲染各页面 PNG，用于设计走查
@MainActor
enum SnapshotRenderer {
  private(set) static var didFail = false

  static func run(outputDirectory: URL) async {
    didFail = false
    do {
      try FileManager.default.createDirectory(
        at: outputDirectory, withIntermediateDirectories: true)
    } catch {
      reportFailure(outputDirectory, error: error)
      return
    }

    if CommandLine.arguments.contains("--hosts-only") {
      let suite = "XStats.hostsSnapshot.\(UUID())"
      guard let defaults = UserDefaults(suiteName: suite) else { return }
      defer { defaults.removePersistentDomain(forName: suite) }
      let settings = AppSettings(defaults: defaults)
      settings.language = L10n.language
      settings.hostsEnabled = true
      settings.menuBarLayout = .iconOnly
      settings.hostsMenuBarPlacement = .followMetrics
      settings.menuBarItems = [.hosts]
      // 所有映射和 ICMP 应答都是演示数据；不访问系统文件或实际网络。
      var file = Array("# Demo\n127.0.0.1 localhost\n::1 localhost\n".utf8)
      let hosts = HostsController(
        defaults: defaults,
        readSystem: { String(decoding: file, as: UTF8.self) },
        replace: { file = try HostsFile.replacing(in: file, expected: $0, with: $1) })
      await hosts.createProfile(name: "Development")
      await hosts.createProfile(name: "Staging")
      guard let profile = hosts.profiles.first else { return }
      await hosts.saveText("192.0.2.22 api.example.test", to: .profile(profile.id))
      await hosts.activate(.profile(profile.id))
      let ping = HostsPingEngine(
        resolve: { _ in
          HostsPingAnswer(addresses: ["192.0.2.22"], status: .complete)
        }, probe: { _, sequence, _ in Double(sequence) * 0.25 })
      ping.start(
        target: "api.example.test", mode: .domain, expectedAddresses: hosts.expectedAddresses)
      await ping.task?.value
      let model = AppModel(
        settings: settings, historyURL: nil, magpieClient: nil,
        networkCacheDefaults: defaults, fanControl: nil, hostsController: hosts)
      guard let appearance = NSAppearance(named: .aqua) else { return }
      write(
        HostsQuickMenu().frame(width: 320).appLanguageEnvironment(), model: model,
        appearance: appearance, to: outputDirectory.appendingPathComponent("hosts-menu.png"))
      write(
        HostsManagerView().frame(width: 760, height: 480).appLanguageEnvironment(), model: model,
        appearance: appearance, to: outputDirectory.appendingPathComponent("hosts-manager.png"))
      write(
        HostsAddView(hosts: hosts, onDraftChange: { _ in }, dismiss: {}).frame(
          width: 440, height: 250
        )
        .appLanguageEnvironment(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("hosts-add.png"))
      write(
        HostsPickerView(dismiss: {}).frame(width: 390, height: 320).appLanguageEnvironment(),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("hosts-picker.png"))
      write(
        HostsPingView(initialTarget: "api.example.test", hosts: hosts, engine: ping).frame(
          width: 550, height: 640
        )
        .appLanguageEnvironment(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("hosts-ping.png"))
      model.combinedPopoverTab = .hosts
      write(
        CombinedPopoverView(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("hosts-overview-active.png"))
      await hosts.activate(.off)
      for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        guard let appearance = NSAppearance(named: name) else { continue }
        write(
          CombinedPopoverView(), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("hosts-overview-off-\(suffix).png"))
      }
      return
    }

    if CommandLine.arguments.contains("--about-only") {
      let suite = "XStats.aboutSnapshot.\(UUID())"
      guard let defaults = UserDefaults(suiteName: suite) else { return }
      defer { defaults.removePersistentDomain(forName: suite) }
      let settings = AppSettings(defaults: defaults)
      settings.language = L10n.language
      settings.enabledMonitoringModules = []
      settings.historyEnabled = false
      let model = AppModel(settings: settings, historyURL: nil, networkCacheDefaults: defaults)
      for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        guard let appearance = NSAppearance(named: name) else { continue }
        for width: CGFloat in [576, 900] {
          write(
            SettingsTabPage { AboutSettings() }
              .frame(width: width).appLanguageEnvironment(),
            model: model, appearance: appearance,
            to: outputDirectory.appendingPathComponent("about-\(Int(width))-\(suffix).png"))
        }
      }
      return
    }

    if CommandLine.arguments.contains("--finder-documents-only") {
      let suite = "XStats.finderDocumentsSnapshot.\(UUID())"
      guard let defaults = UserDefaults(suiteName: suite) else { return }
      defer { defaults.removePersistentDomain(forName: suite) }
      let settings = AppSettings(defaults: defaults)
      settings.language = L10n.language
      settings.enabledMonitoringModules = []
      settings.historyEnabled = false
      let model = AppModel(settings: settings, historyURL: nil, networkCacheDefaults: defaults)
      for enabled in [false, true] {
        settings.finderDocumentsEnabled = enabled
        for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
          guard let appearance = NSAppearance(named: name) else { continue }
          for width: CGFloat in [576, 900] {
            write(
              SettingsGroup {
                GroupRow(showsDivider: false) { FinderDocumentSettings() }
              }.padding(DS.Space.s4).frame(width: width).appLanguageEnvironment(),
              model: model, appearance: appearance,
              to: outputDirectory.appendingPathComponent(
                "finder-\(enabled ? "enabled" : "disabled")-\(Int(width))-\(suffix).png"))
          }
        }
      }
      for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        guard let appearance = NSAppearance(named: name) else { continue }
        write(
          FinderDocumentOptions().appLanguageEnvironment(),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("finder-options-\(suffix).png"))
      }
      return
    }

    if CommandLine.arguments.contains("--network-tools-only") {
      let suite = "XStats.networkToolsSnapshot.\(UUID())"
      guard let defaults = UserDefaults(suiteName: suite) else { return }
      defer { defaults.removePersistentDomain(forName: suite) }
      let settings = AppSettings(defaults: defaults)
      settings.language = L10n.language
      settings.enabledMonitoringModules = []
      settings.historyEnabled = false
      settings.aiUsageEnabled = false
      settings.portsEnabled = true
      settings.portsPlacement = .network
      settings.panelTab = .network
      let model = AppModel(settings: settings, historyURL: nil, networkCacheDefaults: defaults)
      await model.network.refreshDetails(basicOnly: true)
      model.network.maskForSnapshot()
      settings.setExpanded(.networkDNS, true)
      for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        guard let appearance = NSAppearance(named: name) else { continue }
        NSApp.appearance = appearance
        for width: CGFloat in [640, 900, 1200] {
          write(
            PageHeader(cleanerTab: .constant(.clean))
              .appLanguageEnvironment()
              .frame(width: width, height: DS.Size.windowHeader),
            model: model, appearance: appearance,
            to: outputDirectory.appendingPathComponent("network-tools-\(Int(width))-\(suffix).png"))
        }
        for width: CGFloat in [360, 640, 1200] {
          write(
            DNSSection(details: model.network.details)
              .environment(\.isPopover, width == 360)
              .appLanguageEnvironment()
              .padding(DS.Space.s3)
              .frame(width: width),
            model: model, appearance: appearance,
            to: outputDirectory.appendingPathComponent("network-dns-\(Int(width))-\(suffix).png"))
        }
      }
      return
    }

    if CommandLine.arguments.contains("--metric-summary-only") {
      let suite = "XStats.metricSummarySnapshot.\(UUID())"
      guard let defaults = UserDefaults(suiteName: suite) else { return }
      defer { defaults.removePersistentDomain(forName: suite) }
      let settings = AppSettings(defaults: defaults)
      settings.language = L10n.language
      settings.menuBarItems = []
      settings.historyEnabled = false
      settings.enabledAlerts = []
      settings.publicIPLookup = false
      settings.probeEnabled = false
      settings.hiddenPopoverSections.formUnion(
        MenuBarItem.network.popoverSections.filter { $0 != .networkHistory })
      let model = AppModel(
        settings: settings, historyURL: nil,
        networkCacheDefaults: defaults)
      var demand = MetricsDemand()
      demand.cpu = true
      demand.memory = true
      demand.network = true
      var snapshot = MetricsSnapshot()
      await model.hub.update(demand)
      await model.hub.start(primeAllMetrics: false) { snapshot = $0 }
      try? await Task.sleep(for: .seconds(3))
      await model.hub.stop()
      // 演示数据：确定性数值与匿名应用名，截图不包含本机进程及地址。
      snapshot.processes = [
        ProcessUsage(
          pid: 42, name: "Demo", executablePath: nil,
          appBundlePath: nil, cpu: 2, memory: 1_073_741_824)
      ]
      snapshot.thermalState = .serious
      snapshot.networkInterface = nil
      snapshot.memory?.swapUsed = 2_147_483_648
      snapshot.network?.downloadBytesPerSecond = 4_000_000
      snapshot.network?.uploadBytesPerSecond = 1_000_000
      snapshot.disk = DiskUsage(
        volumeName: "Macintosh HD", total: 1_000_000_000_000,
        available: 400_000_000_000, purgeable: 20_000_000_000)
      // 曲线使用匿名演示历史；系统读取已停止，不增加截图期间的采样。
      for index in 0..<60 {
        snapshot.memory?.app = UInt64(4_000_000_000 + 1_000_000_000 * (1 + sin(Double(index) / 8)))
        model.store.apply(snapshot)
      }
      await model.network.refreshDetails(basicOnly: true)
      model.network.maskForSnapshot()
      model.diskTools.showPreview(volumes: [
        MountedVolume(
          url: URL(fileURLWithPath: "/Volumes/Demo"),
          name: "Demo External SSD", total: 2_000_000_000_000, available: 800_000_000_000,
          isInternal: false, isRemovable: true, isEjectable: true, isLocal: true)
      ])
      for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        guard let appearance = NSAppearance(named: name) else { continue }
        NSApp.appearance = appearance
        for perCore in [false, true] {
          settings.cpuSharePerCore = perCore
          let scale = perCore ? "core" : "machine"
          write(
            VStack(spacing: DS.Space.s3) { CPUPopover() }
              .appLanguageEnvironment().padding(DS.Space.s3).frame(width: DS.Size.popoverWidth),
            model: model, appearance: appearance,
            to: outputDirectory.appendingPathComponent("cpu-\(scale)-\(suffix).png"))
          write(
            OverviewPage().appLanguageEnvironment().frame(width: 640, height: 760),
            model: model, appearance: appearance,
            to: outputDirectory.appendingPathComponent("overview-\(scale)-\(suffix).png"))
        }
        write(
          VStack(spacing: DS.Space.s3) {
            MemoryPopover()
            ThermalPopover(item: .temperature)
            NetworkPopover()
          }
          .appLanguageEnvironment().padding(DS.Space.s3).frame(width: DS.Size.popoverWidth),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("summaries-\(suffix).png"))
        write(
          VStack(spacing: DS.Space.s3) { DiskPopover() }
            .appLanguageEnvironment().padding(DS.Space.s3).frame(width: DS.Size.popoverWidth),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("disk-volumes-\(suffix).png"))
        write(
          TemperatureCard().appLanguageEnvironment().padding(DS.Space.s3).frame(width: 600),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("temperature-\(suffix).png"))
      }
      return
    }

    if CommandLine.arguments.contains("--hardware-details-only") {
      let suite = "XStats.hardwareDetailsSnapshot.\(UUID())"
      guard let defaults = UserDefaults(suiteName: suite) else { return }
      defer { defaults.removePersistentDomain(forName: suite) }
      let settings = AppSettings(defaults: defaults)
      settings.language = L10n.language
      settings.menuBarItems = []
      settings.historyEnabled = false
      settings.enabledAlerts = []
      settings.panelTab = .gpu
      let model = AppModel(
        settings: settings, historyURL: nil)
      model.isMainWindowVisible = true
      var demand = model.demand
      demand.disk = true
      demand.diskDetail = true
      demand.battery = true
      await model.hub.update(demand)
      // 只读当前硬件，不启动其他功能或进程采样。截图写入前停止循环。
      await model.hub.start(primeAllMetrics: false) { snapshot in model.store.apply(snapshot) }
      try? await Task.sleep(for: .seconds(5))
      await model.hub.stop()
      for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        guard let appearance = NSAppearance(named: name) else { continue }
        NSApp.appearance = appearance
        for (width, detail) in [(DS.Size.popoverWidth, false), (CGFloat(600), true)] {
          for item in [MenuBarItem.gpu, .battery, .disk] {
            let content = VStack(spacing: DS.Space.s3) {
              switch item {
              case .gpu: GPUPopover()
              case .battery: BatteryPopover()
              default: DiskPopover()
              }
            }
            .environment(\.isDetailPage, detail).appLanguageEnvironment()
            .padding(DS.Space.s3).frame(width: width)
            write(
              content, model: model, appearance: appearance,
              to: outputDirectory.appendingPathComponent(
                "hardware-\(item.rawValue)-\(Int(width))-\(suffix).png"))
          }
        }
      }
      return
    }

    if CommandLine.arguments.contains("--app-management-only") {
      let suite = "XStats.appManagementSnapshot.\(UUID())"
      guard let defaults = UserDefaults(suiteName: suite) else { return }
      defer { defaults.removePersistentDomain(forName: suite) }
      let settings = AppSettings(defaults: defaults)
      settings.language = L10n.language
      settings.panelTab = .uninstaller
      settings.hasAcknowledgedAppCloneRisk = true
      let model = AppModel(
        settings: settings, historyURL: nil)
      var aiTools = AICleanupScan()
      aiTools.tools = [
        AIAgentTool(
          id: "codex", name: "Codex", installation: .installed,
          executable: URL(fileURLWithPath: "/opt/homebrew/bin/codex"),
          dataDirectories: [URL(fileURLWithPath: "/Users/demo/.codex")],
          bytes: 164_000_000, applicationURL: URL(fileURLWithPath: "/Applications/Codex.app")),
        AIAgentTool(
          id: "claude", name: "Claude Code", installation: .installed,
          executable: URL(fileURLWithPath: "/Users/demo/.local/bin/claude"),
          dataDirectories: [URL(fileURLWithPath: "/Users/demo/.claude")], bytes: 38_000_000),
      ]
      model.aiTools.showPreview(aiTools)
      let apps = ["Atlas", "Boreal", "Editor", "Studio", "Terminal", "Weather"].map {
        InstalledApp(
          url: URL(fileURLWithPath: "/Applications/\($0).app"), name: $0,
          bundleIdentifier: "demo.\($0.lowercased())", version: "2.4.1", teamIdentifier: nil)
      }
      let metadata = Dictionary(
        uniqueKeysWithValues: apps.enumerated().map { index, app in
          (
            app.id,
            ApplicationMetadata(
              architecture: index.isMultiple(of: 2) ? .appleSilicon : .universal,
              lastOpened: index < 4 ? Date(timeIntervalSince1970: 1_790_000_000) : nil,
              isAppStore: index == 1)
          )
        })
      let json =
        #"{"formulae":[{"name":"tool","full_name":"vendor/tap/tool","desc":"Command-line development tool with a detailed description for layout review","installed":[{"version":"1.1","time":1790000000,"installed_on_request":true}],"versions":{"stable":"2.0"},"outdated":true},{"name":"runtime","full_name":"runtime","desc":"Runtime dependency for command-line tools","installed":[{"version":"24.0","time":1790000000,"installed_on_request":false}],"versions":{"stable":"24.0"},"pinned":true}],"casks":[{"full_token":"editor","name":["Editor"],"installed":"2.4.1","installed_time":1790000000,"desc":"Native code editor","version":"2.5.0","outdated":true,"artifacts":[{"app":["Editor.app"],"target":"/Applications/Editor.app"}]}]}"#
      // 演示包同样走生产解析器，不构造可能绕过身份检查的操作对象。
      let packages =
        (try? HomebrewManagement.parse(json, prefix: URL(fileURLWithPath: "/opt/homebrew"))) ?? []
      model.appManagement.showPreview(
        apps: apps, metadata: metadata,
        sizes: Dictionary(
          uniqueKeysWithValues: apps.enumerated().map {
            ($0.element.id, UInt64(($0.offset + 1) * 128_000_000))
          }), packages: packages,
        storeUpdates: [
          apps[1].id: .init(
            bundleIdentifier: apps[1].bundleIdentifier, version: "2.5.0",
            minimumSystemVersion: "14.0", storeID: "123")
        ])
      model.startupItems.showPreview(
        items: [
          LaunchItem(
            label: "com.example.editor.agent",
            plist: URL(
              fileURLWithPath: "/Users/demo/Library/LaunchAgents/com.example.editor.agent.plist"),
            scope: .user,
            program: "/Applications/Editor.app/Contents/MacOS/agent", runAtLoad: true,
            keepAlive: false, disabledInPlist: false),
          LaunchItem(
            label: "com.example.sync.agent",
            plist: URL(fileURLWithPath: "/Library/LaunchAgents/com.example.sync.agent.plist"),
            scope: .allUsers,
            program: "/Applications/Sync.app/Contents/MacOS/agent", runAtLoad: true,
            keepAlive: true, disabledInPlist: false),
          LaunchItem(
            label: "com.example.backup.daemon",
            plist: URL(fileURLWithPath: "/Library/LaunchDaemons/com.example.backup.daemon.plist"),
            scope: .system,
            program: "/Library/PrivilegedHelperTools/com.example.backup", runAtLoad: true,
            keepAlive: true, disabledInPlist: false),
        ], status: LaunchStatus(loaded: ["com.example.editor.agent": 2048]))
      model.homebrewServices.showPreview(
        (try? HomebrewServices.parse(
          #"""
          [
            {"name":"redis","status":"started","user":"demo"},
            {"name":"postgresql@17","status":"none"},
            {"name":"backup-timer","status":"scheduled","user":"demo"},
            {"name":"nginx","status":"error","user":"root","file":"/Library/LaunchDaemons/homebrew.mxcl.nginx.plist","exit_code":256}
          ]
          """#
        )) ?? [])
      for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        guard let appearance = NSAppearance(named: name) else { continue }
        NSApp.appearance = appearance
        for section in AppServicesSection.allCases {
          model.settings.appClonesEnabled = section == .clones
          model.settings.appServicesSection = section
          // 覆盖宽窗口的列分配和窄窗口的工具栏换行；保持原有截图文件名。
          for (width, sizeSuffix) in [(CGFloat(1050), ""), (1240, "-wide"), (760, "-compact")] {
            write(
              AppManagementPage().appLanguageEnvironment().frame(width: width, height: 560),
              model: model, appearance: appearance,
              to: outputDirectory.appendingPathComponent(
                "apps-\(section.rawValue)-\(suffix)\(sizeSuffix).png"))
          }
        }
      }
      return
    }

    // 定向诊断不启动指标采样或 AI 日志扫描；demo 仅用于布局走查。
    if CommandLine.arguments.contains("--apple-intelligence-only") {
      let demo = CommandLine.arguments.contains("--demo")
      let report =
        demo
        ? AppleIntelligenceDiagnostics.Report.example
        : ((try? await AppleIntelligenceDiagnostics.load()) ?? .unreadable)
      if !demo {
        let path = outputDirectory.appendingPathComponent("report.json")
        do { try JSONEncoder().encode(report).write(to: path) } catch {
          reportFailure(path, error: error)
          return
        }
      }
      let suite = "XStats.appleIntelligenceSnapshot.\(UUID().uuidString)"
      let defaults = UserDefaults(suiteName: suite)!
      defer { defaults.removePersistentDomain(forName: suite) }
      let settings = AppSettings(defaults: defaults)
      settings.language = L10n.language
      let model = AppModel(
        settings: settings, historyURL: nil)
      for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        guard let appearance = NSAppearance(named: name) else { continue }
        NSApp.appearance = appearance
        write(
          AppleIntelligenceDetailsPopover(report: report), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("apple-intelligence-\(suffix).png"))
        write(
          AppleIntelligenceStatusRow(status: .unavailable).padding(DS.Space.s3).frame(width: 600),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("apple-intelligence-row-\(suffix).png"))
      }
      return
    }

    if CommandLine.arguments.contains("--cleaner-review-only") {
      let suite = "XStats.cleanerReviewSnapshot.\(UUID())"
      guard let defaults = UserDefaults(suiteName: suite) else { return }
      defer { defaults.removePersistentDomain(forName: suite) }
      let settings = AppSettings(defaults: defaults)
      settings.language = L10n.language
      settings.cleanerEnabled = true
      settings.panelTab = .cleaner
      settings.cleanExcludedPaths = ["/Users/demo/Library/Caches/com.example.kept"]
      let model = AppModel(
        settings: settings, historyURL: nil)
      guard let rule = RuleCatalog.rules().first(where: { $0.id == "system.caches" }) else {
        return
      }
      let items = (1...12).map { index in
        CleanItem(
          url: URL(fileURLWithPath: "/Users/demo/Library/Caches/com.example.application\(index)"),
          size: UInt64(index * 1_000_000))
      }
      let scan = RuleScan(
        rule: rule, items: items, skippedCount: 2, blocked: nil,
        skippedReasons: [.recentlyModified: 1, .excluded: 1], unreadableCount: 1)
      let otherScans = RuleCatalog.rules().filter { $0.id != rule.id }.map { rule in
        if ["preview.teams", "preview.zed"].contains(rule.id) {
          return RuleScan(
            rule: rule,
            items: [
              CleanItem(
                url: URL(fileURLWithPath: "/Users/demo/Library/Caches/\(rule.id)"),
                size: 24_000_000)
            ], skippedCount: 0, blocked: nil)
        }
        if rule.id == "preview.chatgpt" {
          return RuleScan(
            rule: rule, items: [], skippedCount: 0, blocked: .appRunning("ChatGPT"))
        }
        return RuleScan(rule: rule, items: [], skippedCount: 0, blocked: nil)
      }
      // 产物演示只扫描临时夹具；使用真实扫描结果保证选择契约与生产一致。
      let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(
        "XStats-cleaner-demo-\(UUID())")
      defer { try? FileManager.default.removeItem(at: fixture) }
      do {
        for project in ["Atlas", "Boreal", "Studio"] {
          for path in ["package.json", "node_modules/example/index.js", "build/output.bin"] {
            let url = fixture.appendingPathComponent("Projects/\(project)/\(path)")
            try FileManager.default.createDirectory(
              at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 65, count: path == "package.json" ? 2 : 256_000).write(to: url)
          }
        }
      } catch {
        reportFailure(fixture, error: error)
        return
      }
      settings.projectPurgeConfiguredPaths = [fixture.appendingPathComponent("Projects").path]
      let projectScan = await ProjectPurge.scan(home: fixture.path)
      model.projectPurge.showPreview(projectScan)
      if let first = projectScan.items.first { model.projectPurge.toggle(first) }
      // 历史空项、缓存残留与正在运行的已安装应用；其余未安装空项应从截图中消失。
      settings.cleanObservedApplicationRuleIDs = ["preview.zoom"]
      let applications = CacheApplicationInventory(
        rules: RuleCatalog.rules(), applications: [], isComplete: true,
        runningNames: ["ChatGPT"])
      model.cleaner.showPreview([scan] + otherScans, applications: applications)
      model.cleaner.toggle(items[0], in: scan)
      for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        guard let appearance = NSAppearance(named: name) else { continue }
        NSApp.appearance = appearance
        write(
          VStack(spacing: 0) {
            PageHeader(cleanerTab: .constant(.clean))
            CleanerPage()
          }.appLanguageEnvironment().frame(width: 900, height: 700), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("cleaner-partial-\(suffix).png"))
        write(
          VStack(spacing: 0) {
            PageHeader(cleanerTab: .constant(.optimize))
            CleanerPage(tab: .constant(.optimize))
          }.appLanguageEnvironment().frame(width: 900, height: 700),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("cleaner-optimize-\(suffix).png"))
        write(
          SpotlightRepairSheet().appLanguageEnvironment().frame(width: 600),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("spotlight-repair-\(suffix).png"))
        write(
          ProjectPurgeWindowView().frame(width: 720, height: 680), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("project-purge-\(suffix).png"))
        write(
          CleanerReviewSheet(scan: scan, cleaner: model.cleaner), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("cleaner-review-\(suffix).png"))
        write(
          CleanerExclusionsSheet(cleaner: model.cleaner), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("cleaner-exclusions-\(suffix).png"))
        let originalExclusions = settings.cleanExcludedPaths
        settings.cleanExcludedPaths = (0..<50).map { "/Users/demo/kept/\($0)" }
        write(
          CleanerReviewSheet(scan: scan, cleaner: model.cleaner), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("cleaner-review-limit-\(suffix).png"))
        write(
          CleanerExclusionsSheet(cleaner: model.cleaner), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("cleaner-exclusions-limit-\(suffix).png"))
        settings.cleanExcludedPaths = originalExclusions
      }
      if CommandLine.arguments.contains("--native-preview") {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .aqua)
        let window = NSWindow(
          contentRect: NSRect(x: 100, y: 100, width: 720, height: 680),
          styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered,
          defer: false)
        window.title = "XStats · UI Preview"
        window.isReleasedWhenClosed = false
        WindowChrome.apply(to: window)
        window.contentView = NSHostingView(rootView: ProjectPurgeWindowView().environment(model))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        try? await Task.sleep(for: .seconds(120))
        window.orderOut(nil)
      }
      // 清单截图使用演示候选，覆盖应用缓存、开发者项目与长译文，不查询本机工具。
      model.cleaner.showPreview(
        RuleCatalog.rules().enumerated().map { index, rule in
          let path =
            switch rule.id {
            case "app.claude": "/Users/demo/Library/Application Support/Claude/Cache"
            case "app.antigravity": "/Users/demo/Library/Application Support/Antigravity/Cache"
            case "app.qoder": "/Users/demo/Library/Application Support/Qoder/CachedData"
            case "app.codebuddy": "/Users/demo/Library/Application Support/CodeBuddy/Cache"
            case "app.codex": "/Users/demo/Library/Caches/Codex/Default/Cache"
            case "app.slack": "/Users/demo/Library/Application Support/Slack/Cache"
            case "app.discord": "/Users/demo/Library/Application Support/discord/Cache"
            case "app.teamsClassic": "/Users/demo/Library/Application Support/Microsoft/Teams/Cache"
            default: "/Users/demo/Library/Caches/" + rule.id
            }
          let items =
            rule.category == .developer || rule.id.hasPrefix("app.")
            ? [
              CleanItem(
                url: URL(fileURLWithPath: path),
                size: UInt64(index + 1) * 1_000_000)
            ]
            : []
          return RuleScan(rule: rule, items: items, skippedCount: 0, blocked: nil)
        })
      for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        guard let appearance = NSAppearance(named: name) else { continue }
        NSApp.appearance = appearance
        write(
          CleanerPage().appLanguageEnvironment().frame(width: 1000, height: 1650), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("developer-cleanup-catalog-\(suffix).png"))
      }
      return
    }

    if CommandLine.arguments.contains("--uninstaller-only") {
      let suite = "XStats.uninstallerSnapshot.\(UUID())"
      guard let defaults = UserDefaults(suiteName: suite) else { return }
      defer { defaults.removePersistentDomain(forName: suite) }
      let settings = AppSettings(defaults: defaults)
      settings.language = L10n.language
      let model = AppModel(
        settings: settings, historyURL: nil)
      let app = InstalledApp(
        url: URL(fileURLWithPath: "/Applications/Demo.app"), name: "Demo",
        bundleIdentifier: "com.example.demo", version: "1.0", teamIdentifier: nil)
      let items = [
        AppLeftover(url: app.url, kind: .application, size: 20_000_000),
        AppLeftover(
          url: URL(fileURLWithPath: "/Users/demo/Library/Caches/com.example.demo"), kind: .caches,
          size: 2_000_000),
        AppLeftover(
          url: URL(
            fileURLWithPath: "/Users/demo/Library/Group Containers/group.com.example.shared"),
          kind: .containers, size: 1_000_000, requiresReview: true),
      ]
      for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        guard let appearance = NSAppearance(named: name) else { continue }
        NSApp.appearance = appearance
        for removed in [false, true] {
          model.uninstaller.showPreview(
            app: app, items: removed ? Array(items.dropFirst()) : items, applicationRemoved: removed
          )
          let state = removed ? "retry" : "selected"
          write(
            UninstallConfirmationSheet(app: app, uninstaller: model.uninstaller), model: model,
            appearance: appearance,
            to: outputDirectory.appendingPathComponent("uninstaller-confirm-\(state)-\(suffix).png")
          )
        }
        model.uninstaller.showPreview(
          app: app, items: items, applicationRemoved: false, scanIncomplete: true)
        write(
          UninstallConfirmationSheet(app: app, uninstaller: model.uninstaller), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("uninstaller-confirm-incomplete-\(suffix).png")
        )
      }
      return
    }

    if CommandLine.arguments.contains("--timer-only") {
      renderTimers(outputDirectory: outputDirectory)
      if CommandLine.arguments.contains("--verify-runtime") {
        do { try await verifyTimerRuntime(outputDirectory: outputDirectory) } catch {
          reportFailure(outputDirectory.appendingPathComponent("timer-runtime.json"), error: error)
        }
      }
      return
    }

    if CommandLine.arguments.contains("--rest-hud-only") {
      renderRestHUD(outputDirectory: outputDirectory)
      return
    }

    if CommandLine.arguments.contains("--wellness-only") {
      renderWellness(outputDirectory: outputDirectory)
      if CommandLine.arguments.contains("--verify-runtime") {
        do { try await verifyWellnessRuntime(outputDirectory: outputDirectory) } catch {
          reportFailure(outputDirectory.appendingPathComponent("runtime.json"), error: error)
        }
      }
      return
    }

    if CommandLine.arguments.contains("--readme-only") {
      await renderReadme(outputDirectory: outputDirectory)
      return
    }

    if CommandLine.arguments.contains("--features-only") {
      await renderFeatures(outputDirectory: outputDirectory)
      await renderAudio(outputDirectory: outputDirectory, demo: true)
      renderCalendar(outputDirectory: outputDirectory, gallery: true)
      return
    }

    // 日历快照只渲染固定日期，不启动系统采样、AI 扫描或磁盘扫描。
    if CommandLine.arguments.contains("--calendar-only") {
      renderCalendar(outputDirectory: outputDirectory)
      return
    }
    if CommandLine.arguments.contains("--audio-only") {
      await renderAudio(outputDirectory: outputDirectory)
      return
    }
    if CommandLine.arguments.contains("--connections-only") {
      await renderConnections(outputDirectory: outputDirectory)
      return
    }
    if CommandLine.arguments.contains("--display-only") {
      await renderDisplays(outputDirectory: outputDirectory)
      return
    }
    if CommandLine.arguments.contains("--menubar-only") {
      await renderMenuBar(outputDirectory: outputDirectory)
      return
    }

    let defaults = UserDefaults(suiteName: "XStats.snapshot") ?? .standard
    let settings = AppSettings(defaults: defaults)
    settings.language = L10n.language
    settings.enabledMonitoringModules = Set(MonitoringModule.allCases)
    settings.menuBarItems = [
      .cpu, .gpu, .memory, .network, .disk, .temperature, .battery, .aiUsage,
    ]
    settings.aiUsageEnabled = true
    settings.cleanerEnabled = true
    settings.processesEnabled = true
    settings.portsEnabled = true
    // 历史页用示例数据：最近 24 小时每分钟一条，中间留一段“睡眠”空档
    let historyURL = FileManager.default.temporaryDirectory.appendingPathComponent(
      "xstats-snapshot-history.sqlite")
    try? FileManager.default.removeItem(at: historyURL)
    if let database = try? HistoryDatabase(url: historyURL) {
      let now = Int(Date().timeIntervalSince1970) / 60 * 60
      for index in 0..<(24 * 60) where !(600..<780).contains(index) {
        let t = Double(index)
        let wave = (sin(t / 90) + 1) / 2
        await database.insert(
          HistoryRecord(
            minute: now - (24 * 60 - index) * 60,
            cpu: 0.08 + wave * 0.3, cpuMax: min(1, 0.2 + wave * 0.6),
            memory: 0.55 + wave * 0.2, pressure: index % 400 == 0 ? 4 : 1,
            download: 200_000 + wave * 3_000_000, upload: 40_000 + wave * 400_000,
            gpu: index % 3 == 0 ? wave * 0.4 : nil, temperature: 45 + wave * 30,
            power: index > 1200 ? 20 + wave * 25 : nil))
      }
    }
    let model = AppModel(
      settings: settings, historyURL: historyURL,
      magpieClient: ReadmeMagpieProvider())
    await model.aiUsage.refresh()
    model.displays.refreshCatalog()
    model.isMainWindowVisible = true
    model.network.setVisibility(inMenuBar: true, detailVisible: true)

    // 采集约 12 秒的真实数据，让历史曲线有内容
    var demand = MetricsDemand()
    demand.cpu = true
    demand.generation = settings.monitoringGeneration
    demand.interval = .milliseconds(250)
    demand.memory = true
    demand.network = true
    demand.gpu = true
    demand.disk = true
    demand.battery = true
    demand.processes = true
    demand.temperatures = Set(TemperatureGroup.allCases)
    demand.fans = true
    demand.power = true
    demand.cpuFrequency = true
    demand.diskDetail = true
    await model.hub.update(demand)
    await model.hub.start { snapshot in model.handle(snapshot) }
    try? await Task.sleep(for: .seconds(12))
    await model.hub.stop()
    model.network.setVisibility(inMenuBar: false, detailVisible: false)
    model.network.maskForSnapshot()
    // 端口页只用匿名演示数据：保留文档保留地址与虚构进程，不读取本机 socket
    let uid = getuid()
    let demoPorts: [PortSocket] = [
      PortSocket(
        pid: 501, name: "web-server", uid: uid, socketID: 501, transport: .tcp,
        state: .listening, localAddress: nil, localPort: 3000),
      PortSocket(
        pid: 502, name: "database", uid: uid, socketID: 502, transport: .tcp,
        state: .listening, localAddress: nil, localPort: 5432),
      PortSocket(
        pid: 503, name: "browser", uid: uid, socketID: 503, transport: .tcp,
        state: .established, localAddress: "192.0.2.2", localPort: 51234,
        remoteAddress: "192.0.2.10", remotePort: 443),
      PortSocket(
        pid: 504, name: "sync-agent", uid: uid, socketID: 504, transport: .tcp,
        state: .established, localAddress: "192.0.2.2", localPort: 51300,
        remoteAddress: "198.51.100.7", remotePort: 443),
    ]
    model.ports.showDemo(
      sockets: demoPorts,
      rates: [
        503: NetworkProcessRate(name: "browser", download: 2_400_000, upload: 180_000),
        504: NetworkProcessRate(name: "sync-agent", download: 12_000, upload: 56_000),
      ])
    // 清理页展示真实扫描结果（只读，不删除任何文件）
    model.cleaner.scan()
    while model.cleaner.isBusy { try? await Task.sleep(for: .milliseconds(200)) }
    model.history.load(.day)
    model.startupItems.refresh()
    try? await Task.sleep(for: .seconds(2))
    // 固定的虚构更新仅用于离屏截图，不随正式发布版本推进，也不执行检查或安装。
    // .invalid 是演示地址；中英文摘要沿用真实更新的语言选择规则。
    model.updates.showPreview(
      UpdateRelease(
        version: "9.9.9", build: "9999", date: "2026-10-01", minimumSystem: "14.0",
        url: URL(string: "https://example.invalid/XStats-9.9.9-AppleSilicon.zip")!,
        sha256: String(repeating: "0", count: 64),
        size: 9_600_000, dmg: URL(string: "https://example.invalid/XStats-9.9.9-AppleSilicon.dmg"),
        notes: ["优化菜单栏弹窗的显示与交互", "改善日历布局与农历显示", "减少后台重复计算，保持原有采样频率"],
        changelog: URL(string: "https://github.com/ysicing/XStats/blob/main/CHANGELOG.md"),
        englishNotes: [
          "Improve menu bar popover display and interaction",
          "Improve calendar layout and lunar date display",
          "Reduce repeated background work while preserving sampling rates",
        ]))

    for (appearanceName, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
      guard let appearance = NSAppearance(named: appearanceName) else { continue }
      NSApp.appearance = appearance
      for tab in PanelTab.allCases where tab != .settingsAccount {
        settings.panelTab = tab
        write(
          MainWindowView(), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("window-\(tab.rawValue)-\(suffix).png"))
      }
      write(
        UpdatePromptView {}, model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("update-prompt-\(suffix).png"))
      write(
        LanguagePickerList(selection: settings.language) { _ in }.appLanguageEnvironment(),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("language-picker-\(suffix).png"))
      for item in MenuBarItem.allCases where item != .fan {
        write(
          PopoverRootView(item: item), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("popover-\(item.rawValue)-\(suffix).png"))
      }
      // 合并模式的面板：状态总览
      model.combinedPopoverTab = nil
      write(
        CombinedPopoverView(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("popover-combined-\(suffix).png"))
    }

    let menuBar = MenuBarRenderer.image(for: model)
    for dark in [false, true] {
      let preview = MenuBarRenderer.preview(menuBar, dark: dark)
      // 垫上菜单栏底色，便于查看
      let padded = NSImage(
        size: NSSize(width: preview.size.width + DS.Space.s4, height: preview.size.height),
        flipped: false
      ) { rect in
        NSColor(hex: dark ? 0x1F2937 : 0xE5E7EB).setFill()
        rect.fill()
        preview.draw(
          in: NSRect(x: DS.Space.s2, y: 0, width: preview.size.width, height: preview.size.height))
        return true
      }
      writePNG(
        padded, scale: 2,
        to: outputDirectory.appendingPathComponent("menubar-\(dark ? "dark" : "light").png"))
    }
    await renderConnections(outputDirectory: outputDirectory)
    print(tr("截图已输出到 \(outputDirectory.path)"))
  }

  /// 固定的虚构连接只用于布局走查；不激活系统扩展，不读取本机连接。
  private static func renderConnections(outputDirectory: URL) async {
    guard NetworkMonitorSupport.isAvailable else { return }
    let suite = "XStats.connectionsSnapshot.\(UUID())"
    guard let defaults = UserDefaults(suiteName: suite) else { return }
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.language = L10n.language
    settings.networkConnectionsEnabled = true
    settings.panelTab = .connections
    let model = AppModel(
      settings: settings, historyURL: nil)
    let demo: [(String, String?, String?, UInt16, ConnectionTransport)] = [
      (
        "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari",
        "192.0.2.10", "example.invalid", 443, .tcp
      ),
      (
        "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari",
        "2001:db8::10", "static.assets.network-observation.demo.example.invalid", 443, .udp
      ),
      (
        "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal", "198.51.100.20",
        "server.example.invalid", 22, .tcp
      ),
      (
        "/System/Applications/Mail.app/Contents/MacOS/Mail", "203.0.113.30", "mail.example.invalid",
        993, .tcp
      ),
      (
        "/System/Applications/Mail.app/Contents/MacOS/Mail", "203.0.113.31",
        "tw.example.invalid", 443, .tcp
      ),
      (
        "/System/Applications/Mail.app/Contents/MacOS/Mail", "203.0.113.32",
        "mo.example.invalid", 443, .tcp
      ),
      ("/usr/bin/z-demo-process", nil, nil, 443, .tcp),
      ("/usr/bin/example-network-observation-background-service", "192.168.1.80", nil, 5351, .udp),
    ]
    let now = Date()
    let previewRecords = demo.enumerated().map { index, value in
      ObservedConnection(
        id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index + 1))!,
        timestamp: now.addingTimeInterval(-Double(index * 5)),
        processID: Int32(100 + index), executablePath: value.0,
        address: value.1, hostname: value.2, port: value.3, transport: value.4,
        direction: .outbound)
    }
    let end = ceil(now.timeIntervalSince1970 / 5) * 5
    var traffic: [UUID: [NetworkTrafficPoint]] = [:]
    for (index, record) in previewRecords.enumerated() {
      traffic[record.id] = (1...60).map { step in
        let wave = sin(Double(step) * 0.23 + Double(index)) + 1.4
        return NetworkTrafficPoint(
          date: Date(timeIntervalSince1970: end + Double(step * 5 - 300)),
          receivedBytesPerSecond: wave * Double(index + 1) * 9600,
          sentBytesPerSecond: wave * Double(index + 1) * 1600, segment: 0)
      }
    }
    model.connectionMonitor.showPreview(previewRecords, traffic: traffic)
    model.connectionMonitor.previewWorld = await OfflineGeography.shared.world()
    // 文档地址及归属地均为演示值；截图不发送连接数据，也不访问地理数据库下载入口。
    model.connectionMonitor.previewCountries = [
      "192.0.2.10": "CN", "2001:db8::10": "US", "198.51.100.20": "CN", "203.0.113.30": "HK",
      "203.0.113.31": "TW", "203.0.113.32": "MO",
    ]
    model.connectionMonitor.previewLocations = [
      "192.0.2.10": NetworkIPLocation.parse("中国|浙江省|杭州市|阿里|CN"),
      "198.51.100.20": NetworkIPLocation.parse("中国|广东省|\u{6df1}\u{5733}市|电信|CN"),
    ].compactMapValues { $0 }
    let historyRecords = previewRecords.enumerated().map { index, record in
      var record = record
      if index == 2 || index == 3 {
        record.closedAt = record.timestamp.addingTimeInterval(2)
      }
      return record
    }
    let originalLanguage = L10n.language
    for language: AppLanguage in [.german, .arabic] {
      L10n.configure(language)
      settings.language = language
      if let appearance = NSAppearance(named: .aqua) {
        NSApp.appearance = appearance
        write(
          NetworkConnectionsPage(
            mode: .history, grouping: .country,
            expandedRegions: ["CN", "CN|浙江"]
          )
          .frame(width: 900, height: 640).background(DS.Palette.background)
          .appLanguageEnvironment(),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent(
            "connections-history-\(language.languageCode).png"))
      }
    }
    L10n.configure(originalLanguage)
    settings.language = originalLanguage
    for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
      guard let appearance = NSAppearance(named: name) else { continue }
      NSApp.appearance = appearance
      model.connectionMonitor.setObservationPaused(false)
      write(
        MainWindowView(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("connections-window-\(suffix).png"))
      write(
        NetworkConnectionsPage().frame(width: 900, height: 640).background(DS.Palette.background)
          .appLanguageEnvironment(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("connections-page-wide-\(suffix).png"))
      write(
        NetworkConnectionsPage(showsMap: false)
          .frame(width: 1040, height: 660).background(DS.Palette.background)
          .appLanguageEnvironment(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("connections-ranking-\(suffix).png"))
      model.connectionMonitor.showPreview(historyRecords, traffic: traffic)
      for width: CGFloat in [1225, 720] {
        write(
          NetworkConnectionsPage(mode: .history)
            .frame(width: width, height: 760).background(DS.Palette.background)
            .appLanguageEnvironment(), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent(
            "connections-layout-\(Int(width))-\(suffix).png"))
      }
      model.connectionMonitor.showPreview(historyRecords)
      write(
        NetworkConnectionsPage(mode: .history)
          .frame(width: 1225, height: 760).background(DS.Palette.background)
          .appLanguageEnvironment(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("connections-layout-empty-\(suffix).png"))
      model.connectionMonitor.showPreview(previewRecords, traffic: traffic)
      for expanded: Bool in [false, true] {
        write(
          NetworkConnectionsPage(
            mode: .history, grouping: .country,
            expandedRegions: expanded ? ["CN", "CN|浙江", "CN|广东"] : []
          )
          .frame(width: 900, height: 640).background(DS.Palette.background)
          .appLanguageEnvironment(),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent(
            "connections-history-regions-\(expanded ? "expanded" : "collapsed")-\(suffix).png"))
      }
      for scale: CGFloat in [1, 3] {
        write(
          VStack(alignment: .leading, spacing: DS.Space.s3) {
            HStack {
              Text(tr("连接地区分布")).dsFont(.lg, weight: .semibold)
              Spacer()
              Text(tr("示例数据")).dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
            }
            ConnectionMapSurface(
              world: model.connectionMonitor.previewWorld, records: previewRecords,
              observedRecords: previewRecords,
              countries: model.connectionMonitor.previewCountries,
              locations: model.connectionMonitor.previewLocations,
              isReading: false, interactive: true,
              initialViewport: NetworkMapViewport(scale: scale), selectCountry: { _ in }
            ).frame(height: 480)
          }
          .padding(DS.Space.s4).frame(width: 920).background(DS.Palette.background)
          .appLanguageEnvironment(),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("connections-map-\(Int(scale))x-\(suffix).png")
        )
      }
      model.connectionMonitor.setObservationPaused(true)
      write(
        NetworkConnectionsPage().frame(width: 900, height: 640).background(DS.Palette.background)
          .appLanguageEnvironment(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("connections-paused-\(suffix).png"))
      model.featureSettingsTab = .optional
      write(
        FeatureSettings().frame(width: 680).appLanguageEnvironment(), model: model,
        appearance: appearance,
        to: outputDirectory.appendingPathComponent("connections-settings-\(suffix).png"))
      model.networkComponent.showPreview(nil)
      write(
        NetworkComponentManagementView().appLanguageEnvironment(), model: model,
        appearance: appearance,
        to: outputDirectory.appendingPathComponent("component-install-\(suffix).png"))
      // 9.9.9/9999 明确标记为虚构版本，避免截图冒充实际已安装或已发布的组件。
      var component = NetworkComponentStatus(
        componentVersion: "9.9.9", componentBuild: "9999",
        extensionVersion: "9.9.9", extensionBuild: "9999",
        observationMachService: "example.invalid",
        registration: .enabled, filterEnabled: true)
      model.networkComponent.showPreview(component)
      write(
        NetworkComponentManagementView().appLanguageEnvironment(), model: model,
        appearance: appearance,
        to: outputDirectory.appendingPathComponent("component-installed-\(suffix).png"))
      component.registration = .requiresApproval
      model.networkComponent.showPreview(component)
      write(
        NetworkComponentManagementView().appLanguageEnvironment(), model: model,
        appearance: appearance,
        to: outputDirectory.appendingPathComponent("component-approval-\(suffix).png"))
      component.registration = .enabled
      component.update = .init(phase: .available, version: "9.9.10")
      model.networkComponent.showPreview(component)
      write(
        NetworkComponentManagementView().appLanguageEnvironment(), model: model,
        appearance: appearance,
        to: outputDirectory.appendingPathComponent("component-update-\(suffix).png"))
    }
  }

  /// 使用隔离偏好只读取设备；不请求权限，不创建 tap，不修改系统音量或路由。
  private static func renderAudio(outputDirectory: URL, demo: Bool = false) async {
    let suite = "XStats.audioSnapshot.\(UUID())"
    guard let defaults = UserDefaults(suiteName: suite) else { return }
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.language = L10n.language
    settings.audioEnabled = true
    settings.menuBarItems = [.audio]
    settings.panelTab = .audio
    let model = AppModel(
      settings: settings, historyURL: nil)
    if demo || CommandLine.arguments.contains("--audio-demo") {
      let builtIn = AudioDeviceInfo(
        id: 1, uid: "demo.builtin", name: tr("系统默认输出"), hasInput: true, hasOutput: true,
        inputVolume: 0.4, outputVolume: 0.5, inputMuted: true, outputMuted: false,
        canSetInputVolume: true, canSetOutputVolume: true, canSetInputMute: true,
        canSetOutputMute: true)
      let external = AudioDeviceInfo(id: 2, uid: "demo.usb", name: "USB Audio", hasOutput: true)
      let headphones = AudioDeviceInfo(
        id: 3, uid: "demo.bluetooth", name: "Studio Headphones", hasInput: true, hasOutput: true,
        inputVolume: 0.4, outputVolume: 0.5, inputMuted: false, outputMuted: false,
        canSetInputVolume: true, canSetOutputVolume: true, canSetInputMute: true,
        canSetOutputMute: true, bluetoothAddress: "AA-BB-CC-DD-EE-FF")
      let apps = [
        AudioApplication(
          id: "demo.playing", name: "Music",
          bundleURL: URL(fileURLWithPath: "/System/Applications/Music.app"), processObjectIDs: [1],
          isPlaying: true),
        AudioApplication(
          id: "demo.paused", name: "Browser",
          bundleURL: URL(fileURLWithPath: "/Applications/Safari.app"), processObjectIDs: [2],
          isPlaying: false),
        AudioApplication(
          id: "demo.default", name: "Video Player",
          bundleURL: URL(fileURLWithPath: "/System/Applications/QuickTime Player.app"),
          processObjectIDs: [3], isPlaying: true),
        // 注册了音频上下文但从未播放、也未调整的进程不应出现在控制列表。
        AudioApplication(
          id: "com.apple.dock", name: "Dock", processObjectIDs: [4], isPlaying: false),
        AudioApplication(
          id: "com.apple.controlcenter", name: "Control Center", processObjectIDs: [5],
          isPlaying: false),
        AudioApplication(
          id: "com.apple.AppStore", name: "App Store", processObjectIDs: [6], isPlaying: false),
      ]
      model.audio.showPreview(
        AudioHardwareSnapshot(
          devices: [builtIn, external, headphones], outputID: 3, inputID: 1, applications: apps),
        volumes: ["demo.playing": AudioAppVolume(level: 1.6)!],
        outputs: ["demo.playing": "demo.usb", "demo.paused": "demo.missing"],
        bluetoothDevices: [
          BluetoothAudioDevice(
            address: "AA-BB-CC-DD-EE-FF", name: "Studio Headphones", hasInput: true, hasOutput: true
          )
        ])
    } else {
      model.audio.setDemand(enabled: true, visible: true, menuVisible: true)
      // HAL 串行队列事件发布到主线程后再离屏测量。
      try? await Task.sleep(for: .milliseconds(300))
    }
    for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
      guard let appearance = NSAppearance(named: name) else { continue }
      NSApp.appearance = appearance
      write(
        PopoverRootView(item: .audio), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("audio-\(suffix).png"))
      write(
        MainWindowView(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("audio-window-\(suffix).png"))
    }
    model.audio.stop()
  }

  /// HUD 样式与状态用独立偏好和演示时钟渲染，不启动计时或写入用户统计。
  private static func renderRestHUD(outputDirectory: URL) {
    let suite = "XStats.restHUDSnapshot.\(UUID())"
    guard let defaults = UserDefaults(suiteName: suite) else { return }
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.language = L10n.language
    settings.restEnabled = true
    let model = AppModel(
      settings: settings, historyURL: nil)
    if CommandLine.arguments.contains("--native-preview") {
      settings.restHUDStyle = .hourglass
      model.rest.showPreview(phase: .work, action: .pause)
      model.wellness.showPreview(activities: [], at: Date(), eyeRest: false)
      let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
      var panels: [RestPanel] = []
      for (index, name) in [NSAppearance.Name.aqua, .darkAqua].enumerated() {
        let panel = RestPanel(
          contentRect: NSRect(
            x: visible.midX - 290 + CGFloat(index) * 304,
            y: visible.midY - 92, width: 276, height: 184),
          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.appearance = NSAppearance(named: name)
        panel.hudDragEnabled = true
        panel.onEscape = { [weak panel] in panel?.orderOut(nil) }
        panel.contentView = NSHostingView(
          rootView: RestHUDView(
            rest: model.rest, close: { [weak panel] in panel?.orderOut(nil) },
            wellness: model.wellness
          )
          .environment(model).environment(\.colorScheme, index == 0 ? .light : .dark))
        panel.orderFrontRegardless()
        panels.append(panel)
      }
      defer { for panel in panels { panel.close() } }
      let path = outputDirectory.appendingPathComponent("native-windows.json")
      do {
        let records = panels.enumerated().map {
          [
            "appearance": $0.offset == 0 ? "light" : "dark",
            "windowNumber": $0.element.windowNumber,
          ] as [String: Any]
        }
        try JSONSerialization.data(withJSONObject: records, options: [.prettyPrinted]).write(
          to: path)
      } catch {
        reportFailure(path, error: error)
        return
      }
      // 真正的玻璃由 WindowServer 合成，离屏 cacheDisplay 无法验证；限时展示且不启动真实计时。
      RunLoop.main.run(until: Date().addingTimeInterval(45))
      return
    }
    for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
      guard let appearance = NSAppearance(named: name) else { continue }
      NSApp.appearance = appearance
      for style in RestHUDStyle.allCases {
        settings.restHUDStyle = style
        for (state, phase, action, eyeRest) in [
          ("focus", RestPhase.work, RestPrimaryAction.pause, false),
          ("paused", .work, .resume, false),
          ("break", .rest, .pause, false),
          ("eye-rest", .work, .pause, true),
        ] {
          model.rest.showPreview(phase: phase, action: action)
          model.wellness.showPreview(activities: [], at: Date(), eyeRest: eyeRest)
          write(
            RestHUDView(rest: model.rest, close: {}, wellness: model.wellness), model: model,
            appearance: appearance,
            to: outputDirectory.appendingPathComponent(
              "hud-\(style.rawValue)-\(state)-\(suffix).png"))
        }
      }
    }
  }

  /// 在独立原生窗口中采样短时进程成本；不创建通知管理器，也不访问用户数据库。
  private static func verifyWellnessRuntime(outputDirectory: URL) async throws {
    let suite = "XStats.wellnessRuntime.\(UUID())"
    guard let defaults = UserDefaults(suiteName: suite) else {
      throw CocoaError(.coderInvalidValue)
    }
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.wellnessEnabled = true
    settings.language = L10n.language
    settings.wellnessPreferences.background = .rotation
    let model = AppModel(
      settings: settings, historyURL: nil)
    model.rest.sync()
    model.wellness.sync()
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 560, height: 580),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.title = "XStats · " + tr("护眼休息")
    window.contentView = NSHostingView(
      rootView: WellnessEyeRestView(wellness: model.wellness)
        .environment(model).frame(width: 560, height: 580))
    let reminderPanel = RestReminderPanel()
    var reminderPlacement: WellnessReminderDisplay?
    defer {
      reminderPanel.dismiss()
      window.orderOut(nil)
      model.rest.stop()
    }
    var observations: [[String: Any]] = []
    for (phase, seconds) in [
      ("idle", 3.0), ("edge_blink", 2.0), ("edge_expired", 2.0),
      ("center_blink", 1.2), ("center_expired", 2.4),
      ("center_water", 1.5), ("center_dismissed", 1.0),
      ("eye_rest_visible", 4.0), ("between_rounds", 1.0), ("next_eye_rest_visible", 4.0),
      ("closed", 3.0),
    ] {
      switch phase {
      case "edge_blink", "center_blink", "center_water":
        let pointer = NSEvent.mouseLocation
        let placement: WellnessReminderDisplay = phase == "edge_blink" ? .edge : .center
        let kind: HealthReminderKind = phase == "center_water" ? .water : .blink
        let motion: RestReminderContent.Motion = kind == .water ? .drink(.hop) : .blink(.sway)
        guard let screen = NSScreen.restTriggerScreen(at: pointer),
          reminderPanel.present(
            RestReminderContent(
              kind: kind, combinesBreaks: false, autoStarts: false,
              language: settings.language, start: {}, postpone: {}, motion: motion,
              placement: placement),
            on: screen, pointer: pointer,
            onExpire: { [weak reminderPanel] in reminderPanel?.dismiss() })
        else { throw CocoaError(.featureUnsupported) }
        reminderPlacement = placement
      case "center_dismissed":
        reminderPanel.dismiss()
      case "eye_rest_visible", "next_eye_rest_visible":
        model.wellness.startBreak(.eye)
        window.center()
        window.orderFrontRegardless()
      case "between_rounds", "closed":
        model.wellness.finishEyeRest(completed: false)
        window.orderOut(nil)
      default: break
      }
      try await Task.sleep(for: .milliseconds(500))  // 先让首次布局与状态切换完成。
      var before = rusage()
      getrusage(RUSAGE_SELF, &before)
      let started = ProcessInfo.processInfo.systemUptime
      try await Task.sleep(for: .seconds(seconds))
      var after = rusage()
      getrusage(RUSAGE_SELF, &after)
      let cpu =
        Double(
          after.ru_utime.tv_sec - before.ru_utime.tv_sec + after.ru_stime.tv_sec
            - before.ru_stime.tv_sec)
        + Double(
          after.ru_utime.tv_usec - before.ru_utime.tv_usec + after.ru_stime.tv_usec
            - before.ru_stime.tv_usec) / 1e6
      let elapsed = ProcessInfo.processInfo.systemUptime - started
      let isCentered =
        reminderPanel.isVisible
        && reminderPanel.screen.map {
          abs(reminderPanel.frame.midX - $0.visibleFrame.midX) < 1
            && abs(reminderPanel.frame.midY - $0.visibleFrame.midY) < 1
        } == true
      observations.append([
        "phase": phase, "seconds": elapsed, "cpuPercent": cpu / elapsed * 100,
        "peakResidentBytes": after.ru_maxrss,
        "deadlineTimer": model.wellness.hasDeadlineTimer,
        "displayTimer": model.wellness.hasDisplayTimer,
        "background": model.wellness.screenBreakPresentation?.background.rawValue ?? "",
        "restWindowVisible": window.isVisible,
        "edgeVisible": reminderPlacement == .edge && reminderPanel.isVisible,
        "edgeIsKey": reminderPlacement == .edge && reminderPanel.isKeyWindow,
        "edgeIgnoresMouseEvents": reminderPlacement == .edge && reminderPanel.ignoresMouseEvents,
        "edgeHasContent": reminderPlacement == .edge && reminderPanel.contentView != nil,
        "reminderVisible": reminderPanel.isVisible, "reminderIsKey": reminderPanel.isKeyWindow,
        "reminderIgnoresMouseEvents": reminderPanel.ignoresMouseEvents,
        "reminderHasContent": reminderPanel.contentView != nil, "reminderCentered": isCentered,
      ])
    }
    await model.wellness.prepareForTermination()
    let report: [String: Any] = [
      "demo": true, "pid": ProcessInfo.processInfo.processIdentifier,
      "observations": observations,
      "timersReleased": !model.wellness.hasDisplayTimer && !model.wellness.hasDeadlineTimer,
    ]
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
      .write(to: outputDirectory.appendingPathComponent("runtime.json"))
  }

  /// 使用隔离偏好测量真实计时器的可见、后台、挂起与关闭路径，不发系统通知。
  private static func verifyTimerRuntime(outputDirectory: URL) async throws {
    let suite = "XStats.timerRuntime.\(UUID())"
    guard let defaults = UserDefaults(suiteName: suite) else {
      throw CocoaError(.coderInvalidValue)
    }
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.restEnabled = true
    let rest = RestController(settings: settings, localDefaults: defaults, sharedDefaults: nil)
    let timer = TimerController(rest: rest, settings: settings)
    let wellness = WellnessController(
      rest: rest, settings: settings, store: WellnessActivityStore(url: nil))
    defer {
      wellness.suspend()
      timer.stop()
      rest.stop()
    }
    rest.sync()
    var observations: [[String: Any]] = []
    for phase in [
      "idle", "visible", "hidden", "suspended", "manual-break", "screen-off-break", "break-ended",
      "disabled",
    ] {
      switch phase {
      case "visible":
        timer.select(.countdown)
        timer.setPageVisible(true)
        timer.startPauseCountdown()
        timer.startPauseStopwatch()
      case "hidden": timer.setPageVisible(false)
      case "suspended": timer.suspend()
      case "manual-break":
        timer.resume()
        wellness.startBreak(.short)
      case "screen-off-break": wellness.suspend(preservingRest: true)
      case "break-ended": wellness.finishEyeRest(completed: false)
      case "disabled":
        timer.resume()
        settings.restEnabled = false
        timer.sync()
        wellness.sync()
      default: break
      }
      var before = rusage()
      getrusage(RUSAGE_SELF, &before)
      let started = ProcessInfo.processInfo.systemUptime
      try await Task.sleep(for: .seconds(3))
      var after = rusage()
      getrusage(RUSAGE_SELF, &after)
      let cpu =
        Double(
          after.ru_utime.tv_sec - before.ru_utime.tv_sec + after.ru_stime.tv_sec
            - before.ru_stime.tv_sec)
        + Double(
          after.ru_utime.tv_usec - before.ru_utime.tv_usec + after.ru_stime.tv_usec
            - before.ru_stime.tv_usec) / 1e6
      let elapsed = ProcessInfo.processInfo.systemUptime - started
      observations.append([
        "phase": phase, "seconds": elapsed, "cpuPercent": cpu / elapsed * 100,
        "peakResidentBytes": after.ru_maxrss, "displayTimer": timer.hasDisplayTimer,
        "deadlineTimer": timer.hasDeadlineTimer,
        "breakActive": wellness.isEyeRestActive, "breakDisplayTimer": wellness.hasDisplayTimer,
        "breakDeadlineTimer": wellness.hasDeadlineTimer,
      ])
    }
    try JSONSerialization.data(
      withJSONObject: ["demo": true, "observations": observations],
      options: [.prettyPrinted, .sortedKeys]
    )
    .write(to: outputDirectory.appendingPathComponent("timer-runtime.json"))
  }

  private static func renderTimers(outputDirectory: URL) {
    let suite = "XStats.timerSnapshot.\(UUID())"
    guard let defaults = UserDefaults(suiteName: suite) else { return }
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.language = L10n.language
    settings.restEnabled = true
    settings.wellnessEnabled = true
    settings.wellnessPreferences.breakEnabled = true
    let model = AppModel(
      settings: settings, historyURL: nil)
    model.rest.showPreview()
    model.wellness.showPreview(activities: [], at: Date())
    for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
      guard let appearance = NSAppearance(named: name) else { continue }
      NSApp.appearance = appearance
      model.rest.showPreview(action: .pause)
      model.timer.showPreview(.pomodoro)
      for (state, timer, breaks, page) in [
        ("combined", true, true, PanelTab.rest),
        ("timer", true, false, .rest),
        ("breaks", false, true, .wellness),
        ("disabled", false, false, .settingsFeatures),
      ] {
        settings.restEnabled = timer
        settings.wellnessEnabled = breaks
        settings.panelTab = page
        model.featureSettingsTab = .optional
        write(
          MainWindowView(), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("timer-navigation-\(state)-\(suffix).png"))
      }
      settings.restEnabled = true
      settings.wellnessEnabled = true
      for mode in TimerMode.allCases {
        model.rest.showPreview(action: mode == .pomodoro ? .pause : .startFocus)
        model.timer.showPreview(mode)
        write(
          TimerPage().frame(width: 900).appLanguageEnvironment(), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("timer-\(mode.rawValue)-\(suffix).png"))
        write(
          TimerPopover(openPage: {}, showHUD: {}, close: {}), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("timer-popover-\(mode.rawValue)-\(suffix).png")
        )
        write(
          RestHUDView(rest: model.rest, close: {}, timer: model.timer), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("timer-hud-\(mode.rawValue)-\(suffix).png"))
        model.rest.showPreview(action: mode == .pomodoro ? .resume : .startFocus)
        model.timer.showPreview(mode, paused: true)
        write(
          TimerPopover(openPage: {}, showHUD: {}, close: {}), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent(
            "timer-popover-\(mode.rawValue)-paused-\(suffix).png"))
      }
      for mode in TimerMode.allCases {
        model.timer.stop()
        model.timer.select(mode)
        model.rest.showPreview(action: .startFocus)
        write(
          TimerPopover(openPage: {}, showHUD: {}, close: {}), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent(
            "timer-popover-\(mode.rawValue)-setup-\(suffix).png"))
      }
      for kind in [ManualBreakKind.short, .long] {
        write(
          TimerPopover(showsRest: true, breakKind: kind, openPage: {}, showHUD: {}, close: {}),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent(
            "timer-popover-break-\(kind)-setup-\(suffix).png"))
      }
      write(
        RestOptionsPopover(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("timer-settings-\(suffix).png"))
      write(
        RestOptionsPopover(forBreaks: true), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("timer-break-settings-\(suffix).png"))
      for kind in ManualBreakKind.allCases {
        model.wellness.showPreview(activities: [], at: Date(), eyeRest: true, kind: kind)
        write(
          TimerPopover(showsRest: true, openPage: {}, showHUD: {}, close: {}),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent(
            "timer-popover-break-\(kind)-active-\(suffix).png"))
        write(
          RestHUDView(rest: model.rest, close: {}, wellness: model.wellness, timer: model.timer),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("timer-break-\(kind)-hud-\(suffix).png"))
      }
      model.wellness.showPreview(activities: [], at: Date())
      for state in ["disabled", "paused", "scheduled"] {
        model.wellness.resume()
        model.wellness.showPreview(activities: [], at: Date())
        settings.wellnessPreferences.breakEnabled = state != "disabled"
        if state == "paused" { model.wellness.suspend() }
        write(
          TimerPopover(showsRest: true, openPage: {}, showHUD: {}, close: {}),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent(
            "timer-popover-reminder-\(state)-\(suffix).png"))
      }
    }
  }

  private static func renderWellness(outputDirectory: URL) {
    let suite = "XStats.wellnessSnapshot.\(UUID())"
    guard let defaults = UserDefaults(suiteName: suite) else { return }
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.language = L10n.language
    settings.restEnabled = true
    settings.wellnessEnabled = true
    settings.wellnessPreferences.breakEnabled = true
    let model = AppModel(
      settings: settings, historyURL: nil)
    model.rest.showPreview()
    let now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(14 * 3600)
    let activities = (0..<7).flatMap { index -> [WellnessActivity] in
      let day = now.addingTimeInterval(-Double(index) * 86400)
      return [
        .init(
          kind: .focus, startedAt: day.addingTimeInterval(-1500), endedAt: day, completed: true),
        .init(kind: .rest, startedAt: day, endedAt: day.addingTimeInterval(300), completed: true),
      ]
    }
    settings.wellnessPreferences.reminderDisplay = .center
    settings.wellnessPreferences.setEnabled(true, for: .stand)
    settings.panelTab = .wellness
    for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
      guard let appearance = NSAppearance(named: name) else { continue }
      NSApp.appearance = appearance
      model.wellness.showPreview(activities: activities, at: now)
      for placement in WellnessReminderDisplay.allCases {
        for kind in [HealthReminderKind.stand, .water, .blink] {
          let content = RestReminderContent(
            kind: kind, combinesBreaks: kind == .stand, autoStarts: false,
            language: settings.language, start: {}, postpone: {}, placement: placement)
          let width = content.preferredWidth(fitting: NSHostingView(rootView: content).fittingSize)
          write(
            content.frame(width: width).appLanguageEnvironment(),
            model: model, appearance: appearance,
            to: outputDirectory.appendingPathComponent(
              "wellness-\(placement.rawValue)-\(kind.rawValue)-\(suffix).png"))
        }
      }
      model.rest.showPreview(action: .startFocus)
      write(
        MainWindowView(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("wellness-page-\(suffix).png"))
      for (state, phase, action) in [
        ("idle", RestPhase.work, RestPrimaryAction.startFocus),
        ("paused", .work, .resume), ("break", .rest, .pause),
        ("next-round", .work, .startNextRound),
      ] {
        model.rest.showPreview(phase: phase, action: action)
        write(
          TimerPage().frame(width: 900).appLanguageEnvironment(), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("wellness-\(state)-\(suffix).png"))
      }
      model.rest.showPreview()
      write(
        RestOptionsPopover(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("focus-settings-\(suffix).png"))
      model.rest.showPreview(action: .startFocus)
      write(
        WellnessHealthCard().padding(16).frame(width: 560).appLanguageEnvironment(), model: model,
        appearance: appearance,
        to: outputDirectory.appendingPathComponent("wellness-card-\(suffix).png"))
      for (state, width, resting, paused) in [
        ("narrow", 320.0, false, false), ("paused", 560.0, false, true),
        ("resting", 560.0, true, false),
      ] {
        model.wellness.showPreview(
          activities: activities, at: now, eyeRest: resting, remindersPaused: paused)
        write(
          WellnessHealthCard().padding(16).frame(width: width).appLanguageEnvironment(),
          model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("wellness-card-\(state)-\(suffix).png"))
      }
      model.wellness.showPreview(activities: activities, at: now)
      write(
        WellnessPreferencesSettings().padding(16).frame(width: 480).appLanguageEnvironment(),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("wellness-settings-\(suffix).png"))
      write(
        WellnessStatisticsView(wellness: model.wellness), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("wellness-statistics-\(suffix).png"))
      for (phase, remaining) in [("contract", 34.0), ("relax", 31.0)] {
        if let step = PelvicExercise.step(remaining: remaining) {
          write(
            PelvicExerciseView(
              step: step, remaining: remaining,
              companion: settings.wellnessPreferences.reminderCompanion, dismiss: {}, finish: {}
            )
            .frame(width: PelvicExerciseView.preferredWidth).appLanguageEnvironment(),
            model: model, appearance: appearance,
            to: outputDirectory.appendingPathComponent("wellness-pelvic-\(phase)-\(suffix).png"))
        }
      }
      for (kind, name, background) in [
        (ManualBreakKind.eye, "eye-rest", WellnessBackground.solid),
        (.stand, "stand-rest", .solid), (.eye, "eye-rest-mountain", .mountain),
        (.eye, "eye-rest-ocean", .ocean),
      ] {
        settings.wellnessPreferences.background = background
        model.wellness.showPreview(activities: activities, at: now, eyeRest: true, kind: kind)
        write(
          WellnessEyeRestView(wellness: model.wellness).frame(width: 1280, height: 720),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("wellness-\(name)-\(suffix).png"))
      }
      settings.wellnessPreferences.background = .solid
    }
  }

  /// README 已有功能使用临时历史库、虚构 AI 数据和设备状态，不调用真实采样/控制后端。
  private static func renderFeatures(outputDirectory: URL) async {
    let suite = "XStats.featuresSnapshot.\(UUID())"
    guard let defaults = UserDefaults(suiteName: suite) else { return }
    defer { defaults.removePersistentDomain(forName: suite) }
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(
      suite, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: temporary) }
    do {
      try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
      let historyURL = temporary.appendingPathComponent("history.sqlite")
      let database = try HistoryDatabase(url: historyURL)
      let now = Int(Date().timeIntervalSince1970) / 60 * 60
      for index in 0..<1440 where !(600..<720).contains(index) {
        let wave = (sin(Double(index) / 75) + 1) / 2
        await database.insert(
          HistoryRecord(
            minute: now - (1440 - index) * 60,
            cpu: 0.1 + wave * 0.35, cpuMax: 0.3 + wave * 0.5, memory: 0.5 + wave * 0.15,
            pressure: 1, download: 500_000 + wave * 5_000_000, upload: 100_000 + wave * 500_000,
            gpu: wave * 0.3, temperature: 40 + wave * 25, power: 12 + wave * 20))
      }
      let settings = AppSettings(defaults: defaults)
      settings.language = L10n.language
      settings.aiUsageEnabled = true

      settings.restEnabled = true
      settings.wellnessEnabled = true
      settings.historyEnabled = true
      let model = AppModel(
        settings: settings, historyURL: historyURL,
        magpieClient: ReadmeMagpieProvider()
      )
      await model.aiUsage.refresh()
      model.history.load(.day)
      while model.history.isQuerying { try await Task.sleep(for: .milliseconds(10)) }
      model.rest.showPreview()
      model.displays.showPreview(
        catalog: [
          DisplayInfo(
            target: .init(id: 1, identity: "demo.display"), name: "Demo Display", isBuiltIn: false,
            isMain: true,
            summary: "27″ · 5120×2880 · 60 Hz")
        ],
        readings: [
          1: [
            .brightness: .value(.init(current: 65, maximum: 100)),
            .contrast: .value(.init(current: 75, maximum: 100)),
            .volume: .value(.init(current: 30, maximum: 100)),
          ]
        ])
      for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        guard let appearance = NSAppearance(named: name) else { continue }
        NSApp.appearance = appearance
        write(
          AIUsagePage(initialActivityMode: .monthly).frame(width: 900).appLanguageEnvironment(),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("ai-usage-\(suffix).png"))
        write(
          HistoryPage().frame(width: 900).appLanguageEnvironment(), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("history-\(suffix).png"))
        write(
          TimerPage().frame(width: 900).appLanguageEnvironment(), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("rest-\(suffix).png"))
        settings.setModuleEnabled(.gpu, false)
        model.featureSettingsTab = .basic
        write(
          FeatureSettings().frame(width: 900).appLanguageEnvironment(), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("monitoring-features-\(suffix).png"))
        model.featureSettingsTab = .optional
        write(
          FeatureSettings().frame(width: 900).appLanguageEnvironment(), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("optional-features-\(suffix).png"))
        model.featureSettingsTab = .experimental
        settings.hostsEnabled = true
        settings.commandBarEnabled = true
        settings.launchpadEnabled = true
        write(
          FeatureSettings().frame(width: 900).appLanguageEnvironment(), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("experimental-features-\(suffix).png"))
        write(
          LauncherOptionsSheet(showsLaunchpadOptions: true), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("launchpad-options-\(suffix).png"))
        write(
          LauncherOptionsSheet(showsLaunchpadOptions: false), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("command-bar-options-\(suffix).png"))
        settings.hostsEnabled = false
        settings.commandBarEnabled = false
        settings.launchpadEnabled = false
        write(
          FeatureSettings().frame(width: 900).appLanguageEnvironment(), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("experimental-features-disabled-\(suffix).png")
        )
        settings.commandBarEnabled = true
        settings.launchpadEnabled = true
        write(
          DisabledMonitoringPage(module: .gpu).frame(width: 900).appLanguageEnvironment(),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("monitoring-disabled-\(suffix).png"))
        settings.setModuleEnabled(.gpu, true)
        write(
          PopoverRootView(item: .display).appLanguageEnvironment(), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("displays-\(suffix).png"))
        settings.setModuleEnabled(.display, false)
        write(
          PopoverRootView(item: .display).appLanguageEnvironment(), model: model,
          appearance: appearance,
          to: outputDirectory.appendingPathComponent("displays-information-only-\(suffix).png"))
        settings.setModuleEnabled(.display, true)
      }
    } catch { reportFailure(outputDirectory, error: error) }
  }

  /// 公开图库：仅用一次本机只读采样取得指标结构，覆盖全部展示数值后停止读取。
  /// AI、音频与无线详情均为虚构数据，不启动监控、读取个人日志或调用硬件控制。
  private static func renderReadme(outputDirectory: URL) async {
    let suite = "XStats.readmeSnapshot.\(UUID())"
    guard let defaults = UserDefaults(suiteName: suite) else {
      reportFailure(outputDirectory, error: CocoaError(.coderInvalidValue))
      return
    }
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.language = L10n.language
    settings.historyEnabled = false
    settings.enabledAlerts = []
    settings.publicIPLookup = false
    settings.probeEnabled = false
    settings.menuBarItems = [.cpu, .memory, .network, .disk, .aiUsage, .audio]
    settings.setMenuBarOrder([.cpu, .memory, .network, .disk, .aiUsage, .audio])
    settings.enabledMonitoringModules = Set(MonitoringModule.allCases)
    settings.cleanerEnabled = true
    settings.aiUsageEnabled = true
    settings.aiMenuBarProviders = ["codex", "claude", "gemini", "grok"]
    settings.aiQuotaSelectedProvider = "codex"
    settings.customPopoverContentEnabled = true
    settings.trio.outer = .cpu
    settings.trio.footer = .aiUsage
    settings.menuBarStyle = .ring
    let model = AppModel(
      settings: settings, historyURL: nil,
      magpieClient: ReadmeMagpieProvider(), networkCacheDefaults: defaults)
    defer { model.aiUsage.stop() }
    await model.aiUsage.refresh()
    await model.aiUsage.selectMagpiePeriod(.monthly)
    var cpuSampler = CPUSampler()
    var networkSampler = NetworkSampler()
    _ = cpuSampler.sample()
    _ = networkSampler.sample()
    // CPU 需要两个不同计数周期；连续读取可能没有 tick 增量，不能据此判断采样不可用。
    try? await Task.sleep(for: .milliseconds(100))
    var snapshot = MetricsSnapshot()
    snapshot.cpu = cpuSampler.sample()
    snapshot.memory = MemorySampler().sample()
    snapshot.network = networkSampler.sample()
    guard snapshot.cpu != nil, snapshot.memory != nil, snapshot.network != nil else {
      reportFailure(outputDirectory, error: CocoaError(.coderInvalidValue))
      return
    }
    snapshot.cpu?.user = 0.18
    snapshot.cpu?.system = 0.06
    snapshot.cpu?.total = 0.24
    snapshot.cpu?.perCore = Array(repeating: 0.24, count: model.store.topology.logicalCores)
    snapshot.cpu?.loadAverage = [1.2, 1.4, 1.1]
    snapshot.cpu?.thermalState = .nominal
    let memoryCapacity = ProcessInfo.processInfo.physicalMemory
    snapshot.memory?.total = memoryCapacity
    snapshot.memory?.app = memoryCapacity * 12 / 32
    snapshot.memory?.wired = memoryCapacity * 3 / 32
    snapshot.memory?.compressed = memoryCapacity * 2 / 32
    snapshot.memory?.cached = memoryCapacity * 5 / 32
    snapshot.memory?.swapUsed = 0
    snapshot.memory?.swapTotal = 0
    snapshot.memory?.pressure = .normal
    snapshot.memory?.uncompressed = memoryCapacity * 3 / 32
    snapshot.memory?.swapInBytes = 0
    snapshot.memory?.swapOutBytes = 0
    snapshot.network?.connection = .wifi(bars: 3)
    snapshot.network?.downloadBytesPerSecond = 4_200_000
    snapshot.network?.uploadBytesPerSecond = 820_000
    snapshot.network?.totalDownloaded = 12_000_000_000
    snapshot.network?.totalUploaded = 2_400_000_000
    snapshot.disk = DiskUsage(
      volumeName: "Macintosh HD", total: 1_000_000_000_000, available: 640_000_000_000)
    snapshot.battery = model.store.battery
    snapshot.battery?.level = 0.86
    snapshot.battery?.isCharging = false
    snapshot.battery?.isPluggedIn = false
    snapshot.battery?.isFullyCharged = false
    snapshot.battery?.minutesRemaining = 240
    snapshot.battery?.cycleCount = 42
    snapshot.battery?.health = 0.98
    snapshot.battery?.adapterWatts = nil
    snapshot.battery?.designCapacity = 5000
    snapshot.battery?.fullChargeCapacity = 4900
    snapshot.battery?.voltage = 11.4
    snapshot.battery?.amperage = -1.2
    snapshot.gpu = GPUSampler.sample()
    snapshot.gpu?.utilization = 0.16
    snapshot.gpu?.rendererUtilization = 0.12
    snapshot.gpu?.tilerUtilization = 0.08
    snapshot.gpu?.memoryInUse = 512_000_000
    snapshot.sensors = SensorSampler().sample()
    if var sensors = snapshot.sensors {
      sensors.temperatures = sensors.temperatures.map { summary in
        var value = summary
        value.average = summary.group == .cpu ? 48 : 36
        value.maximum = value.average + 4
        return value
      }
      sensors.fans = sensors.fans.map { fan in
        var value = fan
        value.current = 1700
        value.target = 1700
        value.isManual = false
        value.isStarting = false
        return value
      }
      snapshot.sensors = sensors
    }
    snapshot.power = PowerReading(
      system: 24, gpu: 3,
      clusterFrequency: Dictionary(
        uniqueKeysWithValues: model.store.topology.clusters.map {
          ($0.id, $0.kind == .efficiency ? 1800.0 : 2800.0)
        }))
    snapshot.processes = ["Editor", "Browser", "Terminal", "Studio", "Notes"].enumerated().map {
      index, name in
      ProcessUsage(
        pid: Int32(900_000 + index), name: name, executablePath: nil, appBundlePath: nil,
        cpu: Double(5 - index) * 0.06, memory: UInt64(5 - index) * 128_000_000)
    }
    for index in 0..<60 {
      snapshot.date = Date().addingTimeInterval(Double(index - 59))
      snapshot.cpu?.total = 0.24 + 0.06 * sin(Double(index) / 6)
      model.store.apply(snapshot)
    }
    // 仅单次读取接口结构，覆盖地址后才允许展示公网区块；不启动网络查询或探测。
    await model.network.refreshDetails(basicOnly: true)
    model.network.maskForSnapshot()
    if let rule = RuleCatalog.rules().first(where: { $0.id == "system.caches" }) {
      model.cleaner.showPreview([
        RuleScan(
          rule: rule,
          items: ["Editor", "Browser", "Studio"].enumerated().map { index, name in
            CleanItem(
              url: URL(fileURLWithPath: "/Users/demo/Library/Caches/com.example.\(name)"),
              size: UInt64(index + 1) * 256_000_000)
          }, skippedCount: 0, blocked: nil)
      ])
    }
    let headphones = AudioDeviceInfo(
      id: 1, uid: "demo.headphones", name: "Studio Headphones", hasOutput: true,
      outputVolume: 0.65, outputMuted: false, canSetOutputVolume: true, canSetOutputMute: true,
      bluetoothAddress: "02-00-00-00-00-01")
    model.audio.showPreview(
      AudioHardwareSnapshot(devices: [headphones], outputID: 1, inputID: nil, applications: []),
      volumes: [:], outputs: [:])
    let wifi = WiFiLink(
      ssid: "Example Wi-Fi", rssi: -48, noise: -92, transmitRate: 1200,
      bssid: "02:00:00:00:00:01", bandGHz: 5, channel: 36, channelWidthMHz: 80,
      phyMode: "802.11ax", security: "WPA3 Personal")
    settings.wifiDetailsExpanded = true
    for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
      guard let appearance = NSAppearance(named: name) else { continue }
      NSApp.appearance = appearance
      var images: [[NSImage]] = []
      for layout in MenuBarLayout.allCases {
        settings.menuBarLayout = layout
        let row: [NSImage]
        if layout == .separate {
          // 独立布局在系统中由多个 NSStatusItem 组成，逐项使用同一原生绘制入口。
          row = model.drawnMenuBarItems.map { item in
            MenuBarRenderer.image(
              reading: MenuBarReading(model: model, items: [item]), items: [item],
              style: { settings.style(for: $0) }, networkStyle: settings.networkStyle,
              colorizeHighLoad: settings.colorizeHighLoad, fahrenheit: settings.useFahrenheit,
              valueOnTop: settings.menuBarValueOnTop, loadSensitivity: settings.loadSensitivity)
          }
        } else {
          row = [MenuBarRenderer.image(for: model)]
        }
        images.append(
          row.map { MenuBarRenderer.preview($0, dark: suffix == "dark", backingScale: 2) })
      }
      write(
        ReadmeMenuBarGallery(images: images).appLanguageEnvironment(),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("menubar-layouts-\(suffix).png"))
      settings.menuBarLayout = .combined
      model.combinedPopoverTab = nil
      write(
        CombinedPopoverView().appLanguageEnvironment(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("combined-overview-\(suffix).png"))
      write(
        AIUsagePage(initialActivityMode: .monthly).frame(width: 900).appLanguageEnvironment(),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("ai-usage-\(suffix).png"))
      settings.menuBarLayout = .iconOnly
      write(
        VStack(spacing: DS.Space.s4) {
          Image(
            nsImage: MenuBarRenderer.preview(
              MenuBarRenderer.image(for: model), dark: suffix == "dark", backingScale: 2))
          TrioSettings()
        }
        .padding(DS.Space.s4).frame(width: 720).appLanguageEnvironment(),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("trio-settings-\(suffix).png"))
      write(
        VStack(alignment: .leading, spacing: DS.Space.s4) {
          Text(MenuBarItem.cpu.title).dsFont(.base, weight: .semibold)
          PopoverSectionPicker(isExpanded: true, item: .cpu)
        }.padding(DS.Space.s4).frame(width: 600).appLanguageEnvironment(),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("popover-order-\(suffix).png"))
      write(
        SectionCard(title: PopoverSection.networkInterface.title) {
          WiFiConnectionRows(wifi: wifi)
        }.padding(DS.Space.s3).frame(width: 360).appLanguageEnvironment(),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("wifi-details-\(suffix).png"))
      for tab: PanelTab in [.overview, .keepAwake, .battery, .cleaner] {
        settings.panelTab = tab
        write(
          MainWindowView(), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("window-\(tab.rawValue)-\(suffix).png"))
      }
      for item: MenuBarItem in [.cpu, .memory, .disk, .temperature] {
        write(
          PopoverRootView(item: item).appLanguageEnvironment(),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("popover-\(item.rawValue)-\(suffix).png"))
      }
      let hiddenSections = settings.hiddenPopoverSections
      settings.hiddenPopoverSections.formUnion(
        MenuBarItem.network.popoverSections.filter {
          $0 != .networkAddresses && $0 != .networkPurity
        })
      settings.publicIPLookup = true
      write(
        VStack(spacing: DS.Space.s3) { NetworkPopover() }
          .padding(DS.Space.s3).frame(width: DS.Size.popoverWidth).appLanguageEnvironment(),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("ip-purity-\(suffix).png"))
      settings.publicIPLookup = false
      settings.hiddenPopoverSections = hiddenSections
    }
  }

  /// 显示器走查只读信息和 Get VCP 能力，不执行设置写入。
  private static func renderDisplays(outputDirectory: URL) async {
    let suite = "XStats.displaySnapshot.\(UUID())"
    guard let defaults = UserDefaults(suiteName: suite) else { return }
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.language = L10n.language
    settings.menuBarItems = [.display]
    let model = AppModel(
      settings: settings, historyURL: nil)
    model.displays.start()
    model.displays.setVisible(true)
    await model.displays.refresh()
    model.displays.setVisible(false)
    model.displays.stop()
    for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
      guard let appearance = NSAppearance(named: name) else { continue }
      NSApp.appearance = appearance
      write(
        PopoverRootView(item: .display), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("displays-\(suffix).png"))
      model.combinedPopoverTab = nil
      write(
        CombinedPopoverView(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("overview-\(suffix).png"))
      model.combinedPopoverTab = .display
      write(
        CombinedPopoverView(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("expanded-\(suffix).png"))
    }
  }

  /// 菜单栏走查只启动相关指标采样，不扫描清理目录、不读取 AI 日志或查询更新。
  private static func renderMenuBar(outputDirectory: URL) async {
    let suite = "XStats.menuBarSnapshot.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else { return }
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.language = L10n.language
    settings.menuBarItems = Set(MenuBarItem.allCases.filter { $0 != .aiUsage })
    settings.setMenuBarOrder([.network, .cpu, .memory, .gpu, .disk])
    settings.combinedOverviewItems = settings.menuBarItems
    settings.processesEnabled = true
    settings.cleanerEnabled = true
    settings.menuBarLayout = .iconOnly
    settings.panelTab = .settingsMenuBar
    let model = AppModel(
      settings: settings, historyURL: nil)
    model.isCombinedPopoverOpen = true
    await model.hub.update(model.demand)
    await model.hub.start(primeAllMetrics: false) { snapshot in model.store.apply(snapshot) }
    try? await Task.sleep(for: .seconds(3))
    await model.hub.stop()
    model.displays.refreshCatalog()
    model.isMainWindowVisible = true
    // CPU 详情需要频率数据；显式按详情需求采一次，避免借用全量预采样的副作用。
    model.combinedPopoverTab = .cpu
    await model.hub.update(model.demand)
    await model.hub.start(primeAllMetrics: false) { snapshot in model.store.apply(snapshot) }
    // 频率首次采样只建立计数器基线；等待有效差值，硬件不支持时最多等 4 秒。
    for _ in 0..<16 {
      try? await Task.sleep(for: .milliseconds(250))
      if model.store.power?.clusterFrequency.isEmpty == false { break }
    }
    await model.hub.stop()
    for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
      guard let appearance = NSAppearance(named: name) else { continue }
      NSApp.appearance = appearance
      model.combinedPopoverTab = nil
      write(
        CombinedPopoverView(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("overview-\(suffix).png"))
      for item: MenuBarItem in [.cpu, .network] {
        model.combinedPopoverTab = item
        write(
          CombinedPopoverView(), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("detail-\(item.rawValue)-\(suffix).png"))
      }
      model.combinedPopoverTab = nil
      for layout in MenuBarLayout.allCases {
        settings.menuBarLayout = layout
        write(
          MainWindowView(), model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("settings-\(layout.rawValue)-\(suffix).png"))
        let image = MenuBarRenderer.preview(
          MenuBarRenderer.image(for: model), dark: suffix == "dark")
        writePNG(
          image, scale: 2,
          to: outputDirectory.appendingPathComponent("menubar-\(layout.rawValue)-\(suffix).png"))
      }
    }
  }

  private static func renderCalendar(outputDirectory: URL, gallery: Bool = false) {
    let name = "XStats.calendarSnapshot.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: name) else { return }
    defer { defaults.removePersistentDomain(forName: name) }
    // 固定地区与周起始日，截图不随运行机器的系统设置变化。
    var weekCalendar = Calendar(identifier: .gregorian)
    weekCalendar.firstWeekday = 2
    let settings = AppSettings(
      defaults: defaults, calendarLocale: Locale(identifier: "zh_CN"), calendar: weekCalendar)
    settings.calendarEnabled = true
    settings.language = L10n.language
    let model = AppModel(settings: settings, historyURL: nil)
    guard let september = CalendarEngine.day(year: 2026, month: 9, day: 23)?.date,
      let summer = CalendarEngine.day(year: 2024, month: 6, day: 11)?.date,
      let agendaDate = CalendarEngine.gregorian().date(
        from: DateComponents(year: 2026, month: 12, day: 4, hour: 10))
    else { return }
    for (name, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
      guard let appearance = NSAppearance(named: name) else { continue }
      NSApp.appearance = appearance
      if gallery, !L10n.language.isChinese {
        // 公共外语图库展示通用日历；农历/中国节假日的专项走查仍由 --calendar-only 覆盖。
        settings.calendarFeatures = []
        settings.calendarPreferences.showHolidayOverview = false
        settings.calendarPreferences.showEvents = false
        settings.calendarPreferences.showReminders = false
        write(
          CalendarPopover(referenceDate: september, firstWeekday: settings.calendarFirstWeekday),
          model: model, appearance: appearance,
          to: outputDirectory.appendingPathComponent("calendar-\(suffix).png"))
        continue
      }
      settings.calendarFeatures = CalendarFeature.mainlandChinaDefaults
      write(
        CalendarPopover(referenceDate: september, firstWeekday: settings.calendarFirstWeekday),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("calendar-\(suffix).png"))
      settings.calendarPreferences.showEvents = true
      settings.calendarPreferences.showReminders = true
      let previewAgenda = calendarPreviewAgenda(at: agendaDate)
      write(
        CalendarPopover(
          referenceDate: agendaDate, firstWeekday: settings.calendarFirstWeekday,
          previewAgenda: previewAgenda),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("calendar-agenda-\(suffix).png"))
      write(
        CalendarPopover(
          referenceDate: agendaDate, initialPage: .agenda,
          firstWeekday: settings.calendarFirstWeekday, previewAgenda: previewAgenda),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("calendar-agenda-full-day-\(suffix).png"))
      settings.calendarPreferences.largeLunarText = true
      settings.calendarPreferences.strongerLunarText = true
      write(
        CalendarOptionsPopover(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("calendar-options-\(suffix).png"))
      settings.calendarPreferences.display = .custom
      settings.calendarPreferences.dateFormat = "yyyy-MM-dd"
      write(
        CalendarOptionsPopover(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("calendar-custom-\(suffix).png"))
      settings.calendarPreferences.display = .dateLunar
      write(
        CalendarOptionsPopover(), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("calendar-lunar-\(suffix).png"))
      // 重置呈现偏好；黄历在日期详情中固定显示，其他选项沿用固定的中国大陆默认值。
      settings.calendarPreferences = CalendarPreferences(locale: Locale(identifier: "zh_CN"))
      write(
        CalendarPopover(
          referenceDate: september, initialPage: .almanac,
          firstWeekday: settings.calendarFirstWeekday), model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("calendar-almanac-\(suffix).png"))
      settings.calendarFeatures = Set(CalendarFeature.allCases)
      write(
        CalendarPopover(
          referenceDate: summer, initialPage: .almanac, firstWeekday: settings.calendarFirstWeekday),
        model: model, appearance: appearance,
        to: outputDirectory.appendingPathComponent("calendar-details-\(suffix).png"))
    }
  }

  private static func calendarPreviewAgenda(at date: Date) -> CalendarAgendaResult {
    let calendar = CalendarEngine.gregorian()
    let start = calendar.startOfDay(for: date)
    let samples: [(String, String, Int, Int, Bool, Bool)] = [
      ("团队开放日", "Team open house", 0, 1440, true, false),
      ("确认会前材料", "Check meeting notes", 540, 0, false, true),
      ("设计同步", "Design sync", 585, 30, false, false),
      ("产品评审", "Product review", 630, 45, false, false),
      ("发出评审纪要", "Share review notes", 690, 0, false, true),
      ("工作坊", "Workshop", 715, 30, false, false),
      ("客户沟通", "Customer call", 870, 30, false, false),
      ("整理周报", "Prepare weekly update", 1020, 0, false, true),
    ]
    let items = samples.enumerated().compactMap { index, sample -> CalendarAgendaItem? in
      let (chinese, english, minute, duration, allDay, reminder) = sample
      guard let itemStart = calendar.date(byAdding: .minute, value: minute, to: start),
        let end = calendar.date(byAdding: .minute, value: duration, to: itemStart)
      else { return nil }
      return .init(
        id: String(index), title: L10n.language.isChinese ? chinese : english,
        source: L10n.language.isChinese ? "工作" : "Work", start: itemStart, end: end,
        isAllDay: allDay, isReminder: reminder)
    }
    return CalendarAgendaResult(
      items: items,
      query: .init(
        start: start, end: calendar.dateInterval(of: .day, for: date)?.end ?? date,
        events: true, reminders: true, eventIDs: nil, reminderIDs: nil, revision: 0,
        timeZone: calendar.timeZone))
  }

  /// 用真实的 NSHostingView 放进离屏窗口截图，渲染路径与 App 内一致
  private static func write<V: View>(
    _ view: V, model: AppModel, appearance: NSAppearance, to url: URL
  ) {
    let hosting = NSHostingView(
      rootView:
        view
        .environment(model)
        .environment(\.isSnapshot, true)
        .background(DS.Palette.background))
    hosting.appearance = appearance
    let size = hosting.fittingSize
    hosting.frame = CGRect(origin: .zero, size: size)

    let window = NSWindow(
      contentRect: CGRect(origin: CGPoint(x: -10_000, y: -10_000), size: size),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = appearance
    window.backgroundColor = .dsBackground
    window.isReleasedWhenClosed = false
    window.contentView = hosting
    window.orderFrontRegardless()
    hosting.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))

    defer { window.orderOut(nil) }
    guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
      reportFailure(url, error: CocoaError(.coderInvalidValue))
      return
    }
    hosting.cacheDisplay(in: hosting.bounds, to: rep)
    do {
      guard let data = rep.representation(using: .png, properties: [:]) else {
        throw CocoaError(.coderInvalidValue)
      }
      try data.write(to: url)
    } catch { reportFailure(url, error: error) }
  }

  private static func writePNG(_ image: NSImage, scale: CGFloat, to url: URL) {
    let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else {
      reportFailure(url, error: CocoaError(.coderInvalidValue))
      return
    }
    bitmap.size = image.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(origin: .zero, size: image.size))
    NSGraphicsContext.restoreGraphicsState()
    do {
      guard let data = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.coderInvalidValue)
      }
      try data.write(to: url)
    } catch { reportFailure(url, error: error) }
  }

  private static func reportFailure(_ url: URL, error: any Error) {
    didFail = true
    FileHandle.standardError.write(
      Data("Snapshot failed: \(url.path): \(error.localizedDescription)\n".utf8))
  }
}

/// 菜单栏比较图直接使用真实渲染结果，保持菜单栏图标的实际点尺寸。
private struct ReadmeMenuBarGallery: View {
  let images: [[NSImage]]

  var body: some View {
    VStack(spacing: DS.Space.s3) {
      ForEach(Array(MenuBarLayout.allCases.enumerated()), id: \.element) { index, layout in
        HStack(spacing: DS.Space.s4) {
          Text(layout.title).dsFont(.sm, weight: .semibold).frame(width: 72, alignment: .leading)
          HStack(spacing: DS.Space.s4) {
            ForEach(images[index].indices, id: \.self) { imageIndex in
              Image(nsImage: images[index][imageIndex])
            }
          }
          Spacer(minLength: 0)
        }
        .padding(DS.Space.s4)
        .frame(height: 72)
        .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
      }
    }
    .padding(DS.Space.s4)
    .frame(width: 760)
  }
}

/// 本地虚构 Magpie 响应；不连接 Magpie，也不访问真实账户或凭据。
private struct ReadmeMagpieProvider: MagpieFetching {
  func quotas() async throws -> [MagpieQuota] {
    try JSONDecoder().decode(
      [MagpieQuota].self,
      from:
        Data(
          """
          [
            {"provider":"codex","name":"Demo Codex","kind":"subscription","plan":"Pro","last":true,
             "windows":[{"name":"5 hours","used":32,"remaining":68},{"name":"7 days","used":41,"remaining":59}]},
            {"provider":"claude","name":"Demo Claude","kind":"subscription","plan":"Pro",
             "windows":[{"name":"7 days","used":48,"remaining":52}]},
            {"provider":"gemini","name":"Demo Gemini","kind":"subscription",
             "windows":[{"name":"1 day","used":18,"remaining":82}]},
            {"provider":"grok","name":"Demo Grok","kind":"subscription",
             "windows":[{"name":"7 days","used":72,"remaining":28}]}
          ]
          """.utf8))
  }

  func usage(period: MagpiePeriod) async throws -> MagpieUsageSummary {
    let count = period == .daily ? 24 : 30
    let interval: TimeInterval = period == .daily ? 3600 : 86400
    let start = Calendar.current.startOfDay(for: Date())
    let formatter = ISO8601DateFormatter()
    let series: [[String: Any]] = (0..<count).map { index in
      [
        "time": formatter.string(
          from: start.addingTimeInterval(Double(index - count + 1) * interval)),
        "input": 240_000 + index * 3000, "output": 32_000 + index * 500,
      ]
    }
    let input = series.reduce(0) { $0 + ($1["input"] as? Int ?? 0) }
    let output = series.reduce(0) { $0 + ($1["output"] as? Int ?? 0) }
    let payload: [String: Any] = [
      "period": period.rawValue, "bucket": period == .daily ? "hour" : "day",
      "input": input, "output": output, "cache_read": 2_400_000, "cache_write": 180_000,
      "calls": 840, "cost": 18.27, "series": series,
      "models": [
        [
          "id": "demo.codex", "provider": "codex", "model": "gpt-5.4", "input": input / 2,
          "output": output / 2,
        ],
        [
          "id": "demo.claude", "provider": "claude", "model": "claude-sonnet",
          "input": input - input / 2, "output": output - output / 2,
        ],
      ],
    ]
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(
      MagpieUsageSummary.self, from: JSONSerialization.data(withJSONObject: payload))
  }
}
