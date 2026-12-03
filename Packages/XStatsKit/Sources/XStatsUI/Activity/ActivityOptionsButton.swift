// SPDX-License-Identifier: AGPL-3.0-or-later

import Localization
import SwiftUI

struct ActivityOptionsButton: View {
  @Environment(AppModel.self) private var model
  @State private var isPresented = false
  @State private var isConfirmingRetention = false
  @State private var pendingRetention: ActivitySyncController.CloudRetentionDraft?

  var body: some View {
    Button(tr("设置")) { isPresented = true }
      .buttonStyle(DSButtonStyle(kind: .secondary))
      .accessibilityLabel(tr("设置 · \(PanelTab.activity.title)"))
      .popover(isPresented: $isPresented, arrowEdge: .top) {
        options
          .confirmationDialog(
            tr("缩短云端活动保留期？"), isPresented: $isConfirmingRetention,
            titleVisibility: .visible, presenting: pendingRetention
          ) { change in
            Button(tr("确认并同步"), role: .destructive) {
              model.activity.sync.applyCloudRetention(change)
            }
            Button(tr("取消"), role: .cancel) {}
          } message: { change in
            Text(
              change.change.revision == nil
                ? tr("同步时会删除此空间内所有设备已上传的过期记录。使用此空间的 Mac 需要升级 XStats。")
                : tr("同步时会删除此空间内所有设备已上传的过期记录。"))
          }
          .onDisappear { pendingRetention = nil }
      }
  }

  private var options: some View {
    @Bindable var settings = model.settings
    let sync = model.activity.sync

    return VStack(alignment: .leading, spacing: DS.Space.s3) {
      SettingsGroup(caption: tr("本机")) {
        GroupRow(showsDivider: false) {
          SettingRow(
            title: tr("本机活动保留期"),
            subtitle: tr("缩短保留期会删除本机的过期记录，云端副本继续保留。")
          ) {
            Picker(tr("本机活动保留期"), selection: $settings.activityRetention) {
              Text(tr("永久保留")).tag(ActivityRetention.forever)
              Text(tr("90 天")).tag(ActivityRetention.ninetyDays)
              Text(tr("30 天")).tag(ActivityRetention.thirtyDays)
            }
            .labelsHidden()
            .fixedSize()
          }
        }
      }
      if sync.enabled {
        SettingsGroup(caption: tr("跨设备同步")) {
          if sync.showsCloudRetention {
            GroupRow(showsDivider: false) {
              cloudRetentionRow(sync)
            }
          }
          GroupRow(showsDivider: sync.showsCloudRetention) {
            SettingRow(title: tr("存储位置"), subtitle: sync.provider.settingsTitle) {
              Button(tr("同步设置")) {
                isPresented = false
                model.settings.panelTab = .settingsSync
              }
              .buttonStyle(DSButtonStyle(kind: .secondary))
            }
          }
        }
      }
    }
    .padding(DS.Space.s4)
    .frame(width: 420)
    .background(DS.Palette.background)
    .appLanguageEnvironment()
  }

  private func cloudRetentionRow(_ sync: ActivitySyncController) -> some View {
    SettingRow(title: tr("云端活动保留期"), subtitle: sync.cloudRetentionError) {
      if let selection = sync.cloudRetentionSelection {
        Picker(
          tr("云端活动保留期"),
          selection: Binding(
            get: { selection },
            set: { newValue in
              guard let change = sync.cloudRetentionChange(to: newValue) else { return }
              if newValue.includes(selection) {
                sync.applyCloudRetention(change)
              } else {
                pendingRetention = change
                isConfirmingRetention = true
              }
            })
        ) {
          Text(tr("永久保留")).tag(ActivityRetention.forever)
          Text(tr("90 天")).tag(ActivityRetention.ninetyDays)
          Text(tr("30 天")).tag(ActivityRetention.thirtyDays)
        }
        .labelsHidden()
        .fixedSize()
        .disabled(!sync.canChangeCloudRetention)
      } else {
        Button(tr("立即同步")) { sync.syncNow() }
          .buttonStyle(DSButtonStyle(kind: .secondary))
          .disabled(!sync.active || sync.syncing)
      }
    }
  }
}
