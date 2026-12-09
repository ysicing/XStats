// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

@MainActor @Observable final class ImageUploadTargetSettings {
  enum DiscardAction: Equatable {
    case closeWindow, returnToList, reload
  }

  enum FilenameTemplateChoice: String, CaseIterable {
    case shortID = "{shortid}"
    case timestamp = "{timestamp}"
    case contentHash = "{md5}"
    case custom = ""
  }

  let library: ImageUploadLibrary
  private let closeWindow: () -> Void
  private(set) var editor: Editor?
  private(set) var returningTo: UUID?
  var pendingDiscard: DiscardAction?

  init(library: ImageUploadLibrary, closeWindow: @escaping () -> Void) {
    self.library = library
    self.closeWindow = closeWindow
    if library.targets.isEmpty {
      editor = Editor(target: nil, closesOnCancel: true)
    }
  }

  func add() {
    editor = Editor(target: nil)
  }

  func edit(_ target: ImageUploadTarget) {
    editor = Editor(target: target)
  }

  func requestWindowClose() -> Bool {
    guard editor?.hasEdits == true else { return true }
    if pendingDiscard == nil { pendingDiscard = .closeWindow }
    return false
  }

  func cancel() {
    requestDiscard(editor?.closesOnCancel == true ? .closeWindow : .returnToList)
  }

  func reload() {
    requestDiscard(.reload)
  }

  private func requestDiscard(_ action: DiscardAction) {
    if editor?.hasEdits == true {
      pendingDiscard = action
    } else {
      discard(action)
    }
  }

  func discard(_ action: DiscardAction) {
    let id = editor?.baseline?.id
    pendingDiscard = nil
    switch action {
    case .closeWindow:
      editor = nil
      closeWindow()
    case .returnToList:
      showList(focusing: id)
    case .reload:
      if let target = library.targets.first(where: { $0.id == id }) {
        edit(target)
      } else {
        showList()
      }
    }
  }

  func save() {
    guard let editor else { return }
    do {
      try library.save(
        editor.draft, baseline: editor.baseline, credentials: editor.editedCredentials)
      showList(focusing: editor.draft.id)
    } catch {
      editor.error = error
    }
  }

  func remove() {
    guard let editor, let baseline = editor.baseline else { return }
    do {
      try library.remove(baseline)
      showList()
    } catch {
      editor.error = error
    }
  }

  private func showList(focusing id: UUID? = nil) {
    returningTo = id
    editor = nil
  }

  @MainActor @Observable final class Editor {
    let baseline: ImageUploadTarget?
    let closesOnCancel: Bool
    private let original: ImageUploadTarget
    private var storedCredentials: ImageUploadCredentials?
    private var customFilenameTemplate: String?

    var draft: ImageUploadTarget
    private(set) var filenameTemplateChoice: FilenameTemplateChoice
    var credentials = ImageUploadCredentials()
    var error: Error?

    var needsReload: Bool { (error as? S3ImageUpload.Failure) == .targetChanged }
    var hasEdits: Bool { draft != original || editedCredentials != nil }
    var editedCredentials: ImageUploadCredentials? {
      let saved = draft.credentialScope == baseline?.credentialScope ? storedCredentials : nil
      return credentials == (saved ?? ImageUploadCredentials()) ? nil : credentials
    }

    init(target: ImageUploadTarget?, closesOnCancel: Bool = false) {
      let original = target ?? ImageUploadTarget(provider: .minio, region: "")
      self.original = original
      self.draft = original
      self.baseline = target
      self.closesOnCancel = closesOnCancel
      let template = original.filenameTemplate
      filenameTemplateChoice =
        template.isEmpty ? .shortID : FilenameTemplateChoice(rawValue: template) ?? .custom
      guard let target else { return }
      do {
        storedCredentials = try ImageUploadCredentials.load(for: target)
        credentials = storedCredentials ?? ImageUploadCredentials()
      } catch {
        self.error = error
      }
    }

    func selectFilenameTemplate(_ choice: FilenameTemplateChoice) {
      guard choice != filenameTemplateChoice else { return }
      if filenameTemplateChoice == .custom {
        customFilenameTemplate = draft.filenameTemplate
      }
      filenameTemplateChoice = choice
      draft.filenameTemplate =
        choice == .custom ? customFilenameTemplate ?? draft.filenameTemplate : choice.rawValue
    }

    func changeProvider(_ provider: ImageUploadProvider) {
      if draft.providerPreset == .r2, draft.region == "auto", provider != .r2 {
        draft.region = ""
      }
      draft.provider = provider
      if !needsReload { error = nil }
    }

    func changeDestination(_ field: WritableKeyPath<ImageUploadTarget, String>, to value: String) {
      guard draft[keyPath: field] != value else { return }
      draft.provider = draft.providerPreset
      draft[keyPath: field] = value
      // 新建时凭据尚未绑定目标。已有图床则要求重新录入，避免向不同目标使用原凭据。
      guard let baseline else { return }
      if draft.credentialScope == baseline.credentialScope {
        credentials = storedCredentials ?? ImageUploadCredentials()
        if !needsReload { error = nil }
        return
      }
      if !credentials.isEmpty, !needsReload {
        error = S3ImageUpload.Failure.credentialsRequiredForDestinationChange
      }
      credentials = ImageUploadCredentials()
    }
  }
}
