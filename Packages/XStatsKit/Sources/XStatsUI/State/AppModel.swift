import AIUsage
import AppKit
import Cleaner
import Foundation
import Metrics
import Observation
import ServiceManagement
import SMC
import Updates

/// 应用状态总入口，注入到所有 SwiftUI 视图
@MainActor
@Observable
public final class AppModel {
  let displays = DisplayController()
  let audio: AudioController
  let menuBarApplicationFolding: MenuBarApplicationFolding
  let connectionMonitor: NetworkMonitorController
  let networkComponent: NetworkComponentController
  let networkGeography = NetworkGeographyController()
  public let settings: AppSettings
  let finderDocuments: FinderDocumentsController
  let timer: TimerController
  let rest: RestController
  let wellness: WellnessController
  let calendarAgenda = CalendarAgendaController()
  @ObservationIgnored lazy var calendarNotifications = CalendarNotificationController(
    settings: settings, center: { [alerts] in alerts.center },
    readEvents: { [calendarAgenda] start, end, ids in
      await calendarAgenda.notificationCandidates(from: start, to: end, eventIDs: ids)
    })
  public let aiUsage: AIUsageController
  public let store: MetricsStore
  // 普通启动不读取或解码 Hosts 配置，首次需要此功能时才加载。
  @ObservationIgnored private(set) lazy var hosts = bindHostsShortcuts(
    HostsController(helper: helper, defaults: settings.hostsDefaults))
  let hostsHotKeys: HostsHotKeys
  public let helper: HelperClient
  public let fans: FanController
  public let keepAwake: KeepAwakeController
  public let cleaner: CleanerController
  public let systemCheck: SystemCheckController
  let aiTools = AICleanupController()
  let projectPurge: ProjectPurgeController
  public let maintenance: MaintenanceController
  public let network: NetworkController
  public let egress = EgressController()
  public let speedTest: SpeedTestController
  public let explainer = ProcessExplainer()
  public let updates: UpdateController
  let diagnostics = DiagnosticsExporter()
  let automation: AutomationController
  public let alerts: AlertController
  public let uninstaller: UninstallerController
  let appManagement: AppManagementController
  let appClones = AppCloneController()
  public let bluetooth = BluetoothController()
  let sleepAssertions = SleepAssertionController()
  let startupItems = StartupItemsController()
  let homebrewServices: HomebrewServicesController
  let ports = PortsController()
  let dashboard = DashboardController()
  public let history: HistoryRecorder
  let activity: ActivityController
  let sync: SyncService
  let imageUploadSync: ImageUploadSyncClient
  let diskTools: DiskToolsController
  @ObservationIgnored public let hub = MetricsHub()
  @ObservationIgnored private var restoringFans: Task<Void, Never>?

  /// 功能页分类仅用于当前窗口，不持久化、不影响采样需求。
  var featureSettingsTab: FeatureSettingsTab = .basic

  private func bindHostsShortcuts(_ controller: HostsController) -> HostsController {
    controller.didRemoveProfile = { [hostsHotKeys] id in hostsHotKeys.setProfile(nil, for: id) }
    return controller
  }

  func setHostsEnabled(_ enabled: Bool) {
    guard enabled != settings.hostsEnabled else { return }
    if !enabled {
      guard !hosts.isBusy, prepareToHideHosts() else { return }
      hosts.invalidateVerification()
    }
    settings.hostsEnabled = enabled
  }

  func setActivityFeatureEnabled(_ enabled: Bool) {
    activity.setEnabled(enabled)
  }

  public var isMainWindowVisible = false {
    didSet {
      if !isMainWindowVisible {
        systemCheck.cancel()
        cleaner.mole.cancelConfirmation()
      }
    }
  }
  /// 网络页的端口 sheet 可见时，与独立端口页共享同一个采集控制器。
  var isPortsSheetPresented = false
  /// 页面间的临时定位，不持久化，也不额外请求后台采样。
  var processNavigationTarget: ProcessNavigationTarget?
  var applicationNavigationPath: String?
  var portNavigationTarget: UInt16?
  var homebrewNavigationQuery: String?

  var portsVisible: Bool {
    isMainWindowVisible
      && ((settings.showsPortsInSidebar && settings.panelTab == .ports)
        || (settings.showsPortsInNetwork && settings.panelTab == .network && isPortsSheetPresented))
  }
  /// 被其他应用占用、没能注册的快捷键
  var isRecordingShortcut = false
  var timerShortcutBlockers: Set<UUID> = []
  public var hotKeyConflicts: Set<HotKeyAction> = []
  var imageUploadShortcutRejections: [HotKeyAction: ShortcutSettingsEditor.Rejection] = [:]
  /// 当前打开的菜单栏详情弹窗；合并模式的弹窗切到某一项时也是这一项
  public var openPopover: MenuBarItem?
  /// 合并模式下点击菜单栏图标弹出的面板正在显示。
  /// 所有摘要行保持可见，展开项叠加详情需求；关闭后释放整个面板需求。
  public var isCombinedPopoverOpen = false {
    didSet {
      guard isCombinedPopoverOpen != oldValue else { return }
      if isCombinedPopoverOpen {
        openPopover = combinedPopoverTab
      } else if openPopover == combinedPopoverTab {
        openPopover = nil
      }
    }
  }
  /// 合并面板当前展开的指标：nil 表示全部收起，同一时间只展开一项。
  public var combinedPopoverTab: MenuBarItem? {
    didSet { if isCombinedPopoverOpen { openPopover = combinedPopoverTab } }
  }
  public private(set) var launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
  public private(set) var launchAtLoginError: String?

  @ObservationIgnored var openSettings: () -> Void = {}
  @ObservationIgnored var openActivityMonitor: () -> Void = {
    NSWorkspace.shared.open(
      URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
  }
  @ObservationIgnored var openCalendar: () -> Void = {}
  var calendarSettingsPresented = false
  var shortcutSettingsTarget: ShortcutSettingsTarget?

  func openShortcutSettings(_ target: ShortcutSettingsTarget? = nil) {
    shortcutSettingsTarget = target
    openMainWindow(.settingsShortcuts)
  }

  func openCalendarSettings() {
    featureSettingsTab = .optional
    calendarSettingsPresented = true
    openMainWindow(.settingsFeatures)
  }

  @ObservationIgnored var restoreCalendarEntry: () -> Void = {}
  @ObservationIgnored var openAIUsageSettings: () -> Void = {}
  @ObservationIgnored var openMainWindow: (PanelTab?) -> Void = { _ in }
  @ObservationIgnored var openCommandBar: () -> Void = {}
  @ObservationIgnored var openLaunchpad: () -> Void = {}
  @ObservationIgnored var openEgressWindow: () -> Void = {}
  @ObservationIgnored var openSpeedTestWindow: () -> Void = {}
  @ObservationIgnored var openClipboardHistory: () -> Void = {}
  @ObservationIgnored var openImageUpload: () -> Void = {}
  @ObservationIgnored var openImageUploadSettings: () -> Void = {}
  @ObservationIgnored var prepareToHideHosts: () -> Bool = { true }
  @ObservationIgnored var openHosts: (HostsRoute) -> Void = { _ in }
  @ObservationIgnored var openDNSBenchmarkWindow: () -> Void = {}
  var localIPQueryRequested = false
  @ObservationIgnored var openProjectPurgeWindow: () -> Void = {}
  @ObservationIgnored var collapseToRestHUD: () -> Void = {}
  @ObservationIgnored var restWindows: RestWindowController?
  @ObservationIgnored var quit: () -> Void = {}

  public convenience init(
    settings: AppSettings = AppSettings(), historyURL: URL? = HistoryDatabase.defaultURL,
    magpieClient: (any MagpieFetching)? = nil,
    networkCacheDefaults: UserDefaults = .standard
  ) {
    self.init(
      settings: settings, historyURL: historyURL, magpieClient: magpieClient,
      networkCacheDefaults: networkCacheDefaults, fanControl: nil)
  }

  /// 测试可替换风扇特权调用，验证手动档位下的安全采样需求；nil 使用辅助工具。
  init(
    settings: AppSettings, historyURL: URL?,
    magpieClient: (any MagpieFetching)?,
    networkCacheDefaults: UserDefaults, fanControl: (any FanControlClient)?,
    activityDeviceName: String? = nil, updateController: UpdateController? = nil,
    hostsController: HostsController? = nil,
    makeMoleController: ((HomebrewOperationState) -> MoleController)? = nil
  ) {
    let store = MetricsStore()
    let helper = HelperClient()
    self.settings = settings
    automation = AutomationController(defaults: settings.automationDefaults)
    finderDocuments = FinderDocumentsController(settings: settings)
    menuBarApplicationFolding = MenuBarApplicationFolding(settings: settings)
    uninstaller = UninstallerController()
    let homebrewOperations = HomebrewOperationState()
    appManagement = AppManagementController(
      cacheURL: AppInventoryCache.defaultURL, homebrewOperations: homebrewOperations)
    homebrewServices = HomebrewServicesController(homebrewOperations: homebrewOperations)
    let observationBackend = NativeNetworkMonitorBackend()
    connectionMonitor = NetworkMonitorController(
      backend: observationBackend, defaults: settings.networkObservationDefaults,
      historyStore: NetworkHistoryStore(
        url: historyURL == nil || settings.networkObservationDefaults !== UserDefaults.standard
          ? nil : NetworkHistoryStore.defaultURL))
    networkComponent = NetworkComponentController(backend: observationBackend)
    audio = AudioController(defaults: settings.audioDefaults)
    rest = RestController(settings: settings)
    timer = TimerController(rest: rest, settings: settings)
    wellness = WellnessController(
      rest: rest, settings: settings, store: WellnessActivityStore(url: settings.wellnessStorageURL)
    )
    aiUsage = AIUsageController(
      settings: settings, discoverLocalMagpie: { magpieClient ?? MagpieInstallation.client() })
    self.store = store
    self.helper = helper
    hostsHotKeys = HostsHotKeys(defaults: settings.hostsDefaults)
    let samplingHub = hub
    fans = FanController(
      helper: fanControl ?? helper, store: store, settings: settings,
      readFans: { await samplingHub.sampleFans() })
    keepAwake = KeepAwakeController(helper: helper, settings: settings)
    cleaner = CleanerController(
      settings: settings,
      mole: makeMoleController?(homebrewOperations)
        ?? MoleController(settings: settings, homebrewOperations: homebrewOperations)
    ) { [weak store] in
      guard let store, store.cpu != nil, let sample = store.cpuTimeline.elements.last,
        (0...5).contains(Date().timeIntervalSince(sample.date))
      else { return nil }
      return sample.value
    }
    systemCheck = SystemCheckController()
    projectPurge = ProjectPurgeController(settings: settings)
    maintenance = MaintenanceController(helper: helper)
    network = NetworkController(settings: settings, cacheDefaults: networkCacheDefaults)
    updates =
      updateController ?? UpdateController(settings: settings, defaults: settings.updateDefaults)
    alerts = AlertController(settings: settings)
    alerts.readBluetoothDevices = { [bluetooth] in await bluetooth.recentDevices(maxAge: 5 * 60) }
    history = HistoryRecorder(settings: settings, databaseURL: historyURL)
    let activityDefaults = settings.activityDefaults
    let deviceName =
      activityDeviceName
      ?? ActivityController.localDeviceName(model: store.system.modelName)
    let sync = SyncService(defaults: activityDefaults, settings: settings, deviceName: deviceName)
    self.sync = sync
    activity = ActivityController(
      defaults: activityDefaults,
      databaseURL: historyURL != nil && activityDefaults === UserDefaults.standard
        ? URL.applicationSupportDirectory.appending(path: "XStats/activity.sqlite") : nil,
      sync: sync, deviceName: deviceName, enabled: settings.activityFeatureEnabled,
      settings: settings)
    let imageUploadSync = ImageUploadSyncClient(sync: sync, defaults: activityDefaults)
    self.imageUploadSync = imageUploadSync
    sync.register(imageUploadSync)
    activity.onEnabledChanged = { [weak settings] enabled in
      settings?.activityFeatureEnabled = enabled
    }
    diskTools = DiskToolsController(helper: helper)
    speedTest = SpeedTestController(settings: settings)
    if let hostsController { hosts = bindHostsShortcuts(hostsController) }
    dashboard.alerts = alerts
    dashboard.history = history
    dashboard.triggerStatusProvider = { [weak automation] in automation?.triggerStatus() ?? [] }
    // 全局快捷键和菜单栏也能启动维护，互斥必须在执行入口生效。
    cleaner.mole.nativeIsBusy = { [weak cleaner, weak maintenance] in
      cleaner?.isBusy == true || maintenance?.isBusy == true
    }
    maintenance.moleIsRunning = { [weak mole = cleaner.mole] in mole?.isRunning == true }
    updates.prepareForInstallation = { [weak self] in self?.connectionMonitor.prepareForAppUpdate()
    }
    networkComponent.onPreparingUpdate = { [weak self] in
      self?.connectionMonitor.beginComponentUpdate()
    }
    networkComponent.prepareForUpdate = { [weak self] in
      try await self?.connectionMonitor.prepareComponentUpdate()
    }
    networkComponent.onUpdateFinished = { [weak self] in
      self?.connectionMonitor.finishComponentUpdate()
    }
    networkComponent.onUninstalled = { [weak self] in
      self?.settings.networkConnectionsEnabled = false
    }
    updates.onCheckCompleted = { [weak self] in
      self?.networkComponent.checkUpdates(background: true)
    }
    updates.cancelInstallationPreparation = { [weak self] in
      self?.connectionMonitor.cancelAppUpdate()
    }
    detectFanHardware()
  }

  /// 风扇数量原本只随传感器采样识别；能耗与风扇都关闭时不再采样，未知数量会隐藏风扇开关和入口，
  /// 用户无法重新开启。启动时在 Hub actor 上只读一次 FNum，不新增轮询，结果由传感器采样器复用。
  private func detectFanHardware() {
    guard store.fanCount == nil else { return }
    let hub = hub
    Task { [weak self] in
      let count = await hub.detectFanCount()
      self?.store.recordFanCount(count)
      self?.settings.updateTrioFanAvailability(count)
    }
  }

  /// 安装面板回调与设置开关共用启用入口；先同步需求，避免偏好观察尚未调度时 start 被拒绝。
  func enableNetworkObservation() {
    settings.networkConnectionsEnabled = true
    connectionMonitor.setDemand(
      enabled: settings.canViewNetworkConnections,
      visible: isMainWindowVisible && settings.panelTab == .connections)
    connectionMonitor.start()
  }

  /// 硬件能力只影响实际展示，不改写保存的菜单栏偏好。
  var availableMenuBarItems: [MenuBarItem] {
    MenuBarItem.allCases.filter {
      ($0 != .hosts || settings.hostsEnabled) && ($0 != .fan || store.supportsFans)
    }
  }

  var visibleMenuBarItems: [MenuBarItem] {
    settings.orderedMenuBarItems.filter { $0 != .fan || store.supportsFans }
  }

  var visibleOverviewItems: [MenuBarItem] {
    settings.orderedOverviewItems.filter {
      ($0 != .fan || store.supportsFans) && ($0 != .hosts || !settings.usesIndependentHostsIcon)
    }
  }

  /// 实际绘制读数的项目与面板项目分开，切换为仅图标时不改写用户的项目选择。
  var drawnMenuBarItems: [MenuBarItem] {
    guard settings.menuBarLayout == .iconOnly else { return visibleMenuBarItems }
    var selected = Set(settings.trio.sources.compactMap(\.item))
    if settings.trio.center == .network, settings.trio.followsBluetoothAudio,
      settings.isModuleEnabled(for: .network)
    {
      selected.insert(.audio)
    }
    return MenuBarItem.allCases.filter {
      selected.contains($0) && settings.isModuleEnabled(for: $0)
        && ($0 != .fan || store.supportsFans)
    }
  }

  var isCombinedOverviewVisible: Bool {
    isCombinedPopoverOpen
  }

  var audioControlsVisible: Bool {
    openPopover == .audio || (isMainWindowVisible && settings.panelTab == .audio)
  }

  var audioMenuVisible: Bool {
    drawnMenuBarItems.contains(.audio)
      || (isCombinedOverviewVisible && visibleOverviewItems.contains(.audio))
  }

  var displayControlsVisible: Bool {
    settings.isModuleEnabled(.display)
      && (openPopover == .display || (isMainWindowVisible && settings.panelTab == .system))
  }

  var fanFeedbackVisible: Bool {
    settings.isModuleEnabled(.thermal) && store.supportsFans
      && (drawnMenuBarItems.contains(.fan) || openPopover == .fan
        || (isCombinedOverviewVisible && visibleOverviewItems.contains(.fan))
        || (isMainWindowVisible && [.overview, .thermal].contains(settings.panelTab)))
  }

  /// 根据当前可见内容决定采集范围：主窗口看标签页，详情弹窗看是哪一项
  var demand: MetricsDemand {
    var demand = MetricsDemand()
    demand.generation = settings.monitoringGeneration
    let tab = settings.panelTab
    let window =
      isMainWindowVisible
      && (tab == .battery || (tab.monitoringModule.map(settings.isModuleEnabled) ?? true))
    let energyEnabled = settings.isModuleEnabled(.battery)
    let processPage = settings.processesEnabled && window && tab == .processes
    let remoteDashboard = settings.dashboardEnabled && dashboard.hasViewerDemand
    let remoteHealth = settings.dashboardEnabled && dashboard.sampling.contains(.health)
    let remoteProcesses =
      settings.dashboardEnabled
      && ((settings.isModuleEnabled(.cpu) && dashboard.sampling.contains(.cpuProcesses))
        || (settings.isModuleEnabled(.memory) && dashboard.sampling.contains(.memoryProcesses)))
    let popover = openPopover.flatMap { settings.isModuleEnabled(for: $0) ? $0 : nil }
    let menu = Set(drawnMenuBarItems)
    let overview = isCombinedOverviewVisible ? Set(visibleOverviewItems) : []
    let summary = menu.union(overview)
    let temperaturePopover = popover == .temperature
    let fanPopover = popover == .fan

    // 仅实时监控页需要每秒采样；历史、工具和设置页沿用用户设置的后台间隔。
    // 能耗关闭时能耗页只展示基础电量，不算实时页，交给下方 10 秒基础电量分支。
    let liveWindow =
      window
      && ([
        .overview, .system, .cpu, .gpu, .memory, .disk,
        .network, .thermal,
      ].contains(tab) || (tab == .battery && energyEnabled))
    // 这些入口按事件或自身需求刷新，不读取系统采样结果。
    let selfRefreshing: Set<MenuBarItem> = [.aiUsage, .display, .audio, .hosts]
    let livePopover = popover.map { !selfRefreshing.contains($0) } ?? false
    // 合并面板的摘要始终可见；只有其中的系统指标需要提高全局采样频率。
    let liveOverview = !overview.subtracting(selfRefreshing).isEmpty
    // 进程页要读全系统进程（启动 ps），每 2 秒刷新一次足够，也更省电
    demand.interval =
      processPage && !livePopover
      ? .seconds(2)
      : liveWindow || livePopover || liveOverview ? .seconds(1) : .seconds(settings.refreshSeconds)
    if remoteDashboard || remoteProcesses || (remoteHealth && energyEnabled) {
      demand.interval = min(demand.interval, .seconds(2))
    }
    let dashboard = window && tab == .overview
    let recording = settings.historyEnabled
    let alerts = settings.activeAlerts
    let showing = { (page: PanelTab, item: MenuBarItem) in
      (window && tab == page) || popover == item
    }
    let triggers = automation.demand
    demand.cpu =
      settings.isModuleEnabled(.cpu)
      && (recording || dashboard || remoteDashboard || processPage || summary.contains(.cpu)
        || showing(.cpu, .cpu)
        || alerts.contains(.cpuLoad) || triggers.cpu)
    demand.memory =
      settings.isModuleEnabled(.memory)
      && (recording || dashboard || remoteDashboard || summary.contains(.memory)
        || showing(.memory, .memory)
        || alerts.contains(.memoryPressure))
    demand.network =
      settings.isModuleEnabled(.network)
      && (recording || dashboard || remoteDashboard || summary.contains(.network)
        || showing(.network, .network) || triggers.wifi)
    demand.wifiSSID = demand.network && triggers.wifi
    demand.networkInterfaceName = settings.networkInterfaceName
    demand.networkConnection =
      demand.network && settings.menuBarLayout == .iconOnly && menu.contains(.network)
    demand.gpu =
      remoteDashboard || (window && [.overview, .system].contains(tab)) || summary.contains(.gpu)
      || showing(.gpu, .gpu)
    demand.disk =
      remoteDashboard || remoteHealth
      || (window && [.overview, .system, .cleaner, .disk].contains(tab))
      || summary.contains(.disk)
      || popover == .disk
    demand.diskDetail = showing(.disk, .disk)
    demand.battery =
      ((remoteDashboard || remoteHealth) && store.hasBattery)
      || (window && [.overview, .system, .keepAwake].contains(tab)) || keepAwake.lidClosedActive
      || summary.contains(.battery) || showing(.battery, .battery) || triggers.battery
    demand.processes =
      processPage || (window && [.overview, .disk].contains(tab)) || showing(.cpu, .cpu)
      || showing(.memory, .memory)
      || popover == .disk
    demand.systemProcesses = processPage

    var groups = Set<TemperatureGroup>()
    if window && tab == .overview { groups.formUnion([.cpu, .gpu]) }
    if remoteHealth {
      groups.formUnion([.cpu, .gpu, .memory])
      if store.hasBattery { groups.insert(.battery) }
    }
    if overview.contains(.cpu) || overview.contains(.temperature) { groups.insert(.cpu) }
    if overview.contains(.gpu) { groups.insert(.gpu) }
    if (window && tab == .battery) || (temperaturePopover && settings.isVisible(.thermalSensors))
      || (popover == .battery && settings.isVisible(.thermalSensors))
    {
      groups.formUnion(TemperatureGroup.allCases)
    }
    if menu.contains(.temperature) || temperaturePopover || fans.mode != .automatic
      || showing(.cpu, .cpu)
    {
      groups.insert(.cpu)
    }
    if showing(.gpu, .gpu) { groups.insert(.gpu) }
    if settings.isModuleEnabled(.battery), showing(.battery, .battery) { groups.insert(.battery) }
    if alerts.contains(.cpuTemperature) { groups.insert(.cpu) }
    demand.temperatures = groups
    demand.power =
      settings.isModuleEnabled(.battery)
      && (remoteHealth || (window && tab == .battery)
        || (temperaturePopover && settings.isVisible(.thermalPower))
        || (popover == .battery && settings.isVisible(.batteryPower)))
    let gpuDetailsVisible =
      (window && tab == .gpu) || (popover == .gpu && settings.isVisible(.gpuDetails))
    demand.gpuFrequency = settings.isModuleEnabled(.gpu) && gpuDetailsVisible
    demand.gpuPower = energyEnabled && demand.gpuFrequency
    demand.cpuFrequency = showing(.cpu, .cpu)
    // 未知时隐藏入口，但保留按需探测；不能用界面可见性阻断首次识别或失败重试。
    demand.fans =
      store.fanCount != 0
      && ((window && (tab == .thermal || tab == .overview)) || summary.contains(.fan)
        || fans.mode != .automatic || fanPopover
        || (store.fanCount == nil && settings.menuBarLayout == .iconOnly
          && settings.trio.footer == .fan)
        || (store.fanCount == nil && settings.menuBarItems.contains(.fan)
          && settings.menuBarLayout != .iconOnly)
        || (store.fanCount == nil && isCombinedOverviewVisible
          && settings.orderedOverviewItems.contains(.fan)))
    demand.gpu = demand.gpu && settings.isModuleEnabled(.gpu)
    demand.disk = demand.disk && settings.isModuleEnabled(.disk)
    demand.diskDetail = demand.diskDetail && settings.isModuleEnabled(.disk)
    demand.cpuFrequency = demand.cpuFrequency && settings.isModuleEnabled(.cpu)
    if !settings.isModuleEnabled(.battery) { demand.temperatures = [] }
    if !settings.isModuleEnabled(.thermal) { demand.fans = false }
    // 能耗与温度不依赖内置电池；只有可见的 App 能耗分区才读取进程计数。
    demand.appEnergy =
      settings.isModuleEnabled(.battery)
      && ((window && tab == .battery) || (popover == .battery && settings.isVisible(.batteryApps)))
    // 风扇交还系统和防休眠电源保护仍须完成，不能由隐藏监控界面切断安全需求。
    if fans.mode != .automatic || fans.isApplying || restoringFans != nil {
      demand.temperatures.insert(.cpu)
      demand.fans = true
    }
    demand.fanSafety = fans.requiresSafetySampling || restoringFans != nil
    demand.batterySafety =
      keepAwake.lidClosedActive
      || (keepAwake.isActive
        && (settings.keepAwakeStopOnUnplug || settings.keepAwakeStopOnLowBattery))
    if demand.batterySafety { demand.battery = true }
    demand.processes =
      processPage
      || remoteProcesses
      || (remoteDashboard && settings.isModuleEnabled(.cpu))
      || (demand.processes
        && (dashboard && (settings.isModuleEnabled(.cpu) || settings.isModuleEnabled(.memory))
          || showing(.cpu, .cpu) || showing(.memory, .memory)
          || demand.diskDetail))
    // 基础电量每 10 秒读取一次；只有这个读取方时无需维持秒级唤醒。
    if demand.battery, !energyEnabled {
      var otherDemand = demand
      otherDemand.battery = false
      otherDemand.batterySafety = false
      if !otherDemand.hasSamples { demand.interval = .seconds(10) }
    }
    return demand
  }

  /// 蓝牙读取很慢：设备相关页面打开时每分钟；菜单栏指定设备或需要蓝牙电量时每 5 分钟。
  /// 前台需求优先于菜单栏后台需求，连接事件复用同一控制器。
  var bluetoothDemand: BluetoothController.Demand {
    let trioBluetooth =
      settings.menuBarLayout == .iconOnly && settings.trio.bluetoothReplacesNetwork
    if trioBluetooth && isMainWindowVisible && settings.panelTab == .settingsMenuBar {
      return .foreground
    }
    if settings.audioEnabled && audioControlsVisible && audio.output?.bluetoothAddress != nil {
      return .foreground
    }
    if (isMainWindowVisible && [.battery, .system].contains(settings.panelTab))
      || openPopover == .battery
    {
      return .foreground
    }
    if isCombinedOverviewVisible && visibleOverviewItems.contains(.battery) && !store.hasBattery {
      return .foreground
    }
    if trioBluetooth, settings.trio.bluetoothDeviceID != nil,
      settings.isModuleEnabled(for: .network)
    {
      return .background
    }
    if drawnMenuBarItems.contains(.battery)
      && (settings.bluetoothLowBatteryInMenuBar || !store.hasBattery)
    {
      return .background
    }
    return .off
  }

  var sleepAssertionsVisible: Bool {
    settings.isModuleEnabled(.battery) && isMainWindowVisible && settings.panelTab == .battery
  }

  var diskVolumesVisible: Bool {
    settings.isModuleEnabled(.disk)
      && (openPopover == .disk || (isMainWindowVisible && settings.panelTab == .disk))
  }

  /// 网络详情（接口、公网 IP、进程流量）正在显示
  /// 端口 sheet 遮挡网络页时暂停其详情采样；独立菜单栏弹窗仍保留自己的需求。
  var isNetworkDetailVisible: Bool {
    settings.isModuleEnabled(.network)
      && (openPopover == .network
        || (isMainWindowVisible && settings.panelTab == .network && !portsVisible))
  }

  func refreshLaunchAtLogin() {
    launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
  }

  func setLaunchAtLogin(_ enabled: Bool) {
    launchAtLoginError = nil
    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    } catch {
      launchAtLoginError = error.localizedDescription
    }
    refreshLaunchAtLogin()
  }

  /// 普通防休眠快捷入口不隐式开启已保存的合盖运行请求。
  func requestKeepAwake(_ active: Bool, duration: KeepAwakeController.Duration? = nil) {
    if active, keepAwake.lidClosedRequested || keepAwake.lidClosedActive {
      openMainWindow(.keepAwake)
      return
    }
    if let duration { keepAwake.setDuration(duration) }
    Task { await keepAwake.setActive(active) }
  }

  /// 快捷切换风扇：缺少参数或辅助工具时打开散热页，按需采样并引导操作。
  func requestFanMode(_ mode: FanController.Mode) {
    guard mode == .automatic || settings.isModuleEnabled(.thermal) else {
      settings.panelTab = .thermal
      if !isMainWindowVisible { openMainWindow(.thermal) }
      return
    }
    guard store.supportsFans else { return }
    if mode != .automatic, store.sensors?.fans.isEmpty != false {
      settings.panelTab = .thermal
      if !isMainWindowVisible { openMainWindow(.thermal) }
      return
    }
    guard helper.isReady else {
      settings.panelTab = .thermal
      if !isMainWindowVisible { openMainWindow(.thermal) }
      return
    }
    Task { await fans.select(mode) }
  }

  /// 概览页快捷开关合盖运行：同时开启防休眠
  func requestLidMode(_ enabled: Bool) {
    guard helper.isReady else {
      settings.panelTab = .keepAwake
      if !isMainWindowVisible { openMainWindow(.keepAwake) }
      return
    }
    Task {
      await keepAwake.setLidClosed(enabled)
      if enabled, !keepAwake.isActive { await keepAwake.start() }
    }
  }

  /// 进程快捷键始终可用；关闭内置模块时交给系统应用，不隐式开启模块。
  func openProcessMonitor() {
    if settings.processesEnabled { openMainWindow(.processes) } else { openActivityMonitor() }
  }

  /// 用 Apple 智能解释进程：结果显示在主窗口的进程页
  func explainProcess(_ subject: ProcessExplainer.Subject) {
    guard settings.processesEnabled else { return }
    settings.panelTab = .processes
    if !isMainWindowVisible { openMainWindow(.processes) }
    explainer.explain(subject)
  }

  func handle(_ snapshot: MetricsSnapshot) {
    if snapshot.isSafetySample {
      if fans.requiresSafetySampling,
        let temperature = snapshot.sensors?.temperature(.cpu)?.maximum
      {
        fans.evaluateSafety(temperature: temperature)
      }
      keepAwake.evaluateBattery(snapshot.battery)
      return
    }
    guard snapshot.samplingGeneration.map({ $0 == settings.monitoringGeneration }) ?? true else {
      return
    }
    // 每个快照只计算一次需求；裁剪与清理期间不改变功耗和 App 能耗的读取方。
    let demand = demand
    // actor 已采完的快照可能晚于开关关闭到达；在主线程再次按最终开关裁剪。
    var filtered = snapshotForEnabledModules(snapshot, demand: demand)
    automation.handle(filtered)
    // SSID 只用于本机条件，不进入历史、大屏或其他快照消费方。
    filtered.wifiSSID = nil
    filtered.sampledSSID = false
    store.clearDisabledModules(
      settings.enabledMonitoringModules, powerRequested: demand.power,
      gpuPowerRequested: demand.gpuPower,
      gpuFrequencyRequested: demand.gpuFrequency, appEnergyRequested: demand.appEnergy)
    if let rate = filtered.network {
      network.reconcileTrafficBaseline(rate, previous: store.network)
    }
    store.apply(filtered)
    dashboard.record(filtered)
    settings.updateTrioFanAvailability(store.fanCount)
    fans.evaluateSafety(temperature: snapshot.sensors?.temperature(.cpu)?.maximum)
    keepAwake.evaluateBattery(snapshot.battery)
    alerts.evaluate(store)
    history.record(filtered)
  }

  func snapshotForEnabledModules(_ snapshot: MetricsSnapshot, demand: MetricsDemand? = nil)
    -> MetricsSnapshot
  {
    let demand = demand ?? self.demand
    var result = snapshot
    if !demand.cpu, demand.temperatures.isEmpty { result.thermalState = nil }
    if !demand.appEnergy { result.appEnergy = nil }
    if !settings.isModuleEnabled(.cpu) {
      result.cpu = nil
      result.power?.clusterFrequency = [:]
    }
    if !settings.isModuleEnabled(.memory) { result.memory = nil }
    if !settings.isModuleEnabled(.network) {
      result.network = nil
      result.networkInterface = nil
      result.wifiSSID = nil
    }
    if !settings.isModuleEnabled(.gpu) { result.gpu = nil }
    if !settings.isModuleEnabled(.disk) {
      result.disk = nil
      result.diskActivity = nil
      result.diskHealth = nil
    }
    if let sensors = result.sensors {
      let energyEnabled = settings.isModuleEnabled(.battery)
      let fansEnabled = settings.isModuleEnabled(.thermal)
      // 硬件数量随既有传感器采样识别，关闭风扇采集仍保留能力判断。
      result.sensors =
        energyEnabled || fansEnabled
        ? SensorReadings(
          temperatures: energyEnabled ? sensors.temperatures : [],
          fans: fansEnabled ? sensors.fans : [],
          fanCount: sensors.fanCount) : nil
    }
    result.power = result.power?.retaining(
      system: demand.power, gpu: demand.power || demand.gpuPower,
      cpuFrequency: settings.isModuleEnabled(.cpu),
      gpuFrequency: demand.gpuFrequency)
    return result
  }

  /// 开关变化后同步清理已停止更新的实时值；旧历史数据库不受影响。
  func applyMonitoringSettings() {
    automation.monitoringChanged(
      cpu: settings.isModuleEnabled(.cpu), network: settings.isModuleEnabled(.network))
    displays.setEnabled(settings.isModuleEnabled(.display))
    store.clearDisabledModules(
      settings.enabledMonitoringModules, powerRequested: demand.power,
      gpuPowerRequested: demand.gpuPower,
      gpuFrequencyRequested: demand.gpuFrequency, appEnergyRequested: demand.appEnergy)
    if let popover = openPopover, !settings.isModuleEnabled(for: popover) { openPopover = nil }
    if !settings.isModuleEnabled(.thermal), fans.mode != .automatic, !fans.isApplying,
      restoringFans == nil
    {
      restoringFans = Task { [weak self] in
        guard let self else { return }
        defer { self.restoringFans = nil }
        guard !self.settings.isModuleEnabled(.thermal) else { return }
        await self.fans.select(.automatic)
        // 交还系统失败时保留安全监控和控制入口，让用户能够处理错误。
        if self.fans.mode != .automatic { self.settings.setModuleEnabled(.thermal, true) }
      }
    }
  }
}
