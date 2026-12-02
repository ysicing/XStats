// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
@_spi(PrivilegedHelper) import HelperShared
import Testing
import os

@Suite struct HelperHostsFenceTests {
  @Test func fenceWaitsForAdmittedWriteAndRejectsLateDeliveryFromAnotherConnection() async {
    let helper = HostsWriteQueue()
    let generation: String = await withCheckedContinuation { continuation in
      helper.generation(settling: false) { continuation.resume(returning: $0) }
    }
    let events = OSAllocatedUnfairLock(initialState: [String]())
    let next: String = await withCheckedContinuation { continuation in
      helper.write(generation: generation) {
        // 恢复客户端提交屏障时，旧连接的写操作已经开始，但尚未提交结果。
        helper.generation(settling: true) { token in
          events.withLock { $0.append("settled") }
          continuation.resume(returning: token)
        }
        events.withLock { $0.append("wrote") }
      } reply: { code in
        #expect(code == 0)
        events.withLock { $0.append("replied") }
      }
    }
    #expect(events.withLock { $0 } == ["wrote", "replied", "settled"])
    #expect(next != generation)
    let stale = await withCheckedContinuation { continuation in
      helper.write(generation: generation) {
        Issue.record("旧连接迟到的写入不应触及磁盘")
      } reply: {
        continuation.resume(returning: $0)
      }
    }
    #expect(stale == HostsFileError.changed.rawValue)
    let current = await withCheckedContinuation { continuation in
      helper.write(generation: next, operation: {}) { continuation.resume(returning: $0) }
    }
    #expect(current == 0)

    let restarted = HostsWriteQueue()
    let previousProcess = await withCheckedContinuation { continuation in
      restarted.write(generation: next) {
        Issue.record("重启前签发的写入代号不应生效")
      } reply: {
        continuation.resume(returning: $0)
      }
    }
    #expect(previousProcess == HostsFileError.changed.rawValue)
  }

  @Test func expiredWriteReplyRemainsUncertainEvenWhenSuccessfulReplyArrivesLate() async {
    let saved = OSAllocatedUnfairLock(initialState: Optional<HelperReply<Int>>.none)
    let code = await withCheckedContinuation { (continuation: CheckedContinuation<Int, Never>) in
      let reply = HelperReply(
        continuation, deadline: .now(), timeout: HostsFileError.writeUncertain.rawValue)
      saved.withLock { $0 = reply }
    }
    saved.withLock { $0 }?.resume(0)
    #expect(code == HostsFileError.writeUncertain.rawValue)
  }

  @Test func handshakeOrFenceWithoutReplyTimesOutAndTimelyReplyWins() async {
    let missing: Result<String, HostsFileError> = await withCheckedContinuation { continuation in
      _ = HelperReply(continuation, deadline: .now(), timeout: .failure(.timeout))
    }
    #expect(missing == .failure(.timeout))
    let timely: Result<String, HostsFileError> = await withCheckedContinuation { continuation in
      let reply = HelperReply(continuation, deadline: .distantFuture, timeout: .failure(.timeout))
      reply.resume(.success("received"))
      reply.resume(.failure(.connectionFailed))
    }
    #expect(timely == .success("received"))
  }
}
