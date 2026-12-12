// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import CoreText
import CryptoKit
import SQLite3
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

  @MainActor @Test(.enabled(if: testsSystemServices))
  func clearDiscardsPendingSampleAndResumesOnTheNextCopy() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: directory)
    }
    let key = SymmetricKey(size: .bits256)
    let archive = ClipboardHistoryArchive(directory: directory, loadKey: { _ in key })
    _ = try await archive.update { $0.record(.init(payload: .text("old", [:]), source: nil)) }
    let recorder = ClipboardHistoryRecorder(archive: archive, pasteboard: board)
    recorder.setEnabled(true)
    let deadline = ContinuousClock.now + .seconds(3)
    while recorder.isLoading, ContinuousClock.now < deadline { await Task.yield() }
    try #require(recorder.library.items.count == 1)
    try #require(ClipboardHistoryPasteboard.write(.text("pending", [:]), to: board))
    recorder.sample()
    let pending = try #require(recorder.sampleTask)
    recorder.clearHistory()
    await pending.value
    recorder.sample()
    #expect(recorder.sampleTask == nil)
    try #require(ClipboardHistoryPasteboard.write(.text("new", [:]), to: board))
    recorder.sample()
    await recorder.sampleTask?.value
    await recorder.prepareForTermination()
    let restored = try await archive.load()
    #expect(restored.items.map(\.payload) == [.text("new", [:])])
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

  @MainActor @Test(.enabled(if: testsSystemServices))
  func unlockWaitsForNewContentAndIgnoresStaleSamples() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: directory)
    }
    let key = SymmetricKey(size: .bits256)
    let archive = ClipboardHistoryArchive(directory: directory, loadKey: { _ in key })
    let original = ClipboardHistoryItem(payload: .text("before", [:]), source: nil)
    _ = try await archive.update { $0.record(original) }
    let recorder = ClipboardHistoryRecorder(archive: archive, pasteboard: board)
    recorder.setEnabled(true)
    let deadline = ContinuousClock.now + .seconds(3)
    while recorder.isLoading, ContinuousClock.now < deadline { await Task.yield() }
    try #require(recorder.library.items.count == 1)
    recorder.setInactive(true)
    try #require(ClipboardHistoryPasteboard.write(.text("locked", [:]), to: board))
    let stale = board.changeCount
    recorder.setInactive(false)
    recorder.sample()
    #expect(!recorder.isLoading)
    #expect(recorder.library.items.isEmpty)
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    let payload = ClipboardHistoryPayload.image(type: "public.png", data: data)
    try #require(ClipboardHistoryPasteboard.write(payload, to: board))
    let reader = ClipboardHistoryPasteboard()
    #expect(await reader.sample(name: board.name.rawValue, count: stale, source: nil) == nil)
    recorder.sample()
    while recorder.library.items.count < 2, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    try #require(recorder.library.items.count == 2)
    let image = try #require(recorder.library.items.first)
    #expect(image.payload == payload.indexed)
    #expect(recorder.library.items.last?.id == original.id)
    let cancelled = Task { await recorder.thumbnail(for: image) }
    cancelled.cancel()
    #expect(await cancelled.value == nil)
    #expect(await recorder.thumbnail(for: image) != nil)
    recorder.setVisible(true)
    #expect(await recorder.copy(image))
    #expect(board.data(forType: .png) == data)
    await recorder.prepareForTermination()
    #expect(await recorder.thumbnail(for: image) == nil)
  }

  @Test func legacyImageIsSplitAndMetadataChangesKeepItsCiphertext() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let key = SymmetricKey(size: .bits256)
    let data = Data(repeating: 0x57, count: 8 * 1024 * 1024)
    let item = ClipboardHistoryItem(payload: .image(type: "public.png", data: data), source: nil)
    let id = item.id.uuidString
    let encrypted = try #require(
      try AES.GCM.seal(
        PropertyListEncoder().encode(item), using: key, authenticating: Data(id.utf8)
      ).combined)
    let path = root.appendingPathComponent("history.sqlite").path(percentEncoded: false)
    var db: OpaquePointer?
    try #require(sqlite3_open(path, &db) == SQLITE_OK)
    defer { sqlite3_close(db) }
    try #require(
      sqlite3_exec(
        db, "CREATE TABLE history(id TEXT PRIMARY KEY, data BLOB NOT NULL)", nil, nil, nil)
        == SQLITE_OK)
    var statement: OpaquePointer?
    try #require(
      sqlite3_prepare_v2(db, "INSERT INTO history VALUES(?, ?)", -1, &statement, nil) == SQLITE_OK)
    let result = id.withCString { text in
      encrypted.withUnsafeBytes { bytes in
        sqlite3_bind_text(statement, 1, text, -1, nil)
        sqlite3_bind_blob(statement, 2, bytes.baseAddress, Int32(bytes.count), nil)
        return sqlite3_step(statement)
      }
    }
    sqlite3_finalize(statement)
    try #require(result == SQLITE_DONE)
    let archive = ClipboardHistoryArchive(directory: root, loadKey: { _ in key })
    // 模拟拆分中途索引写失败。重开库时旧记录仍应完整，不能留下孤立原图。
    let rejectIndex =
      "CREATE TRIGGER fail BEFORE INSERT ON history BEGIN SELECT RAISE(ABORT,'fail'); END"
    try #require(sqlite3_exec(db, rejectIndex, nil, nil, nil) == SQLITE_OK)
    await #expect(throws: ClipboardHistoryArchive.Failure.self) { try await archive.load() }
    try #require(sqlite3_exec(db, "DROP TRIGGER fail", nil, nil, nil) == SQLITE_OK)
    try #require(sqlite3_prepare_v2(db, "SELECT 1 FROM images", -1, &statement, nil) == SQLITE_OK)
    #expect(sqlite3_step(statement) == SQLITE_DONE)
    sqlite3_finalize(statement)
    let migrated = try await archive.load()
    let indexed = try #require(migrated.items.first)
    #expect(indexed.payload == item.payload.indexed)
    #expect(try await archive.imageData(for: indexed) == data)
    // 禁止改写原图，保证 OCR、收藏和重复复制只更新索引。
    try #require(
      sqlite3_exec(
        db,
        "CREATE TRIGGER immutable BEFORE INSERT ON images BEGIN SELECT RAISE(ABORT,'rewrite'); END",
        nil, nil, nil) == SQLITE_OK)
    let saved = try await archive.update {
      $0.edit(item.id) {
        $0.recognizedText = "OCR"
        $0.favorite = true
      }
      $0.record(ClipboardHistoryItem(payload: item.payload, source: nil))
    }
    #expect(saved.items.count == 1)
    await archive.unload()
    let restored = try await archive.load()
    #expect(restored.items.first?.recognizedText == "OCR")
    #expect(restored.items.first?.favorite == true)
    #expect(try await archive.imageData(for: indexed) == data)
    let sizes =
      "SELECT length(history.data), length(images.data) FROM history JOIN images USING(id)"
    try #require(sqlite3_prepare_v2(db, sizes, -1, &statement, nil) == SQLITE_OK)
    try #require(sqlite3_step(statement) == SQLITE_ROW)
    #expect(sqlite3_column_int(statement, 0) < 1024)
    #expect(sqlite3_column_int(statement, 1) > data.count)
    sqlite3_finalize(statement)
    _ = try await archive.update { $0.items.removeAll() }
    try #require(sqlite3_prepare_v2(db, "SELECT 1 FROM images", -1, &statement, nil) == SQLITE_OK)
    defer { sqlite3_finalize(statement) }
    #expect(sqlite3_step(statement) == SQLITE_DONE)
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
