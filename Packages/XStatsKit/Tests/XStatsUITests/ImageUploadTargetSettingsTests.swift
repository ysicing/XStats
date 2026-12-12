// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

@MainActor struct ImageUploadTargetSettingsTests {
  @Test func terminationDrainsCleanupSubmittedByAPendingClaim() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try Data([1]).write(to: url)
    let window = ImageUploadWindow()
    let queue = window.inboxQueue
    let claim = Task {
      // 模拟领取完成后回到主线程，再向同一串行队列提交副本清理。
      await withCheckedContinuation { continuation in
        queue.async { continuation.resume() }
      }
      queue.async { try? FileManager.default.removeItem(at: url) }
    }
    await window.prepareForTermination(pendingClaim: claim)
    #expect(!FileManager.default.fileExists(atPath: url.path))
  }

  @Test func queuedFileDoesNotAdoptAReplacementAtTheSamePath() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try Data([1, 2]).write(to: url)
    let job = ImageUploadWindow.Job(input: .file(url), target: nil)
    let version = try #require(job.fileVersion)
    #expect(version == ImageUploadWindow.FileVersion(url))
    try Data([3, 4]).write(to: url, options: .atomic)
    #expect(job.fileVersion != ImageUploadWindow.FileVersion(url))
  }

  @Test func selectionAndLocalCredentialsCanChangeWithoutRemovingTheTarget() throws {
    let suite = "ImageUploadTargetSettings.pending.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = ImageUploadLibrary(defaults: defaults, saveCredentials: { _, _ in })
    let first = ImageUploadTarget(
      name: "A", endpoint: "https://storage.example.test", bucket: "first")
    let second = ImageUploadTarget(
      name: "B", endpoint: "https://storage.example.test", bucket: "second")
    try library.save(first, baseline: nil, credentials: nil)
    try library.save(second, baseline: nil, credentials: nil)
    let selected = try #require(library.selected)
    #expect(library.isCurrentSelection(selected, dataset: nil))
    library.changePreferences { $0.targetID = second.id }
    #expect(library.targets.contains(selected))
    #expect(!library.isCurrentSelection(selected, dataset: nil))
    #expect(!library.isCurrentSelection(second, dataset: "another-dataset"))

    let before = library.credentialVersions[first.id]
    try library.save(
      first, baseline: first, credentials: .init(accessKey: "fixture", secretKey: "fixture"))
    let replaced = library.credentialVersions[first.id]
    #expect(replaced != before)
    try library.save(first, baseline: first, credentials: .init())
    #expect(library.credentialVersions[first.id] != replaced)
    #expect(library.credentialVersions[second.id] == nil)
    #expect(library.targets.contains(first))
  }

  @Test func duplicateMemoryInputWaitsWithoutReplacingRetryFailure() {
    let screenshot = ImageUploadWindow.MemoryInput.screenshot
    let clipboard = ImageUploadWindow.MemoryInput.clipboard
    for (input, other) in [(screenshot, clipboard), (clipboard, screenshot)] {
      #expect(input.admission(among: [other], canRetry: false) == .allowed)
      #expect(input.admission(among: [other, input], canRetry: false) == .waiting)
      #expect(input.admission(among: [input], canRetry: true) == .preserveRetryError)
    }
  }

  @Test func providerUsesTheSelectedValueAndMustBePresentInSavedData() throws {
    let editor = ImageUploadTargetSettings.Editor(target: nil)
    #expect(editor.draft.provider == .minio)
    editor.changeDestination(\.endpoint, to: "https://account.r2.cloudflarestorage.com")
    #expect(editor.draft.provider == .minio)
    #expect(editor.draft.signingRegion == ImageUploadProvider.defaultSigningRegion)
    editor.changeProvider(.r2)
    #expect(editor.draft.signingRegion == "auto")
    editor.changeDestination(\.bucket, to: "images")
    let encoded = try JSONEncoder().encode(editor.draft)
    #expect(try JSONDecoder().decode(ImageUploadTarget.self, from: encoded) == editor.draft)

    var fields = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    #expect(fields.removeValue(forKey: "provider") as? String == "r2")
    let missingProvider = try JSONSerialization.data(withJSONObject: fields)
    do {
      _ = try JSONDecoder().decode(ImageUploadTarget.self, from: missingProvider)
      Issue.record("Expected decoding to reject the missing provider")
    } catch DecodingError.keyNotFound(let key, _) {
      #expect(key.stringValue == "provider")
    }
  }

  @Test func changingDestinationRemovesOldCredentialsOnlyAfterSavingNewOnes() throws {
    let suite = "ImageUploadTargetSettings.credentials.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let original = ImageUploadTarget(
      name: "Fixture", endpoint: "https://storage.example.test", bucket: "images")
    let service = "work.12306.xstats.image-upload." + original.id.uuidString
    var stored: [String: ImageUploadCredentials] = [:]
    var rejectSave = false
    let library = ImageUploadLibrary(
      defaults: defaults,
      saveCredentials: { credentials, target in
        if rejectSave { throw S3ImageUpload.Failure.keychain }
        stored[target.credentialScope.keychainAccount] = credentials
      },
      removeCredentials: { removedService, account in
        #expect(removedService == service)
        let account = try #require(account)
        #expect(stored.count == 2)
        stored.removeValue(forKey: account)
      })
    let old = ImageUploadCredentials(accessKey: "old-test-key", secretKey: "old-test-secret")
    try library.save(original, baseline: nil, credentials: old)
    var edited = original
    edited.bucket = "new-images"
    let new = ImageUploadCredentials(accessKey: "new-test-key", secretKey: "new-test-secret")

    rejectSave = true
    #expect(throws: S3ImageUpload.Failure.keychain) {
      try library.save(edited, baseline: original, credentials: new)
    }
    #expect(stored == [original.credentialScope.keychainAccount: old])
    #expect(library.targets == [original])

    rejectSave = false
    try library.save(edited, baseline: original, credentials: new)
    #expect(stored == [edited.credentialScope.keychainAccount: new])
    #expect(library.targets == [edited])
  }

  @Test func firstOpenAddsDirectlyAndSavingReturnsToTheList() throws {
    let suite = "ImageUploadTargetSettings.first.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = ImageUploadLibrary(defaults: defaults)

    var closed = false
    let settings = ImageUploadTargetSettings(library: library) { closed = true }
    let editor = try #require(settings.editor)
    #expect(editor.closesOnCancel)
    #expect(editor.draft.provider == .minio)
    #expect(editor.draft.region.isEmpty)
    #expect(settings.requestWindowClose())
    editor.draft.name = "Fixture"
    settings.save()
    #expect(settings.editor === editor)
    #expect(editor.error as? S3ImageUpload.Failure == .invalidEndpoint)

    editor.draft.endpoint = "https://storage.example.test"
    editor.draft.bucket = "images"
    editor.draft.publicBaseURL = "https://cdn.example.test\n附带的说明"
    settings.save()
    #expect(settings.editor === editor)
    #expect(editor.error as? S3ImageUpload.Failure == .multilinePublicAddress)
    #expect(library.targets.isEmpty)

    editor.draft.publicBaseURL = " \r\nhttps://cdn.example.test\r\n\t"
    settings.save()
    #expect(!closed)
    #expect(settings.editor == nil)
    #expect(settings.returningTo == editor.draft.id)
    #expect(library.selected?.id == editor.draft.id)
    #expect(library.selected?.region == "us-east-1")
    #expect(library.selected?.publicBaseURL == "https://cdn.example.test")

    let reopened = ImageUploadTargetSettings(library: library) {}
    #expect(reopened.editor == nil)
    #expect(library.targets.count == 1)
  }

  @Test func editingAndAddingFromTheListCanReturnWithoutSaving() throws {
    let suite = "ImageUploadTargetSettings.edit.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = ImageUploadLibrary(defaults: defaults)
    let target = ImageUploadTarget(
      name: "Fixture", endpoint: "https://storage.example.test", bucket: "images")
    try library.save(target, baseline: nil, credentials: nil)

    let settings = ImageUploadTargetSettings(library: library) {}
    settings.edit(target)
    let editor = try #require(settings.editor)
    #expect(editor.draft.provider == .minio)
    editor.draft.name = "Unsaved"
    settings.cancel()
    #expect(settings.pendingDiscard == .returnToList)
    #expect(settings.editor === editor)
    #expect(library.targets == [target])

    settings.discard(.returnToList)
    #expect(settings.editor == nil)
    #expect(settings.returningTo == target.id)

    settings.add()
    #expect(settings.editor?.draft.provider == .minio)
    settings.cancel()
    #expect(settings.editor == nil)
    #expect(library.targets == [target])
  }

  @Test func choosingCopyFormatsKeepsTheDefaultVisibleAndAllowsNone() {
    var target = ImageUploadTarget()
    #expect(target.displayedLinkFormats == [.url, .html, .markdown, .bbcode])
    #expect(target.defaultCopyFormat == .markdown)

    target.defaultCopyFormat = .bbcode
    target.setLinkFormat(.bbcode, visible: false)
    #expect(target.displayedLinkFormats == [.url, .html, .markdown])
    #expect(target.defaultCopyFormat == .url)
    target.defaultCopyFormat = .bbcode
    #expect(target.defaultCopyFormat == .url)

    for format in target.displayedLinkFormats {
      target.setLinkFormat(format, visible: false)
    }
    #expect(target.displayedLinkFormats.isEmpty)
    #expect(target.defaultCopyFormat == nil)

    target.setLinkFormat(.html, visible: true)
    #expect(target.defaultCopyFormat == .html)
  }

  @Test func filenamePresetsRestoreExistingCustomTemplatesAndKeepCustomEditingActive() {
    let newEditor = ImageUploadTargetSettings.Editor(target: nil)
    #expect(newEditor.filenameTemplateChoice == .shortID)
    newEditor.selectFilenameTemplate(.timestamp)
    #expect(newEditor.draft.filenameTemplate == "{timestamp}")
    newEditor.selectFilenameTemplate(.contentHash)
    #expect(newEditor.draft.filenameTemplate == "{md5}")
    newEditor.selectFilenameTemplate(.custom)
    #expect(newEditor.draft.filenameTemplate == "{md5}")
    #expect(newEditor.filenameTemplateChoice == .custom)

    var target = ImageUploadTarget()
    target.filenameTemplate = "capture-{timestamp}-{shortid}"
    let editor = ImageUploadTargetSettings.Editor(target: target)
    #expect(editor.filenameTemplateChoice == .custom)
    #expect(!editor.hasEdits)
    editor.selectFilenameTemplate(.shortID)
    #expect(editor.draft.filenameTemplate == "{shortid}")
    editor.selectFilenameTemplate(.custom)
    #expect(editor.draft.filenameTemplate == target.filenameTemplate)
    #expect(!editor.hasEdits)
    editor.draft.filenameTemplate = "{shortid}"
    #expect(editor.filenameTemplateChoice == .custom)
    editor.draft.filenameTemplate += "-preview"
    #expect(editor.draft.filenameTemplate == "{shortid}-preview")
  }

  @Test func savedFormatSelectionUpdatesHistoryAndSurvivesReopening() throws {
    let suite = "ImageUploadTargetSettings.copyFormats.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = ImageUploadLibrary(defaults: defaults)
    library.start()
    let target = ImageUploadTarget(
      name: "Fixture", endpoint: "https://storage.example.test", bucket: "images")
    try library.save(target, baseline: nil, credentials: nil)

    let record = ImageUploadRecord(
      id: UUID(), targetID: target.id, targetName: target.name, name: "image.png",
      link: try #require(URL(string: "https://storage.example.test/images/image.png")),
      date: .now, visibleLinkFormats: [.url, .markdown])
    library.add(record, in: library.datasetID)
    #expect(library.displayedLinkFormats(for: record) == [.url, .html, .markdown, .bbcode])

    let settings = ImageUploadTargetSettings(library: library) {}
    settings.edit(target)
    let editor = try #require(settings.editor)
    editor.draft.setLinkFormat(.url, visible: false)
    editor.draft.setLinkFormat(.bbcode, visible: false)
    editor.draft.defaultCopyFormat = .html
    settings.save()
    #expect(settings.editor == nil)

    let reopened = ImageUploadLibrary(defaults: defaults)
    reopened.start()
    let saved = try #require(reopened.selected)
    let recent = try #require(reopened.history.first)
    #expect(saved.defaultCopyFormat == .html)
    #expect(reopened.displayedLinkFormats(for: recent) == [.html, .markdown])
    try reopened.remove(saved)
    #expect(reopened.displayedLinkFormats(for: recent) == [.url, .markdown])
  }

  @Test func closingAfterEditingOnlyCredentialsRequiresConfirmation() throws {
    let suite = "ImageUploadTargetSettings.close.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = ImageUploadLibrary(defaults: defaults)
    var closed = false
    let settings = ImageUploadTargetSettings(library: library) { closed = true }
    let editor = try #require(settings.editor)
    editor.credentials.accessKey = "fixture/user"
    #expect(!settings.requestWindowClose())
    #expect(settings.pendingDiscard == .closeWindow)
    #expect(!closed)

    settings.pendingDiscard = nil
    #expect(settings.editor?.credentials.accessKey == "fixture/user")
    settings.cancel()
    let action = try #require(settings.pendingDiscard)
    settings.discard(action)
    #expect(closed)
    #expect(settings.editor == nil)
    #expect(library.targets.isEmpty)
  }

  @Test func removingTheLastTargetReturnsToAnEmptyListUntilTheNextOpen() throws {
    let suite = "ImageUploadTargetSettings.remove.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = ImageUploadLibrary(defaults: defaults)
    let target = ImageUploadTarget(
      name: "Fixture", endpoint: "https://storage.example.test", bucket: "images")
    try library.save(target, baseline: nil, credentials: nil)
    #expect(ImageUploadCredentials.isMissing(for: target))

    let settings = ImageUploadTargetSettings(library: library) {}
    settings.edit(target)
    settings.remove()
    #expect(settings.editor == nil)
    #expect(library.targets.isEmpty)
    #expect(library.selected == nil)

    let reopened = ImageUploadTargetSettings(library: library) {}
    #expect(reopened.editor?.closesOnCancel == true)
  }
}
