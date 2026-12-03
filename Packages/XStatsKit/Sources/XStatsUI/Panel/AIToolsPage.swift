// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Cleaner
import Localization
import Metrics
import SwiftUI

struct AIToolsPage: View {
  @Environment(AppModel.self) private var model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isSnapshot) private var isSnapshot
  @State private var expandedToolIDs: Set<AIAgentTool.ID> = []
  let search: String

  private var controller: AICleanupController { model.aiTools }
  private var canScan: Bool {
    !isSnapshot && model.isMainWindowVisible && !controller.isPaused
  }

  var body: some View {
    PageScroll {
      if let message = controller.message {
        InfoBanner(
          icon: "exclamationmark.triangle", text: message, tone: .warning)
      }
      if let scan = controller.scan {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let tools = scan.tools.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
        if scan.incomplete {
          Label(
            tr("部分位置未完整扫描，数量与大小仅包含已确认的项目。"),
            systemImage: "exclamationmark.circle"
          )
          .dsFont(.xs)
          .foregroundStyle(DS.Palette.textSecondary)
        }
        if tools.isEmpty {
          ContentUnavailableView(
            scan.tools.isEmpty ? tr("未发现已安装的 AI 工具") : tr("没有匹配的项目"),
            systemImage: scan.tools.isEmpty ? "terminal" : "magnifyingglass")
        } else {
          HStack(spacing: DS.Space.s2) {
            Text(tr("已安装工具"))
            Text(verbatim: tools.count.formatted(.number.locale(L10n.locale))).monospacedDigit()
          }
          .dsFont(.xs)
          .foregroundStyle(DS.Palette.textSecondary)
          VStack(spacing: 0) {
            MainActorForEach(Array(tools.enumerated()), id: \.element.id) { index, tool in
              if index > 0 { HairlineDivider().padding(.leading, DS.Space.s4) }
              toolRow(tool)
            }
          }
          .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.lg))
        }
      } else if controller.isBusy {
        ProgressView(tr("扫描中"))
          .frame(maxWidth: .infinity, minHeight: 156)
      }
    }
    .onChange(of: canScan, initial: true) { _, allowed in
      if allowed { controller.loadIfNeeded() } else { controller.cancel() }
    }
    .onDisappear { controller.cancel() }
  }

  private func toolRow(_ tool: AIAgentTool) -> some View {
    let isExpanded = expandedToolIDs.contains(tool.id)
    return VStack(alignment: .leading, spacing: 0) {
      Button {
        withAnimation(reduceMotion ? nil : DS.Motion.quick) {
          if expandedToolIDs.remove(tool.id) == nil {
            expandedToolIDs.insert(tool.id)
          }
        }
      } label: {
        HStack(spacing: DS.Space.s3) {
          toolIcon(tool)
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
          Text(verbatim: tool.name).dsFont(.sm, weight: .semibold)
          Spacer(minLength: 0)
          Text(verbatim: tool.bytes.map { Format.bytes($0, base: .decimal) } ?? tr("未完整统计"))
            .dsFont(.sm, weight: .medium).monospacedDigit()
            .foregroundStyle(tool.bytes == nil ? DS.Palette.textSecondary : DS.Palette.textPrimary)
            .fixedSize(horizontal: true, vertical: false)
          Image(systemName: isExpanded ? "chevron.down" : "chevron.forward")
            .font(.system(size: DS.TextSize.xs.rawValue, weight: .semibold))
            .foregroundStyle(DS.Palette.textSecondary)
            .frame(width: DS.Size.iconStandalone)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, DS.Space.s4)
        .padding(.vertical, DS.Space.s2)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityValue(isExpanded ? tr("已展开") : tr("已收起"))

      if isExpanded {
        VStack(alignment: .leading, spacing: DS.Space.s2) {
          if let application = tool.applicationURL { location(application, icon: "app") }
          if let executable = tool.executable { location(executable, icon: "terminal") }
          if tool.dataDirectories.isEmpty {
            Text(tr("尚未发现关联数据目录"))
              .dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
          }
          MainActorForEach(tool.dataDirectories, id: \.path) { url in
            location(url, icon: "folder")
          }
        }
        .padding(.leading, DS.Space.s4 + 32 + DS.Space.s3)
        .padding(.trailing, DS.Space.s4)
        .padding(.bottom, DS.Space.s3)
      }
    }
  }

  private func location(_ url: URL, icon: String) -> some View {
    HStack(alignment: .top, spacing: DS.Space.s2) {
      Image(systemName: icon)
        .foregroundStyle(DS.Palette.textTertiary)
        .frame(width: 16)
        .accessibilityHidden(true)
      Text(verbatim: (url.path as NSString).abbreviatingWithTildeInPath)
        .textSelection(.enabled)
        .foregroundStyle(DS.Palette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.layoutDirection, .leftToRight)
      Button {
        NSWorkspace.shared.activateFileViewerSelecting([url])
      } label: {
        Image(systemName: "arrow.up.forward.square")
      }
      .buttonStyle(.borderless)
      .help(tr("在访达中显示"))
      .accessibilityLabel(tr("在访达中显示"))
    }
    .dsFont(.xs)
  }

  @ViewBuilder private func toolIcon(_ tool: AIAgentTool) -> some View {
    if let applicationURL = tool.applicationURL, !isSnapshot {
      AppIconCache.shared.image(bundlePath: applicationURL.path)
        .resizable().scaledToFit().frame(width: 32, height: 32)
    } else if let name = tool.id == "codebuddy"
      ? "tool-codebuddy" : AIServiceBrand.logoName(tool.id == "vscode" ? "copilot" : tool.id),
      let logo = LogoCache.shared.image(
        named: name, template: ["codex", "grok", "vscode"].contains(tool.id))
    {
      Image(nsImage: logo).resizable().scaledToFit()
        .foregroundStyle(DS.Palette.textPrimary)
        .frame(width: 22, height: 22)
        .frame(width: 32, height: 32)
        .background(DS.Palette.background, in: RoundedRectangle(cornerRadius: DS.Radius.md))
    } else {
      Image(systemName: "terminal")
        .font(.system(size: 16, weight: .medium))
        .foregroundStyle(DS.Palette.textSecondary)
        .frame(width: 32, height: 32)
        .background(DS.Palette.background, in: RoundedRectangle(cornerRadius: DS.Radius.md))
    }
  }
}
