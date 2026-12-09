// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import FinderDocuments
import FinderSync
import Localization
import OSLog
import UniformTypeIdentifiers

final class FinderExtension: FIFinderSync {
  private let store = FinderDocumentStore.shared()
  private let logger = Logger(subsystem: "work.12306.xstats.app", category: "FinderExtension")
  private let containingApplicationURL = Bundle.main.bundleURL.deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  private lazy var menuIcon: NSImage? = {
    guard
      let iconURL = Bundle(url: containingApplicationURL)?
        .url(forResource: "AppIcon", withExtension: "icns"),
      let icon = NSImage(contentsOf: iconURL)
    else { return nil }
    icon.size = NSSize(width: 16, height: 16)
    icon.isTemplate = false
    return icon
  }()
  private var registeredEnabled: Bool?
  @MainActor private var uploadingSelection = false

  override init() {
    super.init()
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(configurationChanged),
      name: NSNotification.Name(FinderDocumentStore.changedNotification), object: nil)
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(configurationChanged),
      name: ImageUploadInbox.finderConfigurationChanged, object: nil)
    for notification in [
      NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
      NSWorkspace.didRenameVolumeNotification,
    ] {
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(mountedVolumesChanged), name: notification, object: nil)
    }
    configurationChanged()
  }

  deinit {
    DistributedNotificationCenter.default().removeObserver(self)
    NSWorkspace.shared.notificationCenter.removeObserver(self)
  }

  @objc private func configurationChanged() {
    reloadConfiguration(refreshVolumes: false)
  }

  @objc private func mountedVolumesChanged() {
    reloadConfiguration(refreshVolumes: true)
  }

  private func reloadConfiguration(refreshVolumes: Bool) {
    let documents = try? store?.configuration()
    let enabled = documents?.enabled == true || ImageUploadInbox.finderEnabled
    guard enabled != registeredEnabled || (refreshVolumes && enabled) else { return }
    // Finder Sync 的目录范围不跨挂载卷，网络共享和外置磁盘须单独登记。
    let volumes =
      enabled
      ? FileManager.default.mountedVolumeURLs(
        includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []
      : []
    let directories = FinderDocumentConfiguration(enabled: enabled)
      .directoryURLs(mountedVolumes: volumes)
    let controller = FIFinderSyncController.default()
    if controller.directoryURLs != directories {
      controller.directoryURLs = directories
    }
    registeredEnabled = enabled
    logger.notice(
      "Finder configuration loaded; enabled=\(enabled, privacy: .public); roots=\(directories.count, privacy: .public)"
    )
  }

  override func menu(for menuKind: FIMenuKind) -> NSMenu? {
    let configuration = try? store?.configuration()
    let menu = NSMenu()
    let target: URL?
    let action: Selector
    switch menuKind {
    case .contextualMenuForContainer:
      target = FIFinderSyncController.default().targetedURL()
      action = #selector(createDocumentInContainer(_:))
    case .contextualMenuForItems:
      target = singleSelectedItem()
      action = #selector(createDocumentAtSelectedItem(_:))
      if ImageUploadInbox.finderEnabled, imageSelection() != nil {
        let item = NSMenuItem(
          title: L10n.translate("上传图片", language: configuration?.language ?? .system),
          action: #selector(uploadSelectedImages), keyEquivalent: "")
        item.image = menuIcon
        item.target = self
        menu.addItem(item)
      }
    default:
      return nil
    }
    if let target, let configuration, configuration.permits(target),
      let documents = documentMenuItem(configuration: configuration, action: action)
    {
      menu.insertItem(documents, at: 0)
    }
    return menu.items.isEmpty ? nil : menu
  }

  private func documentMenuItem(configuration: FinderDocumentConfiguration, action: Selector)
    -> NSMenuItem?
  {
    let parent = NSMenuItem(
      title: L10n.translate("新建文档", language: configuration.language),
      action: nil, keyEquivalent: "")
    parent.image = menuIcon
    let documents = NSMenu()
    for (index, kind) in FinderDocumentKind.allCases.enumerated() {
      guard configuration.enabledKinds.contains(kind) else { continue }
      guard
        kind.isAvailable(applicationIsInstalled: {
          NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
        })
      else {
        continue
      }
      let title = L10n.translate(kind.title, language: configuration.language)
      let item = NSMenuItem(
        title: "\(title) (.\(kind.rawValue))", action: action, keyEquivalent: "")
      let type = UTType(filenameExtension: kind.rawValue) ?? .data
      let icon = NSWorkspace.shared.icon(for: type).copy() as? NSImage
      icon?.size = NSSize(width: 16, height: 16)
      item.image = icon
      item.tag = index
      item.target = self
      documents.addItem(item)
    }
    guard !documents.items.isEmpty else { return nil }
    parent.submenu = documents
    return parent
  }

  private func imageSelection() -> [URL]? {
    guard let selection = FIFinderSyncController.default().selectedItemURLs(),
      (1...ImageUploadInbox.maximumCount).contains(selection.count),
      selection.allSatisfy({
        $0.isFileURL && !$0.hasDirectoryPath
          && UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true
      })
    else { return nil }
    return selection
  }

  @MainActor @objc private func uploadSelectedImages() {
    guard !uploadingSelection, ImageUploadInbox.finderEnabled, let selection = imageSelection()
    else { return }
    uploadingSelection = true
    Task {
      defer { uploadingSelection = false }
      await stageSelectedImages(selection, askForReadAccess: true)
    }
  }

  @MainActor private func stageSelectedImages(_ selection: [URL], askForReadAccess: Bool) async {
    do {
      try await Task.detached(priority: .userInitiated) {
        try ImageUploadInbox.enqueueFinderSelection(selection)
      }.value
    } catch ImageUploadInbox.Failure.unreadableSelection where askForReadAccess {
      await requestReadAccess(to: selection)
      return
    } catch ImageUploadInbox.Failure.disabled {
      return
    } catch {
      showUploadError(error)
      return
    }

    do {
      try await ImageUploadInbox.openContainingApplicationIfNeeded()
    } catch {
      logger.error(
        "Unable to open XStats for queued Finder images: \(String(error.localizedDescription.prefix(256)), privacy: .private)"
      )
    }
  }

  @MainActor private func requestReadAccess(to selection: [URL]) async {
    let language = (try? store?.configuration())?.language ?? .system
    let panel = NSOpenPanel()
    panel.prompt = L10n.translate("上传图片", language: language)
    panel.message = L10n.translate(
      "请重新选择刚才在 Finder 中选中的图片，以允许 XStats 读取。", language: language)
    panel.directoryURL = selection.first?.deletingLastPathComponent()
    panel.allowedContentTypes = [.image]
    panel.resolvesAliases = false
    panel.allowsMultipleSelection = selection.count > 1
    let response = await withCheckedContinuation { continuation in
      panel.begin { continuation.resume(returning: $0) }
    }
    guard response == .OK else { return }
    let selectedPaths = Set(selection.map { $0.standardizedFileURL.path })
    guard panel.urls.count == selection.count,
      Set(panel.urls.map { $0.standardizedFileURL.path }) == selectedPaths
    else {
      showUploadError(ImageUploadInbox.Failure.invalidSelection)
      return
    }
    await stageSelectedImages(panel.urls, askForReadAccess: false)
  }

  @MainActor private func showUploadError(_ error: Error) {
    logger.error(
      "Unable to queue Finder images: \(String(error.localizedDescription.prefix(256)), privacy: .private)"
    )
    let language = (try? store?.configuration())?.language ?? .system
    let alert = NSAlert()
    alert.messageText = L10n.translate("上传图片", language: language)
    alert.informativeText = L10n.translate(
      "无法读取所选图片。请确认文件可访问、每张不超过 20 MB，且总大小不超过 50 MB。", language: language)
    alert.runModal()
  }

  private func singleSelectedItem() -> URL? {
    guard let selection = FIFinderSyncController.default().selectedItemURLs(),
      selection.count == 1
    else { return nil }
    return selection.first
  }

  @objc private func createDocumentInContainer(_ sender: NSMenuItem) {
    guard let target = FIFinderSyncController.default().targetedURL() else { return }
    createDocument(sender, at: target, fromSelection: false)
  }

  @objc private func createDocumentAtSelectedItem(_ sender: NSMenuItem) {
    guard let target = singleSelectedItem() else { return }
    createDocument(sender, at: target, fromSelection: true)
  }

  private func createDocument(_ sender: NSMenuItem, at target: URL, fromSelection: Bool) {
    guard FinderDocumentKind.allCases.indices.contains(sender.tag), let store else { return }
    let kind = FinderDocumentKind.allCases[sender.tag]
    let request =
      fromSelection
      ? FinderDocumentRequest(kind: kind, selectedItem: target)
      : FinderDocumentRequest(kind: kind, directory: target)
    do {
      let identifier = try store.enqueue(request)
      // 定向打开包含本扩展的主应用，避免其他构建抢占 URL scheme。
      let options = NSWorkspace.OpenConfiguration()
      options.activates = false
      NSWorkspace.shared.open(
        [FinderDocumentStore.launchURL(identifier)], withApplicationAt: containingApplicationURL,
        configuration: options
      ) { [logger] _, error in
        if let error {
          store.discard(identifier)
          logger.error(
            "Finder request delivery failed: \(String(error.localizedDescription.prefix(256)), privacy: .private)"
          )
        }
      }
    } catch {
      logger.error(
        "Finder request failed: \(String(error.localizedDescription.prefix(256)), privacy: .private)"
      )
    }
  }
}
