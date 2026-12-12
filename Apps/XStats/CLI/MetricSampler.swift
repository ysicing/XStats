// SPDX-License-Identifier: AGPL-3.0-or-later

import CLIKit
import Foundation
import Metrics

enum MetricSampler {
  static func read(_ active: [Metric]) -> [Metric: CLIOutput.Reading] {
    var result: [Metric: CLIOutput.Reading] = [:]
    // 两种差分读数共用采样窗口。其余查询不等待，不启动 MetricsHub 或连接监听。
    var cpu = CPUSampler()
    var network = NetworkSampler()
    let baseline = active.contains(.network) ? network.sample() : nil
    if active.contains(.cpu) { _ = cpu.sample() }
    if active.contains(.network) || active.contains(.cpu) {
      Thread.sleep(forTimeInterval: active.contains(.network) ? 1 : 0.5)
    }

    for metric in active {
      result[metric] = .unavailable
      switch metric {
      case .cpu:
        if let sample = cpu.sample() {
          result[metric] = .live(["usagePercent": sample.total * 100])
        }
      case .memory:
        if let sample = MemorySampler().sample() {
          result[metric] = .live([
            "usedBytes": Double(sample.used), "totalBytes": Double(sample.total),
          ])
        }
      case .disk:
        if let sample = DiskSampler.sample() {
          result[metric] = .live([
            "usedBytes": Double(sample.used), "totalBytes": Double(sample.total),
          ])
        }
      case .battery:
        if let sample = BatterySampler.sample() {
          result[metric] = .live(["levelPercent": sample.level * 100])
        }
      case .network:
        guard let baseline, let name = baseline.interfaceName, let rate = network.sample(),
          rate.interfaceName == name, rate.interfaceIndex == baseline.interfaceIndex,
          rate.totalDownloaded >= baseline.totalDownloaded,
          rate.totalUploaded >= baseline.totalUploaded
        else { continue }
        result[metric] = .live([
          "downloadBytesPerSecond": rate.downloadBytesPerSecond,
          "uploadBytesPerSecond": rate.uploadBytesPerSecond,
        ])
      }
    }
    return result
  }
}
