// SPDX-License-Identifier: AGPL-3.0-or-later

import Localization
import SwiftUI

struct WellnessPage: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var wellness = model.wellness
    PageScroll {
      WellnessHealthCard()
      WellnessTodayCard()
      RestOptionsContent(forBreaks: true)
    }
    .alert(tr("无法关闭显示器"), isPresented: $wellness.displaySleepFailed) {
      Button(tr("完成"), role: .cancel) {}
    } message: {
      Text(tr("休息计时仍会继续，请稍后重试。"))
    }
  }
}
