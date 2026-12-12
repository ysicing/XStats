// Copyright (c) 2026 GiantAccel, LLC
// XStats modifications Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later AND MIT
// See LICENSE, LICENSING.md and LICENSES/OpenStats-MIT.txt.

import AppControl
import AppKit
import AIUsage
import Cleaner
import FinderDocuments
import Localization
import Metrics
import OSLog
import SwiftUI
import WidgetData
import WidgetKit

@MainActor
public final class AppController: NSObject, NSApplicationDelegate {
  private let model: AppModel
  private let widgetStore: WidgetSnapshotStore
  private let reloadWidget: (String) -> Void
  private let applicationInstance: ApplicationInstance?
  private var menuBarFolding: MenuBarFoldingController!
  private var menuBar: MenuBarController!
  private var calendarMenuBar: CalendarMenuBarController!
  private var mainWindow: MainWindowController!
  private var aiUsageSettingsWindow: AIUsageSettingsWindowController!
  private var updateWindow: UpdateWindowController!
  private var speedTestWindow: SpeedTestWindowController!
  private lazy var hostsWindows = HostsWindows(model: model)
  private var dnsBenchmarkWindow: DNSBenchmarkWindowController!
  private var offlineTranslationWindow: OfflineTranslationWindowController!
  private var projectPurgeWindow: ProjectPurgeWindowController!
  private var egressWindow: EgressWindowController!
  private let imageUploadWindow = ImageUploadWindow()
  private lazy var clipboardHistory = ClipboardHistoryRecorder()
  private lazy var clipboardHistoryPanel = ClipboardHistoryPanelController(
    recorder: clipboardHistory, model: model)
  private var rest: RestController { model.rest }
  private var restWindows: RestWindowController!
  private var restMenuBar: RestMenuBarController!
  private var wellnessReminders: WellnessReminderPresenter!
  private lazy var restReminderContext = RestReminderContext(wellness: model.wellness)
  private var widgetTimer: Timer?
  private let hotKeys = HotKeyCenter()
  private let launcherUsage = CommandBarUsage(defaults: .standard)
  private lazy var commandBar = CommandBarWindowController(usage: launcherUsage)
  private lazy var launchpad = LaunchpadWindowController(
    usage: launcherUsage, layoutStore: LaunchpadLayoutStore(defaults: .standard))
  private let launchpadTriggers = LaunchpadTriggers()
  private var launchpadTriggersPaused = false
  private let displaySleep = DisplaySleepController()
  private var workspaceObservers: [NSObjectProtocol] = []
  private var controlObserver: NSObjectProtocol?
  private var controlTask: Task<Void, Never>?
  private var controlsPending = false
  private var imageUploadInboxObserver: NSObjectProtocol?
  private var imageClaimTask: Task<Void, Never>?
  private var pendingImageClaim: Bool?
  private var imageUploadSession = UUID()
  private var observedImageUploadShortcuts: [HotKeyAction: HotKey] = [:]
  private var screenLocked = false
  private var deepLinksReady = false
  private var pendingDeepLinks: [AppDeepLink] = []
  private var deepLinkTask: Task<Void, Never>?
  private var terminationTask: Task<Void, Never>?
  private var isTerminating = false
  private var hubShouldPause = false
  private var hubPauseTask: Task<Void, Never>?

  public override convenience init() {
    self.init(applicationInstance: nil)
  }

  convenience init(applicationInstance: ApplicationInstance?) {
    self.init(
      model: AppModel(),
      widgetStore: WidgetSnapshotStore(), applicationInstance: applicationInstance)
  }

  init(
    model: AppModel, widgetStore: WidgetSnapshotStore,
    reloadWidget: @escaping (String) -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: $0) },
    applicationInstance: ApplicationInstance? = nil
  ) {
    self.model = model
    self.widgetStore = widgetStore
    self.reloadWidget = reloadWidget
    self.applicationInstance = applicationInstance
    super.init()
  }

  public func applicationDidFinishLaunching(_ notification: Notification) {
    let launchEvent = NSAppleEventManager.shared().currentAppleEvent
    _ = DiagnosticsExporter.launchDate
    let version =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? tr("开发版")
    model.settings.releaseHighlightProgress.prepare(currentVersion: model.updates.currentVersion)
    Log.app.notice(
      "XStats \(version, privacy: .public) 启动，macOS \(ProcessInfo.processInfo.operatingSystemVersionString, privacy: .public)"
    )
    installMainMenu()
    menuBar = MenuBarController(model: model)
    calendarMenuBar = CalendarMenuBarController(model: model)
    mainWindow = MainWindowController(model: model)
    mainWindow.onVisibilityChange = { [weak self] _ in self?.updateActivationPolicy() }
    aiUsageSettingsWindow = AIUsageSettingsWindowController(model: model)
    aiUsageSettingsWindow.onVisibilityChange = { [weak self] _ in self?.updateActivationPolicy() }
    updateWindow = UpdateWindowController(model: model)
    updateWindow.onVisibilityChange = { [weak self] _ in self?.updateActivationPolicy() }
    speedTestWindow = SpeedTestWindowController(model: model)
    speedTestWindow.onVisibilityChange = { [weak self] _ in self?.updateActivationPolicy() }
    dnsBenchmarkWindow = DNSBenchmarkWindowController(model: model)
    dnsBenchmarkWindow.onVisibilityChange = { [weak self] _ in self?.updateActivationPolicy() }
    offlineTranslationWindow = OfflineTranslationWindowController(model: model)
    offlineTranslationWindow.onVisibilityChange = { [weak self] _ in self?.updateActivationPolicy()
    }
    projectPurgeWindow = ProjectPurgeWindowController(model: model)
    projectPurgeWindow.onVisibilityChange = { [weak self] _ in self?.updateActivationPolicy() }
    egressWindow = EgressWindowController(model: model)
    egressWindow.onVisibilityChange = { [weak self] _ in self?.updateActivationPolicy() }
    imageUploadWindow.onVisibilityChange = { [weak self] in self?.updateActivationPolicy() }
    imageUploadWindow.openShortcuts = { [weak self] in
      self?.model.openMainWindow(.settingsShortcuts)
    }
    imageUploadWindow.openSyncSettings = { [weak self] in
      self?.model.openMainWindow(.settingsSync)
    }
    imageUploadWindow.applyShortcuts = { [weak self] shortcuts in
      self?.applyImageUploadShortcuts(shortcuts)
    }
    restWindows = RestWindowController(rest: rest, wellness: model.wellness, timer: model.timer)
    model.restWindows = restWindows
    restMenuBar = RestMenuBarController(
      model: model, windows: restWindows,
      prepareToShow: { [weak self] in
        self?.menuBar.dismissPopovers()
        self?.calendarMenuBar.dismiss()
      })
    model.timer.onStateChange = { [weak self] in self?.restMenuBar.updateTimer() }
    model.timer.onSwitchRequested = { [weak self] in
      guard let self, !self.restMenuBar.isPresented else { return }
      self.model.openMainWindow(.rest)
    }
    model.timer.onCountdownStarted = { [weak self] in
      guard let alerts = self?.model.alerts, alerts.authorization == .unknown else { return }
      alerts.requestAuthorization()
    }
    model.timer.onCountdownCompleted = { [weak self] in
      self?.model.alerts.notifyCountdownCompleted()
    }
    rest.onRestChange = { [weak self] active in
      guard let self else { return }
      self.reconcileRestPresentation()
      if active && self.model.settings.timerPreferences.sleepDisplayDuringBreak {
        self.displaySleep.sleep()
      }
    }
    rest.onStateChange = { [weak self] in
      self?.reconcileRestPresentation()
      self?.model.timer.reconcilePresentation()
      self?.restMenuBar.updateTimer()
    }
    model.wellness.onSleepDisplay = { [weak self] in self?.displaySleep.sleep() }
    displaySleep.onFailure = { [weak self] in
      guard let self else { return }
      let settings = self.model.settings
      let page: PanelTab =
        if settings.wellnessEnabled
          && (self.model.wellness.isEyeRestActive || !settings.restEnabled)
        {
          .wellness
        } else {
          settings.restEnabled ? .rest : .overview
        }
      self.model.openMainWindow(page)
      self.model.wellness.displaySleepFailed = true
    }
    model.wellness.onStateChange = { [weak self] in
      guard let self else { return }
      self.reconcileRestPresentation()
      self.wellnessReminders?.reconcile()
      self.model.timer.setHUDReadoutCovered(self.model.wellness.isEyeRestActive)
      self.restMenuBar.updateWellness()
    }
    wellnessReminders = WellnessReminderPresenter(
      wellness: model.wellness, windows: restWindows, refreshContext: restReminderContext.sync)
    observeWellnessSettings()
    model.collapseToRestHUD = { [weak self] in
      guard let self, self.restWindows.canShowHUD else { return }
      self.restWindows.showHUD()
      self.mainWindow.close()
    }
    model.displays.setEnabled(model.settings.isModuleEnabled(.display))
    model.displays.start()
    model.audio.setDemand(
      enabled: model.settings.audioEnabled, visible: model.audioControlsVisible,
      menuVisible: model.audioMenuVisible)
    model.connectionMonitor.setDemand(
      enabled: model.settings.canViewNetworkConnections,
      visible: model.isMainWindowVisible && model.settings.panelTab == .connections)
    model.connectionMonitor.resumeAfterUpdate()
    menuBar.update()
    calendarMenuBar.start()
    model.menuBarApplicationFolding.showManagement = { [weak self] in
      self?.model.featureSettingsTab = .experimental
      self?.model.openMainWindow(.settingsFeatures)
    }
    menuBarFolding = MenuBarFoldingController(
      settings: model.settings, applicationFolding: model.menuBarApplicationFolding)
    menuBarFolding.start()

    // 设置已并入主窗口：所有“设置…”入口都打开主窗口的通用设置
    model.openSettings = { [weak self] in
      self?.menuBar.dismissPopovers()
      self?.calendarMenuBar.dismiss()
      self?.mainWindow.show(tab: .settingsGeneral)
    }
    model.openMainWindow = { [weak self] tab in
      self?.restMenuBar.dismiss()
      self?.menuBar.dismissPopovers()
      self?.calendarMenuBar.dismiss()
      if let tab {
        self?.mainWindow.show(tab: tab)
      } else {
        self?.showMainWindowWithReleaseHighlights()
      }
    }
    model.openCommandBar = { [weak self] in self?.openCommandBarFromMenu() }
    model.openLaunchpad = { [weak self] in self?.openLaunchpadFromMenu() }
    let performLauncherCommand: @MainActor (AppCommand) -> Void = { [weak self] command in
      guard let self, !self.isTerminating, !self.screenLocked
      else { return }
      switch command.action {
      case .route(let link):
        guard self.pendingDeepLinks.count < 16 else { return }
        self.pendingDeepLinks.append(link)
        self.drainDeepLinks()
      case .checkForUpdates:
        self.checkForUpdatesFromMenu()
      case .hotKey(let action):
        guard action.isEnabled(in: self.model.settings) else { return }
        self.perform(action)
      case .toggleMicrophoneMute:
        self.performAudioShortcut { $0.toggleDeviceMute(.input) }
      case .toggleOutputMute:
        self.performAudioShortcut { $0.toggleDeviceMute(.output) }
      case .nextAudioOutput:
        self.performAudioShortcut { $0.selectNextOutput() }
      case .findPort(let port):
        self.model.showPort(port)
      case .findPackage(let query):
        self.model.showHomebrewPackage(query)
      case .hosts(let route):
        guard self.model.settings.hostsEnabled else { return }
        self.model.openHosts(route)
      case .dnsBenchmark:
        self.model.openDNSBenchmarkWindow()
      case .offlineTranslation:
        self.offlineTranslationWindow.show()
      case .launchpad:
        self.openLaunchpadFromMenu()
      case .findProcesses(let query):
        self.model.showProcesses(.query(query))
      case .localIPQuery:
        self.model.showLocalIPQuery()
      case .systemSetting(let pane):
        guard NSWorkspace.shared.open(pane.url) else {
          self.showCommandBarLaunchError()
          return
        }
      case .completeQuery:
        return
      case .openFile(let url):
        guard NSWorkspace.shared.open(url) else {
          self.showCommandBarLaunchError()
          return
        }
      case .revealFile(let url):
        NSWorkspace.shared.activateFileViewerSelecting([url])
      case .terminateProcess(let target):
        CommandBarProcessActions.confirm(target)
        return
      case .openApplication(let url):
        NSWorkspace.shared.openApplication(
          at: url, configuration: NSWorkspace.OpenConfiguration()
        ) { [weak self] application, error in
          Task { @MainActor [weak self] in
            guard let self, !self.isTerminating else { return }
            if application != nil, error == nil {
              self.commandBar.recordUsage(command)
            } else {
              self.showCommandBarLaunchError()
            }
          }
        }
        return
      }
      self.commandBar.recordUsage(command)
    }
    commandBar.onSelect = { [weak self] command in
      guard self?.model.settings.commandBarEnabled == true else { return }
      performLauncherCommand(command)
    }
    launchpad.onSelect = { [weak self] command in
      guard LaunchpadAvailability.isSupported, self?.model.settings.launchpadEnabled == true else {
        return
      }
      performLauncherCommand(command)
    }
    model.openAIUsageSettings = { [weak self] in
      self?.menuBar.dismissPopovers()
      self?.calendarMenuBar.dismiss()
      self?.aiUsageSettingsWindow.show()
    }
    model.openEgressWindow = { [weak self] in
      self?.menuBar.dismissPopovers()
      self?.calendarMenuBar.dismiss()
      self?.egressWindow.show()
    }
    model.openSpeedTestWindow = { [weak self] in
      self?.menuBar.dismissPopovers()
      self?.calendarMenuBar.dismiss()
      self?.speedTestWindow.show()
    }
    model.openClipboardHistory = { [weak self] in self?.showClipboardHistory() }
    model.openImageUpload = { [weak self] in self?.showImageUpload() }
    model.openImageUploadSettings = { [weak self] in
      guard let self, model.settings.imageUploadEnabled, !screenLocked, !isTerminating else {
        return
      }
      imageUploadWindow.showEntrySettings()
    }
    hostsWindows.onVisibilityChange = { [weak self] in self?.updateActivationPolicy() }
    model.prepareToHideHosts = { [weak self] in
      guard let self, self.hostsWindows.confirmDiscardingDrafts() else { return false }
      self.menuBar.dismissHostsPanel()
      self.hostsWindows.closeAll()
      return true
    }
    model.openHosts = { [weak self] route in
      guard let self, self.model.settings.hostsEnabled, !self.isTerminating, !self.screenLocked
      else { return }
      self.menuBar.dismissPopovers()
      self.calendarMenuBar.dismiss()
      self.hostsWindows.show(route)
    }
    model.openDNSBenchmarkWindow = { [weak self] in
      self?.menuBar.dismissPopovers()
      self?.calendarMenuBar.dismiss()
      self?.dnsBenchmarkWindow.show()
    }
    model.openProjectPurgeWindow = { [weak self] in
      guard let self, self.model.settings.cleanerEnabled else { return }
      self.menuBar.dismissPopovers()
      self.calendarMenuBar.dismiss()
      self.projectPurgeWindow.show()
    }
    model.quit = { NSApp.terminate(nil) }
    model.helper.refreshStatus()
    Task { await model.helper.verifyVersion() }
    model.helper.onReconnect = { [weak self] in
      Task { [weak self] in
        await self?.model.fans.reapply()
        await self?.model.keepAwake.reapply()
      }
    }

    observeWorkspace()
    model.activity.start()
    observeRestEnabled()
    observeTimerPresentation()
    observeRestDurations()
    observeCleanerSetting()
    observeRestMode()
    observeRestSound()
    rest.sync()
    model.timer.sync()
    observeRestMenuBarSettings()
    observeModel()
    observeDashboardSettings()
    observeCommandBarSetting()
    observeLaunchpadSettings()
    observeNetworkObservationDemand()
    observePortsDemand()
    observeProbeSettings()
    observeAIUsageSchedule()
    observeAIUsageState()
    observeWidgetState()
    syncWidgetSnapshot()
    widgetTimer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.syncWidgetSnapshot()
      }
    }
    widgetTimer?.tolerance = 5 * 60
    model.aiUsage.start()
    applyAppearance()
    updateNetworkVisibility()
    XStatsCapture.workspace.startShortcuts()
    XStatsCapture.workspace.onWindowsChanged = { [weak self] in self?.updateActivationPolicy() }
    appliedLanguage = model.settings.language
    startUpdateChecks()
    model.alerts.openTab = { [weak self] tab in
      self?.menuBar.dismissPopovers()
      self?.calendarMenuBar.dismiss()
      self?.mainWindow.show(tab: tab)
    }
    model.alerts.openCalendar = { [weak self] in
      Task { await self?.performDeepLink(.calendar) }
    }
    model.alerts.start()
    model.automation.start { [weak self] rule in
      await self?.performAutomation(rule)
    }
    model.calendarNotifications.start()
    hotKeys.onAction = { [weak self] action in self?.perform(action) }
    hotKeys.start(model: model)

    let arguments = CommandLine.arguments
    handleLaunchArguments(arguments)

    let appModel = model
    appModel.bluetooth.setDemand(appModel.bluetoothDemand)
    appModel.sleepAssertions.setVisible(appModel.sleepAssertionsVisible)
    appModel.displays.setVisible(appModel.displayControlsVisible)
    Task { [weak self] in
      await appModel.hub.update(appModel.demand)
      await appModel.hub.start(primeAllMetrics: false) { [weak self] snapshot in
        appModel.handle(snapshot)
        if !snapshot.isSafetySample { self?.menuBar.refreshImages() }
      }
    }
    deepLinksReady = true
    model.finderDocuments.start()
    if applicationInstance?.isPrimary == true {
      imageUploadWindow.inboxQueue.async {
        do {
          try ImageUploadInbox.removeAbandonedClaims()
        } catch ImageUploadInbox.Failure.unavailable {
          // 未签名的预览可能没有 App Group。
        } catch {
          Log.app.error("Unable to remove abandoned image upload inbox claims")
        }
      }
    }
    imageUploadWindow.onQueueSpaceAvailable = { [weak self] in
      self?.drainImageUploadInbox(showsWindow: false)
    }
    imageUploadWindow.start(enabled: model.settings.imageUploadEnabled)
    observeImageUploadSetting()
    observeClipboardHistorySetting()
    model.settings.onHotKeysChange = { [weak self] keys in
      self?.persistImageUploadShortcuts(keys)
    }
    controlObserver = DistributedNotificationCenter.default().addObserver(
      forName: ControlInbox.notification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.drainControlRequests() }
    }
    drainControlRequests()
    imageUploadInboxObserver = DistributedNotificationCenter.default().addObserver(
      forName: ImageUploadInbox.changedNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.drainImageUploadInbox() }
    }
    if ApplicationLaunch.showsMainWindow(
      event: launchEvent, arguments: arguments, hasPendingDeepLink: !pendingDeepLinks.isEmpty,
      showMainWindowOnLaunch: model.settings.showMainWindowOnLaunch)
    {
      showMainWindowWithReleaseHighlights()
    }
    applicationInstance?.handleRequests { [weak self] request in
      guard let self else { return }
      handleLaunchArguments(request.arguments)
      application(NSApp, open: request.urls)
      if request.reopen { showMainWindowWithReleaseHighlights() }
    }
    updateActivationPolicy()
    drainDeepLinks()
    drainImageUploadInbox()
  }

  private func handleLaunchArguments(_ arguments: [String]) {
    // 首次和重复启动共用参数入口，重复进程本身不创建窗口或修改业务偏好。
    // --show-panel 固定指定面板；overview 是合并模式的总览。
    if let index = arguments.firstIndex(of: "--show-panel") {
      let argument = arguments.dropFirst(index + 1).first
      let item = argument.flatMap(MenuBarItem.init(rawValue:)) ?? .network
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
        if argument == "overview" {
          self?.menuBar.toggleOverview(pinned: true)
        } else {
          self?.menuBar.togglePopover(item, pinned: true)
        }
      }
    }
    if arguments.contains("--show-calendar") {
      model.settings.calendarEnabled = true
      calendarMenuBar.update()
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
        self?.calendarMenuBar.show()
      }
    }
    if arguments.contains("--show-timer"), model.settings.restEnabled {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
        self?.restMenuBar.show()
      }
    }
    if arguments.contains("--show-window") {
      showMainWindowWithReleaseHighlights()
    }
    if arguments.contains("--show-speedtest") {
      speedTestWindow.show()
    }
    // 开发调试：--probe <域名> 打开测速窗口并立即用全球探针 ping 这个域名
    if let index = arguments.firstIndex(of: "--probe"),
      let domain = arguments.dropFirst(index + 1).first
    {
      speedTestWindow.show()
      model.speedTest.globalpingTarget = domain
      model.speedTest.runGlobalping()
    }
    if arguments.contains("--show-egress") {
      egressWindow.show()
    }
    // 开发调试：--explain-process <进程名> 打开进程页并用 Apple 智能解释该进程
    if model.settings.processesEnabled, let index = arguments.firstIndex(of: "--explain-process"),
      let name = arguments.dropFirst(index + 1).first
    {
      mainWindow.show(tab: .processes)
      DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
        guard let self else { return }
        let processes = self.model.store.processes
        guard
          let process = processes.first(where: { $0.name.localizedCaseInsensitiveContains(name) })
            ?? processes.first
        else { return }
        self.model.explainProcess(.init(process))
      }
    }
  }

  public func applicationDidBecomeActive(_ notification: Notification) {
    // 用户在系统设置批准后台项目后，原页面不会重新 onAppear。
    model.helper.refreshStatus()
  }

  public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard terminationTask == nil else { return .terminateLater }
    guard hostsWindows.confirmDiscardingDrafts(), XStatsCapture.workspace.confirmTermination()
    else {
      return .terminateCancel
    }
    // brew 写操作的输出指向空设备，XStats 退出不会让它因 SIGPIPE 中断；默认等待，
    // 但不能无条件拒绝退出，否则 brew 卡住时会阻塞注销与关机。
    if model.appManagement.operation != nil || model.homebrewServices.working != nil {
      NSApp.activate()
      let alert = NSAlert()
      alert.messageText = tr("Homebrew 操作尚未完成")
      alert.informativeText = tr("退出后，已启动的 Homebrew 命令可能继续在后台运行；尚未启动的操作不会执行，请稍后在终端核对状态。")
      alert.addButton(withTitle: tr("等待完成"))
      alert.addButton(withTitle: tr("仍然退出"))
      guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
      Log.app.notice("Quitting while a Homebrew operation is still running")
      // 继续走下方的网络组件与健康提醒退出准备，不跳过其他退出门禁。
    }
    let needsNetwork =
      model.updates.installationRequiresPreparation
      || model.connectionMonitor.terminationRequiresPreparation
      || model.networkComponent.terminationRequiresPreparation
    // Sparkle 在安装就绪后可能因用户主动退出而继续安装；退出也必须经过相同的停用门禁。
    terminationTask = Task {
      defer { terminationTask = nil }
      if !(await model.activity.stop()) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = tr("应用活动尚未保存")
        alert.informativeText = tr("仍然退出会丢失尚未写入本机的活动记录。")
        alert.addButton(withTitle: tr("取消"))
        alert.addButton(withTitle: tr("仍然退出"))
        guard alert.runModal() == .alertSecondButtonReturn else {
          model.activity.start()
          sender.reply(toApplicationShouldTerminate: false)
          return
        }
      }
      do {
        try await model.menuBarApplicationFolding.prepareForTermination {
          NSApp.activate()
          let alert = NSAlert()
          alert.messageText = tr("菜单栏应用尚未恢复")
          alert.informativeText = tr("仍然退出会保留恢复记录，下次启动时重试；也可在系统设置的“菜单栏”中恢复显示。")
          alert.addButton(withTitle: tr("取消"))
          alert.addButton(withTitle: tr("仍然退出"))
          return alert.runModal() == .alertSecondButtonReturn
        }
      } catch {
        model.activity.start()
        sender.reply(toApplicationShouldTerminate: false)
        return
      }
      do {
        if needsNetwork {
          let updatingApp = model.updates.installationRequiresPreparation
          if updatingApp { try await model.updates.prepareForTermination() }
          await model.networkComponent.prepareForTermination()
          try await model.connectionMonitor.prepareForTermination(preserveFilter: updatingApp)
        }
        restMenuBar.dismiss()
        model.timer.stop()
        rest.prepareForTermination()
        await model.wellness.prepareForTermination()
        await XStatsCapture.workspace.prepareForTermination()
        await model.finderDocuments.waitForCreation()
        model.cleaner.cancelOperation()
        await model.cleaner.waitForExit()
        model.cleaner.mole.cancel()
        await model.cleaner.mole.waitForExit()
        isTerminating = true
        model.automation.stop()
        clipboardHistoryPanel.close()
        await clipboardHistory.prepareForTermination()
        await imageUploadWindow.prepareForTermination(pendingClaim: imageClaimTask)
        // 退出恢复沿用 WillTerminate 中的有界同步兜底；无响应 XPC 不能阻塞历史刷盘。
        model.fans.setPaused(true)
        model.keepAwake.releaseForTermination()
        setHubPaused(true)
        await hubPauseTask?.value
        await model.history.flushAndWait()
        sender.reply(toApplicationShouldTerminate: true)
      } catch {
        model.activity.start()
        model.menuBarApplicationFolding.cancelTermination()
        model.networkComponent.cancelTermination()
        if model.updates.installationRequiresPreparation {
          model.updates.installationPreparationFailed(error)
        } else {
          model.connectionMonitor.noteTerminationFailure(error)
        }
        sender.reply(toApplicationShouldTerminate: false)
      }
    }
    return .terminateLater
  }

  public func applicationDidHide(_ notification: Notification) {
    hostsWindows.cancelPing()
    dnsBenchmarkWindow?.cancel()
    launchpad.dismiss()
  }

  public func applicationWillTerminate(_ notification: Notification) {
    hostsWindows.cancelPing()
    dnsBenchmarkWindow?.cancel()
    if let controlObserver {
      DistributedNotificationCenter.default().removeObserver(controlObserver)
    }
    model.automation.stop()
    controlTask?.cancel()
    if let observer = imageUploadInboxObserver {
      DistributedNotificationCenter.default().removeObserver(observer)
    }
    imageUploadWindow.stop()
    hotKeys.stop()
    commandBar.dismiss()
    launchpad.dismiss()
    launchpadTriggers.stop()
    model.cleaner.cancelOperation()
    model.cleaner.mole.cancel()
    model.fans.setPaused(true)
    XStatsCapture.workspace.shortcuts.stop()
    XStatsCapture.workspace.cleanUp()
    wellnessReminders?.dismiss()
    restReminderContext.stop()
    deepLinksReady = false
    deepLinkTask?.cancel()
    pendingDeepLinks.removeAll()
    Log.app.notice("XStats 自身即将退出，PID \(ProcessInfo.processInfo.processIdentifier)")
    model.timer.stop()
    restWindows.stop()
    rest.prepareForTermination()
    widgetTimer?.invalidate()
    menuBarFolding.stop()
    calendarMenuBar.stop()
    model.calendarNotifications.stop()
    model.displays.stop()
    model.audio.stop()
    model.bluetooth.stop()
    model.dashboard.stop()
    model.connectionMonitor.shutdown()
    model.networkGeography.setDemand(enabled: false)
    model.aiUsage.stop()
    model.sleepAssertions.setVisible(false)
    model.appManagement.setVisible(false)
    model.keepAwake.releaseForTermination()
    syncWidgetSnapshot()
    if model.fans.mode != .automatic || model.keepAwake.requiresTerminationRestoration {
      model.helper.restoreDefaultsSynchronously()
    }
  }

  /// 再次打开应用（访达或启动台）时显示主窗口
  public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
    -> Bool
  {
    showMainWindowWithReleaseHighlights()
    return true
  }

  public func application(_ application: NSApplication, open urls: [URL]) {
    // 冷启动可能先收到 URL；最多保留 16 条已解析命令，不常驻保存外部原始 URL。
    for url in urls.prefix(16) {
      guard pendingDeepLinks.count < 16 else { break }
      if let link = AppDeepLink(url: url) { pendingDeepLinks.append(link) }
    }
    drainDeepLinks()
  }

  private func drainDeepLinks() {
    guard deepLinksReady, deepLinkTask == nil, !pendingDeepLinks.isEmpty else { return }
    deepLinkTask = Task { [weak self] in
      guard let self else { return }
      defer { deepLinkTask = nil }
      while !Task.isCancelled, deepLinksReady, !pendingDeepLinks.isEmpty {
        await performDeepLink(pendingDeepLinks.removeFirst())
      }
    }
  }

  private func drainControlRequests() {
    guard !isTerminating else { return }
    controlsPending = true
    guard controlTask == nil else { return }
    // 同一时间仅一个消费者。处理过程中收到的通知合并为下一轮读取。
    controlTask = Task { [weak self] in
      guard let self else { return }
      defer { controlTask = nil }
      while controlsPending && !Task.isCancelled && !isTerminating {
        controlsPending = false
        await ControlInbox.drain { [weak self] action in
          guard let self, !self.isTerminating, !Task.isCancelled else { return }
          await self.perform(action)
        }
      }
    }
  }

  private func performAutomation(_ rule: AutomationRule) async {
    guard !isTerminating, !screenLocked, !Task.isCancelled else { return }
    // 本机专有的布局和通知不扩展跨进程请求白名单。
    switch rule.action {
    case .setKeepAwake(let active): await perform(.setKeepAwake(active))
    case .keepAwakeFor(let minutes): await perform(.keepAwakeFor(minutes: minutes))
    case .rest(let action):
      switch action {
      case .startPause: await perform(.startPause)
      case .reset: await perform(.reset)
      case .skip: await perform(.skip)
      }
    case .activateHosts(let id): await perform(.activateHosts(id))
    case .openPage(let route): await perform(.openPage(route))
    case .setMenuBarLayout(let layout):
      if model.settings.menuBarLayout != layout { model.settings.menuBarLayout = layout }
    case .notify(let title, let body):
      model.alerts.notifyAutomation(id: rule.id, title: title, body: body)
    }
  }

  func perform(_ action: ControlRequest.Action) async {
    switch action {
    case .setRestRunning(let running): await performDeepLink(.rest(running ? .start : .pause))
    case .startPause: await performDeepLink(.rest(.toggle))
    case .reset: await performDeepLink(.rest(.reset))
    case .skip: await performDeepLink(.rest(.skip))
    case .openPage(let route):
      guard let page = AppDeepLink.pages[route] else {
        Log.app.error("拒绝未知控制页面")
        return
      }
      await performDeepLink(.open(page))
    case .keepAwakeFor(let minutes):
      guard !model.keepAwake.lidClosedRequested, !model.keepAwake.lidClosedActive,
        let duration = KeepAwakeController.Duration(rawValue: minutes)
      else { return }
      // 已开启时续期，不能复用小组件的 toggle 将它意外关闭。
      model.keepAwake.setDuration(duration)
      await performDeepLink(.keepAwake(.start))
      syncWidgetSnapshot()
    case .toggleKeepAwake(let minutes):
      if !model.keepAwake.isActive, !model.keepAwake.lidClosedRequested,
        !model.keepAwake.lidClosedActive, let minutes,
        let duration = KeepAwakeController.Duration(rawValue: minutes)
      {
        model.keepAwake.setDuration(duration)
      }
      await performDeepLink(.keepAwake(.toggle))
      syncWidgetSnapshot()
    case .setKeepAwake(let active):
      await performDeepLink(.keepAwake(active ? .start : .stop))
      syncWidgetSnapshot()
    case .activateHosts, .switchHosts:
      guard model.settings.hostsEnabled else { return }
      await model.hosts.waitUntilLoaded()
      guard !isTerminating, !Task.isCancelled, model.settings.hostsEnabled,
        !model.hosts.isBusy
      else { return }
      let target: HostsSelection
      switch action {
      case .activateHosts(let id):
        // 控制中心的轮换请求可能已过期，仍须复核下一项。
        guard hostsSnapshot?.next == id else {
          Log.app.notice("忽略已失效的 Hosts 轮换请求")
          return
        }
        target = .profile(id)
      case .switchHosts(.off): target = .off
      case .switchHosts(.local): target = .common
      case .switchHosts(.profile(let id)):
        guard model.hosts.profiles.contains(where: { $0.id == id }) else { return }
        target = .profile(id)
      default: return
      }
      await model.hosts.activate(target)
      syncWidgetSnapshot()
    }
  }

  private func performDeepLink(_ link: AppDeepLink) async {
    switch link {
    case .finderCreate(let identifier):
      guard terminationTask == nil else { return }
      await model.finderDocuments.create(identifier)
    case .finderUpload(let identifier):
      await receiveFinderUpload(identifier)
    case .open(let requested):
      AppDeepLink.openPage(requested, in: model)
    case .panel(let item):
      if let item {
        if item == .hosts && !model.settings.hostsEnabled { return }
        let items =
          model.settings.menuBarLayout == .separate
          ? model.visibleMenuBarItems : model.visibleOverviewItems
        let hasCombinedButton =
          model.settings.menuBarLayout == .combined
          && model.settings.combinedItemDetailsEnabled && model.drawnMenuBarItems.contains(item)
        let hasHostsButton = item == .hosts && menuBar.hostsButton != nil
        guard items.contains(item) || hasCombinedButton || hasHostsButton,
          menuBar.showPopover(item)
        else {
          if item == .hosts {
            model.openHosts(.picker)
          } else {
            AppDeepLink.openPage(PanelTab(item: item), in: model)
          }
          return
        }
      } else if !menuBar.showOverview() {
        model.openMainWindow(.overview)
      }
    case .calendar:
      if model.settings.calendarEnabled, calendarMenuBar.present() {
        return
      } else {
        model.openMainWindow(.settingsFeatures)
      }
    case .speedTest: model.openSpeedTestWindow()
    case .egress: model.openEgressWindow()
    case .rest(let action):
      guard model.settings.restEnabled else {
        AppDeepLink.openPage(.rest, in: model)
        return
      }
      switch action {
      case .start: rest.setRunning(true)
      case .pause: rest.setRunning(false)
      case .toggle: rest.startPause()
      case .reset: rest.resetCurrentPhase()
      case .skip: rest.skip()
      case .hud: model.collapseToRestHUD()
      }
    case .keepAwake(let action):
      // URL 可来自网页或其他应用；普通防休眠入口不得顺带下发合盖模式的特权设置。
      guard !model.keepAwake.lidClosedRequested, !model.keepAwake.lidClosedActive else {
        model.openMainWindow(.keepAwake)
        return
      }
      let active = action == .start || (action == .toggle && !model.keepAwake.isActive)
      if active != model.keepAwake.isActive { await model.keepAwake.setActive(active) }
    }
  }

  @objc private func openSettingsFromMenu() { model.openSettings() }

  @objc private func openAboutFromMenu() { model.openMainWindow(.settingsAbout) }

  @objc private func openMainWindowFromMenu() { model.openMainWindow(nil) }

  @objc private func openImageUploadFromMenu() { showImageUpload() }

  private func showImageUpload(screenshot: CGImage? = nil) {
    guard model.settings.imageUploadEnabled, !screenLocked, !isTerminating else { return }
    menuBar.dismissPopovers()
    calendarMenuBar.dismiss()
    imageUploadWindow.show(screenshot: screenshot)
    drainImageUploadInbox(showsWindow: false)
  }

  private func receiveFinderUpload(_ identifier: UUID) async {
    guard model.settings.imageUploadEnabled, imageUploadWindow.library.preferences.showFinderAction,
      !screenLocked, !isTerminating, let store = FinderDocumentStore.shared(),
      let request = try? store.consumeImageUpload(identifier)
    else { return }
    do {
      try await ImageUploadInbox.stageFinderUpload(request)
      drainImageUploadInbox()
    } catch ImageUploadInbox.Failure.disabled {
      return
    } catch is CancellationError {
      return
    } catch {
      guard model.settings.imageUploadEnabled, !screenLocked, !isTerminating else { return }
      Log.app.error(
        "Unable to stage Finder image upload: \(String(error.localizedDescription.prefix(256)), privacy: .private)"
      )
      imageUploadWindow.showFinderUploadFailure(error)
    }
  }

  private func drainImageUploadInbox(showsWindow: Bool = true) {
    guard model.settings.imageUploadEnabled, deepLinksReady, !screenLocked, !isTerminating else {
      return
    }
    if imageClaimTask != nil {
      pendingImageClaim = showsWindow || pendingImageClaim == true
      return
    }
    let capacity = imageUploadWindow.availableQueueSlots
    guard capacity > 0 else { return }
    let session = imageUploadSession
    let target = imageUploadWindow.library.selected
    let dataset = imageUploadWindow.library.datasetID
    let queue = imageUploadWindow.inboxQueue
    imageClaimTask = Task { [weak self] in
      let urls: [URL] = await withCheckedContinuation { continuation in
        queue.async {
          do {
            continuation.resume(returning: try ImageUploadInbox.take(upTo: capacity))
          } catch {
            Log.app.error("Unable to read image upload inbox")
            continuation.resume(returning: [])
          }
        }
      }
      guard let self else { return }
      imageClaimTask = nil
      if !urls.isEmpty {
        if session != imageUploadSession || !model.settings.imageUploadEnabled || isTerminating {
          queue.async { for url in urls { ImageUploadInbox.remove(url) } }
        } else if screenLocked || urls.count > imageUploadWindow.availableQueueSlots {
          // 领取期间可能锁屏或有手动入队，整批还回收件箱，避免丢图。
          queue.async { ImageUploadInbox.returnClaims(urls) }
          pendingImageClaim = showsWindow || pendingImageClaim == true
        } else {
          imageUploadWindow.receiveInbox(
            urls, target: target, dataset: dataset, showsWindow: showsWindow)
        }
      }
      if let pending = pendingImageClaim {
        pendingImageClaim = nil
        drainImageUploadInbox(showsWindow: pending)
      }
    }
  }

  private func showClipboardHistory() {
    guard model.settings.clipboardHistoryEnabled, !hubShouldPause, !screenLocked,
      !isTerminating, !model.isRecordingShortcut
    else { return }
    commandBar.dismiss()
    launchpad.dismiss()
    menuBar.dismissPopovers()
    calendarMenuBar.dismiss()
    clipboardHistory.setEnabled(true)
    clipboardHistoryPanel.show()
  }

  private func observeClipboardHistorySetting() {
    guard !isTerminating else { return }
    let enabled = withObservationTracking {
      model.settings.clipboardHistoryEnabled
    } onChange: { [weak self] in
      Task { @MainActor in self?.observeClipboardHistorySetting() }
    }
    clipboardHistory.setEnabled(enabled)
    if !enabled { clipboardHistoryPanel.close() }
  }

  private func observeImageUploadSetting() {
    guard !isTerminating else { return }
    let enabled = withObservationTracking {
      model.settings.imageUploadEnabled
    } onChange: { [weak self] in
      Task { @MainActor in self?.observeImageUploadSetting() }
    }
    commandBar.dismiss()
    if !enabled { imageUploadSession = UUID() }
    imageUploadWindow.setEnabled(enabled)
    model.imageUploadSync.setImageUploadLibrary(enabled ? imageUploadWindow.library : nil)
    if enabled {
      XStatsCapture.workspace.onUploadImage = { [weak self] in self?.showImageUpload(screenshot: $0)
      }
      drainImageUploadInbox()
    } else {
      XStatsCapture.workspace.onUploadImage = nil
    }
    installMainMenu()
  }

  private func applyImageUploadShortcuts(_ shortcuts: [HotKeyAction: HotKey]) {
    let editor = ShortcutSettingsEditor(model: model, integration: .shared)
    let (keys, rejected) = editor.mergingImageUploadShortcuts(shortcuts)
    observedImageUploadShortcuts = keys.filter { $0.key.requiresImageUpload }
    model.imageUploadShortcutRejections = rejected
    if keys != model.settings.hotKeys { model.settings.hotKeys = keys }
  }

  private func persistImageUploadShortcuts(_ keys: [HotKeyAction: HotKey]) {
    guard !isTerminating else { return }
    let shortcuts = keys.filter { $0.key.requiresImageUpload }
    let previous = observedImageUploadShortcuts
    guard shortcuts != previous else { return }
    observedImageUploadShortcuts = shortcuts
    // 只同步用户在这台 Mac 修改的动作。远端组合键若在本机冲突，保留其云端值。
    imageUploadWindow.library.changePreferences { preferences in
      for action in HotKeyAction.allCases where action.requiresImageUpload {
        if previous[action] != shortcuts[action] {
          preferences.shortcuts[action] = shortcuts[action]
        }
      }
    }
  }

  private func showMainWindowWithReleaseHighlights() {
    mainWindow.show(tab: nil, releaseHighlightsVersion: model.updates.currentVersion)
  }

  @objc private func openCommandBarFromMenu() {
    guard model.settings.commandBarEnabled, !model.isRecordingShortcut,
      !isTerminating, !screenLocked
    else { return }
    restMenuBar.dismiss()
    menuBar.dismissPopovers()
    calendarMenuBar.dismiss()
    launchpad.dismiss()
    commandBar.show(
      commands: AppCommand.catalog(
        supportsFans: model.store.supportsFans, launchpadEnabled: model.settings.launchpadEnabled,
        hostsEnabled: model.settings.hostsEnabled,
        imageUploadEnabled: model.settings.imageUploadEnabled,
        clipboardHistoryEnabled: model.settings.clipboardHistoryEnabled),
      includesApplications: true)
  }

  @objc private func openLaunchpadFromMenu() {
    guard LaunchpadAvailability.isSupported, model.settings.launchpadEnabled,
      !model.isRecordingShortcut,
      !isTerminating, !screenLocked
    else { return }
    commandBar.dismiss()
    restMenuBar.dismiss()
    menuBar.dismissPopovers()
    calendarMenuBar.dismiss()
    launchpad.show()
  }

  private func showCommandBarLaunchError() {
    Logger(subsystem: Log.subsystem, category: "CommandBar").error("Launch request failed")
    guard !screenLocked, !isTerminating else { return }
    let alert = NSAlert()
    alert.messageText = tr("无法打开项目")
    alert.informativeText = tr("项目可能已移动或不可用，请重新搜索后再试。")
    alert.addButton(withTitle: tr("确定"))
    alert.runModal()
  }

  @objc private func openUserGuideFromMenu() {
    NSWorkspace.shared.open(FeedbackLinks.githubRepository)
  }

  @objc private func openFeedbackFromMenu() {
    NSWorkspace.shared.open(FeedbackLinks.githubBugReport)
  }

  private func installMainMenu() {
    NSApp.mainMenu = MainMenu.make(
      target: self, aboutAction: #selector(openAboutFromMenu),
      settingsAction: #selector(openSettingsFromMenu),
      updateAction: #selector(checkForUpdatesFromMenu),
      openWindowAction: #selector(openMainWindowFromMenu),
      commandBarAction: #selector(openCommandBarFromMenu),
      guideAction: #selector(openUserGuideFromMenu),
      feedbackAction: #selector(openFeedbackFromMenu),
      commandBarEnabled: model.settings.commandBarEnabled,
      launchpadAction: #selector(openLaunchpadFromMenu),
      launchpadEnabled: model.settings.launchpadEnabled,
      imageUploadAction: model.settings.imageUploadEnabled
        ? #selector(openImageUploadFromMenu) : nil)
  }

  @objc private func checkForUpdatesFromMenu() {
    model.updates.check(userInitiated: true)
    mainWindow.show(tab: .settingsAbout)
  }

  private func perform(_ action: HotKeyAction) {
    guard !model.isRecordingShortcut else { return }
    Log.app.info("快捷键：\(action.rawValue, privacy: .public)")
    switch action {
    case .toggleMainWindow:
      if mainWindow.isVisible && NSApp.isActive {
        mainWindow.close()
      } else {
        showMainWindowWithReleaseHighlights()
      }
    case .openCommandBar:
      openCommandBarFromMenu()
    case .openClipboardHistory:
      showClipboardHistory()
    case .openImageUpload:
      showImageUpload()
    case .uploadClipboardImage:
      guard action.isEnabled(in: model.settings), !screenLocked, !isTerminating else { return }
      showImageUpload()
      imageUploadWindow.paste()
    case .toggleMicrophoneMute:
      performAudioShortcut { $0.toggleDeviceMute(.input) }
    case .toggleOutputMute:
      performAudioShortcut { $0.toggleDeviceMute(.output) }
    case .nextAudioOutput:
      performAudioShortcut { $0.selectNextOutput() }
    case .showProcesses:
      menuBar.dismissPopovers()
      model.openProcessMonitor()
    case .toggleKeepAwake:
      Task { await model.keepAwake.setActive(!model.keepAwake.isActive) }
    case .purgeMemory:
      Task { await model.maintenance.run(.purgeMemory) }
    case .openCalendar:
      menuBar.dismissPopovers()
      model.openCalendar()
    case .sleepDisplay:
      displaySleep.sleep()
    case .openTimer, .toggleTimerHUD, .startShortBreak, .startLongBreak, .startEyeRest:
      guard action.isEnabled(in: model.settings) else {
        AppDeepLink.openPage(action.requiresTimer ? .rest : .wellness, in: model)
        return
      }
      menuBar.dismissPopovers()
      calendarMenuBar.dismiss()
      switch action {
      case .openTimer: restMenuBar.show()
      case .toggleTimerHUD: restWindows.toggleHUD()
      case .startShortBreak: model.wellness.startBreak(.short)
      case .startLongBreak: model.wellness.startBreak(.long)
      default: model.wellness.startShortRest()
      }
    }
  }

  private func performAudioShortcut(_ operation: (AudioController) -> Task<Void, Never>?) {
    guard !isTerminating, !screenLocked, !model.isRecordingShortcut else { return }
    guard model.settings.audioEnabled else {
      model.openMainWindow(.settingsFeatures)
      return
    }
    guard let operation = operation(model.audio) else { return }
    Task { [weak self] in
      await operation.value
      guard let self, !self.isTerminating, !self.screenLocked,
        self.model.settings.audioEnabled, self.model.audio.operationError != nil
      else { return }
      // 全局操作失败时沿用音频页的具体错误提示，避免无声失败或新增常驻反馈窗口。
      self.model.openMainWindow(.audio)
    }
  }

  /// 启动 10 秒后启动 Sparkle，由它统一安排后续检查。
  private func startUpdateChecks() {
    model.updates.onPrompt = { [weak self] refresh in
      if refresh { self?.model.updates.refreshOpenPrompt() }
      self?.menuBar.dismissPopovers()
      self?.calendarMenuBar.dismiss()
      self?.updateWindow.show()
    }
    model.updates.onUpdateAvailable = { [weak self] version in
      await self?.model.alerts.notifyUpdate(version: version) ?? false
    }
    model.alerts.openUpdates = { [weak self] in
      self?.model.updates.onPrompt(true)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
      self?.model.updates.start()
    }
  }

  /// 窗口仍打开（包括最小化或隐藏）时显示程序坞；关窗后按偏好回到菜单栏。
  private func updateActivationPolicy() {
    let hasWindow =
      mainWindow.isOpen || aiUsageSettingsWindow.isVisible || updateWindow.isOpen
      || egressWindow.isVisible || speedTestWindow.isVisible || dnsBenchmarkWindow.isVisible
      || projectPurgeWindow.isOpen || hostsWindows.isOpen || offlineTranslationWindow.isVisible
      || XStatsCapture.workspace.hasOpenWindows || imageUploadWindow.isOpen
    let policy: NSApplication.ActivationPolicy =
      hasWindow || model.settings.showDockIcon ? .regular : .accessory
    guard NSApp.activationPolicy() != policy else { return }
    guard NSApp.setActivationPolicy(policy) else {
      Log.app.error("Unable to change application activation policy: \(policy.rawValue)")
      return
    }
    menuBar.refreshDockIcon()
    if hasWindow && !NSApp.isHidden { NSApp.activate() }
  }

  // MARK: 观察

  private func observeCommandBarSetting() {
    withObservationTracking {
      _ = model.settings.commandBarEnabled
      _ = model.settings.hostsEnabled
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        self.observeCommandBarSetting()
        // 已打开的命令栏持有打开时的目录，下次打开时按最新功能开关重建。
        self.commandBar.dismiss()
        if !self.model.settings.commandBarEnabled { self.offlineTranslationWindow.close() }
        self.installMainMenu()
      }
    }
  }

  private func observeLaunchpadSettings() {
    configureLaunchpadTriggers()
    withObservationTracking {
      _ = model.settings.launchpadEnabled
      _ = model.settings.launchpadPinchFingers
      _ = model.settings.launchpadHotCorner
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        self.observeLaunchpadSettings()
        if !self.model.settings.launchpadEnabled {
          self.launchpad.dismiss()
        }
        self.installMainMenu()
      }
    }
  }

  private func configureLaunchpadTriggers() {
    let enabled =
      LaunchpadAvailability.isSupported && model.settings.launchpadEnabled
      && !launchpadTriggersPaused && !screenLocked && !isTerminating
    launchpadTriggers.onOpen = { [weak self] in self?.openLaunchpadFromMenu() }
    launchpadTriggers.onPinch = { [weak self] event in
      guard let self else { return }
      switch event {
      case .progress(let progress):
        // 打开会触发应用扫描、拼音索引和壁纸解码；进度未达提交门槛时不做，放弃的手势不产生开销。
        if !self.launchpad.isVisible {
          guard progress >= LaunchpadPinch.commitProgress else { return }
          self.openLaunchpadFromMenu()
          self.launchpad.setRevealProgress(LaunchpadPinch.revealProgress(for: progress))
        } else if self.launchpad.isRevealing {
          self.launchpad.setRevealProgress(LaunchpadPinch.revealProgress(for: progress))
        }
      case .end(let commit):
        if self.launchpad.isRevealing {
          self.launchpad.finishReveal(commit: commit)
        } else if commit && !self.launchpad.isVisible {
          self.openLaunchpadFromMenu()
        }
      }
    }
    if launchpad.isRevealing {
      launchpad.dismiss()
    }
    launchpadTriggers.configure(
      fingers: enabled ? model.settings.launchpadPinchFingers : 0,
      corner: enabled ? model.settings.launchpadHotCorner : 0)
  }

  /// 设置或可见内容变化时，更新采样范围、网络探测并重绘菜单栏
  private func observeModel() {
    withObservationTracking {
      _ = model.demand
      _ = model.bluetoothDemand
      _ = model.sleepAssertionsVisible
      _ = model.displayControlsVisible
      _ = model.fanFeedbackVisible
      _ = model.diskVolumesVisible
      _ = model.settings.audioEnabled
      _ = model.audioControlsVisible
      _ = model.audioMenuVisible
      _ = model.audio.output
      _ = model.displays.catalog
      _ = model.settings.hostsEnabled
      _ = model.settings.menuBarItems
      _ = model.settings.hostsMenuBarPlacement
      _ = model.settings.combinedOverviewItems
      _ = model.settings.customMenuBarPlacementEnabled
      _ = model.settings.combinedItemDetailsEnabled
      _ = model.settings.menuBarOrder
      _ = model.settings.menuBarItemSpacing
      _ = model.settings.trio
      if model.settings.menuBarLayout == .iconOnly,
        model.settings.trio.bluetoothReplacesNetwork,
        model.settings.trio.bluetoothDeviceID != nil
      {
        _ = model.bluetooth.devices
      }
      _ = model.settings.menuBarLayout
      _ = model.settings.menuBarValueOnTop
      _ = model.settings.menuBarStyle
      _ = model.settings.networkStyle
      _ = model.settings.networkMenuColors
      _ = model.settings.processesEnabled
      _ = model.settings.networkLocationStyle
      _ = model.settings.publicIPLookup
      _ = model.network.publicAddresses?.countryCode
      _ = model.settings.styleOverrides
      _ = model.settings.colorizeHighLoad
      _ = model.settings.loadSensitivity
      _ = model.settings.useFahrenheit
      _ = model.settings.customPopoverContentEnabled
      _ = model.settings.hiddenPopoverSections
      _ = model.settings.popoverSectionOrders
      _ = model.settings.wifiDetailsExpanded
      _ = model.settings.expandedPopoverSections
      _ = model.keepAwake.isActive
      _ = model.settings.appearance
      _ = model.settings.showDockIcon
      _ = model.settings.dockIconStyle
      _ = model.settings.applicationIconStyle
      _ = model.isNetworkDetailVisible
      _ = model.settings.probeEnabled
      _ = model.settings.probeInBackground
      _ = model.settings.enabledAlerts
      _ = model.settings.historyEnabled
      _ = model.settings.enabledMonitoringModules
      _ = model.fans.isApplying
      _ = model.settings.language
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        // 一次性订阅先恢复，再做任何修改或 await，避免漏掉关闭或特权复位的完成/失败。
        self.observeModel()
        self.applyLanguageIfChanged()
        self.model.applyMonitoringSettings()
        if !self.model.settings.processesEnabled { self.model.explainer.dismiss() }
        self.model.alerts.applySettings()
        self.model.sleepAssertions.setVisible(self.model.sleepAssertionsVisible)
        await self.model.hub.update(self.model.demand)
        self.model.bluetooth.setDemand(self.model.bluetoothDemand)
        self.model.displays.setVisible(self.model.displayControlsVisible)
        self.model.audio.setDemand(
          enabled: self.model.settings.audioEnabled, visible: self.model.audioControlsVisible,
          menuVisible: self.model.audioMenuVisible)
        self.applyAppearance()
        self.updateActivationPolicy()
        self.menuBar.update()
        self.menuBar.refreshPopoverHeight()
        self.updateNetworkVisibility()
      }
    }
    model.fans.setFeedbackVisible(model.fanFeedbackVisible)
    model.diskTools.setVolumesVisible(model.diskVolumesVisible)
  }

  /// 网络观察的订阅单独闭环，不跨其它采样模块的 await，避免漏掉等待期间的关闭/暂停。
  private func observeNetworkObservationDemand() {
    withObservationTracking {
      _ = model.settings.canViewNetworkConnections
      _ = model.settings.panelTab
      _ = model.isMainWindowVisible
      _ = model.connectionMonitor.isReading
    } onChange: { [weak self] in
      // Observation 在 willSet 阶段通知；下一次主 actor 调度再读取最终状态。
      Task { @MainActor [weak self] in self?.observeNetworkObservationDemand() }
    }
    // 先恢复一次性订阅，再同步应用需求；中间不 await。
    model.connectionMonitor.setDemand(
      enabled: model.settings.canViewNetworkConnections,
      visible: model.isMainWindowVisible && model.settings.panelTab == .connections)
    model.networkGeography.setDemand(enabled: model.connectionMonitor.isReading)
  }

  /// 独立端口页与网络页 sheet 共用需求；窗口隐藏或端口内容关闭后停止读取。
  private func observePortsDemand() {
    withObservationTracking {
      _ = model.settings.portsEnabled
      _ = model.portsVisible
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in self?.observePortsDemand() }
    }
    model.ports.setDemand(
      enabled: model.settings.portsEnabled,
      visible: model.portsVisible)
  }

  private func observeDashboardSettings() {
    let port: UInt16? = withObservationTracking {
      guard model.settings.dashboardEnabled else { return nil }
      _ = model.settings.dashboardTailscaleEnabled
      return model.settings.dashboardPort
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in self?.observeDashboardSettings() }
    }
    guard !isTerminating else { return }
    model.dashboard.configure(port: port, settings: model.settings, store: model.store)
  }

  /// 探测目标变化时清空历史重新探测；关闭公网 IP 查询时清除已显示的结果
  private func observeProbeSettings() {
    withObservationTracking {
      _ = model.settings.probeTarget
      _ = model.settings.publicIPLookup
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        self.model.network.restartProbing()
        self.model.network.clearPublicAddresses()
        if self.model.settings.publicIPLookup, self.model.isNetworkDetailVisible {
          self.model.network.lookUpPublicAddresses()
        }
        self.observeProbeSettings()
      }
    }
  }

  /// AI 配额使用独立的分钟级轮询；开关或间隔变化时重建这一条调度，不影响系统指标采样。
  private func observeAIUsageSchedule() {
    withObservationTracking {
      _ = model.settings.aiUsageEnabled
      _ = model.settings.aiUsageShowsLocalUsage
      _ = model.settings.aiUsageRefreshMinutes
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        self.model.aiUsage.start()
        // 模块关闭时移除菜单栏入口，切换主开关需要重算布局。
        self.menuBar.update()
        self.menuBar.refreshPopoverHeight()
        self.observeAIUsageSchedule()
      }
    }
  }

  /// 一次低频查询结束后只重绘菜单栏和弹窗；不重启轮询，避免形成刷新回路。
  private func observeAIUsageState() {
    withObservationTracking {
      _ = model.aiUsage.lastAttemptAt
      _ = model.settings.magpiePreferredAccounts
      _ = model.settings.aiWidgetShowsResetRing
      _ = model.settings.aiQuotaShowsRemaining
      _ = model.settings.aiMenuBarProviders
      _ = model.settings.aiMenuBarProviderOrder
      _ = model.settings.aiUsageWesternUnits
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        self.menuBar.refreshImages()
        self.menuBar.refreshPopoverHeight()
        self.observeAIUsageState()
      }
    }
  }

  /// Widget 只读共享的展示摘要；所有凭据读取和网络查询仍留在主应用。
  private var hostsSnapshot: WidgetSnapshot.HostsSnapshot? {
    guard model.settings.hostsEnabled else { return nil }
    let hosts = model.hosts
    let selected: UUID?
    if case .profile(let id) = hosts.selection { selected = id } else { selected = nil }
    return .init(profiles: hosts.profiles.map(\.id), selection: selected)
  }

  func observeWidgetState() {
    withObservationTracking {
      _ = model.keepAwake.isActive
      _ = model.keepAwake.endDate
      if model.settings.hostsEnabled {
        _ = model.hosts.profiles
        _ = model.hosts.selection
      }
      _ = model.settings.aiUsageEnabled
      _ = model.settings.aiMenuBarProviders
      _ = model.settings.aiMenuBarProviderOrder
      _ = model.settings.magpiePreferredAccounts
      _ = model.settings.aiWidgetShowsResetRing
      _ = model.settings.aiQuotaShowsRemaining
      _ = model.settings.aiUsageWesternUnits
      _ = model.settings.aiUsageShowsLocalUsage
      _ = model.settings.publicIPLookup
      _ = model.settings.language
      _ = model.settings.calendarFirstWeekday
      _ = model.settings.calendarFeatures
      _ = model.aiUsage.lastAttemptAt
      _ = model.network.publicResults
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        self.syncWidgetSnapshot()
        self.observeWidgetState()
      }
    }
  }

  func syncWidgetSnapshot(now: Date = .now) {
    let settings = model.settings
    let previous = widgetStore.load()
    let calendar = CalendarEngine.gregorian()
    let today = calendar.startOfDay(for: now)
    let todayKey = CalendarEngine.today(at: today)?.id
    let dataVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    let reusesCalendar = previous.calendarDataVersion == dataVersion
    let monthFeatures = settings.calendarFeatures.map(\.rawValue).sorted()
    // 多预备几天，Widget 午夜换日时无需唤醒主应用；主应用运行期间按小时补足窗口。
    let calendarDays: [WidgetSnapshot.CalendarSummary] = {
      if reusesCalendar, previous.showsSeasonal != nil,
        previous.showsAlmanac == true,
        previous.monthSummaries?.first?.featureKeys == monthFeatures,
        previous.calendarDays?.count == 8,
        previous.calendarDays?.first?.dateKey == todayKey
      {
        return previous.calendarDays ?? []
      }
      return (0..<8).compactMap { offset in
        guard let date = calendar.date(byAdding: .day, value: offset, to: today),
          let day = CalendarEngine.today(at: date)
        else { return nil }
        return CalendarEngine.widgetSummary(for: day, features: settings.calendarFeatures)
      }
    }()
    let monthSummaries: [WidgetSnapshot.MonthSummary] = (0...1).compactMap { offset in
      guard let date = calendar.date(byAdding: .month, value: offset, to: today) else { return nil }
      let parts = calendar.dateComponents([.year, .month], from: date)
      guard let year = parts.year, let month = parts.month else { return nil }
      let key = WidgetSnapshot.monthKey(year: year, month: month)
      if reusesCalendar,
        let cached = previous.monthSummaries?.first(where: {
          $0.monthKey == key && $0.firstWeekday == settings.calendarFirstWeekday
            && $0.featureKeys == monthFeatures && $0.days.count == 42
        })
      {
        return cached
      }
      return CalendarEngine.widgetMonthSummary(
        year: year, month: month,
        firstWeekday: settings.calendarFirstWeekday,
        features: settings.calendarFeatures)
    }
    // 先展示 Magpie 中实际存在的服务，再用缺失的已选服务补位。
    // 依据账号是否存在而非本次额度是否有效，短暂失败不会让圆环换位。
    let available = Set(model.aiUsage.magpieQuotas.map(\.provider))
    let selected = settings.orderedAIMenuBarProviders
    let quotaProviders = Array(
      (selected.filter { available.contains($0) }
        + AIServiceBrand.menuBarOrder.filter { available.contains($0) && !selected.contains($0) }
        + available.subtracting(AIServiceBrand.menuBarOrder).subtracting(selected).sorted()
        + selected.filter { !available.contains($0) }).prefix(4))
    let quotaAccounts = model.aiUsage.widgetQuotaAccounts(at: now)
      .filter { quotaProviders.contains($0.provider) }
    // 旧扩展仍可读取每服务一条的默认摘要；新扩展使用完整账号列表。
    let quotas: [WidgetSnapshot.Quota] = quotaProviders.compactMap { provider in
      WidgetSnapshot.selectedQuotaAccount(
        in: quotaAccounts.filter { $0.provider == provider },
        preferredID: settings.magpiePreferredAccounts[provider])?.quota
    }
    let dailyTokens = model.aiUsage.todayTokens.map { tokens in
      [WidgetSnapshot.DailyTokenUsage(provider: "Magpie", day: today, tokens: tokens)]
    }
    let cumulativeTokens = model.aiUsage.magpieSummary(for: .cumulative).map { summary in
      [
        WidgetSnapshot.TokenUsage(
          provider: "Magpie", input: summary.input, output: summary.output, scope: .all,
          isStale: model.aiUsage.magpieUsageFailures[.cumulative] != nil)
      ]
    }
    let addresses: [WidgetSnapshot.Address] =
      settings.publicIPLookup
      ? IPFamily.allCases.compactMap { family in
        guard let result = model.network.publicResults[family],
          let ip = family == .v4 ? result.ipv4 : result.ipv6
        else { return nil }
        return WidgetSnapshot.Address(
          family: family.rawValue, ip: ip,
          countryCode: result.countryCode, city: result.city,
          organization: result.organization,
          purityScore: result.purity?.score, purityGrade: result.purity?.grade,
          region: result.region, cityEnglish: result.cityEnglish,
          regionEnglish: result.regionEnglish, asn: result.asn,
          isNative: result.isNative, ipType: result.ipType,
          riskFlags: result.risk?.flags)
      } : []
    var snapshot = WidgetSnapshot(
      aiEnabled: settings.aiUsageEnabled, quotas: quotas,
      dailyTokens: dailyTokens,
      cumulativeTokens: cumulativeTokens, quotaProviders: quotaProviders,
      quotaAccounts: quotaAccounts,
      preferredQuotaAccounts: settings.magpiePreferredAccounts,
      quotaShowsResetRing: settings.aiWidgetShowsResetRing,
      localUsageEnabled: settings.aiUsageShowsLocalUsage,
      quotaShowsRemaining: settings.aiQuotaShowsRemaining,
      westernUnits: settings.aiUsageWesternUnits,
      publicIPEnabled: settings.publicIPLookup, addresses: addresses,
      language: settings.language.rawValue,
      calendarFirstWeekday: settings.calendarFirstWeekday,
      showsLunar: settings.calendarFeatures.contains(.lunar),
      calendarDays: calendarDays, monthSummaries: monthSummaries,
      showsSeasonal: settings.calendarFeatures.contains(.seasonalInfo),
      calendarDataVersion: dataVersion, showsAlmanac: true)
    snapshot.hosts = hostsSnapshot
    snapshot.keepAwakeActive = model.keepAwake.isActive
    // 截止点不变时复用同一份读数，避免日历或 AI 更新导致倒计时重复写入。
    if let end = model.keepAwake.endDate {
      if previous.keepAwakeDeadline == end {
        snapshot.keepAwakeUpdatedAt = previous.keepAwakeUpdatedAt
        snapshot.keepAwakeRemaining = previous.keepAwakeRemaining
      } else {
        snapshot.keepAwakeUpdatedAt = now
        snapshot.keepAwakeRemaining = max(0, end.timeIntervalSince(now))
      }
    }
    guard snapshot != previous, widgetStore.save(snapshot) else { return }
    if #available(macOS 26.0, *) {
      if snapshot.keepAwakeActive != previous.keepAwakeActive
        || snapshot.language != previous.language
      {
        ControlCenter.shared.reloadControls(ofKind: ControlKind.keepAwake)
      }
      if snapshot.hosts != previous.hosts || snapshot.language != previous.language {
        ControlCenter.shared.reloadControls(ofKind: ControlKind.hosts)
      }
    }
    for kind in snapshot.changedWidgetKinds(from: previous) {
      reloadWidget(kind)
    }
  }

  private var appliedLanguage: AppLanguage?

  /// 切换语言后重建应用菜单、菜单栏图标文字与已打开的弹窗
  private func applyLanguageIfChanged() {
    let language = model.settings.language
    guard appliedLanguage != nil, appliedLanguage != language else {
      appliedLanguage = language
      return
    }
    appliedLanguage = language
    commandBar.dismiss()
    launchpad.dismiss()
    model.displays.refreshCatalog()
    XStatsCapture.workspace.refreshLanguage()
    imageUploadWindow.refreshLanguage()
    installMainMenu()
    menuBar.dismissPopovers()
    menuBar.refreshImages(force: true)
    speedTestWindow.refreshLanguage()
    dnsBenchmarkWindow.refreshLanguage()
    offlineTranslationWindow.refreshLanguage()
    clipboardHistoryPanel.refreshLanguage()
    hostsWindows.refreshLanguage()
    projectPurgeWindow.refreshLanguage()
    egressWindow.refreshLanguage()
    aiUsageSettingsWindow.refreshLanguage()
    updateWindow.refreshLanguage()
  }

  private func updateNetworkVisibility() {
    model.network.setVisibility(
      inMenuBar: model.drawnMenuBarItems.contains(.network),
      detailVisible: model.isNetworkDetailVisible)
  }

  private func applyAppearance() {
    switch model.settings.appearance {
    case .system: NSApp.appearance = nil
    case .light: NSApp.appearance = NSAppearance(named: .aqua)
    case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
    }
  }

  /// 屏幕休眠、系统睡眠、切换用户、锁屏时暂停采样与探测；唤醒后重新下发风扇设置
  private func observeWorkspace() {
    let center = NSWorkspace.shared.notificationCenter
    let pauses: [Notification.Name] = [
      NSWorkspace.screensDidSleepNotification,
      NSWorkspace.willSleepNotification,
      NSWorkspace.sessionDidResignActiveNotification,
    ]
    let resumes: [Notification.Name] = [
      NSWorkspace.screensDidWakeNotification,
      NSWorkspace.didWakeNotification,
      NSWorkspace.sessionDidBecomeActiveNotification,
    ]
    for name in pauses {
      workspaceObservers.append(
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.pauseForInactivity() }
        })
    }
    for name in resumes {
      workspaceObservers.append(
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.resumeFromInactivity() }
        })
    }
    // 锁屏后显示器可能仍亮着一段时间；这期间不应计入专注，也不应继续播放休息音效。
    let distributed = DistributedNotificationCenter.default()
    workspaceObservers.append(
      distributed.addObserver(
        forName: .init("com.apple.screenIsLocked"),
        object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          self?.screenLocked = true
          self?.pauseForInactivity()
        }
      })
    workspaceObservers.append(
      distributed.addObserver(
        forName: .init("com.apple.screenIsUnlocked"),
        object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          self?.screenLocked = false
          self?.resumeFromInactivity()
        }
      })
  }

  private func pauseForInactivity() {
    guard !isTerminating else { return }
    clipboardHistoryPanel.close()
    model.automation.setPaused(true)
    clipboardHistory.setInactive(true)
    imageUploadWindow.closePopover()
    hotKeys.setPaused(true)
    model.activity.setPaused(true)
    commandBar.dismiss()
    launchpad.dismiss()
    launchpadTriggersPaused = true
    configureLaunchpadTriggers()
    restMenuBar.dismiss()
    menuBar.dismissPopovers()
    model.fans.setPaused(true)
    model.network.setPaused(true)
    model.egress.setPaused(true)
    egressWindow.cancelLeakTests()
    hostsWindows.cancelPing()
    dnsBenchmarkWindow.cancel()
    model.diskTools.setPaused(true)
    model.aiUsage.setPaused(true)
    model.displays.setPaused(true)
    model.audio.setPaused(true)
    model.bluetooth.setPaused(true)
    model.sleepAssertions.setPaused(true)
    model.appManagement.setPaused(true)
    model.aiTools.setPaused(true)
    model.startupItems.setPaused(true)
    model.homebrewServices.setPaused(true)
    model.connectionMonitor.setPaused(true)
    model.ports.setPaused(true)
    model.dashboard.setPaused(true)
    model.systemCheck.setPaused(true)
    model.cleaner.mole.cancelConfirmation()
    model.history.flush()
    model.wellness.suspend(preservingRest: true)
    restReminderContext.stop()
    wellnessReminders.dismiss()
    restWindows.hideRest()
    rest.suspend()
    model.timer.suspend()
    setHubPaused(true)
  }

  private func resumeFromInactivity() {
    // 系统唤醒时常仍停在锁屏界面，要等解锁后再恢复。
    guard !screenLocked, !isTerminating else { return }
    clipboardHistory.setInactive(false)
    drainImageUploadInbox()
    hotKeys.setPaused(false)
    model.activity.setPaused(false)
    launchpadTriggersPaused = false
    configureLaunchpadTriggers()
    model.fans.setPaused(false)
    model.network.setPaused(false)
    model.egress.setPaused(false)
    model.diskTools.setPaused(false)
    model.aiUsage.setPaused(false)
    model.displays.setPaused(false)
    model.audio.setPaused(false)
    model.bluetooth.setPaused(false)
    model.sleepAssertions.setPaused(false)
    model.appManagement.setPaused(false)
    model.aiTools.setPaused(false)
    model.startupItems.setPaused(false)
    model.homebrewServices.setPaused(false)
    model.connectionMonitor.setPaused(false)
    model.ports.setPaused(false)
    model.dashboard.setPaused(false)
    model.systemCheck.setPaused(false)
    rest.sync()
    model.timer.resume()
    model.wellness.resume()
    restReminderContext.sync()
    if rest.phase.isResting && rest.isRunning { restWindows.ensureRestVisible() }
    model.automation.setPaused(false)
    setHubPaused(false)
    Task { await model.fans.reapply() }
  }

  /// 串行提交采样暂停状态，防止跨 actor 的旧暂停晚于恢复生效。
  private func setHubPaused(_ value: Bool) {
    hubShouldPause = value
    guard hubPauseTask == nil else { return }
    hubPauseTask = Task {
      while true {
        let paused = hubShouldPause
        await model.hub.setPaused(paused)
        if paused == hubShouldPause { break }
      }
      hubPauseTask = nil
    }
  }

  private func observeTimerPresentation() {
    withObservationTracking {
      _ = model.isMainWindowVisible
      _ = model.settings.panelTab
      _ = model.settings.timerPreferences
      _ = model.settings.language
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in self?.observeTimerPresentation() }
    }
    model.timer.sync()
    let visibleTab = model.isMainWindowVisible ? model.settings.panelTab : nil
    let timerVisible = visibleTab == .rest
    model.timer.setPageVisible(timerVisible)
    rest.setPageVisible(timerVisible && model.timer.mode == .pomodoro)
    model.wellness.setPageVisible(visibleTab == .wellness)
  }

  private func observeRestEnabled() {
    withObservationTracking {
      _ = model.settings.restEnabled
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in
        guard let self else { return }
        self.rest.restart()
        self.model.timer.sync()
        self.reconcileRestPresentation()
        self.observeRestEnabled()
      }
    }
  }

  private func observeRestMenuBarSettings() {
    withObservationTracking {
      _ = model.settings.restEnabled
      _ = model.settings.wellnessEnabled
      _ = model.settings.showsTimerInMenuBar
      _ = model.settings.showsWellnessInMenuBar
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in self?.observeRestMenuBarSettings() }
    }
    restMenuBar.sync()
  }

  private func observeRestDurations() {
    withObservationTracking {
      _ = model.settings.restWorkMinutes
      _ = model.settings.restBreakMinutes
      _ = model.settings.restLongBreakMinutes
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in
        guard let self else { return }
        self.rest.applyDurationChange()
        self.observeRestDurations()
      }
    }
  }

  private func observeWellnessSettings() {
    withObservationTracking {
      _ = model.settings.wellnessEnabled
      _ = model.settings.wellnessPreferences
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in self?.observeWellnessSettings() }
    }
    model.wellness.sync()
    restReminderContext.sync()
  }

  private func reconcileRestPresentation() {
    if restWindows.isHUDVisible && !restWindows.canShowHUD { restWindows.hideHUD() }
    guard !model.wellness.isSystemPaused else {
      restWindows.hideRest()
      return
    }
    restWindows.ensureRestVisible()
  }

  /// 关闭清理模块时停止尚未结束的扫描或清理，并关闭其独立窗口。
  private func observeCleanerSetting() {
    withObservationTracking {
      _ = model.settings.cleanerEnabled
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in
        guard let self else { return }
        if !self.model.settings.cleanerEnabled {
          self.model.cleaner.cancelClean()
          self.model.cleaner.cancelOperation()
          self.model.cleaner.mole.cancel()
          self.model.projectPurge.isConfirming = false
          self.model.projectPurge.cancelScan()
          self.model.projectPurge.cancelClean()
          self.projectPurgeWindow.close()
        }
        self.observeCleanerSetting()
      }
    }
  }

  private func observeRestMode() {
    withObservationTracking {
      _ = model.settings.restMode
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in
        guard let self else { return }
        self.rest.modeDidChange()
        self.observeRestMode()
      }
    }
  }

  private func observeRestSound() {
    withObservationTracking {
      _ = model.settings.restSound
      _ = model.settings.restCustomAudio
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in
        self?.rest.syncSound()
        self?.observeRestSound()
      }
    }
  }
}

public enum XStatsApplication {
  @MainActor
  public static func main() {
    CleanerDirectoryReader.runIfRequested()
    // 只读诊断子进程不启动 UI、采样或更新服务，也不写入应用偏好。
    if CommandLine.arguments.contains(AppleIntelligenceDiagnostics.argument) {
      AppleIntelligenceDiagnostics.writeReport()
      return
    }
    let instance: ApplicationInstance?
    if CommandLine.arguments.contains("--snapshot") {
      instance = nil
    } else {
      do {
        instance = try ApplicationInstance.acquire()
      } catch {
        Log.app.error("Cannot acquire application instance lock: \(error, privacy: .private)")
        exit(EXIT_FAILURE)
      }
      if let instance, !instance.isPrimary {
        Log.app.notice("Forwarding duplicate launch to the running XStats instance")
        let app = NSApplication.shared
        let relay = DuplicateApplicationLaunch(instance: instance, arguments: CommandLine.arguments)
        app.delegate = relay
        app.setActivationPolicy(.prohibited)
        withExtendedLifetime(relay) { app.run() }
        return
      }
    }
    // 滚动条一律用浮层样式：接了鼠标时系统默认是常驻滚动条，SwiftUI 的 ScrollView 会给它预留一条宽度，
    // 弹窗里的内容就会整体偏左。这是本应用自己的偏好域，只影响 XStats
    if CommandLine.arguments.contains("--snapshot") {
      UserDefaults.standard.register(defaults: ["AppleShowScrollBars": "WhenScrolling"])
    } else {
      UserDefaults.standard.set("WhenScrolling", forKey: "AppleShowScrollBars")
    }
    let app = NSApplication.shared
    // 界面语言在创建任何界面之前确定，切换后重启生效
    let stored =
      UserDefaults.standard.string(forKey: AppSettings.languageKey).flatMap(
        AppLanguage.init(rawValue:)) ?? .system
    L10n.configure(stored)
    if let index = CommandLine.arguments.firstIndex(of: "--snapshot") {
      let path = CommandLine.arguments.dropFirst(index + 1).first ?? "snapshots"
      // --language 接受语言代码或设置枚举值，缺失翻译记录到 untranslated.txt。
      if let languageIndex = CommandLine.arguments.firstIndex(of: "--language"),
        let identifier = CommandLine.arguments.dropFirst(languageIndex + 1).first
      {
        let language =
          AppLanguage(rawValue: identifier) ?? AppLanguage.resolve(preferredLanguages: [identifier])
        L10n.configure(language)
        let log = URL(fileURLWithPath: path).appendingPathComponent("untranslated.txt")
        try? FileManager.default.createDirectory(
          at: URL(fileURLWithPath: path), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: log)
        L10n.missLog = log
      }
      app.setActivationPolicy(.prohibited)
      Task {
        await SnapshotRenderer.run(outputDirectory: URL(fileURLWithPath: path))
        exit(SnapshotRenderer.didFail ? 1 : 0)
      }
      app.run()
      return
    }
    stored.applyToProcessLocale()

    let controller = AppController(applicationInstance: instance)
    app.delegate = controller
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(controller) {
      app.run()
    }
  }
}
