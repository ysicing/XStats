import CoreWLAN
import Foundation
import SMC

/// 描述当前界面需要哪些指标。面板关闭时只采菜单栏用到的项目。
public struct MetricsDemand: Sendable, Equatable {
  public var interval: Duration = .seconds(2)
  /// 所有者单调递增的代次；快速开关最终需求相同时仍须取消已排队的旧快照。
  public var generation: Int = 0
  public var cpu = false
  public var memory = false
  /// 空字符串表示自动选择；指定接口暂时消失时保留选择，不切换统计口径。
  public var networkInterfaceName = ""
  public var network = false
  public var networkConnection = false
  public var wifiSSID = false
  public var gpu = false
  public var disk = false
  public var battery = false
  /// 防休眠的拔电与合盖电量保护；锁屏后只保留此低频读取方。
  public var batterySafety = false
  /// 风扇未交还系统时，暂停期间仍按原间隔读取 CPU 温度。
  public var fanSafety = false
  /// 电池页的按应用 CPU 能耗，首次约一秒建立读数，之后每 5 秒读取一次。
  public var appEnergy = false
  public var processes = false
  /// 进程管理器打开时：连同其他用户与系统的进程一起采集
  public var systemProcesses = false
  public var temperatures: Set<TemperatureGroup> = []
  public var fans = false
  /// 整机功耗与 GPU 功耗
  public var power = false
  /// 各类核心的频率
  public var cpuFrequency = false
  /// GPU 详情可见时的频率；功耗另受能耗开关控制
  public var gpuFrequency = false
  public var gpuPower = false
  /// 磁盘读写速率与 SMART 健康信息
  public var diskDetail = false

  public init() {}

  /// 没有读取方时连采样循环也停止，不能只跳过某几个采集器后继续定时唤醒。
  public var hasSamples: Bool {
    cpu || memory || network || gpu || disk || battery || batterySafety || fanSafety || processes
      || systemProcesses
      || appEnergy || !temperatures.isEmpty || fans || power || cpuFrequency || gpuFrequency
      || gpuPower || diskDetail
  }
}

public actor MetricsHub {
  private var cpu = CPUSampler()
  private let memory = MemorySampler()
  private var network = NetworkSampler()
  private var processes = ProcessSampler()
  private var appEnergy = AppEnergySampler()
  private var nextAppEnergyUptime: TimeInterval?
  private let sensors = SensorSampler()
  private let power = PowerSampler()
  private var diskActivity = DiskActivitySampler()

  private var demand = MetricsDemand()
  private var handler: (@MainActor @Sendable (MetricsSnapshot) -> Void)?
  private var loop: Task<Void, Never>?
  private var paused = false
  /// 启动后第一次采集全部指标，面板首次打开时各页面已有数据，高度一次测准
  private var primed = false

  private var lastDisk = Date.distantPast
  private var lastBattery = Date.distantPast
  private var lastSSID = Date.distantPast
  private var lastInterface = Date.distantPast
  private var lastNetworkInterfaceName: String?
  private var lastPower = Date.distantPast
  private var lastDiskHealth = Date.distantPast
  private let readBattery: @Sendable () -> BatteryStatus?

  public init() {
    readBattery = { BatterySampler.sample() }
  }

  init(readBattery: @escaping @Sendable () -> BatteryStatus?) {
    self.readBattery = readBattery
  }

  var samplingDemand: MetricsDemand {
    if paused {
      var safety = MetricsDemand()
      safety.generation = demand.generation
      safety.interval = .seconds(30)
      safety.battery = demand.batterySafety
      if demand.fanSafety {
        safety.interval = demand.interval
        safety.temperatures = [.cpu]
      }
      return safety
    }
    var active = demand
    active.battery = active.battery || active.batterySafety
    return active
  }

  /// 正常启动预采全部指标以稳定首次布局；专用快照和资源验证可仅采当前需求。
  public func start(
    primeAllMetrics: Bool = true,
    handler: @escaping @MainActor @Sendable (MetricsSnapshot) -> Void
  ) {
    if !primeAllMetrics { primed = true }
    self.handler = handler
    restart()
  }

  public func update(_ newDemand: MetricsDemand) {
    // actor 请求不保证 FIFO，晚到的旧开关需求不能重启已关闭的采样。
    guard newDemand.generation >= demand.generation else { return }
    guard newDemand != demand else { return }
    let needsImmediateRefresh =
      newDemand.interval < demand.interval
      || (newDemand.cpu && !demand.cpu)
      || (newDemand.memory && !demand.memory)
      || (newDemand.network && !demand.network)
      || (newDemand.wifiSSID && !demand.wifiSSID)
      || (newDemand.networkConnection && !demand.networkConnection)
      || (newDemand.network && newDemand.networkInterfaceName != demand.networkInterfaceName)
      || (newDemand.gpu && !demand.gpu)
      || (newDemand.battery && !demand.battery)
      || (newDemand.batterySafety && !demand.batterySafety)
      || (newDemand.fanSafety && !demand.fanSafety)
      || !newDemand.temperatures.isSubset(of: demand.temperatures)
      || (newDemand.fans && !demand.fans)
      || (newDemand.processes && !demand.processes)
      || (newDemand.systemProcesses && !demand.systemProcesses)
      || (newDemand.power && !demand.power)
      || (newDemand.cpuFrequency && !demand.cpuFrequency)
      || (newDemand.appEnergy && !demand.appEnergy)
      || (newDemand.disk && !demand.disk)
      || (newDemand.diskDetail && !demand.diskDetail)
      || (newDemand.gpuFrequency && !demand.gpuFrequency)
      || (newDemand.gpuPower && !demand.gpuPower)
    if newDemand.power != demand.power || newDemand.cpuFrequency != demand.cpuFrequency
      || newDemand.gpuFrequency != demand.gpuFrequency || newDemand.gpuPower != demand.gpuPower
    {
      power.resetBaselines(
        gpu: (newDemand.power || newDemand.gpuPower) != (demand.power || demand.gpuPower),
        cpuFrequency: newDemand.cpuFrequency != demand.cpuFrequency,
        gpuFrequency: newDemand.gpuFrequency != demand.gpuFrequency)
      lastPower = .distantPast
    }
    // 关闭期间的累计计数不属于重新启用后的实时速率。
    if newDemand.cpu && !demand.cpu { cpu = CPUSampler() }
    if (newDemand.processes || newDemand.systemProcesses) && !demand.processes
      && !demand.systemProcesses
    {
      processes.resetCounters()
    }
    if newDemand.network && !demand.network { network = NetworkSampler() }
    if newDemand.diskDetail && !demand.diskDetail { diskActivity = DiskActivitySampler() }
    if newDemand.appEnergy != demand.appEnergy {
      appEnergy = AppEnergySampler()
      nextAppEnergyUptime = nil
    }
    if !newDemand.networkConnection { network.stopConnectionMonitoring() }
    if !newDemand.wifiSSID { lastSSID = .distantPast }
    demand = newDemand
    if needsImmediateRefresh {
      lastDisk = .distantPast
      lastBattery = .distantPast
      lastInterface = .distantPast
      lastDiskHealth = .distantPast
    }

    // 仅新增指标或缩短间隔时立即采样，避免关弹窗、切页打断 CPU 等增量指标的采样窗口。
    // 需求减少由下一轮读取；没有读取方时立即取消，晚到的快照仍由主线程按最终需求裁剪。
    if needsImmediateRefresh || loop == nil || !samplingDemand.hasSamples { restart() }
  }

  /// 启动时识别风扇硬件，不依赖采样循环是否运行；与传感器采样共用连接与缓存。
  public func detectFanCount() -> Int? { sensors.detectFanCount() }

  /// 切档反馈只读风扇，复用 actor 内的 SMC 连接；不推进其他指标或发布全量快照。
  /// nil 表示读取方已停用、暂停或停止，调用方应结束短时跟踪。
  public func sampleFans() -> [FanState]? {
    guard !Task.isCancelled, !paused, handler != nil, demand.fans else { return nil }
    return sensors.sample(groups: [], includeFans: true)?.fans
  }

  /// 暂停普通监控，仅保留尚未恢复的风扇与防休眠电源保护。
  public func setPaused(_ value: Bool) {
    guard value != paused else { return }
    paused = value
    if value { processes.resetCounters() }
    if value { network.stopConnectionMonitoring() }
    power.resetBaselines()
    lastPower = .distantPast
    lastBattery = .distantPast
    lastSSID = .distantPast
    appEnergy = AppEnergySampler()
    nextAppEnergyUptime = nil
    restart()
  }

  public func stop() {
    network.stopConnectionMonitoring()
    loop?.cancel()
    loop = nil
    handler = nil
    processes.resetCounters()
    power.resetBaselines()
    appEnergy = AppEnergySampler()
    nextAppEnergyUptime = nil
  }

  private static func everything(interval: Duration) -> MetricsDemand {
    var demand = MetricsDemand()
    demand.interval = interval
    demand.cpu = true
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
    return demand
  }

  private func restart() {
    loop?.cancel()
    guard handler != nil, samplingDemand.hasSamples else {
      loop = nil
      return
    }
    loop = Task { await self.run() }
  }

  private func run() async {
    while !Task.isCancelled {
      let snapshot = collect()
      if let handler {
        await MainActor.run {
          // 等待主线程期间需求可能已关闭；取消的旧轮次不能发布快照。
          if !Task.isCancelled { handler(snapshot) }
        }
      }
      // 容差让系统合并定时器唤醒，降低功耗
      let interval = samplingDemand.interval
      try? await Task.sleep(for: interval, tolerance: interval / 4)
    }
  }

  private func collect() -> MetricsSnapshot {
    let now = Date()
    var snapshot = MetricsSnapshot()
    snapshot.isSafetySample = paused
    snapshot.samplingGeneration = self.demand.generation
    let demand =
      paused || primed ? samplingDemand : Self.everything(interval: self.demand.interval)
    if !paused { primed = true }
    if demand.cpu { snapshot.cpu = cpu.sample() }
    if demand.cpu || !demand.temperatures.isEmpty {
      snapshot.thermalState = snapshot.cpu?.thermalState ?? ProcessInfo.processInfo.thermalState
    }

    if demand.memory { snapshot.memory = memory.sample() }
    if demand.network {
      // 默认路由可能走有线或 VPN。只按需读取 Wi-Fi 名称，避免枚举所有网络服务。
      if demand.wifiSSID, now.timeIntervalSince(lastSSID) >= 10 {
        snapshot.sampledSSID = true
        snapshot.wifiSSID = CWWiFiClient.shared().interface()?.ssid()
        lastSSID = now
      }
      snapshot.network = network.sample(
        includeConnection: demand.networkConnection,
        interfaceName: self.demand.networkInterfaceName)
      if snapshot.network?.interfaceName != lastNetworkInterfaceName
        || now.timeIntervalSince(lastInterface) > 15
      {
        lastNetworkInterfaceName = snapshot.network?.interfaceName
        snapshot.networkInterface = lastNetworkInterfaceName.flatMap {
          NetworkSampler.primaryInterface(named: $0)
        }
        lastInterface = now
      }
    }
    if demand.gpu { snapshot.gpu = GPUSampler.sample() }
    if demand.disk, now.timeIntervalSince(lastDisk) > 30 {
      snapshot.disk = DiskSampler.sample(includeBreakdown: self.demand.diskDetail)
      lastDisk = now
    }
    if demand.battery, now.timeIntervalSince(lastBattery) > (paused ? 30 : 10) {
      snapshot.sampledBattery = true
      snapshot.battery = readBattery()
      lastBattery = now
    }
    let uptime = ProcessInfo.processInfo.systemUptime
    if demand.appEnergy, nextAppEnergyUptime.map({ uptime >= $0 }) ?? true {
      let reading = appEnergy.sample()
      snapshot.appEnergy = reading
      // 基线之后借用现有循环尽快计算首个区间；有读数后恢复五秒频率，
      // 不为缩短首次等待增加后台定时器，也不跨页面关闭保留累计计数。
      nextAppEnergyUptime = uptime + (reading.interval == nil ? 1 : 5)
    }
    if demand.processes || demand.systemProcesses {
      snapshot.processes = processes.sample(includeSystem: demand.systemProcesses)
      snapshot.processCPUReady = processes.cpuReady
      snapshot.systemCounts = SystemCounts.read()
    }
    if !demand.temperatures.isEmpty || demand.fans {
      snapshot.sensors = sensors.sample(groups: demand.temperatures, includeFans: demand.fans)
    }
    if demand.diskDetail {
      snapshot.diskActivity = diskActivity.sample(now: now)
      if now.timeIntervalSince(lastDiskHealth) > 60 {
        snapshot.diskHealth = DiskHealthReader.read()
        lastDiskHealth = now
      }
    }
    // IOReport 采样有一定开销，至少间隔 2 秒
    if demand.power || demand.cpuFrequency || demand.gpuFrequency || demand.gpuPower,
      now.timeIntervalSince(lastPower) >= 1.9
    {
      snapshot.power = power.sample(
        system: demand.power, gpu: demand.power || demand.gpuPower, frequency: demand.cpuFrequency,
        gpuFrequency: self.demand.gpuFrequency, now: now)
      lastPower = now
    }
    return snapshot
  }
}
