// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI

struct WellnessPage: View {
  var body: some View {
    PageScroll {
      WellnessHealthCard()
      WellnessTodayCard()
      RestOptionsContent(forBreaks: true)
    }
  }
}
