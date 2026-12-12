import Darwin
import Foundation

public struct MemorySampler {
  private let total = ProcessInfo.processInfo.physicalMemory
  private let pageSize: UInt64 = {
    var size: vm_size_t = 0
    host_page_size(metricsHostPort, &size)
    return UInt64(size)
  }()

  public init() {}

  public func sample() -> MemoryUsage? {
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(
      MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
    let kr = withUnsafeMutablePointer(to: &stats) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(metricsHostPort, HOST_VM_INFO64, $0, &count)
      }
    }
    guard kr == KERN_SUCCESS else { return nil }

    // 与“活动监视器”口径一致：App 内存 = internal - purgeable
    let internalPages = UInt64(stats.internal_page_count)
    let purgeable = UInt64(stats.purgeable_count)
    let app = (internalPages > purgeable ? internalPages - purgeable : 0) * pageSize

    let (pressure, swapUsed, swapTotal) = Self.pressureAndSwap()
    return MemoryUsage(
      total: total,
      app: app,
      wired: UInt64(stats.wire_count) * pageSize,
      compressed: UInt64(stats.compressor_page_count) * pageSize,
      cached: (UInt64(stats.external_page_count) + purgeable) * pageSize,
      swapUsed: swapUsed ?? 0,
      swapTotal: swapTotal,
      pressure: pressure ?? .normal,
      uncompressed: stats.total_uncompressed_pages_in_compressor * pageSize,
      swapInBytes: stats.swapins * pageSize,
      swapOutBytes: stats.swapouts * pageSize)
  }

  /// 体检需区分读取失败与正常压力、零交换量，常驻采样沿用原有回退值。
  package static func pressureAndSwap() -> (pressure: MemoryPressure?, used: UInt64?, total: UInt64)
  {
    var swap = xsw_usage()
    var size = MemoryLayout<xsw_usage>.size
    let available = sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0
    let pressure = Sysctl.int("kern.memorystatus_vm_pressure_level").flatMap(
      MemoryPressure.init(rawValue:))
    return (pressure, available ? swap.xsu_used : nil, available ? swap.xsu_total : 0)
  }
}
