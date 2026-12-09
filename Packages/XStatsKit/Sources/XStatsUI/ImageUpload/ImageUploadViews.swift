// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import SwiftUI
import UniformTypeIdentifiers

struct ImageUploadView: View {
  let model: ImageUploadWindow
  let compact: Bool
  @Environment(\.locale) private var locale
  @State private var dragging = false

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      HStack {
        if compact { Text(tr("图片上传")).font(.headline) }
        Spacer(minLength: 0)
        if !model.library.targets.isEmpty {
          Picker(tr("上传目标"), selection: targetSelection) {
            Text(tr("上传目标")).tag(nil as UUID?).disabled(true)
            ForEach(model.library.targets) { target in
              Text(target.name).tag(Optional(target.id))
            }
          }.labelsHidden()
        }
        Button(tr("图床设置…"), action: model.showTargetSettings).fixedSize()
      }
      uploadArea
      if let name = model.pendingName {
        HStack {
          Label(name, systemImage: "photo").lineLimit(1)
          Spacer()
          Button(tr("取消"), action: model.discardDraft)
          Button(tr("上传"), action: model.uploadDraft).buttonStyle(.borderedProminent)
        }
      }
      if let name = model.currentName { transfer(name) }
      if let error = model.error {
        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      if !model.library.history.isEmpty { history }
      if !compact { Spacer(minLength: 0) }
    }
    .padding(compact ? 14 : 20)
    .frame(width: compact ? 365 : nil)
  }

  private var targetSelection: Binding<UUID?> {
    Binding(
      get: { model.library.selected?.id },
      set: { id in
        model.library.changePreferences { $0.targetID = id }
      })
  }

  private var uploadArea: some View {
    VStack(spacing: 9) {
      Image(systemName: "icloud.and.arrow.up").font(.title2).foregroundStyle(Color.accentColor)
        .accessibilityHidden(true)
      Text(tr("拖入图片以上传")).font(.headline)
      HStack {
        Button(tr("选取图片…"), action: model.chooseFiles).buttonStyle(.borderedProminent)
        Button(tr("粘贴图片"), action: model.paste)
      }
    }
    .frame(maxWidth: .infinity, minHeight: compact ? 106 : 126)
    .background(Color.accentColor.opacity(dragging ? 0.13 : 0.045), in: .rect(cornerRadius: 9))
    .overlay {
      RoundedRectangle(cornerRadius: 9).strokeBorder(
        Color.accentColor.opacity(0.45), style: StrokeStyle(dash: [5, 4])
      )
      .allowsHitTesting(false)
    }
    .dropDestination(for: URL.self) { urls, _ in
      let files = urls.filter(\.isFileURL)
      guard !files.isEmpty else { return false }
      model.enqueue(files.map { .file($0) })
      return true
    } isTargeted: {
      dragging = $0
    }
  }

  private func transfer(_ name: String) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack {
        Text(name).lineLimit(1).truncationMode(.middle)
        Spacer()
        if model.waitingCount > 0 {
          Text(tr("另有 \(model.waitingCount) 项等待上传")).font(.caption).foregroundStyle(.secondary)
        }
        if model.canRetry {
          Button(tr("重试"), action: model.retry)
          Button(tr("跳过"), action: model.skip)
        } else {
          Button(tr("取消"), action: model.skip)
        }
      }
      if let progress = model.progress {
        ProgressView(value: progress) {
          Text(tr("正在上传"))
        } currentValueLabel: {
          Text(progress.formatted(.percent.locale(locale))).monospacedDigit()
        }
      } else if model.busy {
        ProgressView().controlSize(.small).accessibilityLabel(tr("正在处理图片"))
      }
    }
  }

  private var history: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(tr("最近上传")).font(.headline)
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(model.library.history) { record in
            Divider()
            HStack(spacing: 8) {
              Group {
                if let thumbnail = record.thumbnail, let image = NSImage(data: thumbnail) {
                  Image(nsImage: image).resizable().scaledToFill()
                } else {
                  Image(systemName: "photo").frame(maxWidth: .infinity, maxHeight: .infinity)
                    .foregroundStyle(.secondary)
                }
              }
              .frame(width: 40, height: 32)
              .background(.quaternary)
              .clipShape(.rect(cornerRadius: 5))
              .accessibilityHidden(true)
              VStack(alignment: .leading, spacing: 2) {
                Text(record.name).lineLimit(1).truncationMode(.middle)
                if model.lastCopied == record.id {
                  Text(tr("链接已复制")).font(.caption).foregroundStyle(.secondary)
                } else if !record.targetName.isEmpty {
                  Text(record.targetName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
              }
              Spacer(minLength: 6)
              HStack(spacing: 4) {
                ForEach(ImageUploadLinkFormat.historyFormats, id: \.self) { format in
                  copyButton(format, record: record)
                }
              }
              .controlSize(.small)
              .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.vertical, 6)
            .contextMenu {
              Button(record.primaryFormat.title) {
                model.copy(record, format: record.primaryFormat)
              }
              if record.alternateFormat != record.primaryFormat {
                Button(record.alternateFormat.title) {
                  model.copy(record, format: record.alternateFormat)
                }
              }
            }
          }
        }
      }
      .frame(
        minHeight: compact ? min(CGFloat(model.library.history.count) * 45, 180) : 70,
        maxHeight: compact ? 190 : .infinity)
    }
  }

  private func copyButton(_ format: ImageUploadLinkFormat, record: ImageUploadRecord) -> some View {
    let label = tr("复制为 \(format.title)")
    return Button {
      model.copy(record, format: format)
    } label: {
      Group {
        switch format {
        case .url: Image(systemName: "link")
        case .html: Image(systemName: "chevron.left.forwardslash.chevron.right")
        case .markdown: Text(verbatim: "MD").monospaced()
        case .bbcode: Text(verbatim: "[BB]").monospaced()
        case .custom: Text(format.title)
        }
      }
      .font(.caption.weight(.semibold))
      .frame(minWidth: 20)
    }
    .buttonStyle(.bordered)
    .help(label)
    .accessibilityLabel(label)
  }
}

struct ImageUploadEntrySettingsView: View {
  let library: ImageUploadLibrary
  let openShortcuts: () -> Void
  let openSyncSettings: () -> Void
  @Environment(\.openURL) private var openURL

  var body: some View {
    Form {
      Section(tr("上传入口")) {
        Toggle(
          tr("显示菜单栏上传入口"),
          isOn: Binding(
            get: { library.preferences.showMenuBar },
            set: { value in library.changePreferences { $0.showMenuBar = value } }))
        Toggle(
          tr("显示访达右键上传"),
          isOn: Binding(
            get: { library.preferences.showFinderAction },
            set: { value in library.changePreferences { $0.showFinderAction = value } }))
        LabeledContent(tr("全局快捷键")) {
          Button(tr("打开快捷键设置"), action: openShortcuts)
        }
        LabeledContent(tr("系统分享")) {
          Button(tr("打开系统设置")) {
            let pane: String
            if #available(macOS 15, *) {
              pane = "com.apple.LoginItems-Settings.extension"
            } else {
              pane = "com.apple.ExtensionsPreferences"
            }
            if let url = URL(string: "x-apple.systempreferences:\(pane)") { openURL(url) }
          }
        }
      }
      Section(tr("同步")) {
        LabeledContent(tr("iCloud 同步")) {
          Button(tr("打开同步设置"), action: openSyncSettings)
        }
      }
    }
    .formStyle(.grouped)
  }
}
