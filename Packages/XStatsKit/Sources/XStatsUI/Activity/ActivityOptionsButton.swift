// SPDX-License-Identifier: AGPL-3.0-or-later

import Localization
import SwiftUI

struct ActivityOptionsButton: View {
  @Environment(AppModel.self) private var model
  @State private var isPresented = false

  var body: some View {
    Button(tr("设置")) { isPresented = true }
      .buttonStyle(DSButtonStyle(kind: .secondary))
      .accessibilityLabel(tr("设置 · \(PanelTab.activity.title)"))
      .popover(isPresented: $isPresented, arrowEdge: .top) {
        options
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
          GroupRow(showsDivider: false) {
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
}
