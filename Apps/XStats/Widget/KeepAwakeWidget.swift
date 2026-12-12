// SPDX-License-Identifier: AGPL-3.0-or-later

import AppControl
import AppIntents
import Localization
import SwiftUI
import WidgetData
import WidgetKit

struct KeepAwakeWidgetIntent: AppIntent {
  static var title: LocalizedStringResource {
    LocalizedStringResource("切换防休眠", table: "AppIntents")
  }
  static var isDiscoverable: Bool { false }

  @Parameter(title: LocalizedStringResource("防休眠", table: "AppIntents"))
  var active: Bool

  init() {}

  init(active: Bool) {
    self.active = active
  }

  func perform() async throws -> some IntentResult {
    try await ControlInbox.send(.setKeepAwake(active))
    return .result()
  }
}

private struct AwakeEntry: TimelineEntry {
  let date: Date
  let active: Bool?
  let deadline: Date?
}

private struct AwakeProvider: TimelineProvider {
  func placeholder(in context: Context) -> AwakeEntry {
    AwakeEntry(date: .now, active: true, deadline: .now.addingTimeInterval(3600))
  }

  func getSnapshot(in context: Context, completion: @escaping (AwakeEntry) -> Void) {
    completion(context.isPreview ? placeholder(in: context) : read())
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<AwakeEntry>) -> Void) {
    let entry = read()
    var entries = [entry]
    if let deadline = entry.deadline, deadline > entry.date {
      entries.append(AwakeEntry(date: deadline, active: false, deadline: nil))
    }
    completion(Timeline(entries: entries, policy: .never))
  }

  private func read() -> AwakeEntry {
    let snapshot = WidgetSnapshotStore().load()
    let now = Date()
    L10n.configure(AppLanguage(rawValue: snapshot.language) ?? .system)
    return AwakeEntry(
      date: now, active: snapshot.keepAwakeActive == nil ? nil : snapshot.isKeepingAwake(at: now),
      deadline: snapshot.keepAwakeDeadline)
  }
}

private struct AwakeView: View {
  let entry: AwakeEntry

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Label(tr("防休眠"), systemImage: "moon.zzz")
        .font(.headline)
      if let active = entry.active {
        Text(tr(active ? "已开启" : "已关闭"))
          .font(.subheadline)
          .foregroundStyle(.secondary)
        if active {
          if let deadline = entry.deadline {
            Text(timerInterval: entry.date...deadline, countsDown: true)
              .font(.title2.monospacedDigit())
          } else {
            Text(tr("不限")).font(.title3)
          }
        }
        Spacer(minLength: 0)
        Button(intent: KeepAwakeWidgetIntent(active: !active)) {
          Label(tr(active ? "关闭" : "开启"), systemImage: "power")
            .frame(maxWidth: .infinity, minHeight: 30)
            .overlay(Capsule().stroke(.cyan.opacity(0.6)))
        }
        .buttonStyle(.plain)
      } else {
        Text(tr("共享数据不可用")).foregroundStyle(.secondary)
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .containerBackground(.background, for: .widget)
    .environment(\.locale, L10n.locale)
    .environment(\.layoutDirection, L10n.language.isRightToLeft ? .rightToLeft : .leftToRight)
  }
}

struct KeepAwakeWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: WidgetKind.keepAwake, provider: AwakeProvider()) { entry in
      AwakeView(entry: entry)
    }
    .configurationDisplayName(tr("防休眠"))
    .description(tr("查看剩余时间，开启或关闭防休眠。"))
    .supportedFamilies([.systemSmall])
  }
}
