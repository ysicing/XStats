// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import CoreText
import CryptoKit
import Testing
@testable import XStatsUI

struct ClipboardHistoryTests {
  // 系统服务用例需要图形会话和可用的 Vision 模型。其余用例使用独立数据。
  private static let testsSystemServices =
    ProcessInfo.processInfo.environment["XSTATS_TEST_CLIPBOARD_SYSTEM_SERVICES"] == "1"

  @MainActor @Test func recordingIsOptInAndCommandUsesTheExistingShortcutRoute() throws {
    let suite = "XStats.ClipboardHistoryTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    #expect(!settings.clipboardHistoryEnabled)
    #expect(!HotKeyAction.openClipboardHistory.isEnabled(in: settings))
    #expect(!AppCommand.catalog(supportsFans: false).contains { $0.id == "clipboardHistory" })
    settings.clipboardHistoryEnabled = true
    #expect(AppSettings(defaults: defaults).clipboardHistoryEnabled)
    #expect(HotKeyAction.openClipboardHistory.isEnabled(in: settings))
    let catalog = AppCommand.catalog(supportsFans: false, clipboardHistoryEnabled: true)
    #expect(
      CommandBarSearch(commands: catalog).results(for: "clipboard history").first?.action
        == .hotKey(.openClipboardHistory))
  }

  @MainActor @Test func panelRoutesTabAcrossNativeFiltersAndReturnToCopy() throws {
    _ = NSApplication.shared
    let panel = ClipboardHistoryPanel(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 180),
      styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    defer { panel.close() }
    let search = ClipboardHistorySearchField.SearchField(
      frame: NSRect(x: 10, y: 130, width: 350, height: 28))
    panel.contentView?.addSubview(search)
    let filters = (0..<4).map { index in
      let picker = ClipboardHistoryFilterPicker.Picker(
        frame: NSRect(x: CGFloat(10 + index * 92), y: 92, width: 90, height: 26), pullsDown: false)
      picker.tag = index
      picker.addItem(withTitle: "Test filter")
      panel.contentView?.addSubview(picker)
      return picker
    }
    let tab = try #require(keyEvent(kVK_Tab, characters: "\t", panel: panel))
    panel.focusSearch()
    for filter in filters {
      panel.sendEvent(tab)
      #expect(panel.firstResponder === filter)
    }
    panel.sendEvent(tab)
    #expect(panel.firstResponder === search || panel.firstResponder === search.currentEditor())
    let back = try #require(keyEvent(kVK_Tab, characters: "\u{19}", panel: panel, flags: .shift))
    panel.sendEvent(back)
    #expect(panel.firstResponder === filters[3])
    panel.focusSearch()
    var copied = false
    panel.copySelection = { copied = true }
    let enter = try #require(keyEvent(kVK_Return, characters: "\r", panel: panel))
    panel.sendEvent(enter)
    #expect(copied)
  }

  @MainActor private func keyEvent(
    _ key: Int, characters: String, panel: NSPanel, flags: NSEvent.ModifierFlags = []
  ) -> NSEvent? {
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
      windowNumber: panel.windowNumber, context: nil, characters: characters,
      charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(key))
  }

  @Test(.enabled(if: testsSystemServices))
  func recognizesTextInAnImageAndSearchesTheResult() throws {
    let context = try #require(
      CGContext(
        data: nil, width: 640, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 640, height: 160))
    let text = NSAttributedString(
      string: "Clipboard verification",
      attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String):
          CTFontCreateWithName("Helvetica" as CFString, 44, nil),
        NSAttributedString.Key(kCTForegroundColorAttributeName as String):
          CGColor(gray: 0, alpha: 1),
      ])
    context.textPosition = CGPoint(x: 26, y: 60)
    CTLineDraw(CTLineCreateWithAttributedString(text), context)
    let cgImage = try #require(context.makeImage())
    let data = try #require(
      NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]))
    var item = ClipboardHistoryItem(payload: .image(type: "public.png", data: data), source: nil)
    item.recognizedText = try ClipboardHistoryOCR().recognize(data)
    #expect(ClipboardHistoryFilters(kind: .image).matches(item, query: "clipboard verification"))
  }

  @Test func searchesAcrossFieldsAndCombinesFilters() {
    let folder = UUID()
    var entry = ClipboardHistoryItem(
      payload: .image(type: "public.png", data: Data([1])),
      source: .init(id: "com.apple.Preview", name: "预览"))
    entry.recognizedText = "Café XStats\n发布清单"
    entry.note = "验收"
    entry.folders.insert(folder)
    var filters = ClipboardHistoryFilters(kind: .image, source: "com.apple.Preview", folder: folder)
    #expect(filters.matches(entry, query: "CAFE 验收 预览"))
    #expect(entry.ocrExcerpt(for: "发布") == "发布清单")
    filters.kind = .file
    #expect(!filters.matches(entry, query: "发布"))
    #expect(
      ClipboardHistoryFilters().matches(
        .init(payload: .files(["/tmp/报告/清单.txt"]), source: nil), query: "报告 清单.txt"))
  }

  @Test func repeatsPreserveAnnotationsAndUpdateSource() {
    var library = ClipboardHistoryLibrary()
    var first = ClipboardHistoryItem(payload: .text("hello", [:]), source: nil)
    first.note = "备注"
    first.favorite = true
    library.record(first)
    library.record(.init(payload: .text("other", [:]), source: nil))
    library.record(
      .init(payload: first.payload, source: .init(id: "test.app", name: "Editor")))
    #expect(library.items.count == 2)
    #expect(library.items.first?.id == first.id)
    #expect(library.items.first?.note == "备注")
    #expect(library.items.first?.favorite == true)
    #expect(library.items.first?.source?.id == "test.app")
  }

  @Test func prunesOldUnstarredItemsWithoutEvictingFavorites() {
    var library = ClipboardHistoryLibrary()
    var favorite = ClipboardHistoryItem(payload: .text("saved", [:]), source: nil)
    favorite.favorite = true
    library.record(favorite)
    let old = ClipboardHistoryItem(payload: .text("old", [:]), source: nil)
    library.record(old)
    for index in 0..<ClipboardHistoryLibrary.itemLimit {
      library.record(.init(payload: .text("item \(index)", [:]), source: nil))
    }
    #expect(library.items.count == ClipboardHistoryLibrary.itemLimit)
    #expect(library.items.contains { $0.id == favorite.id })
    #expect(!library.items.contains { $0.id == old.id })
  }

  @MainActor @Test func parsesFilePathsOnceAndSkipsConcealedItems() throws {
    let path = "/tmp/剪贴板/A %20 100%.txt"
    let file = NSPasteboardItem()
    file.setString(URL(fileURLWithPath: path).absoluteString, forType: .fileURL)
    let entry = try #require(ClipboardHistoryPasteboard.read(items: [file], source: nil))
    #expect(entry.payload == .files([path]))
    #expect(ClipboardHistoryFilters(kind: .file).matches(entry, query: "剪贴板 %20"))
    file.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
    #expect(ClipboardHistoryPasteboard.read(items: [file], source: nil) == nil)
  }

  @MainActor @Test(.enabled(if: testsSystemServices))
  func privatePasteboardItemsAreNeverCaptured() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let privateItem = NSPasteboardItem()
    privateItem.setString("private fixture", forType: .string)
    privateItem.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
    #expect(board.writeObjects([privateItem]))
    #expect(ClipboardHistoryPasteboard.read(board, source: nil) == nil)

    board.clearContents()
    let plain = NSPasteboardItem()
    plain.setString("public fixture", forType: .string)
    plain.setData(Data("rtf fixture".utf8), forType: .rtf)
    #expect(board.writeObjects([plain]))
    let captured = try #require(ClipboardHistoryPasteboard.read(board, source: nil))
    #expect(captured.payload == .text("public fixture", ["public.rtf": Data("rtf fixture".utf8)]))
    #expect(ClipboardHistoryPasteboard.write(captured.payload, to: board))
    #expect(board.string(forType: .string) == "public fixture")
    #expect(board.data(forType: .rtf) == Data("rtf fixture".utf8))
    #expect(
      ClipboardHistoryPasteboard.read(
        board,
        source: .init(
          id: "com.1password.1password", name: "Password Manager")) == nil)
  }

  @MainActor @Test(.enabled(if: testsSystemServices))
  func copiesMultipleFileReferencesWithoutReadingFileContents() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let paths = ["/tmp/clipboard-fixture/发布清单.txt", "/tmp/clipboard-fixture/第二项 100%.png"]
    #expect(ClipboardHistoryPasteboard.write(.files(paths), to: board))
    let entry = try #require(ClipboardHistoryPasteboard.read(board, source: nil))
    #expect(entry.payload == .files(paths))
    #expect(ClipboardHistoryFilters(kind: .file).matches(entry, query: "发布清单"))
  }

  @MainActor @Test func terminationPersistsQueuedEditsBeforeUnloadingHistory() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: directory)
    }
    let key = SymmetricKey(size: .bits256)
    let archive = ClipboardHistoryArchive(directory: directory, loadKey: { _ in key })
    let item = ClipboardHistoryItem(payload: .text("termination fixture", [:]), source: nil)
    _ = try await archive.update { $0.record(item) }
    let recorder = ClipboardHistoryRecorder(archive: archive, pasteboard: board)
    recorder.setEnabled(true)
    let deadline = ContinuousClock.now + .seconds(2)
    while recorder.isLoading, ContinuousClock.now < deadline { await Task.yield() }
    try #require(!recorder.isLoading)
    try #require(recorder.library.items.first?.id == item.id)
    recorder.update { $0.edit(item.id) { $0.note = "saved before exit" } }
    recorder.update { $0.edit(item.id) { $0.favorite = true } }

    await recorder.prepareForTermination()
    let reopened = ClipboardHistoryArchive(directory: directory, loadKey: { _ in key })
    let reopenedLibrary = try await reopened.load()
    let saved = try #require(reopenedLibrary.items.first)
    #expect(saved.note == "saved before exit")
    #expect(saved.favorite)
  }

  @Test func encryptedArchiveSurvivesReopenAndRejectsWrongKey() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "剪贴板 100% \(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let key = SymmetricKey(size: .bits256)
    let store = ClipboardHistoryArchive(directory: directory, loadKey: { _ in key })
    let entry = ClipboardHistoryItem(payload: .text("private archive fixture", [:]), source: nil)
    _ = try await store.update { $0.record(entry) }
    let second = ClipboardHistoryArchive(directory: directory, loadKey: { _ in key })
    let loaded = try await second.load()
    #expect(loaded.items == [entry])
    let file = try Data(contentsOf: directory.appendingPathComponent("history.sqlite"))
    #expect(file.range(of: Data("private archive fixture".utf8)) == nil)
    let wrong = ClipboardHistoryArchive(
      directory: directory, loadKey: { _ in SymmetricKey(size: .bits256) })
    await #expect(throws: (any Error).self) { try await wrong.load() }
  }
}
