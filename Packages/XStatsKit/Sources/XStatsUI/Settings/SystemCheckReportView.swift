// SPDX-License-Identifier: AGPL-3.0-or-later

import Localization
import SwiftUI

struct SystemCheckReportView: View {
  @Environment(AppModel.self) private var model
  @State private var saveFailed = false
  @State private var isSaving = false

  var body: some View {
    let check = model.systemCheck
    VStack(alignment: .leading, spacing: DS.Space.s3) {
      HStack(spacing: DS.Space.s2) {
        if check.isChecking {
          ProgressView().controlSize(.small)
          Text(tr("正在检查…")).dsFont(.sm)
          Spacer()
          Button(tr("取消")) { check.cancel() }
        } else {
          Button {
            saveFailed = false
            check.start(report: SystemCheckReport.liveProbe(model: model))
          } label: {
            Label(tr("生成体检报告"), systemImage: "doc.text.magnifyingglass")
          }
          Spacer()
        }
      }
      if let markdown = check.reportMarkdown {
        Text(verbatim: markdown)
          .font(.system(.callout, design: .monospaced))
          .textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
        HStack(spacing: DS.Space.s2) {
          Spacer()
          ShareLink(item: markdown) { Label(tr("分享"), systemImage: "square.and.arrow.up") }
          Button(tr("保存…")) {
            isSaving = true
            saveFailed = false
            Task {
              defer { isSaving = false }
              do {
                try await DiagnosticsExporter.saveReport(markdown)
              } catch {
                saveFailed = true
                Log.app.error("System report save failed")
              }
            }
          }
        }
      }
      if let error = check.reportError {
        InfoBanner(icon: "exclamationmark.triangle.fill", text: error, tone: .error)
      } else if saveFailed {
        InfoBanner(icon: "exclamationmark.triangle.fill", text: tr("无法保存报告"), tone: .error)
      }
    }
    .buttonStyle(DSButtonStyle(kind: .secondary))
    .disabled(isSaving)
    .onDisappear { check.cancel() }
  }
}
