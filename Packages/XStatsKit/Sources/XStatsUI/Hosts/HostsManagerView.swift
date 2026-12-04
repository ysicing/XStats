// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import SwiftUI

struct HostsSystemTextView: NSViewRepresentable {
  let text: String

  final class Coordinator {
    var displayedText: String?
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.hasHorizontalScroller = true
    scroll.autohidesScrollers = true
    scroll.drawsBackground = false

    let view = NSTextView(usingTextLayoutManager: false)
    view.isEditable = false
    view.isSelectable = true
    view.isRichText = false
    view.drawsBackground = false
    view.textContainerInset = .zero
    view.textContainer?.lineFragmentPadding = 0
    view.textContainer?.containerSize = CGSize(
      width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    view.textContainer?.widthTracksTextView = false
    view.isHorizontallyResizable = true
    view.isVerticallyResizable = true
    view.maxSize = view.textContainer?.containerSize ?? .zero
    view.autoresizingMask = [.width]
    // 系统文件可达 1 MB，允许 TextKit 优先排版可见区域。
    view.layoutManager?.allowsNonContiguousLayout = true
    scroll.documentView = view
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let view = scroll.documentView as? NSTextView else { return }
    view.setAccessibilityLabel(tr("系统 hosts"))
    // 窗口布局更新时避免重新从 AppKit 读取或写入整份正文。
    guard context.coordinator.displayedText != text else { return }
    context.coordinator.displayedText = text
    view.string = text
    view.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    view.textColor = .labelColor
  }
}

struct HostsManagerView: View {
  @Environment(\.isSnapshot) private var isSnapshot
  @Environment(AppModel.self) private var model
  var onDraftsChanged: (Bool) -> Void = { _ in }
  // .off 在侧栏中用于查看系统文件；选择侧栏项目不会调用 activate。
  @State private var selected: HostsSelection? = .off
  @State private var drafts: [HostsSelection: Draft] = [:]
  @State private var naming = false
  @State private var savingName = false
  @State private var renamingID: UUID?
  @State private var name = ""
  @State private var deleting: UUID?
  private struct Draft {
    let original: String
    var text: String
  }

  private var hosts: HostsController { model.hosts }
  private var target: HostsSelection { selected ?? .off }
  private var savedText: String {
    switch target {
    case .off: hosts.systemText
    case .common: hosts.commonText
    case .profile(let id): hosts.profiles.first { $0.id == id }?.text ?? ""
    }
  }
  private var applies: Bool {
    target == .common ? hosts.selection != .off : target == hosts.selection
  }
  private var binding: Binding<String> {
    Binding {
      drafts[target]?.text ?? savedText
    } set: { value in
      if value == savedText {
        drafts[target] = nil
      } else {
        drafts[target] = Draft(original: drafts[target]?.original ?? savedText, text: value)
      }
    }
  }

  var body: some View {
    let _ = model.settings.language
    HSplitView {
      VStack(spacing: 0) {
        List(selection: $selected) {
          Label(tr("系统 hosts"), systemImage: "doc.text").tag(HostsSelection.off)
          row(.common, title: tr("公共配置"))
          Section(tr("环境")) {
            ForEach(hosts.profiles) { profile in
              row(.profile(profile.id), title: profile.name)
            }
          }
        }.listStyle(.sidebar)
        HStack {
          Button {
            renamingID = nil
            name = ""
            naming = true
          } label: {
            Image(systemName: "plus")
          }.help(tr("新建环境")).accessibilityLabel(tr("新建环境"))
          if case .profile(let id) = target {
            Button {
              renamingID = id
              name = hosts.title(for: target)
              naming = true
            } label: {
              Image(systemName: "pencil")
            }
            .help(tr("重命名")).accessibilityLabel(tr("重命名"))
            Button {
              deleting = id
            } label: {
              Image(systemName: "minus")
            }
            .help(tr("删除环境")).accessibilityLabel(tr("删除环境"))
          }
          Spacer()
        }.buttonStyle(.borderless).padding(10)
      }
      .frame(minWidth: 140, idealWidth: 180, maxWidth: 270)
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text(verbatim: target == .off ? tr("系统 hosts") : hosts.title(for: target)).font(.headline)
          Spacer()
          if target == .off { Text(tr("只读")).foregroundStyle(.secondary) }
        }
        if target == .off {
          HostsSystemTextView(text: hosts.systemText)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
          TextEditor(text: binding)
            .font(.system(.body, design: .monospaced))
            .autocorrectionDisabled().accessibilityLabel(tr("Hosts 映射"))
        }
        if let draft = drafts[target], draft.original != savedText {
          HStack {
            Text(tr("配置已更改，请重新载入后编辑。")).foregroundStyle(.secondary)
            Button(tr("重新载入")) { drafts[target] = nil }
          }
        }
        if case .profile(let id) = target { HostsProfileShortcutRow(profileID: id) }
        HostsWriteStatus()
        Divider()
        HStack {
          Button(tr("快速 Ping…")) { model.openHosts(.ping(model.hosts.quickPingDomain)) }
          if hosts.canUndo { Button(tr("撤销上次切换")) { Task { await hosts.undo() } } }
          Spacer()
          if target == .off {
            Button(tr("刷新")) { Task { await hosts.refresh() } }
          } else {
            if target != hosts.selection {
              Button(tr("启用")) {
                let destination = target
                Task { await hosts.activate(destination) }
              }.disabled(drafts[target] != nil)
            }
            Button(applies ? tr("保存并应用") : tr("保存")) { save() }
              .keyboardShortcut("s", modifiers: .command)
              .disabled(drafts[target] == nil || drafts[target]?.original != savedText)
          }
        }
      }.padding().frame(minWidth: 380)
    }
    .disabled(hosts.isBusy)
    .task { if !isSnapshot { await hosts.refresh() } }
    .onChange(of: !drafts.isEmpty) { _, changed in onDraftsChanged(changed) }
    .sheet(isPresented: $naming) {
      VStack(alignment: .leading, spacing: 14) {
        Text(renamingID == nil ? tr("新建环境") : tr("重命名")).font(.headline)
        TextField(tr("环境名称"), text: $name).onSubmit(commitName)
        if let error = hosts.errorMessage { Text(verbatim: error).foregroundStyle(.red) }
        HStack {
          Spacer()
          Button(tr("取消")) { naming = false }.keyboardShortcut(.cancelAction)
          Button(tr("保存"), action: commitName).keyboardShortcut(.defaultAction)
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }.padding().frame(width: 320).disabled(savingName)
    }
    .confirmationDialog(
      tr("删除环境"),
      isPresented: Binding(
        get: { deleting != nil },
        set: {
          if !$0 { deleting = nil }
        }), presenting: deleting
    ) { id in
      Button(tr("删除"), role: .destructive) {
        Task {
          await hosts.removeProfile(id)
          if !hosts.profiles.contains(where: { $0.id == id }) {
            drafts[.profile(id)] = nil
            selected = .off
          }
        }
      }
    }
  }

  private func row(_ item: HostsSelection, title: String) -> some View {
    HStack {
      Text(verbatim: title)
      Spacer()
      if hosts.isVerified && hosts.selection == item {
        Image(systemName: "checkmark").accessibilityLabel(tr("已启用"))
      }
    }.tag(item)
  }

  private func save() {
    let destination = target
    guard let draft = drafts[destination], draft.original == savedText else { return }
    Task {
      await hosts.saveText(draft.text, to: destination)
      if hosts.errorMessage == nil, drafts[destination]?.text == draft.text {
        drafts[destination] = nil
      }
    }
  }

  private func commitName() {
    let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, !savingName else { return }
    savingName = true
    Task { [renamingID] in
      defer { savingName = false }
      if let renamingID {
        guard await hosts.renameProfile(renamingID, to: value) else { return }
      } else {
        guard let id = await hosts.createProfile(name: value) else { return }
        selected = .profile(id)
      }
      naming = false
    }
  }
}
