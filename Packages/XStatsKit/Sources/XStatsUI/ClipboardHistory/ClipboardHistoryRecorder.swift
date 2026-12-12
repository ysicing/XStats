// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import ImageIO
import Observation
import Vision
import os

@MainActor @Observable
final class ClipboardHistoryRecorder {
  private static let logger = Logger(subsystem: "work.12306.xstats", category: "clipboard-history")
  private let archive: ClipboardHistoryArchive
  private let pasteboard: NSPasteboard
  private let reader = ClipboardHistoryPasteboard()
  private let preview = ClipboardHistoryPreview()

  func thumbnail(for item: ClipboardHistoryItem) async -> CGImage? {
    await preview.thumbnail(for: item, archive: archive)
  }

  private(set) var library = ClipboardHistoryLibrary()
  private(set) var hasStorageError = false
  private(set) var pasteboardDenied = false
  private(set) var isLoading = false
  private(set) var isIndexing = false
  private(set) var recordingPaused = false

  @ObservationIgnored private var enabled = false
  @ObservationIgnored private var inactive = false
  @ObservationIgnored private var visible = false
  @ObservationIgnored private var generation = UUID()
  @ObservationIgnored private var lastChangeCount = 0
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var writeTask: Task<Void, Never>?
  @ObservationIgnored private var recognitionTask: Task<Void, Never>?
  @ObservationIgnored private(set) var sampleTask: Task<Void, Never>?
  @ObservationIgnored private var needsLoad = false
  @ObservationIgnored private var ingesting = false
  @ObservationIgnored private var recognitionFailures: Set<UUID> = []

  init(
    archive: ClipboardHistoryArchive = .init(
      directory: URL.applicationSupportDirectory.appending(path: "XStats/ClipboardHistory"),
      loadKey: { try SyncKeys.key(account: "clipboard-history", createIfMissing: $0) }),
    pasteboard: NSPasteboard = .general
  ) {
    self.archive = archive
    self.pasteboard = pasteboard
  }

  func setEnabled(_ value: Bool) {
    guard enabled != value else { return }
    enabled = value
    Self.logger.info("Clipboard recording preference changed: \(value, privacy: .public)")
    reconcile()
  }

  func setInactive(_ value: Bool) {
    guard inactive != value else { return }
    inactive = value
    // 唤醒后等首次复制或打开面板再解密历史。重新建立基线，跳过锁屏期间的内容。
    if enabled && !inactive {
      needsLoad = true
      updateTimer()
    } else {
      reconcile()
    }
  }

  func setVisible(_ value: Bool) {
    visible = value
    if value {
      if needsLoad { load() }
      recognitionFailures.removeAll()
      refreshPasteboardAccess()
      startRecognition()
    } else {
      recognitionTask?.cancel()
    }
  }

  func toggleRecordingPaused() {
    recordingPaused.toggle()
    if recordingPaused { sampleTask?.cancel() }
    updateTimer()
  }

  func retryStorage() {
    guard enabled, !inactive, !isLoading else { return }
    load()
  }

  private func reconcile() {
    if enabled, !inactive {
      load()
      return
    }
    generation = UUID()
    sampleTask?.cancel()
    sampleTask = nil
    needsLoad = false
    timer?.invalidate()
    timer = nil
    recognitionTask?.cancel()
    library = .init()
    ingesting = false
    isLoading = false
    hasStorageError = false
    let previous = writeTask
    writeTask = Task { [archive] in
      await previous?.value
      await archive.unload()
    }
  }

  func prepareForTermination() async {
    timer?.invalidate()
    timer = nil
    sampleTask?.cancel()
    sampleTask = nil
    setVisible(false)
    // 先保存已接收的修改，再让停用流程失效会话并释放加密库。
    // 首次加载 Vision 模型可能较慢，取消识别后只等待存储队列。
    await writeTask?.value
    setEnabled(false)
    await writeTask?.value
  }

  private func load() {
    needsLoad = false
    isLoading = true
    hasStorageError = false
    enqueue { archive in try await archive.load() }
    updateTimer()
  }

  private func updateTimer() {
    let needed = enabled && !inactive && !recordingPaused && !hasStorageError
    if !needed {
      timer?.invalidate()
      timer = nil
      return
    }
    guard timer == nil else { return }
    lastChangeCount = pasteboard.changeCount
    let timer = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.sample() }
    }
    timer.tolerance = 0.15
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func sample() {
    guard enabled, !inactive, !recordingPaused, !hasStorageError, !isLoading, !ingesting,
      sampleTask == nil
    else { return }
    let count = pasteboard.changeCount
    guard count != lastChangeCount else { return }
    lastChangeCount = count
    refreshPasteboardAccess()
    guard !pasteboardDenied else { return }
    let foreground = NSWorkspace.shared.frontmostApplication.flatMap {
      app -> ClipboardHistorySource? in
      guard let id = app.bundleIdentifier else { return nil }
      return .init(id: id, name: app.localizedName ?? id)
    }
    let name = pasteboard.name.rawValue
    let session = generation
    sampleTask = Task { [weak self, reader] in
      let item = await reader.sample(name: name, count: count, source: foreground)
      guard let self, session == generation else { return }
      sampleTask = nil
      guard !Task.isCancelled, let item, pasteboard.changeCount == count else { return }
      needsLoad = false
      ingesting = true
      enqueue(ingest: true) { archive in try await archive.update { $0.record(item) } }
    }
  }

  private func refreshPasteboardAccess() {
    if #available(macOS 15.4, *) {
      pasteboardDenied = pasteboard.accessBehavior == .alwaysDeny
    }
  }

  func copy(_ item: ClipboardHistoryItem) async -> Bool {
    guard enabled, !inactive else { return false }
    var payload = item.payload
    if case .storedImage(let type, _, _) = payload {
      let session = generation
      let count = pasteboard.changeCount
      guard let data = try? await archive.imageData(for: item),
        !Task.isCancelled, generation == session, visible, count == pasteboard.changeCount,
        library.items.contains(where: { $0.id == item.id })
      else { return false }
      payload = .image(type: type, data: data)
    }
    let written = ClipboardHistoryPasteboard.write(payload, to: pasteboard)
    // 从历史里取回条目不应把 XStats 记成它的新来源。
    lastChangeCount = pasteboard.changeCount
    return written
  }

  func clearHistory() {
    // 还没入写队列的采样必须作废，已入队的写入会在清空前完成。
    sampleTask?.cancel()
    lastChangeCount = pasteboard.changeCount
    update { $0.items.removeAll() }
  }

  func update(_ change: @escaping @Sendable (inout ClipboardHistoryLibrary) -> Void) {
    guard enabled, !inactive, !isLoading, !hasStorageError else { return }
    enqueue { archive in try await archive.update(change) }
  }

  private func enqueue(
    ingest: Bool = false,
    _ operation:
      @escaping @Sendable (ClipboardHistoryArchive) async throws -> ClipboardHistoryLibrary
  ) {
    let previous = writeTask
    let session = generation
    writeTask = Task { [weak self, archive] in
      await previous?.value
      guard self?.generation == session else { return }
      do {
        let next = try await operation(archive)
        guard let self, generation == session else { return }
        library = next
        hasStorageError = false
        isLoading = false
        if ingest { ingesting = false }
        startRecognition()
      } catch {
        guard let self, generation == session else { return }
        if !hasStorageError { Self.logger.error("Clipboard history database operation failed") }
        if ingest { ingesting = false }
        hasStorageError = true
        isLoading = false
        updateTimer()
      }
    }
  }

  private func startRecognition() {
    guard visible, enabled, !inactive, !isLoading, !hasStorageError, recognitionTask == nil,
      let item = library.items.first(where: {
        $0.payload.kind == .image && $0.recognizedText == nil
          && !recognitionFailures.contains($0.id)
      })
    else { return }
    isIndexing = true
    let session = generation
    recognitionTask = Task { [weak self, archive] in
      let detector = ClipboardHistoryOCR()
      let worker = Task.detached(priority: .utility) { [archive] in
        let data = try await archive.imageData(for: item)
        return try detector.recognize(data)
      }
      let outcome = await withTaskCancellationHandler {
        await worker.result
      } onCancel: {
        worker.cancel()
        detector.cancel()
      }
      guard let self else { return }
      if !Task.isCancelled, generation == session, visible {
        switch outcome {
        case .success(let text):
          // 写入完成后再开始下一张，避免重复调度尚未落盘的条目。
          update { $0.edit(item.id) { $0.recognizedText = text } }
          await writeTask?.value
        case .failure:
          // Vision 可能暂时不可用。跳过本轮，面板下次打开时仍可重试。
          recognitionFailures.insert(item.id)
          Self.logger.debug("Unable to recognize clipboard image text")
        }
      }
      recognitionTask = nil
      isIndexing = false
      startRecognition()
    }
  }
}

// ImageIO 的单次解码不能中断。串行处理预览，跳过等待期间已失效的选择。
private actor ClipboardHistoryPreview {
  func thumbnail(for item: ClipboardHistoryItem, archive: ClipboardHistoryArchive) async -> CGImage?
  {
    guard !Task.isCancelled, let data = try? await archive.imageData(for: item),
      !Task.isCancelled
    else { return nil }
    return ClipboardHistoryOCR.thumbnail(data, size: 320)
  }
}

final class ClipboardHistoryOCR: Sendable {
  private struct State {
    var request: VNRecognizeTextRequest?
    var cancelled = false
  }

  // 识别在后台顺序执行，只有 Vision 提供的取消方法从停止路径调用。
  private let state = OSAllocatedUnfairLock(uncheckedState: State())

  func cancel() {
    state.withLockUnchecked {
      $0.cancelled = true
      $0.request?.cancel()
    }
  }

  static func thumbnail(_ data: Data, size: Int) -> CGImage? {
    let options = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithData(data as CFData, options),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int,
      let height = properties[kCGImagePropertyPixelHeight] as? Int,
      (1...16_384).contains(width), (1...16_384).contains(height), width * height <= 48_000_000
    else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(
      source, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: size,
      ] as CFDictionary)
  }

  func recognize(_ data: Data) throws -> String {
    try Task.checkCancellation()
    guard let image = Self.thumbnail(data, size: 3000) else { return "" }
    let request = VNRecognizeTextRequest()
    let cancelled = state.withLockUnchecked {
      guard !$0.cancelled else { return true }
      $0.request = request
      return false
    }
    guard !cancelled else { throw CancellationError() }
    defer { state.withLockUnchecked { $0.request = nil } }
    request.recognitionLevel = .accurate
    request.automaticallyDetectsLanguage = true
    let supported = try request.supportedRecognitionLanguages()
    let preferred = Locale.preferredLanguages + ["zh-Hans", "zh-Hant", "en-US"]
    var languages: [String] = []
    for language in preferred {
      let match =
        supported.first { $0 == language }
        ?? supported.first {
          $0.split(separator: "-").first == language.split(separator: "-").first
        }
      if let match, !languages.contains(match) { languages.append(match) }
      if languages.count == 4 { break }
    }
    if !languages.isEmpty { request.recognitionLanguages = languages }
    try Task.checkCancellation()
    try VNImageRequestHandler(cgImage: image).perform([request])
    try Task.checkCancellation()
    let text = (request.results ?? []).prefix(128).compactMap {
      $0.topCandidates(1).first.map { String($0.string.prefix(256)) }
    }.joined(separator: "\n")
    return String(text.prefix(8192))
  }
}
