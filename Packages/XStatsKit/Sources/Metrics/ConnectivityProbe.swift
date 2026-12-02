import Darwin
import Foundation

/// 用 ICMP 回显（ping）测量到目标地址的往返延迟。
/// macOS 允许普通用户创建 SOCK_DGRAM 类型的 ICMP 套接字，不需要 root，也不经过 shell。
public enum ConnectivityProbe {
  /// 发送一次回显请求，返回往返毫秒数；超时或不可达时返回 nil。调用会阻塞，最长 `timeout`。
  public static func ping(_ address: String, sequence: UInt16, timeout: TimeInterval) -> Double? {
    ping(address, sequence: sequence, timeout: timeout, cancelFD: -1)
  }

  /// 同一 ICMP 探针的异步入口。取消直接唤醒 poll，无需等到回显超时。
  package static func pingCancellable(_ address: String, sequence: UInt16, timeout: TimeInterval)
    async throws -> Double?
  {
    try Task.checkCancellation()
    guard let signal = CancellationPipe() else { return nil }
    let result: Double? = await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .utility).async {
          continuation.resume(
            returning: ping(address, sequence: sequence, timeout: timeout, cancelFD: signal.reader))
        }
      }
    } onCancel: {
      signal.interrupt()
    }
    try Task.checkCancellation()
    return result
  }

  // 两个描述符共同存活到阻塞调用和取消回调都退出，避免关闭后误写复用的描述符。
  private final class CancellationPipe: Sendable {
    let reader: Int32
    let writer: Int32

    init?() {
      var ends = [Int32](repeating: -1, count: 2)
      guard pipe(&ends) == 0 else { return nil }
      reader = ends[0]
      writer = ends[1]
      _ = fcntl(reader, F_SETFD, FD_CLOEXEC)
      _ = fcntl(writer, F_SETFD, FD_CLOEXEC)
    }

    func interrupt() {
      var byte: UInt8 = 1
      while Darwin.write(writer, &byte, 1) == -1 && errno == EINTR {}
    }

    deinit {
      close(reader)
      close(writer)
    }
  }

  /// 规范化数字地址以作集合比较，保留 IPv6 接口作用域。
  package static func numericAddress(_ address: String) -> String? {
    withSocketAddress(address) { _, raw in
      var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
      let capacity = socklen_t(host.count)
      let result = raw.withMemoryRebound(to: sockaddr.self) {
        getnameinfo($0.baseAddress, socklen_t(raw.count), &host, capacity, nil, 0, NI_NUMERICHOST)
      }
      guard result == 0 else { return nil }
      return String(decoding: host.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
  }

  private static func ping(
    _ address: String, sequence: UInt16, timeout: TimeInterval, cancelFD: Int32
  ) -> Double? {
    withSocketAddress(address) { family, raw in
      send(
        family: family, proto: family == AF_INET ? IPPROTO_ICMP : IPPROTO_ICMPV6,
        target: raw, sequence: sequence, timeout: timeout, cancelFD: cancelFD)
    }
  }

  private static func withSocketAddress<T>(
    _ address: String, _ body: (Int32, UnsafeRawBufferPointer) -> T?
  ) -> T? {
    guard !address.utf8.contains(0) else { return nil }
    var v4 = in_addr()
    var v6 = in6_addr()
    if inet_pton(AF_INET, address, &v4) == 1 {
      var target = sockaddr_in()
      target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
      target.sin_family = sa_family_t(AF_INET)
      target.sin_addr = v4
      return withUnsafeBytes(of: &target) { body(AF_INET, $0) }
    }
    let parts = address.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false)
    if let literal = parts.first, inet_pton(AF_INET6, String(literal), &v6) == 1 {
      var target = sockaddr_in6()
      target.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
      target.sin6_family = sa_family_t(AF_INET6)
      target.sin6_addr = v6
      if parts.count == 2 {
        let zone = String(parts[1])
        target.sin6_scope_id = UInt32(zone) ?? if_nametoindex(zone)
        guard target.sin6_scope_id != 0 else { return nil }
      }
      return withUnsafeBytes(of: &target) { body(AF_INET6, $0) }
    }
    return nil
  }

  private static let echoRequest: [Int32: UInt8] = [AF_INET: 8, AF_INET6: 128]
  private static let echoReply: [Int32: UInt8] = [AF_INET: 0, AF_INET6: 129]
  private static let payloadSize = 16

  private static func send(
    family: Int32, proto: Int32, target: UnsafeRawBufferPointer,
    sequence: UInt16, timeout: TimeInterval, cancelFD: Int32
  ) -> Double? {
    let socketFD = socket(family, SOCK_DGRAM, proto)
    guard socketFD >= 0 else { return nil }
    defer { close(socketFD) }

    // 内核会改写标识符，所以用序号 + 随机令牌匹配应答
    let token = UInt32.random(in: .min ... .max)
    var packet = [UInt8](repeating: 0, count: 8 + payloadSize)
    packet[0] = echoRequest[family] ?? 8
    packet[6] = UInt8(sequence >> 8)
    packet[7] = UInt8(sequence & 0xFF)
    withUnsafeBytes(of: token.bigEndian) { packet.replaceSubrange(8..<12, with: $0) }
    if family == AF_INET {
      // ICMPv6 的校验和由内核填写
      let sum = checksum(packet)
      packet[2] = UInt8(sum >> 8)
      packet[3] = UInt8(sum & 0xFF)
    }

    var interrupt = pollfd(fd: cancelFD, events: Int16(POLLIN), revents: 0)
    if cancelFD >= 0 && poll(&interrupt, 1, 0) != 0 { return nil }
    let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    let sent = target.withMemoryRebound(to: sockaddr.self) { address in
      sendto(
        socketFD, packet, packet.count, cancelFD >= 0 ? MSG_DONTWAIT : 0,
        address.baseAddress, socklen_t(target.count))
    }
    guard sent == packet.count else { return nil }

    let deadline = start + UInt64(timeout * 1_000_000_000)
    var buffer = [UInt8](repeating: 0, count: 512)
    var descriptors = [pollfd(fd: socketFD, events: Int16(POLLIN), revents: 0), interrupt]
    while true {
      let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
      guard now < deadline else { return nil }
      let waitMilliseconds = Int32(max(1, (deadline - now) / 1_000_000))
      guard poll(&descriptors, cancelFD >= 0 ? 2 : 1, waitMilliseconds) > 0,
        descriptors[1].revents == 0, descriptors[0].revents & Int16(POLLIN) != 0
      else { return nil }
      let count = recv(socketFD, &buffer, buffer.count, MSG_DONTWAIT)
      guard count > 0 else { return nil }
      if matches(buffer, count: count, family: family, sequence: sequence, token: token) {
        return Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1_000_000
      }
    }
  }

  static func matches(_ buffer: [UInt8], count: Int, family: Int32, sequence: UInt16, token: UInt32)
    -> Bool
  {
    // IPv4 的 DGRAM 套接字在 macOS 上会带回 IP 头
    var offset = 0
    if family == AF_INET, count > 0, buffer[0] >> 4 == 4 {
      offset = Int(buffer[0] & 0x0F) * 4
    }
    guard count >= offset + 12, buffer[offset] == echoReply[family] else { return false }
    let replySequence = UInt16(buffer[offset + 6]) << 8 | UInt16(buffer[offset + 7])
    let replyToken = buffer[(offset + 8)..<(offset + 12)].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
    return replySequence == sequence && replyToken == token
  }

  static func checksum(_ bytes: [UInt8]) -> UInt16 {
    var sum: UInt32 = 0
    var index = 0
    while index + 1 < bytes.count {
      sum += UInt32(bytes[index]) << 8 | UInt32(bytes[index + 1])
      index += 2
    }
    if index < bytes.count { sum += UInt32(bytes[index]) << 8 }
    while sum >> 16 != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
    return ~UInt16(sum)
  }
}
