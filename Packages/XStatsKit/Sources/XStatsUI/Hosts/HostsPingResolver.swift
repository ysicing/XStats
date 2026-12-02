// SPDX-License-Identifier: AGPL-3.0-or-later

import CFNetwork
import Darwin
import Foundation
import Metrics
import dnssd

struct HostsPingAnswer: Equatable, Sendable {
  enum Status: Sendable { case complete, timedOut, failed }
  let addresses: [String]
  let status: Status

  init(addresses: [String], status: Status) {
    self.addresses = Self.uniqueAddresses(addresses)
    self.status = status
  }

  func forFamily(_ family: IPFamily) -> Self {
    Self(addresses: addresses.filter { $0.contains(":") == (family == .v6) }, status: status)
  }

  static func uniqueAddresses(_ input: [String]) -> [String] {
    var seen = Set<String>()
    return input.compactMap(ConnectivityProbe.numericAddress).filter { seen.insert($0).inserted }
  }
}

/// 一次 CFHost 查询给出两族共用的系统快照。流式记录只在快照不可用时供探测。
@MainActor
final class HostsPingResolver {
  private struct Record: Equatable {
    let address: String
    let interface: UInt32
  }

  private var records: [Record] = []
  private var host: CFHost?
  private var observation: HostsPingAddressObservation?
  private var waiter: CheckedContinuation<HostsPingAnswer, any Error>?
  private var timer: Task<Void, Never>?
  private var deadline: ContinuousClock.Instant?

  static func resolve(_ name: String) async throws -> HostsPingAnswer {
    let query = HostsPingResolver()
    return try await query.waitForSnapshot { query.start(name) }
  }

  static func resolve(_ name: String, family: IPFamily) async throws -> HostsPingAnswer {
    try await resolve(name).forFamily(family)
  }

  func waitForSnapshot(timeout: Duration = .seconds(3), start: @MainActor () -> Void) async throws
    -> HostsPingAnswer
  {
    try await withTaskCancellationHandler {
      try Task.checkCancellation()
      let answer = try await withCheckedThrowingContinuation { continuation in
        waiter = continuation
        let deadline = ContinuousClock.now.advanced(by: timeout)
        self.deadline = deadline
        timer = Task {
          do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
          timeOut()
        }
        start()
      }
      try Task.checkCancellation()
      return answer
    } onCancel: {
      Task { @MainActor in self.finish(.failure(CancellationError())) }
    }
  }

  private func start(_ name: String) {
    let host = CFHostCreateWithName(nil, name as CFString).takeRetainedValue()
    self.host = host
    var context = CFHostClientContext()
    context.info = Unmanaged.passUnretained(self).toOpaque()
    context.retain = { info in
      if let info { _ = Unmanaged<HostsPingResolver>.fromOpaque(info).retain() }
      return info
    }
    context.release = { info in
      if let info { Unmanaged<HostsPingResolver>.fromOpaque(info).release() }
    }
    guard
      CFHostSetClient(
        host,
        { _, _, error, info in
          guard let info else { return }
          let query = Unmanaged<HostsPingResolver>.fromOpaque(info).takeUnretainedValue()
          let failure = error?.pointee
          // 客户端仅注册在主 RunLoop，与取消、超时和结果发布串行。
          MainActor.assumeIsolated { query.hostDidResolve(failure) }
        }, &context)
    else {
      finishIncomplete(.failed)
      return
    }
    CFHostScheduleWithRunLoop(host, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    let observation = HostsPingAddressObservation()
    self.observation = observation
    observation.start(name) { [weak self] address, interface, flags in
      self?.receive(address, interface: interface, flags: flags)
    }
    var error = CFStreamError()
    if !CFHostStartInfoResolution(host, .addresses, &error) { hostDidResolve(error) }
  }

  func receive(_ address: String, interface: UInt32, flags: DNSServiceFlags) {
    guard let deadline, .now < deadline else { return }
    // 同一地址可能来自多个接口。撤销一条记录不能抹掉另一个接口的地址。
    let record = Record(address: address, interface: interface)
    if flags & DNSServiceFlags(kDNSServiceFlagsAdd) == 0 {
      records.removeAll { $0 == record }
    } else if !records.contains(record) {
      records.append(record)
    }
  }

  private func hostDidResolve(_ error: CFStreamError?) {
    guard waiter != nil, let host else { return }
    if let error, error.error != 0 {
      if error.domain == Int(kCFStreamErrorDomainNetDB),
        error.error == EAI_NONAME || error.error == EAI_NODATA
      {
        finishSnapshot([])
      } else {
        finishIncomplete(.failed)
      }
      return
    }
    var resolved = DarwinBoolean(false)
    let data = CFHostGetAddressing(host, &resolved)?.takeUnretainedValue()
    guard resolved.boolValue else {
      finishIncomplete(.failed)
      return
    }
    guard let data else {
      finishSnapshot([])
      return
    }
    guard let entries = data as? [Data] else {
      finishIncomplete(.failed)
      return
    }
    let addresses = entries.compactMap(hostsPingNumericAddress)
    guard addresses.count == entries.count else {
      finishIncomplete(.failed)
      return
    }
    finishSnapshot(addresses)
  }

  func finishSnapshot(_ addresses: [String]) {
    guard let deadline else { return }
    guard .now < deadline else {
      timeOut()
      return
    }
    finish(.success(HostsPingAnswer(addresses: addresses, status: .complete)))
  }

  func timeOut() { finishIncomplete(.timedOut) }

  private func finishIncomplete(_ status: HostsPingAnswer.Status) {
    finish(.success(HostsPingAnswer(addresses: records.map(\.address), status: status)))
  }

  private func finish(_ result: Result<HostsPingAnswer, any Error>) {
    guard let waiter else { return }
    self.waiter = nil
    deadline = nil
    timer?.cancel()
    timer = nil
    if let host {
      CFHostSetClient(host, nil, nil)
      CFHostUnscheduleFromRunLoop(host, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
      CFHostCancelInfoResolution(host, .addresses)
      self.host = nil
    }
    observation?.stop()
    observation = nil
    waiter.resume(with: result)
  }
}

/// DNSService 的注册、回调与释放共用后台队列，守护进程的 IPC 不阻塞快照或取消。
private final class HostsPingAddressObservation: @unchecked Sendable {
  private static let queue = DispatchQueue(label: "XStats.HostsPing.partial", qos: .utility)
  private var service: DNSServiceRef?
  private var onRecord: (@MainActor @Sendable (String, UInt32, DNSServiceFlags) -> Void)?

  func start(
    _ name: String,
    onRecord: @escaping @MainActor @Sendable (String, UInt32, DNSServiceFlags) -> Void
  ) {
    Self.queue.async { [self] in
      self.onRecord = onRecord
      let families = DNSServiceProtocol(kDNSServiceProtocol_IPv4 | kDNSServiceProtocol_IPv6)
      var reference: DNSServiceRef?
      let status = DNSServiceGetAddrInfo(
        &reference, 0, 0, families, name,
        { _, flags, interface, error, _, address, _, context in
          guard error == kDNSServiceErr_NoError, let address, let context,
            let text = hostsPingNumericAddress(address)
          else { return }
          let query = Unmanaged<HostsPingAddressObservation>.fromOpaque(context)
            .takeUnretainedValue()
          if let onRecord = query.onRecord {
            DispatchQueue.main.async { onRecord(text, interface, flags) }
          }
        }, Unmanaged.passUnretained(self).toOpaque())
      guard status == kDNSServiceErr_NoError, let reference else { return }
      if DNSServiceSetDispatchQueue(reference, Self.queue) == kDNSServiceErr_NoError {
        service = reference
      } else {
        DNSServiceRefDeallocate(reference)
      }
    }
  }

  func stop() {
    Self.queue.async { [self] in
      if let service { DNSServiceRefDeallocate(service) }
      service = nil
      onRecord = nil
    }
  }
}

private func hostsPingNumericAddress(_ address: UnsafePointer<sockaddr>) -> String? {
  switch Int32(address.pointee.sa_family) {
  case AF_INET where Int(address.pointee.sa_len) >= MemoryLayout<sockaddr_in>.size,
    AF_INET6 where Int(address.pointee.sa_len) >= MemoryLayout<sockaddr_in6>.size:
    break
  default: return nil
  }
  var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
  let capacity = socklen_t(host.count)
  guard
    getnameinfo(address, socklen_t(address.pointee.sa_len), &host, capacity, nil, 0, NI_NUMERICHOST)
      == 0
  else { return nil }
  return String(decoding: host.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
}

private func hostsPingNumericAddress(_ data: Data) -> String? {
  // CFData 的字节未保证按 sockaddr 对齐。
  var storage = sockaddr_storage()
  guard data.count >= MemoryLayout<sockaddr>.size,
    data.count <= MemoryLayout<sockaddr_storage>.size
  else { return nil }
  _ = withUnsafeMutableBytes(of: &storage) { data.copyBytes(to: $0) }
  return withUnsafePointer(to: &storage) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
      guard Int(address.pointee.sa_len) <= data.count else { return nil }
      return hostsPingNumericAddress(address)
    }
  }
}
