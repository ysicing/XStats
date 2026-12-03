// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
import dnssd
@testable import XStatsUI

@MainActor
struct HostsPingEngineTests {
  @Test func literalSkipsHostsAndResolverAndRecordsExactlyThreeBoundedAttempts() async {
    let calls = PingCalls()
    let engine = HostsPingEngine(
      resolve: { _ in
        Issue.record("A literal must bypass the resolver")
        return .init(addresses: [], status: .failed)
      },
      probe: { address, sequence, timeout in
        await calls.record(address, sequence, timeout)
        return sequence == 2 ? nil : Double(sequence)
      })
    #expect(engine.phase == .idle)
    #expect(engine.task == nil)
    engine.start(target: " [2001:0DB8::1] ", mode: .ip) { _ in
      Issue.record("A literal must bypass Hosts")
      return []
    }
    await engine.task?.value
    let attempts = await calls.attempts
    #expect(attempts.map(\.address) == Array(repeating: "2001:db8::1", count: 3))
    #expect(attempts.map(\.sequence) == [1, 2, 3])
    #expect(attempts.allSatisfy { $0.timeout > 0 && $0.timeout <= 1 })
    #expect(engine.samples == [1, nil, 3])
    #expect(engine.match == nil)
    #expect(engine.phase == .complete)
    #expect(engine.task == nil)
  }

  @Test func comparesBothFamiliesAndOnlyProbesSelectedActualAddresses() async {
    let calls = PingCalls()
    let engine = HostsPingEngine(
      resolve: { name in
        #expect(name == "Build.Example.")
        await calls.recordLookup(name)
        let addresses = ["192.0.2.9", "192.0.2.10", "2001:0db8::1", "2001:db8::1"]
        return .init(addresses: addresses, status: .complete)
      },
      probe: { address, sequence, timeout in
        await calls.record(address, sequence, timeout)
        return nil
      })
    engine.start(target: " Build.Example. ", mode: .domain) { name in
      #expect(name == "build.example")
      return ["192.0.2.4", "2001:0DB8:0000::1"]
    }
    await engine.task?.value
    #expect(engine.expected == ["192.0.2.4", "2001:db8::1"])
    #expect(engine.actual == ["192.0.2.9", "192.0.2.10", "2001:db8::1"])
    #expect(engine.match == .partial)
    #expect(engine.selectedAddress == "192.0.2.9")
    engine.selectAddress("192.0.2.4")
    #expect(engine.task == nil)
    engine.selectAddress("2001:db8::1")
    await engine.task?.value
    let attempts = await calls.attempts
    #expect(attempts.map(\.sequence) == [1, 2, 3, 1, 2, 3])
    #expect(
      attempts.map(\.address) == [
        "192.0.2.9", "192.0.2.9", "192.0.2.9", "2001:db8::1", "2001:db8::1", "2001:db8::1",
      ])
    let lookups = await calls.lookups
    #expect(lookups == ["Build.Example."])
    #expect(engine.samples == [nil, nil, nil])
  }

  @Test func exactSubsetSupersetDisjointAndUnconfiguredHaveDistinctMeanings() async {
    let engine = HostsPingEngine(
      resolve: { _ in
        .init(addresses: ["192.0.2.1", "::1"], status: .complete)
      }, probe: { _, _, _ in 0.5 })
    let cases: [([String], HostsPingEngine.Match?)] = [
      (["0:0:0:0:0:0:0:1", "192.0.2.1", "::1"], .exact),
      (["192.0.2.1"], .partial),
      (["192.0.2.1", "::1", "192.0.2.2"], .partial),
      (["192.0.2.2"], .mismatch),
      ([], nil),
    ]
    for (expected, match) in cases {
      engine.start(target: "dev", mode: .domain) { _ in expected }
      await engine.task?.value
      #expect(engine.match == match)
      #expect(engine.selectedAddress == "192.0.2.1")
    }
  }

  @Test func scopedIPv6MatchesHostsAndKeepsItsInterfaceForProbes() async throws {
    let scoped = try #require(HostsPingEngine.literal("fe80::1%lo0"))
    try #require(scoped.contains("%"))
    let engine = HostsPingEngine(
      resolve: { _ in .init(addresses: [scoped], status: .complete) },
      probe: { address, _, _ in
        #expect(address == scoped)
        return 1
      })
    let cases: [([String], HostsPingEngine.Match)] = [
      (["fe80::1"], .exact), (["fe80::1", "fe80::2"], .partial), (["fe80::2"], .mismatch),
    ]
    for (expected, match) in cases {
      engine.start(target: "api.test", mode: .domain) { _ in expected }
      await engine.task?.value
      #expect(engine.match == match)
      #expect(engine.answers[.v6]?.addresses == [scoped])
      #expect(engine.selectedAddress == scoped)
    }
  }

  @Test func multipleBurstsWaitForTheSystemSnapshotBeforeComparingOrProbing() async throws {
    let query = HostsPingResolver()
    let (started, signal) = AsyncStream<Void>.makeStream()
    let add = DNSServiceFlags(kDNSServiceFlagsAdd)
    let engine = HostsPingEngine(
      resolve: { _ in
        try await query.waitForSnapshot {
          query.receive("192.0.2.1", interface: 1, flags: add)
          signal.yield(())
        }
      }, probe: { _, _, _ in 1 })
    engine.start(target: "dev.example", mode: .domain) { _ in ["192.0.2.1"] }
    let task = try #require(engine.task)
    var events = started.makeAsyncIterator()
    _ = await events.next()
    #expect(engine.phase == .resolving)
    #expect(engine.match == nil)
    #expect(engine.selectedAddress == nil)

    // 两批均未置 MoreComing，后续仍可撤销、添加或出现另一地址族。
    query.receive("192.0.2.1", interface: 1, flags: 0)
    query.receive("192.0.2.2", interface: 1, flags: add)
    query.receive("2001:db8::2", interface: 1, flags: add)
    #expect(engine.match == nil)
    query.finishSnapshot(["2001:db8::2", "192.0.2.3"])
    query.receive("192.0.2.1", interface: 1, flags: add)
    await task.value
    #expect(engine.actual == ["192.0.2.3", "2001:db8::2"])
    #expect(engine.match == .mismatch)
    #expect(engine.selectedAddress == "192.0.2.3")
    #expect(engine.samples == [1, 1, 1])
  }

  @Test func deadlinePreservesActiveRecordsAcrossBurstsWithoutClaimingAMatch() async {
    let query = HostsPingResolver()
    let add = DNSServiceFlags(kDNSServiceFlagsAdd)
    let engine = HostsPingEngine(
      resolve: { _ in
        try await query.waitForSnapshot {
          query.receive("192.0.2.7", interface: 1, flags: add)
          query.receive("192.0.2.7", interface: 2, flags: add)
          query.receive("192.0.2.7", interface: 1, flags: 0)
          query.receive("192.0.2.8", interface: 1, flags: add)
          query.receive("192.0.2.8", interface: 1, flags: 0)
          query.receive("2001:db8::7", interface: 2, flags: add)
          query.timeOut()
        }
      }, probe: { _, _, _ in nil })
    engine.start(target: "dev.example", mode: .domain) { _ in ["192.0.2.7", "2001:db8::7"] }
    await engine.task?.value
    query.finishSnapshot(["192.0.2.99"])
    #expect(engine.answers[.v4]?.status == .timedOut)
    #expect(engine.answers[.v6]?.status == .timedOut)
    #expect(engine.actual == ["192.0.2.7", "2001:db8::7"])
    #expect(engine.match == .inconclusive)
    #expect(engine.selectedAddress == "192.0.2.7")
    #expect(engine.samples == [nil, nil, nil])
  }

  @Test func expiredDeadlineRejectsQueuedAddressesAndSnapshotBeforeTimerRuns() async throws {
    let query = HostsPingResolver()
    let answer = try await query.waitForSnapshot(timeout: .zero) {
      query.receive("192.0.2.1", interface: 1, flags: DNSServiceFlags(kDNSServiceFlagsAdd))
      query.finishSnapshot(["192.0.2.1"])
    }
    #expect(answer == HostsPingAnswer(addresses: [], status: .timedOut))
  }

  @Test func silentLookupTimesOutAndCancellationDiscardsProvisionalRecords() async throws {
    let silent = HostsPingResolver()
    let answer = try await silent.waitForSnapshot(timeout: .zero) {}
    #expect(answer == HostsPingAnswer(addresses: [], status: .timedOut))

    let query = HostsPingResolver()
    let (started, signal) = AsyncStream<Void>.makeStream()
    let task = Task {
      try await query.waitForSnapshot {
        query.receive("192.0.2.7", interface: 1, flags: DNSServiceFlags(kDNSServiceFlagsAdd))
        signal.yield(())
      }
    }
    var events = started.makeAsyncIterator()
    _ = await events.next()
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    query.finishSnapshot(["192.0.2.7"])
  }

  @Test(arguments: [HostsPingAnswer.Status.complete, .failed, .timedOut])
  func emptyAnswersNeverProbeAnExpectedAddress(status: HostsPingAnswer.Status) async {
    let engine = HostsPingEngine(
      resolve: { _ in .init(addresses: [], status: status) },
      probe: { _, _, _ in
        Issue.record("No resolved address to probe")
        return nil
      })
    engine.start(target: "missing.example", mode: .domain) { _ in ["192.0.2.8"] }
    await engine.task?.value
    #expect(engine.phase == .noAddress)
    #expect(engine.expected == ["192.0.2.8"])
    #expect(engine.match == (status == .complete ? .mismatch : .inconclusive))
    #expect(engine.selectedAddress == nil)
    #expect(engine.samples.isEmpty)
  }

  @Test func invalidInputStartsNoWork() {
    let engine = HostsPingEngine(
      resolve: { _ in
        Issue.record("Invalid input must not start a lookup")
        return .init(addresses: [], status: .failed)
      },
      probe: { _, _, _ in
        Issue.record("Invalid input must not start a probe")
        return nil
      })
    let cases: [(String, HostsPingEngine.Mode)] = [
      ("", .domain), ("https://example.test", .domain), ("a..b", .domain),
      ("127.0.0.1\0suffix", .ip), ("256.0.0.1", .ip), ("localhost", .ip),
    ]
    for (target, mode) in cases {
      engine.start(target: target, mode: mode) { _ in
        Issue.record("Invalid input should not consult Hosts")
        return []
      }
      #expect(engine.phase == .invalidTarget)
      #expect(engine.task == nil)
    }
  }

  @Test func cancellingWhileHostsLoadSkipsLookupAndDiscardsExpectedAddresses() async throws {
    let gate = PingGate()
    let engine = HostsPingEngine(
      resolve: { _ in
        Issue.record("Cancelled lookup must not start")
        return .init(addresses: [], status: .failed)
      })
    engine.start(target: "pending.example", mode: .domain) { _ in
      await gate.wait()
      return ["192.0.2.8"]
    }
    let old = try #require(engine.task)
    await gate.waitUntilEntered()
    engine.cancel()
    await gate.release()
    await old.value
    #expect(engine.phase == .cancelled && engine.expected.isEmpty && engine.task == nil)
  }

  @Test func cancellingPendingLookupDiscardsLateAddressesAndNeverStartsAProbe() async throws {
    let gate = PingGate()
    let engine = HostsPingEngine(
      resolve: { _ in
        await gate.wait()
        #expect(Task.isCancelled)
        return .init(addresses: ["192.0.2.8"], status: .complete)
      },
      probe: { _, _, _ in
        Issue.record("A cancelled lookup must not start probing")
        return nil
      })
    engine.start(target: "pending.example", mode: .domain) { _ in [] }
    let old = try #require(engine.task)
    await gate.waitUntilEntered()
    engine.cancel()
    engine.cancel()
    await gate.release()
    await old.value
    #expect(engine.phase == .cancelled)
    #expect(engine.answers.isEmpty)
    #expect(engine.samples.isEmpty)
    #expect(engine.task == nil)
  }

  @Test func supersededProbeCannotAppendOrScheduleAnotherAttempt() async throws {
    let gate = PingGate()
    let calls = PingCalls()
    let engine = HostsPingEngine(probe: { address, sequence, timeout in
      await calls.record(address, sequence, timeout)
      if address == "192.0.2.1" {
        await gate.wait()
        #expect(Task.isCancelled)
        return 100
      }
      return 2
    })
    engine.start(target: "192.0.2.1", mode: .ip) { _ in [] }
    let old = try #require(engine.task)
    await gate.waitUntilEntered()
    engine.start(target: "192.0.2.2", mode: .ip) { _ in [] }
    await engine.task?.value
    await gate.release()
    await old.value
    #expect(engine.phase == .complete)
    #expect(engine.selectedAddress == "192.0.2.2")
    #expect(engine.samples == [2, 2, 2])
    let attempts = await calls.attempts
    #expect(attempts.map(\.address) == ["192.0.2.1", "192.0.2.2", "192.0.2.2", "192.0.2.2"])
  }
}

private actor PingCalls {
  struct Attempt: Sendable {
    let address: String
    let sequence: UInt16
    let timeout: TimeInterval
  }
  private(set) var attempts: [Attempt] = []
  private(set) var lookups: [String] = []

  func record(_ address: String, _ sequence: UInt16, _ timeout: TimeInterval) {
    attempts.append(Attempt(address: address, sequence: sequence, timeout: timeout))
  }

  func recordLookup(_ name: String) { lookups.append(name) }
}

/// 故意让已取消的替身等到测试放行后才返回，确定性覆盖系统回调迟到的时序。
private actor PingGate {
  private var entry: CheckedContinuation<Void, Never>?
  private var exit: CheckedContinuation<Void, Never>?
  private var released = false

  func wait() async {
    guard !released else { return }
    await withCheckedContinuation {
      exit = $0
      entry?.resume()
      entry = nil
    }
  }

  func waitUntilEntered() async {
    guard exit == nil, !released else { return }
    await withCheckedContinuation { entry = $0 }
  }

  func release() {
    released = true
    exit?.resume()
    exit = nil
  }
}
