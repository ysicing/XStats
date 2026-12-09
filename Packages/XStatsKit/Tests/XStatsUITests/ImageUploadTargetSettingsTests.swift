// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

@MainActor struct ImageUploadTargetSettingsTests {
  @Test func firstOpenAddsDirectlyAndSavingReturnsToTheList() throws {
    let suite = "ImageUploadTargetSettings.first.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = ImageUploadLibrary(defaults: defaults)

    var closed = false
    let settings = ImageUploadTargetSettings(library: library) { closed = true }
    let editor = try #require(settings.editor)
    #expect(editor.closesOnCancel)
    #expect(settings.requestWindowClose())
    editor.draft.name = "Fixture"
    settings.save()
    #expect(settings.editor === editor)
    #expect(editor.error as? S3ImageUpload.Failure == .invalidEndpoint)

    editor.draft.endpoint = "https://storage.example.test"
    editor.draft.bucket = "images"
    settings.save()
    #expect(!closed)
    #expect(settings.editor == nil)
    #expect(settings.returningTo == editor.draft.id)
    #expect(library.selected?.id == editor.draft.id)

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
    editor.draft.name = "Unsaved"
    settings.cancel()
    #expect(settings.pendingDiscard == .returnToList)
    #expect(settings.editor === editor)
    #expect(library.targets == [target])

    settings.discard(.returnToList)
    #expect(settings.editor == nil)
    #expect(settings.returningTo == target.id)

    settings.add()
    #expect(settings.editor != nil)
    settings.cancel()
    #expect(settings.editor == nil)
    #expect(library.targets == [target])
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
