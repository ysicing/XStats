// SPDX-License-Identifier: AGPL-3.0-or-later

import Localization
import SwiftUI

enum RecoveryAction: Hashable {
  case show, enter
}

struct ActivityRecoverySheet: View {
  let controller: ActivitySyncController
  let action: RecoveryAction
  @Environment(\.dismiss) private var dismiss
  @State private var code = ""
  @State private var failure: String?
  @State private var confirm = false

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(tr("同步恢复密钥")).font(.headline)
      Text(tr("在其他 Mac 导入同一恢复密钥，即可读取加密的同步数据。请妥善保存。"))
        .foregroundStyle(.secondary)
      if action == .show {
        Text(verbatim: code).font(.body.monospaced()).textSelection(.enabled)
          .privacySensitive()
      } else {
        SecureField(tr("同步恢复密钥"), text: $code)
      }
      if let failure { Text(verbatim: failure).foregroundStyle(.secondary) }
      HStack {
        Spacer()
        Button(tr("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
        if action == .enter {
          Button(tr("导入恢复密钥")) {
            Task { await importCode() }
          }
          .disabled(code.isEmpty || controller.changingKey)
          .keyboardShortcut(.defaultAction)
        }
      }
    }
    .padding(20)
    .frame(idealWidth: 460)
    .task {
      if action == .show {
        do { code = try await controller.recoveryCode() } catch {
          failure = tr("无法读取或保存活动密钥，请检查钥匙串")
        }
      }
    }
    .alert(tr("替换这台 Mac 的同步密钥？"), isPresented: $confirm) {
      Button(tr("取消"), role: .cancel) {}
      Button(tr("替换密钥"), role: .destructive) {
        Task { await importCode(confirmExisting: true) }
      }
    } message: {
      Text(tr("请先保存原恢复密钥，以便日后读取使用原密钥加密的云端记录。"))
    }
  }

  private func importCode(confirmExisting: Bool = false) async {
    do {
      try await controller.importRecoveryCode(code, confirmExisting: confirmExisting)
      dismiss()
    } catch ActivityKeys.Failure.replacementRequired {
      failure = nil
      confirm = true
    } catch ActivityKeys.Failure.invalidRecoveryCode {
      failure = tr("恢复密钥格式无效")
    } catch ActivityKeys.Failure.sharedKeyUnavailable {
      failure = tr("这台 Mac 的同步密钥已切换，但未能更新 iCloud 钥匙串。其他 Mac 需手动导入同一恢复密钥。")
    } catch {
      failure = tr("无法读取或保存活动密钥，请检查钥匙串")
    }
  }
}
