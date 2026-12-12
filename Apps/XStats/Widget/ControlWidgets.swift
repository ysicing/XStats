// SPDX-License-Identifier: AGPL-3.0-or-later

import AppControl
import AppIntents
import Localization
import SwiftUI
import WidgetData
import WidgetKit

@available(macOS 26.0, *)
struct SetKeepAwakeIntent: SetValueIntent {
  static var title: LocalizedStringResource {
    LocalizedStringResource("切换防休眠", table: "AppIntents")
  }
  static var isDiscoverable: Bool { false }

  @Parameter(title: LocalizedStringResource("防休眠", table: "AppIntents"))
  var value: Bool

  func perform() async throws -> some IntentResult {
    try await ControlInbox.send(.setKeepAwake(value))
    return .result()
  }
}

@available(macOS 26.0, *)
struct KeepAwakeControl: ControlWidget {
  private struct Provider: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
      WidgetSnapshotStore().load().isKeepingAwake(at: .now)
    }
  }

  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: ControlKind.keepAwake, provider: Provider()) { active in
      ControlWidgetToggle(isOn: active, action: SetKeepAwakeIntent()) {
        Label(tr("防休眠"), systemImage: "moon.zzz")
      }
    }
    .displayName(LocalizedStringResource(stringLiteral: tr("防休眠")))
    .description(LocalizedStringResource(stringLiteral: tr("切换防休眠")))
  }
}

@available(macOS 26.0, *)
struct RestControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: ControlKind.rest) {
      ControlWidgetButton(action: RestWidgetIntent()) {
        Label(tr("番茄钟"), systemImage: "timer")
      }
    }
    .displayName(LocalizedStringResource(stringLiteral: tr("番茄钟")))
    .description(LocalizedStringResource(stringLiteral: tr("开始或暂停")))
  }
}

@available(macOS 26.0, *)
struct NextHostsIntent: AppIntent {
  static var title: LocalizedStringResource {
    LocalizedStringResource("切换 Hosts 环境", table: "AppIntents")
  }
  static var isDiscoverable: Bool { false }

  func perform() async throws -> some IntentResult {
    guard let id = WidgetSnapshotStore().loadIfAvailable()?.hosts?.next else {
      return .result()
    }
    try await ControlInbox.send(.activateHosts(id))
    return .result()
  }
}

@available(macOS 26.0, *)
struct HostsControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: ControlKind.hosts) {
      ControlWidgetButton(action: NextHostsIntent()) {
        Label(tr("切换 Hosts 环境"), systemImage: "network")
      }
    }
    .displayName(LocalizedStringResource(stringLiteral: tr("切换 Hosts 环境")))
    .description(LocalizedStringResource(stringLiteral: tr("切换到下一个可用的 Hosts 环境。")))
  }
}
