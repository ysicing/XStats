// SPDX-License-Identifier: AGPL-3.0-or-later

import Localization
import SwiftUI

struct HostsPickerView: View {
  @Environment(\.isSnapshot) private var isSnapshot
  @Environment(AppModel.self) private var model
  @State private var query = ""
  @State private var highlighted: HostsSelection?
  @FocusState private var searching: Bool
  let dismiss: () -> Void

  private var choices: [HostsSelection] {
    let all: [HostsSelection] = model.hosts.profiles.map { .profile($0.id) } + [.common, .off]
    return query.isEmpty
      ? all : all.filter { model.hosts.title(for: $0).localizedStandardContains(query) }
  }

  var body: some View {
    let _ = model.settings.language
    VStack(alignment: .leading, spacing: 10) {
      TextField(tr("搜索环境"), text: $query)
        .textFieldStyle(.roundedBorder).focused($searching)
        .onSubmit {
          apply(highlighted.flatMap { choices.contains($0) ? $0 : nil } ?? choices.first)
        }
        .onKeyPress(.downArrow) {
          move(1)
          return .handled
        }
        .onKeyPress(.upArrow) {
          move(-1)
          return .handled
        }
      List(selection: $highlighted) {
        ForEach(choices, id: \.self) { target in
          Button {
            apply(target)
          } label: {
            HStack {
              Text(verbatim: model.hosts.title(for: target))
              Spacer()
              if model.hosts.isVerified && target == model.hosts.selection {
                Image(systemName: "checkmark").accessibilityLabel(tr("已启用"))
              }
            }.contentShape(Rectangle())
          }.buttonStyle(.plain).tag(target)
        }
      }
      .accessibilityLabel(tr("切换 Hosts 环境"))
      HostsWriteStatus()
      HStack {
        Button(tr("快速添加 Hosts")) {
          dismiss()
          model.openHosts(.add)
        }
        Button(tr("快速 Ping")) {
          dismiss()
          model.openHosts(.ping(model.hosts.quickPingDomain))
        }
        Spacer()
        Button(tr("管理 Hosts")) {
          dismiss()
          model.openHosts(.manage)
        }
      }.controlSize(.small)
    }
    .padding()
    .onExitCommand(perform: dismiss)
    .onChange(of: query) { _, _ in highlighted = choices.first }
    .task {
      searching = true
      let hosts = model.hosts
      let recheck = hosts.isVerified
      await hosts.waitUntilLoaded()
      guard !Task.isCancelled else { return }
      highlighted = choices.contains(hosts.selection) ? hosts.selection : choices.first
      // 从失败的全局快捷键打开时，保留原错误供用户处理。
      if !isSnapshot {
        await hosts.refresh { hosts.errorMessage == nil && (recheck || !hosts.isVerified) }
      }
      if let highlighted, choices.contains(highlighted) { return }
      highlighted = choices.first
    }
  }

  private func move(_ direction: Int) {
    let rows = choices
    guard !rows.isEmpty else { return }
    let index = highlighted.flatMap { rows.firstIndex(of: $0) } ?? (direction > 0 ? -1 : rows.count)
    highlighted = rows[min(max(index + direction, 0), rows.count - 1)]
  }

  private func apply(_ target: HostsSelection?) {
    guard let target, !model.hosts.isBusy else { return }
    Task {
      await model.hosts.activate(target)
      if model.hosts.errorMessage == nil, model.hosts.selection == target { dismiss() }
    }
  }
}

struct HostsWriteStatus: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    if let message = model.hosts.errorMessage {
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: message).foregroundStyle(.red).textSelection(.enabled)
        if !model.helper.canWriteHosts {
          Button(tr("辅助工具设置")) { model.openMainWindow(.settingsHelper) }
        }
      }.font(.callout)
    }
  }
}
