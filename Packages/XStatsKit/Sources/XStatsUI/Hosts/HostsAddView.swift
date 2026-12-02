// SPDX-License-Identifier: AGPL-3.0-or-later

import Localization
import SwiftUI

struct HostsAddView: View {
  @Environment(\.isSnapshot) private var isSnapshot
  @Environment(AppModel.self) private var model
  let hosts: HostsController
  let onDraftChange: (Bool) -> Void
  let dismiss: () -> Void
  @State private var target: HostsSelection
  @State private var address = ""
  @State private var domains = ""
  @State private var warning: String?
  @State private var confirmation: HostsReplacementConfirmation?
  @State private var addedDomain: String?
  @FocusState private var addressFocused: Bool

  init(
    hosts: HostsController, onDraftChange: @escaping (Bool) -> Void,
    dismiss: @escaping () -> Void
  ) {
    self.hosts = hosts
    self.onDraftChange = onDraftChange
    self.dismiss = dismiss
    _target = State(initialValue: hosts.selection == .off ? .common : hosts.selection)
  }

  private var applies: Bool {
    target != .off && (target == .common ? hosts.selection != .off : target == hosts.selection)
  }

  var body: some View {
    let _ = model.settings.language
    VStack(alignment: .leading, spacing: 12) {
      Form {
        Picker(tr("目标配置"), selection: $target) {
          if target == .off { Text(tr("请选择有效的 Hosts 配置。")).tag(HostsSelection.off) }
          Text(tr("公共配置")).tag(HostsSelection.common)
          ForEach(hosts.profiles) { profile in
            Text(verbatim: profile.name).tag(HostsSelection.profile(profile.id))
          }
        }
        TextField(tr("IP 地址"), text: $address, prompt: Text(verbatim: "192.0.2.22"))
          .focused($addressFocused)
          .onChange(of: address) { _, text in
            let parts = text.split(whereSeparator: \.isWhitespace)
            // 完整 hosts 行可以直接粘贴到首个输入框。保留注释交给同一解析器处理。
            if domains.isEmpty, parts.count > 1, !text.contains(where: \.isNewline) {
              address = String(parts[0])
              domains = parts.dropFirst().joined(separator: " ")
            }
          }
        TextField(tr("域名"), text: $domains, prompt: Text(verbatim: "service.example.test"))
      }
      if let warning {
        Text(verbatim: warning).font(.callout).foregroundStyle(.red)
        if !model.helper.canWriteHosts, applies {
          Button(tr("辅助工具设置")) { model.openMainWindow(.settingsHelper) }
        }
      }
      Spacer(minLength: 0)
      HStack {
        if let addedDomain {
          Button(tr("验证此域名")) { model.openHosts(.ping(addedDomain)) }
        }
        Spacer()
        Button(tr("关闭窗口"), action: dismiss).keyboardShortcut(.cancelAction)
        Button(applies ? tr("添加并应用") : tr("保存到配置")) { submit() }
          .keyboardShortcut(.defaultAction)
          .disabled(target == .off || address.isEmpty || domains.isEmpty || hosts.isBusy)
      }
    }
    .disabled(hosts.isBusy)
    .padding()
    .onChange(of: !address.isEmpty || !domains.isEmpty) { _, hasDraft in
      onDraftChange(hasDraft)
    }
    .task {
      addressFocused = true
      if !isSnapshot { await hosts.refresh() }
    }
    .onChange(of: target) { _, _ in
      warning = nil
      addedDomain = nil
    }
    .onChange(of: hosts.profiles.map(\.id)) { _, ids in
      if case .profile(let id) = target, !ids.contains(id) {
        target = .off
        confirmation = nil
      }
    }
    .alert(
      tr("替换已有映射？"),
      isPresented: Binding(
        get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
      ), presenting: confirmation
    ) { replacement in
      Button(tr("取消"), role: .cancel) {}
      Button(tr("替换")) { submit(confirming: replacement) }
    } message: { conflict in
      Text(verbatim: HostsAddError.conflict(conflict).localizedDescription)
    }
  }

  private func submit(confirming replacement: HostsReplacementConfirmation? = nil) {
    guard target != .off else { return }
    let destination = target
    let entry = "\(address) \(domains)"
    guard !entry.contains(where: \.isNewline) else {
      warning = tr("每次添加一行 Hosts 映射。")
      return
    }
    let first = domains.split(whereSeparator: \.isWhitespace).first.map(String.init)
    warning = nil
    addedDomain = nil
    Task {
      do {
        try await hosts.add(entry, to: destination, confirming: replacement)
        addedDomain = applies ? first : nil
        address = ""
        domains = ""
        addressFocused = true
        if !applies { dismiss() }
      } catch let HostsAddError.conflict(conflict) {
        warning = HostsAddError.conflict(conflict).localizedDescription
        confirmation = conflict
      } catch {
        warning = hosts.errorMessage ?? error.localizedDescription
      }
    }
  }
}
