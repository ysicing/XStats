// SPDX-License-Identifier: AGPL-3.0-or-later

import Localization
import SwiftUI

struct ClipboardHistoryView: View {
  let recorder: ClipboardHistoryRecorder
  @Bindable var state: ClipboardHistoryPanelState
  let copy: (ClipboardHistoryItem) -> Void

  @State private var editor: Editor?
  @State private var draft = ""
  @State private var confirmClear = false
  @State private var confirmRemoveFolder = false
  @Environment(\.locale) private var locale

  private enum Editor: Identifiable {
    case note(UUID)
    case newFolder(UUID?)
    case renameFolder(UUID)

    var id: String {
      switch self {
      case .note(let id): "note.\(id)"
      case .newFolder: "new"
      case .renameFolder(let id): "folder.\(id)"
      }
    }

    var title: String {
      switch self {
      case .note: tr("编辑备注")
      case .newFolder: tr("新建收藏夹")
      case .renameFolder: tr("重命名收藏夹")
      }
    }
  }

  private struct SearchRequest: Equatable {
    let items: [ClipboardHistoryItem]
    let filters: ClipboardHistoryFilters
    let query: String
  }

  var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: DS.Space.s2) {
        ClipboardHistorySearchField(text: $state.query)
          .frame(height: 32)
        filterBar
      }
      .padding(.horizontal, DS.Space.s4)
      .padding(.vertical, DS.Space.s3)
      Divider()
      results
      if let entry = state.selected, entry.payload.kind == .image {
        Divider()
        ClipboardHistoryImagePreview(entry: entry, query: state.query)
          .padding(.horizontal, DS.Space.s4)
          .padding(.vertical, DS.Space.s2)
      }
      Divider()
      footer
    }
    .task(
      id: SearchRequest(items: recorder.library.items, filters: state.filters, query: state.query)
    ) {
      let request = SearchRequest(
        items: recorder.library.items, filters: state.filters, query: state.query)
      let worker = Task.detached(priority: .userInitiated) {
        let terms = ClipboardHistoryFilters.terms(in: request.query)
        return request.items.filter {
          !Task.isCancelled && request.filters.matches($0, terms: terms)
        }
      }
      let filtered = await withTaskCancellationHandler {
        await worker.value
      } onCancel: {
        worker.cancel()
      }
      guard !Task.isCancelled else { return }
      state.showResults(filtered)
    }
    .sheet(item: $editor) { action in
      VStack(alignment: .leading, spacing: DS.Space.s3) {
        Text(action.title).font(.headline)
        TextField(action.title, text: $draft, axis: .vertical)
          .textFieldStyle(.roundedBorder)
          .lineLimit(1...4)
          .accessibilityIdentifier("clipboard-history-edit")
        HStack {
          Spacer()
          Button(tr("取消")) { editor = nil }.keyboardShortcut(.cancelAction)
          Button(tr("保存")) { save(action) }.keyboardShortcut(.defaultAction)
        }
      }
      .padding(20)
      .frame(width: 340)
    }
    .alert(tr("清空剪贴板历史？"), isPresented: $confirmClear) {
      Button(tr("取消"), role: .cancel) {}
      Button(tr("清空"), role: .destructive) { recorder.update { $0.items.removeAll() } }
    } message: {
      Text(tr("收藏的条目也会删除。"))
    }
    .alert(tr("删除收藏夹？"), isPresented: $confirmRemoveFolder) {
      Button(tr("取消"), role: .cancel) {}
      Button(tr("删除"), role: .destructive) {
        guard let folder = state.filters.folder else { return }
        state.filters.folder = nil
        recorder.update { $0.removeFolder(folder) }
      }
    }
    .alert(tr("无法复制剪贴板条目"), isPresented: $state.copyFailed) {
      Button(tr("好"), role: .cancel) {}
    }
  }

  private var filterBar: some View {
    let sources = Dictionary(
      recorder.library.items.compactMap(\.source).map { ($0.id, $0.name) },
      uniquingKeysWith: { first, _ in first }
    ).sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
    return HStack(spacing: DS.Space.s2) {
      filter(
        0, tr("类型"), state.filters.kind?.rawValue,
        ClipboardHistoryKind.allCases.map {
          .init(value: $0.rawValue, title: $0.title)
        }
      ) {
        state.filters.kind = ClipboardHistoryKind(rawValue: $0)
        if let kind = state.filters.kind, kind != .text { state.filters.form = nil }
      }
      filter(
        1, tr("内容形态"), state.filters.form?.rawValue,
        ClipboardHistoryForm.allCases.map {
          .init(value: $0.rawValue, title: $0.title)
        }
      ) {
        state.filters.form = ClipboardHistoryForm(rawValue: $0)
        if state.filters.form != nil, let kind = state.filters.kind, kind != .text {
          state.filters.kind = .text
        }
      }
      filter(
        2, tr("来源 App"), state.filters.source,
        sources.map {
          .init(value: $0.key, title: $0.value)
        }
      ) { state.filters.source = $0.isEmpty ? nil : $0 }
      filter(
        3, tr("收藏夹"),
        state.filters.favoritesOnly ? "favorites" : state.filters.folder?.uuidString,
        [.init(value: "favorites", title: tr("全部收藏"))]
          + recorder.library.folders.map {
            .init(value: $0.id.uuidString, title: $0.name)
          }
      ) {
        state.filters.favoritesOnly = $0 == "favorites"
        state.filters.folder = UUID(uuidString: $0)
      }
      if state.filters != .init() {
        Button(tr("清除筛选")) { state.filters = .init() }
          .buttonStyle(.link)
          .controlSize(.small)
      }
      Spacer(minLength: 0)
      moreMenu
    }
  }

  private func filter(
    _ index: Int, _ label: String, _ choice: String?,
    _ options: [ClipboardHistoryFilterPicker.Option], select: @escaping (String) -> Void
  ) -> some View {
    ClipboardHistoryFilterPicker(
      index: index, label: label, options: [.init(value: "", title: label)] + options,
      choice: choice ?? "", select: select
    )
    .frame(minWidth: 64, maxWidth: 132)
    .help(label)
  }

  @ViewBuilder private var results: some View {
    if recorder.hasStorageError {
      ContentUnavailableView {
        Label(tr("无法读取或保存剪贴板历史"), systemImage: "exclamationmark.circle")
      } actions: {
        Button(tr("重试"), action: recorder.retryStorage)
      }
      .frame(maxHeight: .infinity)
    } else if recorder.isLoading {
      ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
    } else if state.results.isEmpty {
      ContentUnavailableView(
        state.query.isEmpty && state.filters == .init() ? tr("暂无剪贴板历史") : tr("没有符合条件的条目"),
        systemImage: "list.clipboard"
      )
      .frame(maxHeight: .infinity)
    } else {
      ScrollViewReader { scroll in
        List(selection: $state.selection) {
          ForEach(state.results) { item in
            row(item)
              .tag(item.id)
              .id(item.id)
              .onTapGesture(count: 2) { copy(item) }
              .contextMenu { actions(for: item) }
          }
        }
        .listStyle(.plain)
        .onKeyPress(.return) {
          guard let entry = state.selected else { return .ignored }
          copy(entry)
          return .handled
        }
        .onChange(of: state.selection) { _, selection in
          if let selection { scroll.scrollTo(selection) }
        }
      }
    }
  }

  private func row(_ item: ClipboardHistoryItem) -> some View {
    HStack(spacing: DS.Space.s3) {
      Image(systemName: item.symbol)
        .foregroundStyle(Color.accentColor)
        .frame(width: 24)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
        if let detail = item.ocrExcerpt(for: state.query) ?? item.detail {
          Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
      }
      Spacer(minLength: DS.Space.s2)
      if item.favorite || !item.folders.isEmpty {
        Image(systemName: "star.fill").foregroundStyle(.secondary).font(.caption)
          .accessibilityLabel(tr("收藏"))
      }
      if let source = item.source {
        Text(source.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
      }
      Text(item.date, format: .dateTime.hour().minute().locale(locale))
        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
    }
    .frame(minHeight: 38)
    .contentShape(Rectangle())
  }

  private var moreMenu: some View {
    Menu {
      Button(
        recorder.recordingPaused ? tr("继续记录") : tr("暂停记录"),
        action: recorder.toggleRecordingPaused)
      Divider()
      Button(tr("新建收藏夹")) { edit(.newFolder(nil)) }
        .disabled(recorder.library.folders.count >= ClipboardHistoryLibrary.folderLimit)
      if let folder = recorder.library.folders.first(where: { $0.id == state.filters.folder }) {
        Button(tr("重命名收藏夹")) { edit(.renameFolder(folder.id), text: folder.name) }
        Button(tr("删除收藏夹"), role: .destructive) { confirmRemoveFolder = true }
      }
      Button(tr("清空剪贴板历史"), role: .destructive) { confirmClear = true }
        .disabled(recorder.library.items.isEmpty)
    } label: {
      Image(systemName: "ellipsis.circle")
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize()
    .accessibilityLabel(tr("更多"))
  }

  @ViewBuilder private func actions(for item: ClipboardHistoryItem) -> some View {
    Button(tr("复制")) { copy(item) }
    Button(tr("编辑备注")) { edit(.note(item.id), text: item.note) }
    Button(item.favorite ? tr("取消收藏") : tr("收藏")) {
      recorder.update { $0.edit(item.id) { $0.favorite.toggle() } }
    }
    Menu(tr("收藏夹")) {
      ForEach(recorder.library.folders) { folder in
        Button {
          recorder.update {
            $0.edit(item.id) {
              if !$0.folders.insert(folder.id).inserted { $0.folders.remove(folder.id) }
            }
          }
        } label: {
          if item.folders.contains(folder.id) {
            Label(folder.name, systemImage: "checkmark")
          } else {
            Text(folder.name)
          }
        }
      }
      Button(tr("新建收藏夹")) { edit(.newFolder(item.id)) }
        .disabled(recorder.library.folders.count >= ClipboardHistoryLibrary.folderLimit)
    }
    Divider()
    Button(tr("删除"), role: .destructive) {
      recorder.update { $0.items.removeAll { $0.id == item.id } }
    }
  }

  private var footer: some View {
    HStack(spacing: DS.Space.s3) {
      Text(tr("Tab 筛选")).accessibilityLabel(tr("Tab 筛选"))
      Text(tr("↑↓ 选择"))
      Text(tr("↵ 复制"))
      Spacer()
      if recorder.isIndexing {
        ProgressView().controlSize(.small)
        Text(tr("正在识别图片文字…"))
      } else if recorder.pasteboardDenied {
        Text(tr("系统已禁止 XStats 读取剪贴板。"))
      } else if recorder.recordingPaused {
        Text(tr("已暂停记录"))
      }
    }
    .font(.caption)
    .foregroundStyle(.secondary)
    .padding(.horizontal, DS.Space.s4)
    .frame(height: 32)
  }

  private func edit(_ action: Editor, text: String = "") {
    draft = text
    editor = action
  }

  private func save(_ action: Editor) {
    let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    switch action {
    case .note(let id):
      recorder.update { $0.edit(id) { $0.note = String(value.prefix(512)) } }
    case .newFolder(let item):
      guard !value.isEmpty else { return }
      let folder = ClipboardHistoryFolder(name: String(value.prefix(48)))
      recorder.update {
        guard $0.folders.count < ClipboardHistoryLibrary.folderLimit else { return }
        $0.folders.append(folder)
        if let item { $0.edit(item) { $0.folders.insert(folder.id) } }
      }
    case .renameFolder(let id):
      guard !value.isEmpty else { return }
      recorder.update {
        guard let index = $0.folders.firstIndex(where: { $0.id == id }) else { return }
        $0.folders[index].name = String(value.prefix(48))
      }
    }
    editor = nil
  }
}

private struct ClipboardHistoryImagePreview: View {
  let entry: ClipboardHistoryItem
  let query: String
  @State private var thumbnail: CGImage?

  var body: some View {
    HStack(spacing: DS.Space.s3) {
      Group {
        if let thumbnail {
          Image(decorative: thumbnail, scale: 1).resizable().scaledToFit()
        } else {
          Image(systemName: "photo").foregroundStyle(.secondary)
        }
      }
      .frame(width: 100, height: 66)
      VStack(alignment: .leading, spacing: DS.Space.s1) {
        Label(tr("图片文字"), systemImage: "text.viewfinder")
          .font(.caption).foregroundStyle(.secondary)
        if let text = entry.ocrExcerpt(for: query) ?? entry.recognizedText, !text.isEmpty {
          Text(emphasized(text)).lineLimit(3).textSelection(.enabled)
        }
      }
      Spacer(minLength: 0)
    }
    .task(id: entry.id) {
      thumbnail = nil
      guard case .image(_, let data) = entry.payload else { return }
      let worker = Task.detached(priority: .userInitiated) {
        ClipboardHistoryOCR.thumbnail(data, size: 320)
      }
      let result = await worker.value
      if !Task.isCancelled { thumbnail = result }
    }
  }
  private func emphasized(_ text: String) -> AttributedString {
    var result = AttributedString(text)
    for term in ClipboardHistoryFilters.terms(in: query) {
      guard
        let match = result.range(
          of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive])
      else { continue }
      result[match].foregroundColor = .accentColor
      result[match].inlinePresentationIntent = .stronglyEmphasized
    }
    return result
  }

}

extension ClipboardHistoryKind {
  fileprivate var title: String {
    switch self {
    case .text: tr("文本")
    case .image: tr("图片")
    case .file: tr("文件")
    }
  }
}

extension ClipboardHistoryForm {
  fileprivate var title: String {
    switch self {
    case .plainText: tr("纯文本")
    case .formattedText: tr("富文本")
    case .link: tr("链接")
    case .code: tr("代码")
    }
  }
}

extension ClipboardHistoryItem {
  fileprivate var title: String {
    switch payload {
    case .text(let text, _): String(text.prefix(512))
    case .image: tr("图片")
    case .files(let paths):
      paths.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: ", ")
    }
  }

  fileprivate var detail: String? {
    if !note.isEmpty { return note }
    if case .files(let paths) = payload { return paths.first }
    return nil
  }

  fileprivate var symbol: String {
    switch payload {
    case .image: "photo"
    case .files: "doc"
    case .text:
      payload.form == .link
        ? "link"
        : payload.form == .code ? "chevron.left.forwardslash.chevron.right" : "text.alignleft"
    }
  }
}
