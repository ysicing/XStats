// SPDX-License-Identifier: AGPL-3.0-or-later

import Cleaner
import CoreGraphics
import Foundation
import Metrics

extension SystemCheckReport {
  /// 只在点击时复制已有状态。查询网络组件本身可能启动服务，不为报告刷新或申请权限。
  @MainActor
  static func liveProbe(model: AppModel) -> Probe {
    let helperStatus = model.helper.status
    let monitor = model.connectionMonitor.status
    let component = model.networkComponent.status
    let approval =
      model.networkComponent.needsBackgroundApproval || component?.needsSystemApproval == true
    let filter = component?.filterEnabled
    let settings = model.settings
    let network = settings.isModuleEnabled(.network)
    let lookup = network && settings.publicIPLookup
    let target = network && settings.probeEnabled ? settings.probeTarget : nil
    let threshold = settings.alertCPUTemperature
    let fahrenheit = settings.useFahrenheit

    return { item in
      switch item {
      case .capacity:
        return capacity(DiskSampler.sample())
      case .smart:
        return smart(DiskHealthReader.read())
      case .battery:
        guard let sample = BatterySampler.sample() else {
          return noBattery
        }
        return battery(health: sample.health, cycles: sample.cycleCount)
      case .memory:
        let sample = MemorySampler.pressureAndSwap()
        return memory(pressure: sample.pressure, swap: sample.used)
      case .startup:
        return try startup(LaunchItems.scan())
      case .updates:
        // 只读取 macOS 已有检查结果，缺失不代表没有可用更新。
        let count =
          CFPreferencesCopyValue(
            "LastUpdatesAvailable" as CFString, "com.apple.SoftwareUpdate" as CFString,
            kCFPreferencesAnyUser, kCFPreferencesAnyHost) as? Int
        return updates(count: count)
      case .helper:
        return helper(helperStatus)
      case .networkExtension:
        guard #available(macOS 15, *) else {
          return unsupportedExtension
        }
        guard FileManager.default.fileExists(atPath: NetworkComponentInstaller.componentURL.path)
        else {
          return missingExtension
        }
        return networkExtension(monitor, needsApproval: approval, filterEnabled: filter)
      case .screenRecording:
        return screenRecording(allowed: CGPreflightScreenCaptureAccess())
      case .dns:
        return dns(NetworkDetailsReader.read().dnsServers)
      case .publicIP:
        guard lookup else { return item.disabled }
        return publicIP(await PublicAddressLookup.fetch(includeGeo: false))
      case .connectivity:
        guard let target else { return item.disabled }
        let router = target == .gateway ? NetworkDetailsReader.read().physical?.router : nil
        guard let address = target.address(router: router) else { return item.unavailable }
        let latency = try await ConnectivityProbe.pingCancellable(
          address, sequence: 1, timeout: 1.5)
        return connectivity(latency)
      case .temperature:
        let sample = SensorSampler().sample(groups: [.cpu], includeFans: false)
        return temperature(
          sample?.temperature(.cpu)?.maximum, threshold: threshold, fahrenheit: fahrenheit)
      case .fans:
        return fans(SensorSampler().sample(groups: []))
      }
    }
  }
}
