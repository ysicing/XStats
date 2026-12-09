// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import FinderDocuments
import Localization
import OSLog
import UniformTypeIdentifiers

final class ShareViewController: NSViewController {
  private let logger = Logger(subsystem: "work.12306.xstats.app", category: "ShareExtension")
  private var operation: Task<Void, Never>?
  private var loading: Progress?
  private var cancelButton: NSButton?
  private var handedOff = false

  override func loadView() {
    let label = NSTextField(
      wrappingLabelWithString: L10n.translate("正在准备图片…", language: .system))
    let progress = NSProgressIndicator()
    progress.style = .spinning
    progress.controlSize = .small
    progress.startAnimation(nil)
    let cancel = NSButton(
      title: L10n.translate("取消", language: .system), target: self,
      action: #selector(cancelShare))
    cancelButton = cancel
    cancel.keyEquivalent = "\u{1b}"
    let content = NSStackView(views: [progress, label, cancel])
    content.spacing = 8
    content.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
    view = content
    preferredContentSize = content.fittingSize
  }

  override func viewDidAppear() {
    super.viewDidAppear()
    guard operation == nil, let context = extensionContext else { return }
    operation = Task { [weak self] in
      await self?.handleShare(context)
    }
  }

  override func viewDidDisappear() {
    super.viewDidDisappear()
    guard !handedOff else { return }
    operation?.cancel()
    loading?.cancel()
  }

  @objc private func cancelShare() {
    guard !handedOff else { return }
    operation?.cancel()
    loading?.cancel()
    extensionContext?.cancelRequest(
      withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError, userInfo: nil))
  }

  private func handleShare(_ context: NSExtensionContext) async {
    do {
      let items = context.inputItems.compactMap { $0 as? NSExtensionItem }
      let attachments = items.flatMap { $0.attachments ?? [] }
      guard items.count == context.inputItems.count,
        (1...ImageUploadInbox.maximumCount).contains(attachments.count)
      else { throw ImageUploadInbox.Failure.invalidSelection }
      let staging = try ImageUploadInbox.Staging()
      var remaining = ImageUploadInbox.maximumBatchBytes
      for (index, attachment) in attachments.enumerated() {
        try Task.checkCancellation()
        remaining -= try await stage(
          attachment, in: staging, index: index, remainingBytes: remaining)
      }
      try Task.checkCancellation()
      try staging.publish()
      // 发布后主程序可立即领取，取消入口随所有权一起移交。
      handedOff = true
      cancelButton?.isEnabled = false
    } catch ImageUploadInbox.Failure.disabled {
      guard !Task.isCancelled else { return }
      context.cancelRequest(
        withError: NSError(
          domain: "work.12306.xstats.share", code: 2,
          userInfo: [
            NSLocalizedDescriptionKey: L10n.translate("功能未启用，启用后生效", language: .system)
          ]))
      return
    } catch ImageUploadInbox.Failure.full {
      guard !Task.isCancelled else { return }
      context.cancelRequest(
        withError: NSError(
          domain: "work.12306.xstats.share", code: 3,
          userInfo: [
            NSLocalizedDescriptionKey: L10n.translate("上传队列已满。", language: .system)
          ]))
      return
    } catch {
      guard !Task.isCancelled else { return }
      logger.error(
        "Unable to queue shared images: \(String(error.localizedDescription.prefix(256)), privacy: .private)"
      )
      context.cancelRequest(
        withError: NSError(
          domain: "work.12306.xstats.share", code: 1,
          userInfo: [
            NSLocalizedDescriptionKey: L10n.translate(
              "无法读取所选图片。请确认文件可访问、每张不超过 20 MB，且总大小不超过 50 MB。",
              language: .system)
          ]))
      return
    }

    do {
      try await ImageUploadInbox.openContainingApplicationIfNeeded()
    } catch {
      // 图片已入队。若系统未打开主程序，下次启动仍能领取。
      logger.error(
        "Unable to open XStats for queued shared images: \(String(error.localizedDescription.prefix(256)), privacy: .private)"
      )
    }
    guard !Task.isCancelled else { return }
    context.completeRequest(returningItems: [], completionHandler: nil)
  }

  private func stage(
    _ attachment: NSItemProvider, in staging: ImageUploadInbox.Staging, index: Int,
    remainingBytes: Int
  ) async throws -> Int {
    guard
      let identifier = attachment.registeredTypeIdentifiers.first(where: {
        UTType($0)?.conforms(to: .image) == true
      })
    else { throw ImageUploadInbox.Failure.invalidSelection }
    let name = attachment.suggestedName
    defer { loading = nil }
    return try await withCheckedThrowingContinuation { continuation in
      loading = attachment.loadFileRepresentation(forTypeIdentifier: identifier) { file, error in
        continuation.resume(
          with: Result {
            if let error { throw error }
            guard let file else { throw ImageUploadInbox.Failure.invalidSelection }
            // 系统可能在此回调返回时删除临时文件。
            return try staging.stage(
              file, index: index, remainingBytes: remainingBytes, suggestedName: name)
          })
      }
    }
  }
}
