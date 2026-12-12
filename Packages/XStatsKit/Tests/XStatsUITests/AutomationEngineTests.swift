// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

struct AutomationEngineTests {
  private let start = Date(timeIntervalSince1970: 1_704_067_200)  // 周一，UTC 零点
  private var rule = AutomationRule(name: "Test", minimumIntervalSeconds: 60)

  @Test func sustainEpisodeAndCooldown() {
    var engine = AutomationEngine()
    engine.configure([rule], now: start)
    func cpu(_ percent: Double?, _ offset: TimeInterval) -> Int {
      engine.evaluate(.cpu(percent), rules: [rule], now: start.addingTimeInterval(offset)).count
    }
    #expect(cpu(80, 0) == 0)
    #expect(cpu(81, 1) == 0)
    #expect(cpu(81, 10.99) == 0)
    #expect(cpu(81, 11) == 1)
    #expect(cpu(90, 12) == 0)
    #expect(cpu(50, 13) == 0)
    #expect(cpu(90, 14) == 0)
    #expect(cpu(90, 70.99) == 0)
    #expect(cpu(90, 71) == 1)
    #expect(cpu(90, 150) == 0)
  }

  @Test func missingSamplesBreakSustainAndPowerDoesNotCountAsCPU() {
    var engine = AutomationEngine()
    var low = rule
    low.condition = .cpuThreshold(.below, percent: 20)
    engine.configure([low], now: start)
    for (offset, event) in [
      (0, AutomationEngine.Event.cpu(10)), (8, .cpu(nil)), (10, .cpu(10)),
      (15, .power(true)), (19, .cpu(10)),
    ] {
      #expect(
        engine.evaluate(event, rules: [low], now: start.addingTimeInterval(Double(offset))).isEmpty)
    }
    #expect(engine.evaluate(.cpu(10), rules: [low], now: start.addingTimeInterval(20)) == [low])
  }

  @Test func ssidRequiresKnownContinuousMatch() {
    var engine = AutomationEngine()
    var wifi = rule
    wifi.condition = .wifiSSID(" Office WiFi ")
    engine.configure([wifi], now: start)
    for (offset, ssid) in [(0, "office   WIFI"), (10, nil), (20, "OFFICE wifi")] {
      #expect(
        engine.evaluate(.wifi(ssid), rules: [wifi], now: start.addingTimeInterval(Double(offset)))
          .isEmpty)
    }
    #expect(
      engine.evaluate(.wifi("office WiFi"), rules: [wifi], now: start.addingTimeInterval(30)) == [
        wifi
      ])
  }

  @Test func displayBounceAndResumeRebase() {
    var engine = AutomationEngine()
    var display = rule
    display.condition = .displayCountChanged
    engine.configure([display], now: start, displayCount: 1)
    func send(_ event: AutomationEngine.Event, _ offset: Double) -> Int {
      engine.evaluate(event, rules: [display], now: start.addingTimeInterval(offset)).count
    }
    #expect(send(.displays(2), 0) == 0)
    #expect(send(.displays(1), 9) == 0)
    #expect(engine.nextDeadline == nil)
    #expect(send(.clock, 10) == 0)
    #expect(send(.displays(2), 11) == 0)
    #expect(send(.displays(2), 19) == 0)
    #expect(send(.clock, 21) == 1)
    #expect(send(.displays(1), 82) == 0)
    engine.suspend()
    engine.configure([display], now: start.addingTimeInterval(100), displayCount: 1)
    #expect(send(.clock, 101) == 0)
    // 唤醒时暂时没有屏幕，第一份有效数量只用于恢复基线。
    engine.resetDisplays(to: 0)
    #expect(send(.displays(2), 102) == 0)
    #expect(engine.nextDeadline == nil)
  }

  @Test func dailyDeadlineFollowsLocalTimeAfterTravel() throws {
    var engine = AutomationEngine()
    engine.calendar = Calendar(identifier: .gregorian)
    engine.calendar.timeZone = .gmt
    let rule = AutomationRule(
      name: "daily", condition: .dailyTime(hour: 9, minute: 0, weekday: nil))
    engine.configure([rule], now: start)
    let original = try #require(engine.nextDeadline)
    engine.suspend()
    engine.calendar.timeZone = try #require(TimeZone(secondsFromGMT: 3600))
    engine.configure([rule], now: start)
    #expect(engine.nextDeadline == original.addingTimeInterval(-3600))
    #expect(
      engine.evaluate(.clock, rules: [rule], now: original.addingTimeInterval(-3600)) == [rule])
  }

  @Test func dailyAndWeekdayShareDeadlineAndCatchUpOnlyOnce() {
    var engine = AutomationEngine()
    engine.calendar = Calendar(identifier: .gregorian)
    engine.calendar.timeZone = .gmt
    let daily = AutomationRule(
      name: "daily", condition: .dailyTime(hour: 23, minute: 59, weekday: nil), debounceSeconds: 90)
    let monday = AutomationRule(
      name: "weekly", condition: .dailyTime(hour: 23, minute: 59, weekday: 2), debounceSeconds: 90)
    let rules = [daily, monday]
    engine.configure(rules, now: start)
    #expect(engine.nextDeadline == start.addingTimeInterval(86430))
    #expect(engine.evaluate(.clock, rules: rules, now: start.addingTimeInterval(86429)).isEmpty)
    engine.suspend()
    let wake = start.addingTimeInterval(2 * 86400 + 300)
    engine.configure(rules, now: wake)
    #expect(engine.evaluate(.clock, rules: rules, now: wake) == rules)
    #expect(engine.evaluate(.clock, rules: rules, now: wake).isEmpty)
    #expect(engine.nextDeadline == start.addingTimeInterval(3 * 86400 + 30))
    #expect(
      engine.evaluate(.clock, rules: rules, now: start.addingTimeInterval(3 * 86400 + 30)) == [
        daily
      ])
  }

  @Test func persistedCooldownAndPauseInterruptPower() {
    var engine = AutomationEngine()
    let power = AutomationRule(
      name: "power", condition: .powerPlugged(false), minimumIntervalSeconds: 60, lastFiredAt: start
    )
    engine.configure([power], now: start)
    for offset in [0.0, 50] {
      #expect(
        engine.evaluate(.power(false), rules: [power], now: start.addingTimeInterval(offset))
          .isEmpty)
    }
    engine.suspend()
    let wake = start.addingTimeInterval(65)
    engine.configure([power], now: wake)
    #expect(engine.evaluate(.power(false), rules: [power], now: wake).isEmpty)
    #expect(
      engine.evaluate(.power(false), rules: [power], now: wake.addingTimeInterval(10)) == [power])
  }
}
