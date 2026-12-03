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
    VStack(alignment: .leading, spacing: DS.Space.s2) {
      if compact {
        Card(padding: DS.Space.s3, spacing: DS.Space.s2) {
          compactActions
          HostsWriteStatus()
        }
      } else {
        statusBar
        HostsWriteStatus()
        VStack(spacing: 0) {
          MainActorForEach(hosts.profiles, id: \.id) { profile in
            choice(.profile(profile.id), title: profile.name)
          }
          if !hosts.profiles.isEmpty { HairlineDivider() }
          choice(.common, title: hosts.title(for: .common))
          if !showsRestoreState {
            choice(.off, title: hosts.title(for: .off))
          }
        }
        HairlineDivider()
        quickActions
      }
    }
    .padding(.vertical, compact ? 0 : DS.Space.s1)
    .disabled(!model.settings.hostsEnabled)
    .buttonStyle(.link)
    .dsFont(.sm)
    .task {
      guard model.settings.hostsEnabled, !isSnapshot else { return }
      // 已核验的环境在打开弹窗时重查。如果排队期间其他入口已完成首次核验，就复用结果。
      let recheck = hosts.isVerified && !hosts.isBusy
      await hosts.refresh {
        model.settings.hostsEnabled && hosts.errorMessage == nil && (recheck || !hosts.isVerified)
      }
    }
  }

  private var showsRestoreState: Bool {
    let hosts = model.hosts
    return (hosts.isBusy ? hosts.selection : hosts.verifiedMenuSelection) == .off
  }

  private var compactActions: some View {
    HStack(spacing: DS.Space.s2) {
      Button {
        model.openHosts(.picker)
      } label: {
        HStack(spacing: DS.Space.s2) {
          Label(MenuBarItem.hosts.title, systemImage: MenuBarItem.hosts.symbol)
          Spacer(minLength: DS.Space.s2)
          Text(verbatim: model.hosts.menuSelectionTitle)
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
        MiniIconButton(systemName: "list.bullet.rectangle", help: tr("管理 Hosts")) {
          model.openHosts(.manage)
        }
      }
    }
  }

  private var statusBar: some View {
    let hosts = model.hosts
    let selection = hosts.verifiedMenuSelection
    let symbol =
      switch selection {
      case nil: "questionmark.circle"
      case .off?: "minus.circle"
      default: "checkmark.circle"
      }
    return HStack(spacing: DS.Space.s2) {
      Label(hosts.menuSelectionTitle, systemImage: symbol)
        .dsFont(.sm, weight: .semibold)
        .foregroundStyle(DS.Palette.textPrimary)
        .lineLimit(1)
        .help(hosts.menuSelectionTitle)
      Spacer(minLength: DS.Space.s1)
      if hosts.canUndo {
        undoButton(restoring: showsRestoreState)
          .layoutPriority(1)
      }
    }
    .padding(.horizontal, DS.Space.s2)
    .padding(.vertical, DS.Space.s1)
    .frame(minHeight: DS.Size.controlHeight)
    .background(DS.Palette.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: DS.Radius.md))
  }

  private var quickActions: some View {
    HStack(spacing: DS.Space.s1) {
      quickAction(tr("管理 Hosts"), symbol: "list.bullet.rectangle") { model.openHosts(.manage) }
      Divider().frame(height: DS.Size.iconInline)
      quickAction(tr("快速添加 Hosts"), symbol: "plus.circle") { model.openHosts(.add) }
      Divider().frame(height: DS.Size.iconInline)
      quickAction(tr("快速 Ping"), symbol: "waveform.path.ecg") {
        model.openHosts(.ping(model.hosts.quickPingDomain))
      }
    }
    .dsFont(.xs)
    .frame(maxWidth: .infinity)
  }

  private func quickAction(_ title: String, symbol: String, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      HStack(spacing: DS.Space.s1) {
        Image(systemName: symbol).accessibilityHidden(true)
        Text(title)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(.horizontal, DS.Space.s1)
      .frame(minHeight: DS.Size.segmentHeight)
      .contentShape(Rectangle())
    }
    .help(title)
    .accessibilityLabel(title)
  }

  private func undoButton(restoring: Bool) -> some View {
    let title = restoring ? tr("恢复上次 Hosts 配置") : tr("撤销上次切换")
    return Button {
      Task {
        guard model.settings.hostsEnabled else { return }
        await model.hosts.undo(onlyWhenDisabled: restoring)
      }
    } label: {
      Text(title)
        .multilineTextAlignment(.trailing)
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: DS.Size.segmentHeight)
        .contentShape(Rectangle())
    }
    .disabled(model.hosts.isBusy)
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
        Image(systemName: "checkmark")
          .foregroundStyle(DS.Palette.primary)
          .opacity(selected ? 1 : 0)
          .dsSelectionAnimation(DS.Motion.quick, value: selected)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, DS.Space.s2)
      .frame(minHeight: DS.Size.segmentHeight + DS.Space.s1)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(model.hosts.isBusy)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .help(title)
  }
}
