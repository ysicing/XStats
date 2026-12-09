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
        Button(
          model.library.targets.isEmpty ? tr("配置图床…") : tr("图床设置…"),
          action: model.showTargetSettings
        )
        .fixedSize()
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
      if !model.library.history.isEmpty {
        if compact { Divider() }
        Text(tr("按住 ⌥ 复制备用格式")).font(.caption).foregroundStyle(.secondary)
      }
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
              Button(tr("复制链接"), systemImage: "doc.on.doc") {
                model.copy(record, useAlternate: NSEvent.modifierFlags.contains(.option))
              }
              .help(tr("按住 ⌥ 复制备用格式"))
              .contextMenu {
                Button(record.primaryFormat.title) { model.copy(record, useAlternate: false) }
                Button(record.alternateFormat.title) { model.copy(record, useAlternate: true) }
              }
            }.padding(.vertical, 6)
          }
        }
      }
      .frame(
        minHeight: compact ? min(CGFloat(model.library.history.count) * 45, 180) : 70,
        maxHeight: compact ? 190 : .infinity)
    }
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

struct ImageUploadTargetSettingsView: View {
  let library: ImageUploadLibrary
  @State private var selected: UUID?
  @State private var baseline: ImageUploadTarget?
  @State private var draft = ImageUploadTarget(provider: .s3Compatible)
  @State private var credentials = ImageUploadCredentials()
  @State private var storedCredentials: ImageUploadCredentials?
  @State private var showCredentials = false
  @State private var confirmRemove = false
  @State private var needsTargetReload = false
  @State private var error: String?

  var body: some View {
    targetSettings
      .onAppear {
        if selected == nil, let target = library.selected ?? library.targets.first {
          select(target.id)
        }
      }
  }

  private var targetSettings: some View {
    HStack(spacing: 0) {
      VStack(spacing: 0) {
        List(selection: Binding(get: { selected }, set: select)) {
          ForEach(library.targets) { target in
            Text(target.name).lineLimit(1).tag(target.id)
          }
        }
        Divider()
        HStack {
          Button {
            select(nil)
          } label: {
            Image(systemName: "plus")
          }.help(tr("添加目标"))
            .accessibilityLabel(tr("添加目标"))
          Button {
            confirmRemove = true
          } label: {
            Image(systemName: "minus")
          }.help(tr("移除目标"))
            .accessibilityLabel(tr("移除目标")).disabled(selected == nil || needsTargetReload)
          Spacer()
        }.buttonStyle(.borderless).padding(10)
      }.frame(minWidth: 136, idealWidth: 165, maxWidth: 185)
      Divider()
      VStack {
        Form {
          Section(tr("服务与访问地址")) {
            Picker(
              tr("服务商"),
              selection: Binding(
                get: { draft.providerPreset },
                set: { provider in
                  if draft.providerPreset == .r2, draft.region == "auto", provider != .r2 {
                    draft.region = ImageUploadTarget().region
                  }
                  draft.provider = provider
                  if !needsTargetReload { error = nil }
                })
            ) {
              ForEach(ImageUploadProvider.allCases, id: \.self) { provider in
                Text(provider.title).tag(provider)
              }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("image-upload-provider")
            TextField(tr("名称"), text: $draft.name)
            TextField(
              draft.providerPreset == .r2 ? tr("S3 API 地址") : tr("上传地址"),
              text: destinationField(\.endpoint),
              prompt: Text(verbatim: draft.providerPreset.endpointExample))
            TextField(tr("存储桶"), text: destinationField(\.bucket))
            TextField(
              draft.transport(credentials: .init()).requiresPublicBaseURL
                ? tr("公开访问地址") : tr("公开访问地址（可选）"),
              text: $draft.publicBaseURL,
              prompt: Text(verbatim: "https://cdn.example.com"))
            if draft.providerPreset == .s3Compatible {
              TextField(tr("签名区域"), text: $draft.region)
            }
            Button(storedCredentials == nil ? tr("配置本机凭据…") : tr("编辑凭据…")) {
              showCredentials = true
            }
            if draft.providerPreset == .minio {
              DisclosureGroup(tr("高级设置")) {
                TextField(tr("签名区域"), text: $draft.region)
              }
            }
          }
          Section(tr("图片处理")) {
            Picker(tr("输出格式"), selection: $draft.processing.format) {
              ForEach(ImageUploadOutputFormat.allCases, id: \.self) { format in
                Text(format == .original ? tr("保持原格式") : format.rawValue.uppercased())
                  .tag(format).disabled(!format.isAvailable)
              }
            }
            if draft.processing.format.supportsQuality {
              LabeledContent(tr("质量")) {
                Slider(value: $draft.processing.quality, in: 0.1...1, step: 0.01)
                  .accessibilityLabel(tr("质量"))
                Text(draft.processing.quality.formatted(.percent.locale(L10n.locale)))
                  .monospacedDigit()
              }
            }
            Toggle(tr("移除位置和拍摄信息"), isOn: $draft.processing.removesCaptureMetadata)
          }
          Section(tr("对象与链接")) {
            TextField(tr("上传目录"), text: $draft.directory, prompt: Text("screenshots/"))
            TextField(tr("文件名模板"), text: $draft.filenameTemplate)
              .help("{shortid} · {timestamp} · {md5}")
            TextField(tr("CDN 后缀"), text: $draft.cdnSuffix, prompt: Text("?width=960"))
            Picker(tr("链接格式"), selection: $draft.primaryLink) { linkStyles }
            Picker(tr("备用链接格式"), selection: $draft.alternateLink) { linkStyles }
            TextField(tr("链接模板"), text: $draft.linkTemplate)
              .disabled(draft.primaryLink != .custom && draft.alternateLink != .custom)
            if let url = try? draft.exampleLink() {
              LabeledContent(tr("复制链接预览")) {
                Text(draft.primaryLink.render(url, template: draft.linkTemplate))
                  .font(.caption).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
              }
            }
          }
        }.formStyle(.grouped)
        HStack {
          if let error {
            Text(error).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: 8)
          if needsTargetReload {
            Button(tr("重新载入")) { select(selected) }
          }
          Button(tr("保存"), action: save).keyboardShortcut(.defaultAction)
            .disabled(needsTargetReload)
        }.padding([.horizontal, .bottom], 12)
      }
    }
    .sheet(isPresented: $showCredentials) {
      VStack(alignment: .leading, spacing: 12) {
        Text(tr("本机凭据")).font(.headline)
        Form {
          TextField("Access Key ID", text: $credentials.accessKey)
          SecureField("Secret Access Key", text: $credentials.secretKey)
          SecureField(tr("会话令牌（可选）"), text: $credentials.sessionToken)
        }
        HStack {
          Spacer()
          Button(tr("完成")) { showCredentials = false }.keyboardShortcut(.defaultAction)
        }
      }.padding(20).frame(width: 420)
    }
    .confirmationDialog(tr("移除上传目标？"), isPresented: $confirmRemove) {
      Button(tr("移除目标"), role: .destructive) {
        guard let baseline else { return }
        do {
          try library.remove(baseline)
          select(library.selected?.id ?? library.targets.first?.id)
        } catch { showError(error) }
      }
    }
  }

  private var linkStyles: some View {
    ForEach(ImageUploadLinkFormat.allCases, id: \.self) { format in
      Text(format.title).tag(format)
    }
  }

  private func select(_ id: UUID?) {
    baseline = library.targets.first { $0.id == id }
    selected = baseline?.id
    draft = baseline ?? ImageUploadTarget(provider: .s3Compatible)
    storedCredentials = try? ImageUploadCredentials.load(for: draft)
    credentials = storedCredentials ?? ImageUploadCredentials()
    needsTargetReload = false
    error = nil
  }

  private func destinationField(
    _ field: WritableKeyPath<ImageUploadTarget, String>
  ) -> Binding<String> {
    Binding(
      get: { draft[keyPath: field] },
      set: { value in
        guard draft[keyPath: field] != value else { return }
        draft.provider = draft.providerPreset
        draft[keyPath: field] = value
        // 地址即使改回原值，也要丢弃这次编辑前的草稿凭据。
        storedCredentials = nil
        credentials = ImageUploadCredentials()
      })
  }

  private func save() {
    do {
      let editedCredentials =
        credentials == (storedCredentials ?? ImageUploadCredentials()) ? nil : credentials
      try library.save(draft, baseline: baseline, credentials: editedCredentials)
      select(draft.id)
    } catch { showError(error) }
  }

  private func showError(_ error: Error) {
    needsTargetReload = (error as? S3ImageUpload.Failure) == .targetChanged
    self.error = error.localizedDescription
  }
}
