// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Metrics
import OSLog
import Observation

@MainActor
@Observable
final class HostsPingEngine {
  enum Mode: Hashable { case domain, ip }
  enum Phase { case idle, invalidTarget, resolving, noAddress, probing, complete, cancelled }
  enum Match { case exact, partial, mismatch, inconclusive }
  typealias Resolver = @Sendable (String) async throws -> HostsPingAnswer
  typealias Probe = @Sendable (String, UInt16, TimeInterval) async throws -> Double?

  private let resolve: Resolver
  private let probe: Probe
  private static let logger = Logger(subsystem: Log.subsystem, category: "HostsPing")
  private(set) var phase: Phase = .idle
  private(set) var expected: [String] = []
  private(set) var answers: [IPFamily: HostsPingAnswer] = [:]
  private(set) var selectedAddress: String?
  private(set) var samples: [Double?] = []
  @ObservationIgnored private(set) var task: Task<Void, Never>?

  init(
    resolve: @escaping Resolver = HostsPingResolver.resolve,
    probe: @escaping Probe = ConnectivityProbe.pingCancellable
  ) {
    self.resolve = resolve
    self.probe = probe
  }

  var actual: [String] { IPFamily.allCases.flatMap { answers[$0]?.addresses ?? [] } }

  var match: Match? {
    guard !expected.isEmpty, !answers.isEmpty else { return nil }
    guard answers.values.allSatisfy({ $0.status == .complete }) else { return .inconclusive }
    // 接口作用域用于展示和 ICMP 探测，Hosts 映射只指定地址。
    let withoutScope = { (address: String) in address.prefix { $0 != "%" } }
    let actual = Set(self.actual.map(withoutScope))
    let configured = Set(expected.map(withoutScope))
    if actual == configured { return .exact }
    return actual.isDisjoint(with: configured) ? .mismatch : .partial
  }

  func start(
    target: String, mode: Mode, expectedAddresses: @escaping @MainActor (String) async -> [String]
  ) {
    reset()
    let name = target.trimmingCharacters(in: .whitespacesAndNewlines)
    if mode == .ip {
      guard let address = Self.literal(name) else {
        phase = .invalidTarget
        return
      }
      startProbes(address)
      return
    }

    // 绝对域名末尾的点只在对照 Hosts 时移除，解析时保留以遵循系统搜索域语义。
    let key = (name.hasSuffix(".") ? String(name.dropLast()) : name).lowercased()
    guard Self.validDomain(key), Self.literal(name) == nil else {
      phase = .invalidTarget
      return
    }
    phase = .resolving
    Self.logger.debug("System address lookup started")
    task = Task { [weak self, resolve] in
      guard !Task.isCancelled else { return }
      // 等待本机配置也属于本次探测，关闭窗口或更换目标后不能再启动解析。
      let addresses = await expectedAddresses(key)
      guard !Task.isCancelled else { return }
      self?.expected = HostsPingAnswer.uniqueAddresses(addresses)
      let result = (try? await resolve(name)) ?? HostsPingAnswer(addresses: [], status: .failed)
      guard let self, !Task.isCancelled else { return }
      answers = [.v4: result.forFamily(.v4), .v6: result.forFamily(.v6)]
      if result.status != .complete {
        Self.logger.notice("System address lookup incomplete")
      }
      guard let address = actual.first else {
        phase = .noAddress
        task = nil
        return
      }
      await runProbes(address)
    }
  }

  static func literal(_ target: String) -> String? {
    let text = target.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.hasPrefix("["), text.hasSuffix("]"), text.contains(":") {
      return ConnectivityProbe.numericAddress(String(text.dropFirst().dropLast()))
    }
    return ConnectivityProbe.numericAddress(text)
  }

  private static func validDomain(_ name: String) -> Bool {
    guard !name.isEmpty, name.utf8.count <= 253 else { return false }
    return name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
      !label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-"
        && label.utf8.allSatisfy {
          (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
    }
  }

  func selectAddress(_ address: String) {
    guard actual.contains(address), address != selectedAddress else { return }
    task?.cancel()
    startProbes(address)
  }

  private func startProbes(_ address: String) {
    task = Task { [weak self] in
      guard !Task.isCancelled else { return }
      await self?.runProbes(address)
    }
  }

  private func runProbes(_ address: String) async {
    selectedAddress = address
    samples = []
    phase = .probing
    for sequence in UInt16(1)...3 {
      guard !Task.isCancelled else { return }
      let latency = try? await probe(address, sequence, 1)
      // 更换目标或关闭后，旧探针即使迟到也不能覆盖新一轮的结果。
      guard !Task.isCancelled else { return }
      samples.append(latency)
    }
    phase = .complete
    task = nil
    Self.logger.debug("ICMP probe batch completed")
  }

  func cancel() {
    guard let task else { return }
    task.cancel()
    self.task = nil
    phase = .cancelled
    Self.logger.debug("Quick Ping cancelled")
  }

  func reset() {
    cancel()
    expected = []
    answers = [:]
    samples = []
    selectedAddress = nil
    phase = .idle
  }
}
