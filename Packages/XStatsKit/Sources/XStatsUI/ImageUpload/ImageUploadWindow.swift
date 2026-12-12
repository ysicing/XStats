// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Darwin
import FinderDocuments
import ImageIO
import Localization
import OSLog
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable final class ImageUploadWindow: NSObject, NSWindowDelegate {
  enum Input: Sendable {
    case file(URL, inbox: Bool = false)
    case screenshot(CGImage)
    case clipboard(Data)

    var name: String {
      switch self {
      case .file(let path, let inbox):
        inbox ? ImageUploadInbox.displayName(for: path) : path.lastPathComponent
      case .screenshot: "Screenshot"
      case .clipboard: "Clipboard"
      }
    }

    var inboxURL: URL? {
      guard case .file(let url, inbox: true) = self else { return nil }
      return url
    }

    var memoryKind: MemoryInput? {
      switch self {
      case .file: nil
      case .screenshot: .screenshot
      case .clipboard: .clipboard
      }
    }
  }

  enum MemoryInput: Equatable {
    case screenshot, clipboard

    enum Admission: Equatable {
      case allowed, waiting, preserveRetryError
    }

    func admission(among queued: some Sequence<MemoryInput>, canRetry: Bool) -> Admission {
      guard queued.contains(self) else { return .allowed }
      return canRetry ? .preserveRetryError : .waiting
    }

    var waitingMessage: String {
      switch self {
      case .screenshot: tr("请等待上一张截图上传完成。")
      case .clipboard: tr("请等待上一张剪贴板图片上传完成。")
      }
    }
  }

  struct Job: Sendable {
    let input: Input
    let fileVersion: FileVersion?
    let id = UUID()
    let date = Date.now
    var target: ImageUploadTarget?
    var collisionSuffix: String?

    init(input: Input, target: ImageUploadTarget?) {
      self.input = input
      self.target = target
      // 版本必须在入队前确定，否则替换后的文件可能被当成用户选择的原图。
      if case .file(let url, _) = input {
        fileVersion = FileVersion(url)
      } else {
        fileVersion = nil
      }
    }
  }

  struct FileVersion: Equatable, Sendable {
    let device: dev_t
    let inode: ino_t
    let size: off_t
    let modificationTime: Int
    let modificationNanoseconds: Int
    let changeTime: Int
    let changeNanoseconds: Int

    init?(_ url: URL) {
      var info = stat()
      guard url.isFileURL, stat(url.path, &info) == 0 else { return nil }
      self.init(info)
    }

    init?(_ info: stat) {
      guard info.st_mode & S_IFMT == S_IFREG else { return nil }
      device = info.st_dev
      inode = info.st_ino
      size = info.st_size
      modificationTime = info.st_mtimespec.tv_sec
      modificationNanoseconds = info.st_mtimespec.tv_nsec
      changeTime = info.st_ctimespec.tv_sec
      changeNanoseconds = info.st_ctimespec.tv_nsec
    }
  }

  private struct Prepared: Sendable {
    let image: ImageUploadEncodedImage
    let key: String
    let thumbnail: Data?
  }

  nonisolated static let limit = 20_000_000
  private static let queueLimit = 20
  private static let logger = Logger(subsystem: Log.subsystem, category: "image-upload")
  let library = ImageUploadLibrary()
  // 共享容器的跨进程锁可能阻塞，启动清理、开关、领取和删除须保持提交顺序。
  let inboxQueue = DispatchQueue(label: "work.12306.xstats.image-upload.inbox", qos: .utility)
  @ObservationIgnored private var pasteTask: Task<Void, Never>?
  @ObservationIgnored private var window: NSWindow?
  @ObservationIgnored private var targetSettingsWindow: NSWindow?
  @ObservationIgnored private var targetSettings: ImageUploadTargetSettings?
  @ObservationIgnored private var entrySettingsWindow: NSWindow?
  @ObservationIgnored private var filePanel: NSOpenPanel?
  @ObservationIgnored private var operation: Task<Void, Never>?
  @ObservationIgnored private var cancellation: Task<Void, Never>?
  @ObservationIgnored private var operationID: UUID?
  @ObservationIgnored private var activeJobID: UUID?
  @ObservationIgnored private var queue: [Job] = []
  @ObservationIgnored private var draft: Input?
  @ObservationIgnored private var prepared: Prepared?
  @ObservationIgnored private var clipboardVersion: Int?
  @ObservationIgnored private var waitingForMemoryInput: MemoryInput?
  @ObservationIgnored private var statusItem: NSStatusItem?
  @ObservationIgnored private var popover: NSPopover?
  @ObservationIgnored private var statusDragView: ImageUploadStatusDropView?
  @ObservationIgnored private var appliedShortcuts: [HotKeyAction: HotKey]?
  @ObservationIgnored var onVisibilityChange: () -> Void = {}
  @ObservationIgnored var openShortcuts: () -> Void = {}
  @ObservationIgnored var openSyncSettings: () -> Void = {}
  @ObservationIgnored var applyShortcuts: ([HotKeyAction: HotKey]) -> Void = { _ in }
  @ObservationIgnored var onQueueSpaceAvailable: () -> Void = {}
  private(set) var currentName: String?
  private(set) var pendingName: String?
  private(set) var waitingCount = 0
  private(set) var progress: Double?
  private(set) var lastCopied: UUID?
  private(set) var error: String? {
    // 实际上传失败会替换排队提示，随后移出队列时只清掉仍在显示的排队提示。
    didSet { waitingForMemoryInput = nil }
  }
  private(set) var busy = false
  private(set) var canRetry = false
  private var enabled = false
  var isOpen: Bool { window != nil || targetSettingsWindow != nil || entrySettingsWindow != nil }
  var availableQueueSlots: Int { max(0, Self.queueLimit - queue.count) }

  func start(enabled: Bool) {
    self.enabled = enabled
    library.onPreferencesChange = { [weak self] preferences in
      guard let self else { return }
      reconcileVisibility()
      if preferences.shortcuts != appliedShortcuts {
        appliedShortcuts = preferences.shortcuts
        applyShortcuts(preferences.shortcuts)
      }
    }
    library.start()
  }

  func setEnabled(_ value: Bool) {
    guard enabled != value else { return }
    enabled = value
    reconcileVisibility()
    if !value { stop() }
  }

  private func reconcileVisibility() {
    let finder = library.preferences.showFinderAction
    inboxQueue.async { [enabled] in
      ImageUploadInbox.setAvailability(enabled: enabled, finderEnabled: finder)
    }
    setMenuBarVisible(enabled && library.preferences.showMenuBar)
  }

  func show(screenshot: CGImage? = nil) {
    guard enabled else { return }
    if window == nil {
      let uploadWindow = makeWindow(
        width: 690, height: 485, minimum: CGSize(width: 470, height: 400))
      setContent(ImageUploadView(model: self, compact: false), title: tr("图片上传"), in: uploadWindow)
      window = uploadWindow
      onVisibilityChange()
    }
    present(window)
    if let screenshot {
      draft = .screenshot(screenshot)
      pendingName = draft?.name
    }
  }

  func showTargetSettings() {
    guard enabled else { return }
    popover?.performClose(nil)
    if targetSettingsWindow == nil {
      let window = makeWindow(width: 640, height: 525, minimum: CGSize(width: 540, height: 400))
      window.titleVisibility = .hidden
      let settings = ImageUploadTargetSettings(library: library) { [weak window] in window?.close()
      }
      setContent(ImageUploadTargetSettingsView(settings: settings), title: tr("图床设置"), in: window)
      targetSettings = settings
      targetSettingsWindow = window
      onVisibilityChange()
    }
    present(targetSettingsWindow)
  }

  func showEntrySettings() {
    guard enabled else { return }
    if entrySettingsWindow == nil {
      let window = makeWindow(width: 570, height: 335, minimum: CGSize(width: 480, height: 280))
      setContent(entrySettings, title: tr("图片上传设置"), in: window)
      entrySettingsWindow = window
      onVisibilityChange()
    }
    present(entrySettingsWindow)
  }

  func refreshLanguage() {
    if let window {
      setContent(ImageUploadView(model: self, compact: false), title: tr("图片上传"), in: window)
    }
    if let targetSettingsWindow, let targetSettings {
      setContent(
        ImageUploadTargetSettingsView(settings: targetSettings), title: tr("图床设置"),
        in: targetSettingsWindow
      )
    }
    if let entrySettingsWindow {
      setContent(entrySettings, title: tr("图片上传设置"), in: entrySettingsWindow)
    }
    popover?.contentViewController = makePopoverContent()
    updateStatusItem()
  }

  private var entrySettings: ImageUploadEntrySettingsView {
    ImageUploadEntrySettingsView(
      library: library,
      openShortcuts: { [weak self] in
        self?.entrySettingsWindow?.close()
        self?.openShortcuts()
      },
      openSyncSettings: { [weak self] in
        self?.entrySettingsWindow?.close()
        self?.openSyncSettings()
      })
  }

  private func setContent<V: View>(_ view: V, title: String, in window: NSWindow) {
    let content = NSHostingView(rootView: localized(view))
    content.sizingOptions = []
    window.title = title
    window.contentView = content
  }

  private func localized<V: View>(_ view: V) -> some View {
    view.environment(\.locale, L10n.locale)
      .environment(\.layoutDirection, L10n.language.isRightToLeft ? .rightToLeft : .leftToRight)
  }

  private func makeWindow(width: CGFloat, height: CGFloat, minimum: CGSize) -> NSWindow {
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: width, height: height),
      styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false
    )
    window.delegate = self
    window.isReleasedWhenClosed = false
    window.contentMinSize = minimum
    window.center()
    return window
  }

  private func present(_ window: NSWindow?) {
    window?.deminiaturize(nil)
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard sender === targetSettingsWindow, let targetSettings else { return true }
    return targetSettings.requestWindowClose()
  }

  func windowWillClose(_ notification: Notification) {
    if notification.object as? NSWindow === window {
      draft = nil
      pendingName = nil
      window = nil
    }
    if notification.object as? NSWindow === targetSettingsWindow {
      targetSettingsWindow = nil
      targetSettings = nil
    }
    if notification.object as? NSWindow === entrySettingsWindow { entrySettingsWindow = nil }
    onVisibilityChange()
  }

  func stop() {
    pasteTask?.cancel()
    pasteTask = nil
    filePanel?.cancel(nil)
    window?.close()
    targetSettingsWindow?.close()
    entrySettingsWindow?.close()
    let activeJob = queue.first.flatMap { $0.id == activeJobID ? $0 : nil }
    if operation != nil {
      cancelOperation(discarding: activeJob)
    } else {
      finishOperation()
    }
    for job in queue where job.id != activeJob?.id { removeInboxFile(job.input) }
    queue.removeAll()
    prepared = nil
    draft = nil
    pendingName = nil
    canRetry = false
    error = nil
    updateQueue()
    setMenuBarVisible(false)
  }

  func prepareForTermination(pendingClaim: Task<Void, Never>?) async {
    enabled = false
    stop()
    await cancellation?.value
    // 领取结果回到主线程后才会提交清理，须先等交接完成再排空收件箱队列。
    await pendingClaim?.value
    await withCheckedContinuation { continuation in
      inboxQueue.async { continuation.resume() }
    }
  }

  func receiveInbox(_ urls: [URL], target: ImageUploadTarget?, dataset: String?, showsWindow: Bool)
  {
    guard !urls.isEmpty else { return }
    if showsWindow { show() }
    // 等锁期间可能加入了发往新目标的批次，发生切换时由用户重试确认。
    let pinned = library.isCurrentSelection(target, dataset: dataset) ? target : nil
    enqueue(urls.map { .file($0, inbox: true) }, target: pinned)
  }

  func showFinderUploadFailure(_ failure: Error) {
    guard enabled else { return }
    show()
    switch failure as? ImageUploadInbox.Failure {
    case .full:
      error = tr("上传队列已满。")
    default:
      error = tr("无法读取所选图片。请确认文件可访问、每张不超过 20 MB，且总大小不超过 50 MB。")
    }
  }

  func chooseFiles() {
    guard enabled, filePanel == nil else { return }
    popover?.performClose(nil)
    show()
    guard let window else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image]
    panel.allowsMultipleSelection = true
    filePanel = panel
    panel.beginSheetModal(for: window) { [weak self] result in
      guard let self, filePanel === panel else { return }
      filePanel = nil
      if result == .OK { enqueue(panel.urls.map { .file($0) }) }
    }
  }

  func paste() {
    guard enabled, pasteTask == nil else { return }
    let count = NSPasteboard.general.changeCount
    let target = library.selected
    let dataset = library.datasetID
    let allowImage = !queue.contains { $0.input.memoryKind == .clipboard }
    pasteTask = Task {
      let inputs = await Self.readClipboard(count: count, allowImage: allowImage)
      guard !Task.isCancelled else { return }
      pasteTask = nil
      guard enabled, NSPasteboard.general.changeCount == count else { return }
      guard library.isCurrentSelection(target, dataset: dataset) else {
        error = S3ImageUpload.Failure.targetChanged.localizedDescription
        return
      }
      if inputs.first?.memoryKind == .clipboard || inputs.isEmpty {
        guard canEnqueue(.clipboard) else { return }
        guard case .clipboard(let data) = inputs.first else {
          error = S3ImageUpload.Failure.clipboard.localizedDescription
          return
        }
        guard data.count <= Self.limit else {
          error = S3ImageUpload.Failure.size.localizedDescription
          return
        }
      }
      enqueue(inputs)
    }
  }

  @concurrent nonisolated private static func readClipboard(count: Int, allowImage: Bool) async
    -> [Input]
  {
    let clipboard = NSPasteboard.general
    guard !Task.isCancelled, clipboard.changeCount == count else { return [] }
    if let files = clipboard.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty
    {
      return files.map { .file($0) }
    }
    guard allowImage, let data = clipboard.data(forType: .png) ?? clipboard.data(forType: .tiff)
    else { return [] }
    return [.clipboard(data)]
  }

  func uploadDraft() {
    guard let draft else { return }
    guard canEnqueue(.screenshot) else { return }
    guard queue.count < Self.queueLimit else {
      error = tr("上传队列已满。")
      return
    }
    self.draft = nil
    pendingName = nil
    enqueue([draft])
  }

  private func canEnqueue(_ input: MemoryInput) -> Bool {
    switch input.admission(among: queue.lazy.compactMap { $0.input.memoryKind }, canRetry: canRetry)
    {
    case .allowed: return true
    case .waiting:
      error = input.waitingMessage
      waitingForMemoryInput = input
      return false
    case .preserveRetryError: return false
    }
  }

  func discardDraft() {
    draft = nil
    pendingName = nil
  }

  func enqueue(_ inputs: [Input]) {
    enqueue(inputs, target: library.selected)
  }

  private func enqueue(_ inputs: [Input], target: ImageUploadTarget?) {
    guard !inputs.isEmpty else { return }
    guard enabled else {
      for input in inputs { removeInboxFile(input) }
      return
    }
    let space = availableQueueSlots
    if !busy, !canRetry { error = nil }
    if queue.isEmpty { clipboardVersion = NSPasteboard.general.changeCount }
    for input in inputs.prefix(space) {
      queue.append(Job(input: input, target: target))
    }
    for input in inputs.dropFirst(space) { removeInboxFile(input) }
    if inputs.count > space { error = tr("上传队列已满，部分图片未加入。") }
    updateQueue()
    if !canRetry { processNext() }
  }

  func retry() {
    guard !busy else { return }
    if queue.first?.target == nil, let selected = library.selected {
      // 用户重试时才给未指定目标的图片绑定当前选择。
      for index in queue.indices where queue[index].target == nil { queue[index].target = selected }
    }
    canRetry = false
    error = nil
    processNext()
  }

  func skip() {
    guard let job = queue.first else { return }
    if job.id == activeJobID {
      cancelOperation(discarding: job)
    } else {
      discard(job)
    }
  }

  private func cancelOperation(discarding job: Job?) {
    guard let active = operation, operationID != nil else { return }
    operationID = nil
    active.cancel()
    // 等编码或请求真正收尾。关闭功能后可能已清空旧队列，仍要释放任务。
    cancellation = Task { [weak self] in
      await active.value
      guard let self else { return }
      cancellation = nil
      finishOperation()
      if let job, queue.first?.id == job.id {
        discard(job)
      } else {
        if let job { removeInboxFile(job.input) }
        processNext()
      }
    }
  }

  private func discard(_ job: Job) {
    guard queue.first?.id == job.id else { return }
    removeInboxFile(job.input)
    queue.removeFirst()
    canRetry = false
    error = nil
    prepared = nil
    updateQueue()
    onQueueSpaceAvailable()
    processNext()
  }

  private func updateQueue() {
    if let waitingForMemoryInput,
      !queue.contains(where: { $0.input.memoryKind == waitingForMemoryInput })
    {
      error = nil
    }
    currentName = queue.first?.input.name
    waitingCount = max(queue.count - 1, 0)
    if queue.isEmpty { progress = nil }
    updateStatusItem()
  }

  private func processNext() {
    guard enabled, operation == nil, let first = queue.first else { return }
    let target: ImageUploadTarget
    if let pinned = first.target {
      // 排队的图片只属于入队时选定的目的地。目标删除或换桶后需要重新明确入队。
      guard
        let current = library.targets.first(where: {
          $0.id == pinned.id && $0.credentialScope == pinned.credentialScope
            && $0.signingRegion == pinned.signingRegion
        })
      else {
        prepared = nil
        canRetry = true
        error = tr("原上传目标已移除或更改。请跳过此项，选好目标后重新添加图片。")
        return
      }
      if current != pinned { prepared = nil }
      target = current
    } else {
      canRetry = true
      error =
        library.targets.isEmpty ? tr("请先配置上传目标。") : tr("请先选择上传目标。")
      return
    }
    queue[0].target = target
    let id = UUID()
    operationID = id
    activeJobID = first.id
    busy = true
    progress = nil
    updateStatusItem()
    let dataset = library.datasetID
    operation = Task { [weak self] in
      guard let self else { return }
      do {
        try Task.checkCancellation()
        let asset = try await prepare(first, target: target, cached: prepared)
        guard operationID == id, !Task.isCancelled else { return }
        guard library.datasetID == dataset, library.targets.contains(target) else {
          finishOperation()
          prepared = nil
          canRetry = true
          error = tr("上传目标设置已更改，请重试。")
          return
        }
        // 编码过程中可能修改凭据，仅在发送前读取一次，并重新核对目标和操作代次。
        let credentialVersion = library.credentialVersions[target.id]
        let loaded = try await ImageUploadCredentials.fetch(for: target)
        guard operationID == id, !Task.isCancelled else { return }
        guard library.datasetID == dataset, library.targets.contains(target),
          credentialVersion == library.credentialVersions[target.id]
        else {
          throw S3ImageUpload.Failure.targetChanged
        }
        guard let credentials = loaded else {
          finishOperation()
          canRetry = true
          error = tr("请在这台 Mac 为上传目标配置凭据。")
          return
        }
        let transport = target.transport(credentials: credentials)
        prepared = asset
        progress = 0
        updateStatusItem()
        let link = try await transport.upload(
          key: asset.key, contentType: asset.image.contentType, data: asset.image.data,
          cdnSuffix: target.cdnSuffix, preventsOverwrite: true
        ) { [weak self] fraction in
          let percent = Int(fraction * 100)
          Task { @MainActor in
            guard let self, self.operationID == id,
              percent > Int((self.progress ?? 0) * 100)
            else { return }
            self.progress = Double(percent) / 100
            self.updateStatusItem()
          }
        }
        guard operationID == id, !Task.isCancelled else { return }
        // 上传期间可调整复制格式，切换同步数据集时仍使用该上传所属图床的配置。
        let copyTarget =
          library.datasetID == dataset
          ? library.targets.first(where: { $0.id == target.id }) ?? target : target
        let defaultCopyFormat = copyTarget.defaultCopyFormat
        let record = ImageUploadRecord(
          id: first.id, targetID: target.id, targetName: target.name,
          name: (first.input.name as NSString).deletingPathExtension + "."
            + asset.image.fileExtension,
          link: link, date: .now,
          visibleLinkFormats: copyTarget.visibleLinkFormats, thumbnail: asset.thumbnail)
        library.add(record, in: dataset)
        if let defaultCopyFormat, NSPasteboard.general.changeCount == clipboardVersion {
          copy(record, format: defaultCopyFormat)
          clipboardVersion = NSPasteboard.general.changeCount
        }
        Self.logger.info("Image upload completed")
        removeInboxFile(first.input)
        finishOperation()
        queue.removeFirst()
        prepared = nil
        updateQueue()
        onQueueSpaceAvailable()
        processNext()
      } catch {
        guard operationID == id, !Task.isCancelled else { return }
        finishOperation()
        canRetry = true
        if case .rejected(412)? = error as? S3ImageUpload.Failure {
          queue[0].collisionSuffix = UUID().uuidString.prefix(8).lowercased()
          prepared = nil
          self.error = tr("目标上已有同名对象。重试将使用新文件名。")
        } else if let localized = error as? LocalizedError, let message = localized.errorDescription
        {
          self.error = message
        } else {
          self.error = S3ImageUpload.Failure.image.localizedDescription
        }
        Self.logger.error("Image upload failed")
      }
    }
  }

  private func finishOperation() {
    operationID = nil
    activeJobID = nil
    operation = nil
    progress = nil
    busy = false
    updateStatusItem()
  }

  private func removeInboxFile(_ input: Input) {
    if let url = input.inboxURL {
      inboxQueue.async { ImageUploadInbox.remove(url) }
    }
  }

  @concurrent nonisolated private func prepare(
    _ job: Job, target: ImageUploadTarget, cached: Prepared?
  ) async throws -> Prepared {
    if let cached { return cached }
    let image: ImageUploadEncodedImage
    switch job.input {
    case .file(let url, _):
      guard let expected = job.fileVersion else { throw S3ImageUpload.Failure.image }
      let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
      guard descriptor >= 0 else { throw S3ImageUpload.Failure.image }
      let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
      defer { try? handle.close() }
      var info = stat()
      guard fstat(descriptor, &info) == 0, FileVersion(info) == expected else {
        throw S3ImageUpload.Failure.image
      }
      let data = try handle.read(upToCount: Self.limit + 1) ?? Data()
      guard fstat(descriptor, &info) == 0, FileVersion(info) == expected else {
        throw S3ImageUpload.Failure.image
      }
      image = try ImageUploadProcessing.prepare(data: data, options: target.processing)
    case .screenshot(let screenshot):
      image = try ImageUploadProcessing.prepare(image: screenshot, options: target.processing)
    case .clipboard(let data):
      var options = target.processing
      if options.format == .original,
        CGImageSourceCreateWithData(data as CFData, nil)
          .flatMap({ CGImageSourceGetType($0) as String? }) == UTType.tiff.identifier
      {
        options.format = .png
      }
      image = try ImageUploadProcessing.prepare(data: data, options: options)
    }
    try Task.checkCancellation()
    var key = try target.objectKey(for: image, id: job.id, date: job.date)
    if let suffix = job.collisionSuffix {
      key = key.dropLast(image.fileExtension.count + 1) + "-\(suffix).\(image.fileExtension)"
      _ = try S3ImageUpload.encodedObjectPath(key)
    }
    return Prepared(
      image: image, key: key, thumbnail: ImageUploadProcessing.thumbnail(for: image.data))
  }

  func copy(_ record: ImageUploadRecord, format: ImageUploadLinkFormat) {
    let clipboard = NSPasteboard.general
    clipboard.clearContents()
    if clipboard.setString(format.render(record.link), forType: .string) {
      lastCopied = record.id
    }
  }

  func closePopover() { popover?.performClose(nil) }

  private func setMenuBarVisible(_ visible: Bool) {
    if !visible {
      closePopover()
      if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
      statusItem = nil
      statusDragView = nil
      popover = nil
      return
    }
    guard statusItem == nil else { return }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    statusItem = item
    guard let button = item.button else { return }
    button.imagePosition = .imageLeading
    button.target = self
    button.action = #selector(togglePopover)
    let dropView = ImageUploadStatusDropView(frame: button.bounds)
    dropView.autoresizingMask = [.width, .height]
    dropView.onDrop = { [weak self] urls in
      guard let self else { return }
      openPopover()
      enqueue(urls.map { .file($0) })
    }
    dropView.onClick = { [weak self] in self?.togglePopover() }
    button.addSubview(dropView)
    statusDragView = dropView
    updateStatusItem()
  }

  @objc private func togglePopover() {
    if popover?.isShown == true { closePopover() } else { openPopover() }
  }

  private func openPopover() {
    guard let button = statusItem?.button else { return }
    if popover == nil {
      let panel = NSPopover()
      panel.behavior = .transient
      panel.contentViewController = makePopoverContent()
      popover = panel
    }
    if let popover, !popover.isShown, let content = popover.contentViewController {
      // 菜单栏按钮的外观会受桌面背景影响，弹窗应使用应用当前外观。
      popover.appearance = NSApp.effectiveAppearance
      // 历史增减会改变内容高度，打开前同步尺寸，避免 AppKit 按旧高度定位。
      popover.contentSize = content.view.fittingSize
      popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }
  }

  private func makePopoverContent() -> NSViewController {
    NSHostingController(
      rootView: localized(
        ImageUploadView(model: self, compact: true)
          .background(Color(nsColor: .windowBackgroundColor))
      ))
  }

  private func updateStatusItem() {
    guard let button = statusItem?.button else { return }
    let symbol = busy ? "arrow.up.circle" : "icloud.and.arrow.up"
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tr("图片上传"))
    button.image?.isTemplate = true
    button.title = progress.map { " \($0.formatted(.percent.locale(L10n.locale)))" } ?? ""
    button.toolTip = tr("图片上传")
  }
}

@MainActor private final class ImageUploadStatusDropView: NSView {
  var onDrop: ([URL]) -> Void = { _ in }
  var onClick: () -> Void = {}

  override init(frame: NSRect) {
    super.init(frame: frame)
    registerForDraggedTypes([.fileURL])
    setAccessibilityElement(false)
  }

  required init?(coder: NSCoder) { nil }

  override func mouseDown(with event: NSEvent) {}
  override func mouseUp(with event: NSEvent) {
    if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick() }
  }

  override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
    (sender.draggingPasteboard.canReadObject(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])) ? .copy : []
  }

  override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    guard
      let urls = sender.draggingPasteboard.readObjects(
        forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty
    else { return false }
    onDrop(urls)
    return true
  }
}

extension ImageUploadProcessing.Failure: LocalizedError {
  var errorDescription: String? {
    switch self {
    case .invalidImage: S3ImageUpload.Failure.image.localizedDescription
    case .sizeLimit: tr("图片尺寸或大小超过限制。")
    case .multipleFrames: tr("图片包含多个画面，不能转换或清除元数据。")
    case .formatUnavailable: tr("当前 Mac 不支持此输出格式。")
    case .encodingFailed: tr("图片编码失败。")
    }
  }
}
