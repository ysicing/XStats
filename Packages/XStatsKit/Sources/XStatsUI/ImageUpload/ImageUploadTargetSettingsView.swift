// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import SwiftUI

struct ImageUploadTargetSettingsView: View {
  @Bindable var settings: ImageUploadTargetSettings

  var body: some View {
    Group {
      if let editor = settings.editor {
        ImageUploadTargetForm(settings: settings, editor: editor)
      } else {
        ImageUploadTargetList(settings: settings)
      }
    }
    .alert(
      tr("放弃未保存的更改？"),
      isPresented: Binding(
        get: { settings.pendingDiscard != nil },
        set: { if !$0 { settings.pendingDiscard = nil } }),
      presenting: settings.pendingDiscard
    ) { action in
      Button(tr("放弃更改"), role: .destructive) { settings.discard(action) }
      Button(tr("继续编辑"), role: .cancel) {}
    }
  }
}

private struct ImageUploadTargetList: View {
  let settings: ImageUploadTargetSettings
  @FocusState private var focusedTarget: UUID?
  @State private var missingCredentials: Set<UUID> = []

  var body: some View {
    let targets = settings.library.targets
    let ids = targets.map(\.id)
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(tr("图床设置")).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
        Spacer(minLength: 12)
        Button(action: settings.add) {
          Label(tr("添加图床…"), systemImage: "plus")
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("image-upload-target-add")
      }
      .padding(.horizontal, 24)

      if targets.isEmpty {
        Text(tr("尚无图床"))
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollViewReader { scroll in
          ScrollView {
            VStack(spacing: 0) {
              ForEach(targets) { target in
                if target.id != ids.first { Divider().padding(.horizontal, 14) }
                row(target).id(target.id)
              }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 11))
            .overlay {
              RoundedRectangle(cornerRadius: 11).strokeBorder(.quaternary, lineWidth: 1)
                .allowsHitTesting(false)
            }
            .padding(.horizontal, 24)
          }
          .onAppear {
            if let target = settings.returningTo, ids.contains(target) {
              scroll.scrollTo(target, anchor: .center)
              focusedTarget = target
            }
          }
        }
      }
    }
    .padding(.vertical, 20)
    .task(id: targets) {
      let missing = await Self.missingCredentials(for: targets)
      if !Task.isCancelled { missingCredentials = missing }
    }
  }

  private func row(_ target: ImageUploadTarget) -> some View {
    Button {
      settings.edit(target)
    } label: {
      HStack(spacing: 12) {
        Image(systemName: "externaldrive")
          .font(.system(size: 18, weight: .medium)).foregroundStyle(.tint)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(target.name).fontWeight(.semibold).lineLimit(1)
          Text(target.providerPreset.title).font(.callout)
            .foregroundStyle(.secondary)
        }
        Spacer(minLength: 12)
        VStack(alignment: .trailing, spacing: 4) {
          if settings.library.preferences.targetID == target.id {
            Text(tr("当前图床"))
          }
          if missingCredentials.contains(target.id) {
            Text(tr("待配置本机凭据"))
          }
        }
        .font(.callout).foregroundStyle(.secondary)
        Image(systemName: "chevron.forward")
          .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, 15)
      .padding(.vertical, 12)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .focused($focusedTarget, equals: target.id)
  }

  @concurrent private static func missingCredentials(for targets: [ImageUploadTarget]) async
    -> Set<UUID>
  {
    var missing: Set<UUID> = []
    for target in targets {
      guard !Task.isCancelled else { break }
      if ImageUploadCredentials.isMissing(for: target) { missing.insert(target.id) }
    }
    return missing
  }
}

private struct ImageUploadTargetForm: View {
  let settings: ImageUploadTargetSettings
  @Bindable var editor: ImageUploadTargetSettings.Editor
  @State private var showCredentials = false
  @State private var confirmRemove = false
  @State private var showProcessingOptions = false
  @State private var showLinkOptions = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(editor.baseline == nil ? tr("添加图床") : tr("编辑图床"))
        .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
        .padding([.horizontal, .top], 24)
      Form {
        Section {
          Picker(
            tr("服务商"),
            selection: Binding(
              get: { editor.draft.providerPreset }, set: editor.changeProvider)
          ) {
            ForEach(ImageUploadProvider.allCases, id: \.self) { provider in
              Text(provider.title).tag(provider)
            }
          }
          .pickerStyle(.menu)
          .accessibilityIdentifier("image-upload-provider")
          TextField(tr("名称"), text: $editor.draft.name)
          TextField(
            editor.draft.providerPreset == .r2 ? tr("S3 API 地址") : tr("上传地址"),
            text: destinationField(\.endpoint),
            prompt: Text(verbatim: editor.draft.providerPreset.endpointExample))
          TextField(tr("存储桶"), text: destinationField(\.bucket))
          if editor.draft.providerPreset != .r2 {
            TextField(
              tr("签名区域（可选）"), text: $editor.draft.region,
              prompt: Text(verbatim: ImageUploadProvider.defaultSigningRegion))
          }
          TextField(
            editor.draft.transport(credentials: .init()).requiresPublicBaseURL
              ? tr("公开访问地址") : tr("公开访问地址（可选）"),
            text: $editor.draft.publicBaseURL,
            prompt: Text(verbatim: "https://cdn.example.com"))
          LabeledContent(tr("本机凭据")) {
            Button(editor.credentials.isEmpty ? tr("配置凭据…") : tr("编辑凭据…")) {
              showCredentials = true
            }
          }
        }
        Section {
          DisclosureGroup(tr("图片处理"), isExpanded: $showProcessingOptions) {
            if showProcessingOptions { processingOptions }
          }
        }
        Section {
          DisclosureGroup(tr("对象与链接"), isExpanded: $showLinkOptions) {
            if showLinkOptions { linkOptions }
          }
        }
      }
      .formStyle(.grouped)
      VStack(alignment: .leading, spacing: 8) {
        if let error = editor.error {
          Text(error.localizedDescription)
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        HStack {
          if editor.baseline != nil {
            Button(tr("移除图床…"), role: .destructive) { confirmRemove = true }
              .disabled(editor.needsReload)
          }
          Spacer(minLength: 12)
          if editor.needsReload {
            Button(tr("重新载入"), action: settings.reload)
          }
          Button(tr("取消"), action: settings.cancel).keyboardShortcut(.cancelAction)
          Button(tr("保存"), action: settings.save).keyboardShortcut(.defaultAction)
            .disabled(editor.needsReload)
        }
      }
      .padding(.horizontal, 24)
      .padding(.bottom, 16)
    }
    .sheet(isPresented: $showCredentials) {
      VStack(alignment: .leading, spacing: 12) {
        Text(tr("本机凭据")).font(.headline)
        Form {
          TextField("Access Key ID", text: $editor.credentials.accessKey)
          SecureField("Secret Access Key", text: $editor.credentials.secretKey)
          SecureField(tr("会话令牌（可选）"), text: $editor.credentials.sessionToken)
        }
        HStack {
          Spacer()
          Button(tr("完成")) { showCredentials = false }.keyboardShortcut(.defaultAction)
        }
      }.padding(20).frame(width: 420)
    }
    .confirmationDialog(tr("移除上传目标？"), isPresented: $confirmRemove) {
      Button(tr("移除目标"), role: .destructive, action: settings.remove)
    }
  }

  @ViewBuilder private var processingOptions: some View {
    Picker(tr("输出格式"), selection: $editor.draft.processing.format) {
      ForEach(ImageUploadOutputFormat.allCases, id: \.self) { format in
        Text(format == .original ? tr("保持原格式") : format.rawValue.uppercased())
          .tag(format).disabled(!format.isAvailable)
      }
    }
    if editor.draft.processing.format.supportsQuality {
      LabeledContent(tr("质量")) {
        Slider(value: $editor.draft.processing.quality, in: 0.1...1, step: 0.01)
          .accessibilityLabel(tr("质量"))
        Text(editor.draft.processing.quality.formatted(.percent.locale(L10n.locale)))
          .monospacedDigit()
      }
    }
    Toggle(tr("移除位置和拍摄信息"), isOn: $editor.draft.processing.removesCaptureMetadata)
  }

  @ViewBuilder private var linkOptions: some View {
    let displayed = editor.draft.displayedLinkFormats
    TextField(tr("上传目录"), text: $editor.draft.directory, prompt: Text("screenshots/"))
    Picker(tr("日期分组"), selection: $editor.draft.dateGrouping) {
      Text(tr("不分组")).tag(nil as ImageUploadTarget.DateGrouping?)
      Text(tr("按年月")).tag(Optional(ImageUploadTarget.DateGrouping.yearMonth))
      Text(tr("按年月日")).tag(Optional(ImageUploadTarget.DateGrouping.yearMonthDay))
    }
    .pickerStyle(.menu)
    .help(tr("按 UTC 日期在上传目录下创建子目录。"))
    Picker(
      tr("文件名模板"),
      selection: Binding(
        get: { editor.filenameTemplateChoice },
        set: { editor.selectFilenameTemplate($0) })
    ) {
      ForEach(ImageUploadTargetSettings.FilenameTemplateChoice.allCases, id: \.self) { choice in
        Text(choice.title).tag(choice)
      }
    }
    .pickerStyle(.menu)
    if editor.filenameTemplateChoice == .custom {
      TextField(
        tr("自定义模板"), text: $editor.draft.filenameTemplate,
        prompt: Text("{timestamp}-{shortid}"))
    }
    Text(editor.filenameTemplateChoice.detail)
      .font(.caption)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
    TextField(tr("CDN 后缀"), text: $editor.draft.cdnSuffix, prompt: Text("?width=960"))
    LabeledContent(tr("显示的复制格式")) {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 14) {
          ForEach(ImageUploadLinkFormat.allCases, id: \.self) { format in
            formatToggle(format)
          }
        }
        Grid(horizontalSpacing: 14, verticalSpacing: 7) {
          GridRow {
            formatToggle(.url)
            formatToggle(.html)
          }
          GridRow {
            formatToggle(.markdown)
            formatToggle(.bbcode)
          }
        }
      }
    }
    if let format = editor.draft.defaultCopyFormat {
      Picker(tr("默认复制"), selection: $editor.draft.defaultCopyFormat) {
        ForEach(displayed, id: \.self) { format in
          Text(format.title).tag(Optional(format))
        }
      }
      .pickerStyle(.menu)
      .accessibilityIdentifier("image-upload-default-copy-format")
      if let url = try? editor.draft.exampleLink() {
        LabeledContent(tr("复制链接预览")) {
          Text(format.render(url))
            .font(.caption).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
        }
      }
    }
  }

  private func formatToggle(_ format: ImageUploadLinkFormat) -> some View {
    Toggle(
      format.title,
      isOn: Binding(
        get: { editor.draft.displayedLinkFormats.contains(format) },
        set: { editor.draft.setLinkFormat(format, visible: $0) })
    )
    .toggleStyle(.checkbox)
    .fixedSize()
  }

  private func destinationField(
    _ field: WritableKeyPath<ImageUploadTarget, String>
  ) -> Binding<String> {
    Binding(
      get: { editor.draft[keyPath: field] },
      set: { editor.changeDestination(field, to: $0) })
  }
}

extension ImageUploadTargetSettings.FilenameTemplateChoice {
  fileprivate var title: String {
    switch self {
    case .shortID: tr("短 ID")
    case .timestamp: tr("上传时间")
    case .contentHash: tr("内容哈希")
    case .custom: tr("自定义")
    }
  }

  fileprivate var detail: String {
    switch self {
    case .shortID: tr("用 12 位短 ID 命名。")
    case .timestamp: tr("用 UTC 上传时间命名。")
    case .contentHash: tr("用上传文件的 MD5 命名。")
    case .custom: tr("可组合文字与 {shortid}、{timestamp}、{md5}，扩展名会自动添加。")
    }
  }
}
