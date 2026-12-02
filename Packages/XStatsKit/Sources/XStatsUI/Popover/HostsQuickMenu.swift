// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Localization
import SwiftUI

extension HostsController {
  var verifiedMenuSelection: HostsSelection? { isVerified ? selection : nil }

  /// 菜单标签描述当前状态；选择列表中「停用」仍是可执行的操作。
  var menuSelectionTitle: String {
    guard let selection = verifiedMenuSelection else { return tr("未知环境") }
    return selection == .off ? tr("已关闭") : title(for: selection)
  }
}

struct HostsQuickMenu: View {
  var compact = false
  @Environment(AppModel.self) private var model
  @Environment(\.isSnapshot) private var isSnapshot

  var body: some View {
    let hosts = model.hosts
    Card(padding: DS.Space.s3, spacing: DS.Space.s2) {
      if compact {
        HStack(spacing: DS.Space.s2) {
          Button {
            model.openHosts(.picker)
          } label: {
            HStack(spacing: DS.Space.s2) {
              Label(MenuBarItem.hosts.title, systemImage: MenuBarItem.hosts.symbol)
              Spacer(minLength: DS.Space.s2)
              Text(verbatim: hosts.menuSelectionTitle)
                .foregroundStyle(DS.Palette.textSecondary)
                .lineLimit(1)
              Image(systemName: "chevron.forward")
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .help(tr("切换 Hosts 环境"))
          HeaderActionGroup {
            MiniIconButton(systemName: "plus", help: tr("快速添加 Hosts")) { model.openHosts(.add) }
            MiniIconButton(systemName: "waveform.path.ecg", help: tr("快速 Ping")) {
              model.openHosts(.ping(model.hosts.quickPingDomain))
            }
          }
        }
      } else {
        MainActorForEach(hosts.profiles, id: \.id) { profile in
          choice(.profile(profile.id), title: profile.name)
        }
        if !hosts.profiles.isEmpty { Divider() }
        choice(.common, title: hosts.title(for: .common))
        choice(.off, title: hosts.title(for: .off))
        Divider()
        Button(tr("快速添加 Hosts")) { model.openHosts(.add) }
        Button(tr("快速 Ping")) { model.openHosts(.ping(model.hosts.quickPingDomain)) }
        Button(tr("管理 Hosts")) { model.openHosts(.manage) }
        if hosts.canUndo {
          Button(tr("撤销上次切换")) {
            Task {
              guard model.settings.hostsEnabled else { return }
              await hosts.undo()
            }
          }
          .disabled(hosts.isBusy)
        }
      }
      HostsWriteStatus()
    }
    .disabled(!model.settings.hostsEnabled)
    .buttonStyle(.link)
    .dsFont(.sm)
    .task {
      // 只在真实弹窗打开时核验一次。保留上一次操作错误，手动刷新可重试。
      guard model.settings.hostsEnabled, !isSnapshot, !hosts.isBusy, hosts.errorMessage == nil
      else { return }
      await hosts.refresh()
    }
  }

  private func choice(_ target: HostsSelection, title: String) -> some View {
    let selected = model.hosts.verifiedMenuSelection == target
    return Button {
      Task {
        guard model.settings.hostsEnabled else { return }
        await model.hosts.activate(target)
      }
    } label: {
      HStack(spacing: DS.Space.s2) {
        Text(verbatim: title).lineLimit(1)
        Spacer(minLength: DS.Space.s2)
        if selected { Image(systemName: "checkmark").foregroundStyle(DS.Palette.primary) }
      }
      .frame(minHeight: DS.Size.segmentHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(model.hosts.isBusy)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .help(title)
  }
}
