// Copyright (c) 2026 GiantAccel, LLC
// XStats modifications Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later AND MIT
// See LICENSE, LICENSING.md and LICENSES/OpenStats-MIT.txt.

import Cleaner
import Localization
import Metrics
import SwiftUI

struct UninstallOutcomeBanner: View {
  let uninstaller: UninstallerController
  var language: AppLanguage = L10n.language

  var body: some View {
    if let outcome = uninstaller.outcome {
      if let url = uninstaller.permissionRecoveryURL {
        HStack(alignment: .top, spacing: DS.Space.s3) {
          Image(systemName: "exclamationmark.triangle")
            .dsFont(.sm, weight: .semibold)
            .foregroundStyle(DS.Palette.error)
            .frame(width: DS.Size.iconInline)
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: DS.Space.s2) {
            Text(L10n.translate("权限不足，无法完成卸载", language: language))
              .dsFont(.sm, weight: .semibold)
              .foregroundStyle(DS.Palette.textPrimary)
            Text(L10n.translate("请在访达中移到废纸篓，按提示输入管理员密码。", language: language))
              .dsFont(.sm)
              .foregroundStyle(DS.Palette.textSecondary)
              .fixedSize(horizontal: false, vertical: true)
            Button(L10n.translate("打开访达", language: language)) {
              NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .disabled(uninstaller.isRemoving)
            DisclosureGroup(L10n.translate("错误详情", language: language)) {
              Text(verbatim: outcome.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .dsFont(.xs)
            .foregroundStyle(DS.Palette.textSecondary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(DS.Space.s3)
        .background(
          DS.Palette.error.opacity(0.08), in: RoundedRectangle(cornerRadius: DS.Radius.md))
      } else {
        InfoBanner(
          icon: outcome.isError ? "exclamationmark.triangle" : "checkmark.circle",
          text: outcome.text, tone: outcome.isError ? .error : .success)
      }
    }
  }
}

struct UninstallConfirmationSheet: View {
  let app: InstalledApp
  let uninstaller: UninstallerController

  var body: some View {
    let selectedCount = uninstaller.chosen.count.formatted(.number.locale(L10n.locale))
    VStack(alignment: .leading, spacing: DS.Space.s4) {
      HStack(alignment: .top, spacing: DS.Space.s3) {
        AppIconCache.shared.image(bundlePath: app.url.path)
          .resizable()
          .frame(width: DS.Space.s8, height: DS.Space.s8)
        Text(
          uninstaller.includesApplication ? tr("将“\(app.name)”移到废纸篓？") : tr("清理“\(app.name)”的残留？")
        )
        .dsFont(.lg, weight: .semibold)
        .foregroundStyle(DS.Palette.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      }

      VStack(alignment: .leading, spacing: DS.Space.s3) {
        Text(
          uninstaller.includesApplication
            ? tr(
              "包含应用及所选残留，共 \(selectedCount) 项（\(Format.bytes(uninstaller.chosenSize, base: .decimal))）。"
            )
            : tr(
              "所选残留共 \(selectedCount) 项（\(Format.bytes(uninstaller.chosenSize, base: .decimal))）。")
        )
        .dsFont(.sm)
        .foregroundStyle(DS.Palette.textPrimary)
        Text(tr("可在废纸篓中恢复。清空废纸篓后才会释放空间。"))
          .dsFont(.sm)
          .foregroundStyle(DS.Palette.textSecondary)
        if uninstaller.installationCheckIncomplete {
          Text(tr("无法完整检查应用安装位置；为避免影响其他副本，本次保留共用数据。"))
            .dsFont(.sm).foregroundStyle(DS.Palette.warning)
        } else if !uninstaller.otherInstalledCopies.isEmpty {
          Text(tr("检测到相同应用的其他安装副本；本次只移除所选应用，共用的数据会保留。"))
            .dsFont(.sm).foregroundStyle(DS.Palette.textSecondary)
        } else if uninstaller.scanIncomplete {
          Text(tr("部分位置未能读取，可能仍有残留。仅移除已确认的项目。"))
            .dsFont(.sm).foregroundStyle(DS.Palette.warning)
        }
      }
      .fixedSize(horizontal: false, vertical: true)

      HStack(spacing: DS.Space.s2) {
        Spacer()
        Button(tr("取消")) { uninstaller.cancelUninstall() }
          .buttonStyle(.bordered)
          .keyboardShortcut(.cancelAction)
        Button(tr("移到废纸篓"), role: .destructive) { uninstaller.confirmUninstall() }
          .buttonStyle(.borderedProminent)
          .tint(DS.Palette.error)
      }
      .controlSize(.large)
      .buttonBorderShape(.capsule)
      .dsFont(.sm, weight: .medium)
    }
    .padding(DS.Space.s6)
    .frame(width: 440)
    .background(DS.Palette.background)
    .appLanguageEnvironment()
  }
}

struct AppDetailCard: View {
  @Environment(AppModel.self) private var model
  let app: InstalledApp
  let confirm: () -> Void

  private var scanStatus: String {
    let uninstaller = model.uninstaller
    switch uninstaller.scanStage {
    case .identity: return tr("正在核对应用身份…")
    case .installations: return tr("正在核对其他安装副本…")
    case .sizes:
      let completed = uninstaller.leftovers.filter(\.isSizeKnown).count.formatted(
        .number.locale(L10n.locale))
      let total = uninstaller.leftovers.count.formatted(.number.locale(L10n.locale))
      return tr("正在统计大小（\(completed) / \(total)）…")
    case .leftovers, nil: return tr("正在查找残留…")
    }
  }

  var body: some View {
    @Bindable var uninstaller = model.uninstaller
    let running = uninstaller.isRunning(app)
    let selectedSize =
      uninstaller.leftovers.contains { uninstaller.chosen.contains($0.id) && !$0.isSizeKnown }
      ? tr("待统计") : Format.bytes(uninstaller.chosenSize, base: .decimal)

    Card {
      HStack(spacing: DS.Space.s3) {
        AppIconCache.shared.image(bundlePath: app.url.path)
          .resizable()
          .frame(width: DS.Space.s12, height: DS.Space.s12)
        VStack(alignment: .leading, spacing: DS.Space.s1 / 2) {
          Text(verbatim: app.name).dsFont(.lg, weight: .semibold).foregroundStyle(
            DS.Palette.textPrimary)
          Text(
            verbatim: [app.version.map { tr("版本 \($0)") }, app.bundleIdentifier].compactMap { $0 }
              .joined(separator: " · ")
          )
          .dsFont(.xs)
          .foregroundStyle(DS.Palette.textSecondary)
          .lineLimit(1)
        }
        Spacer(minLength: 0)
      }

      if running {
        InfoBanner(
          icon: "exclamationmark.triangle", text: tr("\(app.name) 正在运行，卸载前需要先退出。"), tone: .warning
        ) {
          Button(tr("退出应用")) { uninstaller.quit(app) }
            .buttonStyle(DSButtonStyle(kind: .secondary))
        }
      }

      if uninstaller.installationCheckIncomplete {
        InfoBanner(
          icon: "exclamationmark.triangle", text: tr("无法完整检查应用安装位置；为避免影响其他副本，本次保留共用数据。"),
          tone: .warning)
      } else if !uninstaller.otherInstalledCopies.isEmpty {
        InfoBanner(
          icon: "doc.on.doc", text: tr("检测到相同应用的其他安装副本；本次只移除所选应用，共用的数据会保留。"), tone: .neutral)
      }

      HairlineDivider()
      HStack {
        Text(tr("将移到废纸篓")).dsFont(.sm, weight: .semibold).foregroundStyle(DS.Palette.textPrimary)
        Spacer()
        Text(
          verbatim: uninstaller.isScanning
            ? scanStatus
            : tr(
              "已选 \(uninstaller.chosen.count) 项 · \(selectedSize)"
            )
        )
        .dsFont(.xs)
        .foregroundStyle(DS.Palette.textTertiary)
        .multilineTextAlignment(.trailing)
      }

      ForEach(AppLeftover.Kind.allCases, id: \.self) { kind in
        let items = uninstaller.leftovers.filter { $0.kind == kind }
        if !items.isEmpty {
          VStack(alignment: .leading, spacing: DS.Space.s1) {
            Text(kind.title).dsFont(.xs, weight: .medium).foregroundStyle(DS.Palette.textSecondary)
            ForEach(items) { item in
              HStack(spacing: DS.Space.s2) {
                DSCheckbox(isOn: uninstaller.chosen.contains(item.id)) { uninstaller.toggle(item) }
                  .disabled(item.kind == .application || uninstaller.isRemoving)
                VStack(alignment: .leading, spacing: DS.Space.s1 / 2) {
                  Text(verbatim: (item.url.path as NSString).abbreviatingWithTildeInPath)
                    .dsFont(.xs)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.url.path)
                  if item.requiresReview {
                    Text(tr("可能与其他应用共用，默认保留"))
                      .dsFont(.xs)
                      .foregroundStyle(DS.Palette.textSecondary)
                      .fixedSize(horizontal: false, vertical: true)
                  }
                }
                Spacer(minLength: DS.Space.s2)
                Text(
                  verbatim: item.isSizeKnown ? Format.bytes(item.size, base: .decimal) : tr("待统计")
                )
                .dsFont(.xs)
                .foregroundStyle(DS.Palette.textTertiary)
                .monospacedDigit()
                if item.url.standardizedFileURL.path
                  != uninstaller.permissionRecoveryURL?.standardizedFileURL.path
                {
                  MiniIconButton(systemName: "magnifyingglass", help: tr("在访达中显示")) {
                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                  }
                }
              }
            }
          }
        }
      }

      HairlineDivider()
      HStack(spacing: DS.Space.s3) {
        Spacer()
        Button(
          uninstaller.isRemoving
            ? tr("正在移除…") : uninstaller.includesApplication ? tr("卸载") : tr("清理残留")
        ) { confirm() }
        .buttonStyle(DSButtonStyle(kind: .primary))
        .disabled(running || !uninstaller.canUninstall)
      }
      Text(tr("查找应用数据、辅助组件和沙盒容器；可能共用的数据默认不勾选。所选项目移到废纸篓，应用移除后才清除程序坞图标。"))
        .dsFont(.xs)
        .foregroundStyle(DS.Palette.textTertiary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
