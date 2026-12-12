// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppControl
import AppIntents
import Localization
import SwiftUI
import WidgetKit

struct RestWidgetIntent: AppIntent {
  static var title: LocalizedStringResource {
    LocalizedStringResource("控制番茄钟", table: "AppIntents")
  }
  static var isDiscoverable: Bool { false }

  @Parameter(title: LocalizedStringResource("跳过", table: "AppIntents"), default: false)
  var skip: Bool

  @Parameter(title: LocalizedStringResource("动作", table: "AppIntents"))
  var running: Bool?

  init() {}

  init(skip: Bool) {
    self.skip = skip
  }

  init(running: Bool) {
    self.running = running
  }

  func perform() async throws -> some IntentResult {
    // 控制中心没有显示当前状态，保留切换语义。桌面按钮以用户看到的目标状态为准。
    if let running {
      try await ControlInbox.send(.setRestRunning(running))
    } else {
      try await ControlInbox.send(skip ? .skip : .startPause)
    }
    return .result()
  }
}

private struct RestEntry: TimelineEntry {
  let date: Date
  let enabled: Bool
  let isResting: Bool
  let running: Bool
  let remaining: TimeInterval
  let deadline: Date
  let duration: TimeInterval
  var hasSnapshot = true
}

private struct RestProvider: TimelineProvider {
  func placeholder(in context: Context) -> RestEntry {
    RestEntry(
      date: .now, enabled: true, isResting: false, running: true, remaining: 20 * 60,
      deadline: .now.addingTimeInterval(20 * 60), duration: 20 * 60)
  }

  func getSnapshot(in context: Context, completion: @escaping (RestEntry) -> Void) {
    completion(context.isPreview ? placeholder(in: context) : read())
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<RestEntry>) -> Void) {
    let entry = read()
    guard entry.enabled, entry.running, entry.deadline > entry.date else {
      completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(3600))))
      return
    }

    // 倒计时文字可由系统更新；圆环需要在阶段内提供新的 TimelineEntry。
    var entries = [entry]
    var date = entry.date
    while date < entry.deadline {
      date = min(date.addingTimeInterval(60), entry.deadline)
      entries.append(
        RestEntry(
          date: date, enabled: entry.enabled, isResting: entry.isResting,
          running: entry.running, remaining: entry.remaining,
          deadline: entry.deadline, duration: entry.duration, hasSnapshot: entry.hasSnapshot))
    }
    completion(Timeline(entries: entries, policy: .after(entry.deadline)))
  }

  private func read() -> RestEntry {
    let defaults = UserDefaults(suiteName: "group.work.12306.xstats")
    if let language = defaults?.string(forKey: "rest.language").flatMap(AppLanguage.init(rawValue:))
    {
      L10n.configure(language)
    }
    let now = Date()
    return RestEntry(
      date: now, enabled: defaults?.bool(forKey: "rest.enabled") ?? false,
      isResting: ["rest", "longRest"].contains(defaults?.string(forKey: "rest.phase") ?? ""),
      running: defaults?.bool(forKey: "rest.running") ?? false,
      remaining: defaults?.double(forKey: "rest.remaining") ?? 0,
      deadline: Date(timeIntervalSince1970: defaults?.double(forKey: "rest.deadline") ?? 0),
      duration: TimeInterval(defaults?.double(forKey: "rest.duration") ?? 0),
      hasSnapshot: defaults?.object(forKey: "rest.enabled") is Bool)
  }
}

private struct RestWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: RestEntry

  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: family == .systemSmall ? 8 : 12) {
        ZStack {
          Circle().stroke(Color.cyan.opacity(0.17), lineWidth: 8)
          Circle().trim(from: 0, to: progress)
            .stroke(.cyan, style: StrokeStyle(lineWidth: 8, lineCap: .round))
            .rotationEffect(.degrees(-90))
          Image(systemName: entry.isResting ? "eye" : "timer")
            .font(.system(size: family == .systemSmall ? 20 : 36, weight: .ultraLight))
        }
        .frame(width: family == .systemSmall ? 46 : 96, height: family == .systemSmall ? 46 : 96)
        VStack(alignment: .leading, spacing: 6) {
          Text(
            tr(
              !entry.hasSnapshot
                ? "共享数据不可用"
                : entry.enabled
                  ? (entry.running ? (entry.isResting ? "休息中" : "专注中") : "已暂停")
                  : "护眼休息未开启")
          )
          .font(.system(size: 13, weight: .medium))
          .foregroundStyle(.secondary)
          if entry.enabled {
            if entry.running {
              Text(entry.deadline, style: .timer)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .monospacedDigit()
            } else {
              Text(
                String(
                  format: "%02d:%02d", max(0, Int(entry.remaining)) / 60,
                  max(0, Int(entry.remaining)) % 60)
              )
              .font(.system(size: 22, weight: .semibold, design: .rounded))
              .monospacedDigit()
            }
          }
        }
      }
      .lineLimit(1)
      .minimumScaleFactor(0.65)
      if entry.enabled && entry.hasSnapshot {
        HStack(spacing: 12) {
          Button(intent: RestWidgetIntent(running: !entry.running)) {
            Label(
              tr(entry.running ? "暂停" : "开始"),
              systemImage: entry.running ? "pause.fill" : "play.fill"
            )
            .frame(width: 48, height: 30)
            .overlay(Capsule().stroke(.cyan.opacity(0.6)))
          }
          Button(intent: RestWidgetIntent(skip: true)) {
            Label(tr("跳过"), systemImage: "forward.end.fill")
              .frame(width: 48, height: 30)
              .overlay(Capsule().stroke(.cyan.opacity(0.6)))
          }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .containerBackground(.background, for: .widget)
    .environment(\.locale, L10n.locale(for: L10n.language))
    .environment(\.layoutDirection, L10n.language.isRightToLeft ? .rightToLeft : .leftToRight)
  }

  private var progress: Double {
    guard entry.enabled, entry.duration > 0 else { return 0 }
    let remaining =
      entry.running ? max(0, entry.deadline.timeIntervalSince(entry.date)) : entry.remaining
    return min(1, max(0, 1 - remaining / entry.duration))
  }
}

struct RestWidget: Widget {
  init() {
    let defaults = UserDefaults(suiteName: "group.work.12306.xstats")
    let language =
      defaults?.string(forKey: "rest.language").flatMap(AppLanguage.init(rawValue:)) ?? .system
    L10n.configure(language)
  }

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "rest", provider: RestProvider()) { entry in
      RestWidgetView(entry: entry)
    }
    .configurationDisplayName(tr("番茄钟"))
    .description(tr("查看下一次休息或当前休息倒计时。"))
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}
