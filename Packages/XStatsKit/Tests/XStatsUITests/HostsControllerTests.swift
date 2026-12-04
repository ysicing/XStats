// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import HelperShared
import Testing
@testable import XStatsUI

@MainActor
struct HostsControllerTests {
  @Test func sharedConflictLogCategoryOmitsTheDomain() {
    let error = HostsControlError.sharedConflict("internal.example.test")
    #expect(error.logCategory == "sharedConflict")
    #expect(HostsControlError.journalWrite.logCategory == "journalWrite")
  }

  @Test(arguments: [false, true])
  func localProfilesAndVerifiedSelectionSurviveRelaunch(legacyBlock: Bool) async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    await hosts.createProfile(name: "  QA  ")
    let id = try #require(hosts.profiles.first?.id)
    await hosts.saveText("192.0.2.2 common.test", to: .common)
    await hosts.saveText("2001:db8::8 api.test alias.test", to: .profile(id))
    await hosts.renameProfile(id, to: "Test")
    #expect(f.reads == 0 && f.writes == 0)
    await hosts.activate(.profile(id))
    #expect(hosts.isVerified && hosts.selection == .profile(id))
    #expect(hosts.expectedAddresses(for: " API.Test. ") == ["2001:db8::8"])
    #expect(Set(hosts.recentDomains) == ["common.test", "api.test", "alias.test"])
    let activeBody = try #require(f.block)
    #expect(activeBody.hasPrefix("# Managed by XStats, library="))
    #expect(activeBody.contains(" configuration=\(id.uuidString)\n"))
    #expect(hosts.systemText == f.system)
    if legacyBlock {
      f.block =
        activeBody
        .replacingOccurrences(of: "# Managed by XStats, library=", with: "# XStats owner=")
        .replacingOccurrences(of: " configuration=", with: " selection=")
    }
    let relaunched = f.controller()
    await relaunched.waitUntilLoaded()
    #expect(!relaunched.isVerified)
    #expect(relaunched.expectedAddresses(for: "alias.test") == ["2001:db8::8"])
    await relaunched.refresh()
    #expect(relaunched.isVerified && relaunched.selection == .profile(id))
    #expect(relaunched.title(for: .profile(id)) == "Test")
    #expect(relaunched.profiles == hosts.profiles)
    let reads = f.reads
    for _ in 0..<20 { #expect(relaunched.expectedAddresses(for: "alias.test") == ["2001:db8::8"]) }
    #expect(f.reads == reads)
    await relaunched.activate(.common)
    #expect(relaunched.isVerified && relaunched.expectedAddresses(for: "api.test").isEmpty)
    #expect(f.block?.hasPrefix("# Managed by XStats, library=") == true)
    await relaunched.activate(.off)
    #expect(f.block == nil && f.system == f.outside)
  }

  @Test func menuRechecksExternallyRemovedMappingAfterReenablingHosts() async throws {
    let fixture = HostsFixture()
    defer { fixture.clean() }
    let settings = AppSettings(defaults: fixture.defaults)
    let hosts = fixture.controller()
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: nil,
      networkCacheDefaults: fixture.defaults, fanControl: nil, hostsController: hosts)
    model.setHostsEnabled(true)
    settings.menuBarItems = [.hosts]
    settings.menuBarLayout = .separate
    await hosts.activate(.common)
    let menu = MenuBarController(model: model)
    defer { withExtendedLifetime(menu) {} }
    let writes = fixture.writes
    model.setHostsEnabled(false)
    #expect(!hosts.isVerified)
    fixture.block = nil
    model.setHostsEnabled(true)
    let deadline = ContinuousClock.now + .seconds(2)
    while !hosts.isVerified && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(hosts.isVerified && hosts.selection == .off)
    #expect(fixture.writes == writes)
  }

  @Test func sameFamilyConflictsAcrossLayersAreCheckedIndependently() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    await hosts.createProfile(name: "Development")
    let target = HostsSelection.profile(try #require(hosts.profiles.first?.id))
    await hosts.saveText("192.0.2.1 api\n2001:db8::1 api", to: .common)
    await hosts.activate(.common)
    let old = f.block
    for conflicting in [
      "192.0.2.2 api\n2001:db8::1 api",
      "192.0.2.1 api\n2001:db8::2 api",
      "192.0.2.1 api\n192.0.2.2 api",
    ] {
      await hosts.saveText(conflicting, to: target)
      await hosts.activate(target)
      #expect(hosts.errorMessage != nil && hosts.selection == .common)
      #expect(f.block == old && f.writes == 1)
    }
    await hosts.saveText("2001:db8::1 api", to: .common)
    await hosts.saveText("192.0.2.1 api\n192.0.2.2 API.", to: target)
    await hosts.activate(target)
    #expect(hosts.isVerified && hosts.selection == target)
    #expect(Set(hosts.expectedAddresses(for: "api")) == ["192.0.2.1", "192.0.2.2", "2001:db8::1"])
  }

  @Test func addDeduplicatesByNumericAddressAndReplacesOnlyConflictingAliases() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    let original = "# header\n192.0.2.1 API. old-alias # keep\n2001:db8::1 api six\n"
    await hosts.saveText(original, to: .common)
    try await hosts.add("2001:0db8:0:0:0:0:0:1 API.", to: .common)
    #expect(hosts.commonText == original)
    let required = try await confirmation(for: "192.0.2.2 api new-alias", in: hosts)
    #expect(
      required.conflicts == [.init(domain: "api", existing: ["192.0.2.1"], incoming: ["192.0.2.2"])]
    )
    #expect(hosts.commonText == original)
    try await hosts.add("192.0.2.2 api API. new-alias", to: .common, confirming: required)
    #expect(
      hosts.commonText
        == "# header\n192.0.2.1 old-alias # keep\n2001:db8::1 api six\n192.0.2.2 api new-alias\n")
    #expect(f.writes == 0 && f.reads == 0)
    await hosts.activate(.common)
    let committed = hosts.commonText
    try await hosts.add("192.0.2.2 API new-alias", to: .common)
    #expect(hosts.commonText == committed && f.writes == 1)
  }

  @Test(arguments: [false, true])
  func replacingAliasRecognizesASCIICommentInsideKeycap(keepSibling: Bool) async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    let prefix = keepSibling ? "other.test\t" : ""
    await hosts.saveText("192.0.2.1 \(prefix)api.test#️⃣备注", to: .common)
    let entry = "192.0.2.2 api.test API.TEST.#️⃣新增"
    let required = try await confirmation(for: entry, in: hosts)
    try await hosts.add(entry, to: .common, confirming: required)

    let expected = (keepSibling ? "192.0.2.1 other.test " : "") + "#️⃣备注\n192.0.2.2 api.test #️⃣新增\n"
    #expect(hosts.commonText.utf8.elementsEqual(expected.utf8))
    let mappings = try HostsFile.mappings(in: hosts.commonText)
    #expect(mappings["api.test"] == ["192.0.2.2"])
    #expect(f.reads == 0 && f.writes == 0)
  }

  @Test func undoUsesLatestInactiveEditAndKeepsExternalLines() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    await hosts.createProfile(name: "A")
    await hosts.createProfile(name: "B")
    let a = HostsSelection.profile(hosts.profiles[0].id)
    let b = HostsSelection.profile(hosts.profiles[1].id)
    await hosts.saveText("192.0.2.1 first", to: a)
    await hosts.activate(a)
    await hosts.activate(b)
    await hosts.saveText("192.0.2.9 first", to: a)
    await hosts.renameProfile(hosts.profiles[0].id, to: "Renamed")
    f.outside += "198.51.100.5 external.test # another tool\n"
    let relaunched = f.controller()
    await relaunched.undo()
    #expect(relaunched.selection == a && !relaunched.canUndo)
    #expect(relaunched.title(for: a) == "Renamed")
    #expect(relaunched.expectedAddresses(for: "first") == ["192.0.2.9"])
    #expect(relaunched.systemText.contains("198.51.100.5 external.test # another tool"))
    #expect(f.block?.contains("192.0.2.9 first") == true)
  }

  private func confirmation(
    for entry: String, in hosts: HostsController, to target: HostsSelection = .common,
    submitting previous: HostsReplacementConfirmation? = nil
  ) async throws -> HostsReplacementConfirmation {
    do {
      try await hosts.add(entry, to: target, confirming: previous)
    } catch HostsAddError.conflict(let required) {
      return required
    }
    throw HostsFixture.Failure.expectedConflict
  }

  @Test func replacementIsBoundToEveryAliasAddressFamilyAndTargetAtSubmission() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    let original = "192.0.2.1 a b\n192.0.2.3 a\n2001:db8::1 a"
    await hosts.saveText(original, to: .common)
    let first = try await confirmation(for: "192.0.2.9 a", in: hosts)
    let entry = "192.0.2.9 b A.\n2001:db8::9 a"
    let all = try await confirmation(for: entry, in: hosts, submitting: first)
    #expect(
      all.conflicts == [
        .init(domain: "a", existing: ["192.0.2.1", "192.0.2.3"], incoming: ["192.0.2.9"]),
        .init(domain: "a", existing: ["2001:db8::1"], incoming: ["2001:db8::9"]),
        .init(domain: "b", existing: ["192.0.2.1"], incoming: ["192.0.2.9"]),
      ])
    #expect(hosts.commonText == original)
    let changed = original.replacingOccurrences(of: "192.0.2.3", with: "192.0.2.4")
    await hosts.saveText(changed, to: .common)
    let fresh = try await confirmation(for: entry, in: hosts, submitting: all)
    #expect(fresh.conflicts[0].existing == ["192.0.2.1", "192.0.2.4"])
    #expect(hosts.commonText == changed)
    let otherIP = try await confirmation(
      for: entry.replacingOccurrences(of: "192.0.2.9", with: "192.0.2.8"),
      in: hosts, submitting: fresh)
    #expect(otherIP.conflicts[0].incoming == ["192.0.2.8"])
    await hosts.createProfile(name: "A")
    let target = HostsSelection.profile(try #require(hosts.profiles.first?.id))
    await hosts.saveText(changed, to: target)
    let other = try await confirmation(for: entry, in: hosts, to: target, submitting: fresh)
    #expect(other.conflicts == fresh.conflicts && other.target == target && other != fresh)
    #expect(hosts.profiles[0].text == changed)
    try await hosts.add(entry, to: .common, confirming: fresh)
    let committed = hosts.commonText
    #expect(
      try HostsFile.mappings(in: committed) == [
        "a": ["192.0.2.9", "2001:db8::9"], "b": ["192.0.2.9"],
      ])
    await #expect(throws: (any Error).self) {
      try await hosts.add(entry + "\n192.0.2.1 extra", to: .common, confirming: fresh)
    }
    #expect(hosts.commonText == committed && f.writes == 0)
  }

  @Test func undoSwitchKeepsEditsAndAdditionsToTheDestination() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    await hosts.createProfile(name: "A")
    await hosts.createProfile(name: "B")
    let a = HostsSelection.profile(hosts.profiles[0].id)
    let b = HostsSelection.profile(hosts.profiles[1].id)
    await hosts.activate(a)
    await hosts.activate(b)
    await hosts.saveText("192.0.2.2 edited", to: b)
    try await hosts.add("192.0.2.3 added", to: b)
    let relaunched = f.controller()
    await relaunched.undo()
    #expect(relaunched.selection == a && relaunched.isVerified && !relaunched.canUndo)
    #expect(relaunched.profiles[1].text == "192.0.2.2 edited\n192.0.2.3 added\n")
    await relaunched.activate(b)
    #expect(relaunched.expectedAddresses(for: "added") == ["192.0.2.3"])
    await relaunched.removeProfile(hosts.profiles[0].id)
    #expect(relaunched.selection == b && !relaunched.canUndo)
  }

  @Test func undoActiveRemovalRestoresDeletedProfileAndKeepsOtherEdits() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    await hosts.createProfile(name: "A")
    let id = try #require(hosts.profiles.first?.id)
    await hosts.saveText("192.0.2.1 a", to: .profile(id))
    await hosts.activate(.profile(id))
    await hosts.saveText("192.0.2.2 a", to: .profile(id))
    var removed: [UUID] = []
    hosts.didRemoveProfile = { removed.append($0) }
    await hosts.removeProfile(id)
    #expect(hosts.selection == .common && hosts.profiles.isEmpty)
    await hosts.createProfile(name: "B")
    let b = try #require(hosts.profiles.first?.id)
    await hosts.saveText("192.0.2.3 b", to: .profile(b))
    await hosts.undo()
    #expect(hosts.profiles.map(\.id) == [id, b])
    #expect(hosts.profiles[1].text == "192.0.2.3 b")
    #expect(hosts.selection == .profile(id) && hosts.isVerified)
    #expect(hosts.expectedAddresses(for: "a") == ["192.0.2.2"])
    #expect(removed == [id])
  }

  @Test func anotherAccountAndEditedOwnedBlockAreNeverAdopted() async throws {
    let f = HostsFixture()
    let other = HostsFixture()
    defer {
      f.clean()
      other.clean()
    }
    let hosts = f.controller()
    await hosts.saveText("192.0.2.1 api", to: .common)
    await hosts.activate(.common)
    let second = f.controller(defaults: other.defaults)
    await second.saveText(hosts.commonText, to: .common)
    await second.activate(.common)
    #expect(second.selection == .off && !second.isVerified && second.errorMessage != nil)
    let owned = try #require(f.block)
    f.block = owned + "\n# user edit"
    let restarted = f.controller()
    await restarted.refresh()
    #expect(!restarted.isVerified && restarted.errorMessage != nil)
    await restarted.undo()
    await restarted.activate(.off)
    #expect(f.block == owned + "\n# user edit" && f.writes == 1)
    f.outside += "# user edit\n"
    f.block = nil
    await restarted.refresh()
    #expect(restarted.selection == .off && restarted.isVerified && !restarted.canUndo)
    #expect(restarted.commonText == hosts.commonText && f.writes == 1)
  }

  @Test func failureOrFalseAcknowledgementKeepsActiveTextSelectionAndUndo() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    await hosts.saveText("192.0.2.1 api", to: .common)
    await hosts.activate(.common)
    let old = f.block
    f.rejectWrites = true
    await hosts.saveText("192.0.2.9 api", to: .common)
    #expect(hosts.errorMessage != nil && hosts.selection == .common)
    #expect(hosts.commonText == "192.0.2.1 api" && !hosts.isVerified)
    f.rejectWrites = false
    f.ignoreWrites = true
    await hosts.activate(.off)
    #expect(hosts.errorMessage != nil && hosts.selection == .common && hosts.canUndo)
    #expect(f.block == old)
    f.ignoreWrites = false
    await hosts.undo()
    #expect(hosts.selection == .off && f.block == nil)
  }

  @Test func interruptedReadbackResolvesOnlyTheJournaledBlockAfterRelaunch() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    await hosts.saveText("192.0.2.9 api", to: .common)
    f.afterWrite = { f.failRead = true }
    await hosts.activate(.common)
    #expect(hosts.selection == .off && !hosts.isVerified && hosts.errorMessage != nil)
    let desired = try #require(f.block)
    f.failRead = false
    let relaunched = f.controller()
    f.block = desired + "\n# unforeseen edit"
    await relaunched.refresh()
    #expect(relaunched.selection == .off && !relaunched.isVerified)
    f.block = desired
    await relaunched.refresh()
    #expect(relaunched.selection == .common && relaunched.isVerified && relaunched.canUndo)
    #expect(f.writes == 1)
  }

  @Test func explicitRefreshRecoversRemovedBlockAfterPendingProfileSwitchSettles() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    await hosts.createProfile(name: "A")
    await hosts.createProfile(name: "B")
    let a = HostsSelection.profile(hosts.profiles[0].id)
    let b = HostsSelection.profile(hosts.profiles[1].id)
    await hosts.saveText("192.0.2.1 shared", to: .common)
    await hosts.saveText("192.0.2.2 first", to: a)
    await hosts.saveText("192.0.2.3 second", to: b)
    await hosts.activate(a)
    f.afterWrite = { f.failRead = true }
    await hosts.activate(b)
    try #require(hosts.selection == a && !hosts.isVerified && f.writes == 2)
    f.afterWrite = nil
    f.failRead = false
    let relaunched = f.controller()
    f.block = nil
    await relaunched.activate(.off)
    #expect(relaunched.selection == a && !relaunched.isVerified && relaunched.errorMessage != nil)
    let foreign = "# XStats owner=\(UUID().uuidString) selection=common\n192.0.2.4 foreign"
    f.block = foreign
    await relaunched.activate(.off)
    await relaunched.refresh()
    #expect(relaunched.selection == a && !relaunched.isVerified && f.block == foreign)

    f.block = nil
    let reads = f.reads
    f.beforeSettle = { throw HostsFileError.timeout }
    await relaunched.refresh()
    #expect(relaunched.selection == a && !relaunched.isVerified && f.reads == reads)
    f.beforeSettle = nil
    let settles = f.settles
    await relaunched.refresh()
    #expect(f.settles == settles + 1 && relaunched.isVerified && relaunched.errorMessage == nil)
    #expect(relaunched.selection == .off && !relaunched.canUndo)
    #expect(relaunched.expectedAddresses(for: "first").isEmpty)
    let restored = f.controller()
    await restored.refresh()
    #expect(restored.isVerified && restored.selection == .off && !restored.canUndo)
    #expect(restored.profiles == hosts.profiles && restored.commonText == hosts.commonText)
    #expect(f.settles == settles + 1 && f.writes == 2 && f.block == nil)
  }

  @Test(arguments: [HostsFileError.writeUncertain, .timeout])
  func durablePendingPrecedesDispatchAndLateWriteSettlesBeforeRelaunchRead(failure: HostsFileError)
    async throws
  {
    let f = HostsFixture()
    defer { f.clean() }
    f.journalDirectory = FileManager.default.temporaryDirectory.appending(path: f.suite)
    let hosts = f.controller()
    await hosts.saveText("192.0.2.1 api", to: .common)
    var delayed: String?
    f.replaceOverride = { _, desired in
      let record = try f.diskRecord()
      #expect(record["current"] != nil && record["pending"] != nil)
      delayed = desired
      throw failure
    }
    await hosts.activate(.common)
    #expect(!hosts.isVerified && hosts.selection == .off && f.block == nil)
    #expect(try f.diskRecord()["pending"] != nil)
    let relaunched = f.controller()
    let reads = f.reads
    f.beforeSettle = { throw HostsFileError.timeout }
    await relaunched.refresh()
    #expect(f.reads == reads && !relaunched.isVerified)
    #expect(try f.diskRecord()["pending"] != nil)
    await relaunched.createProfile(name: "Offline")
    let offline = try #require(relaunched.profiles.first?.id)
    try await relaunched.add("192.0.2.3 offline", to: .profile(offline))
    try #require(f.settles == 1 && f.reads == reads)
    let gate = HostsTestGate()
    f.beforeSettle = {
      await gate.pause()
      f.block = delayed
    }
    let refresh = Task { await relaunched.refresh() }
    await gate.waitForPause()
    #expect(f.reads == reads && relaunched.selection == .off)
    gate.release()
    await refresh.value
    #expect(relaunched.isVerified && relaunched.selection == .common && f.writes == 1)
    #expect(relaunched.profiles.first?.text == "192.0.2.3 offline\n")
    #expect(try f.diskRecord()["pending"] == nil)
    #expect(f.defaults.object(forKey: "hosts.localConfiguration.v1") == nil)
  }

  @Test func journalWriteFailurePreventsDispatch() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let directory = FileManager.default.temporaryDirectory.appending(path: f.suite)
    f.journalDirectory = directory
    let hosts = f.controller()
    await hosts.waitUntilLoaded()
    try Data().write(to: directory)
    await hosts.activate(.common)
    #expect(hosts.selection == .off && hosts.errorMessage != nil)
    #expect(f.writes == 0 && f.block == nil)
  }

  @Test(arguments: [false, true])
  func localEditDuringInitialLoadPreservesStoredProfiles(useJournal: Bool) async throws {
    let f = HostsFixture()
    defer { f.clean() }
    if useJournal {
      f.journalDirectory = FileManager.default.temporaryDirectory.appending(path: f.suite)
    }
    let saved = f.controller()
    let first = try #require(await saved.createProfile(name: "Development"))
    await saved.saveText("192.0.2.1 dev.test", to: .profile(first))

    let hosts = f.controller()
    #expect(!hosts.isLoaded && hosts.isBusy)
    let second = try #require(await hosts.createProfile(name: "Staging"))
    #expect(hosts.isLoaded && !hosts.isBusy)
    let restored = f.controller()
    await restored.waitUntilLoaded()
    #expect(restored.profiles.map(\.id) == [first, second])
    #expect(restored.profiles.first?.text == "192.0.2.1 dev.test")
    #expect(f.reads == 0 && f.writes == 0)
  }

  @Test(arguments: [false, true])
  func corruptStorageRejectsLocalEditsAfterLoading(useJournal: Bool) async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let damaged = Data("invalid plist".utf8)
    let key = "hosts.localConfiguration.v1"
    let directory = FileManager.default.temporaryDirectory.appending(path: f.suite)
    let journal = directory.appending(path: "hosts-journal.plist")
    if useJournal {
      f.journalDirectory = directory
      try FileManager.default.createDirectory(
        at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      try damaged.write(to: journal)
    } else {
      f.defaults.set(damaged, forKey: key)
    }

    let hosts = f.controller()
    await hosts.waitUntilLoaded()
    #expect(hosts.isLoaded && !hosts.isBusy)
    #expect(hosts.errorMessage == HostsControlError.localData.localizedDescription)
    #expect(await hosts.createProfile(name: "Staging") == nil)
    await #expect(throws: HostsControlError.localData) {
      try await hosts.add("192.0.2.1 dev.test", to: .common)
    }
    let persisted = useJournal ? try Data(contentsOf: journal) : f.defaults.data(forKey: key)
    #expect(persisted == damaged)
    #expect(hosts.profiles.isEmpty && f.reads == 0 && f.writes == 0)
  }

  @Test func failedLocalJournalEditKeepsTheLastSavedProfileAndCanRetry() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let directory = FileManager.default.temporaryDirectory.appending(path: f.suite)
    f.journalDirectory = directory
    let hosts = f.controller()
    let id = try #require(await hosts.createProfile(name: "Original"))
    let original = hosts.profiles
    // journal 拒绝组可写目录，以此稳定触发真正的写入失败。
    try FileManager.default.setAttributes([.posixPermissions: 0o720], ofItemAtPath: directory.path)
    #expect(await hosts.renameProfile(id, to: "Renamed") == false)
    #expect(hosts.profiles == original && hosts.errorMessage != nil && !hosts.isBusy)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    let afterFailure = f.controller()
    await afterFailure.waitUntilLoaded()
    #expect(afterFailure.profiles == original)
    #expect(await hosts.renameProfile(id, to: "Renamed"))
    #expect(hosts.errorMessage == nil && !hosts.isBusy)
    let afterRetry = f.controller()
    await afterRetry.waitUntilLoaded()
    #expect(afterRetry.profiles == [HostsProfile(id: id, name: "Renamed", text: "")])
    #expect(f.reads == 0 && f.writes == 0)
  }

  @Test func unavailableHelperAllowsLocalConfigurationWithoutSettling() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    f.replaceOverride = { _, _ in throw HostsFileError.helperUnavailable }
    f.beforeSettle = { throw HostsFileError.helperUnavailable }
    await hosts.activate(.common)
    #expect(hosts.errorMessage != nil)
    await hosts.createProfile(name: "Offline")
    let target = HostsSelection.profile(try #require(hosts.profiles.first?.id))
    try await hosts.add("192.0.2.1 api", to: target)
    #expect(hosts.profiles[0].text == "192.0.2.1 api\n" && f.settles == 0)
  }

  @Test func helperInitializerReadsInjectedSuite() async {
    let f = HostsFixture()
    defer { f.clean() }
    let isolated = f.controller()
    await isolated.createProfile(name: f.suite)
    let helper = HelperClient(teamIdentifier: nil, service: SystemHelperRegistration())
    let modelHosts = HostsController(helper: helper, defaults: f.defaults)
    await modelHosts.waitUntilLoaded()
    #expect(modelHosts.profiles.count == 1 && modelHosts.profiles == isolated.profiles)
  }

  @Test func fullConfigurationCanStillDisableAndUndo() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    // 从接近上限的快照起步，避免为构造夹具重复写入数百 MiB。
    let size = 65_536
    let profiles = (0..<63).map { index in
      let header = "#\(index) "
      return [
        "id": UUID().uuidString, "name": "P\(index)",
        "text": header + String(repeating: "x", count: size - header.utf8.count),
      ]
    }
    let config: [String: Any] = [
      "owner": UUID().uuidString, "selection": ["off": [String: String]()],
      "profiles": profiles, "commonText": "",
    ]
    let current: [String: Any] = ["config": config, "recentDomains": [String]()]
    let data = try PropertyListSerialization.data(
      fromPropertyList: ["current": current], format: .binary, options: 0)
    let directory = FileManager.default.temporaryDirectory.appending(path: f.suite)
    f.journalDirectory = directory
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    try data.write(to: directory.appending(path: "hosts-journal.plist"))
    let hosts = f.controller()
    await hosts.waitUntilLoaded()
    let remaining = size - hosts.profiles.reduce(0) { $0 + $1.name.utf8.count }
    let common = "#" + String(repeating: "z", count: remaining - 1)
    await hosts.saveText(common, to: .common)
    #expect(hosts.commonText == common && hosts.profiles.count == 63)
    await hosts.saveText(common + "!", to: .common)
    #expect(hosts.errorMessage != nil && hosts.commonText == common)
    await hosts.activate(.common)
    #expect(hosts.selection == .common && hosts.isVerified)
    await hosts.activate(.off)
    #expect(hosts.selection == .off && hosts.canUndo && hosts.isVerified)
    let relaunched = f.controller()
    await relaunched.undo()
    #expect(relaunched.selection == .common && !relaunched.canUndo && relaunched.isVerified)
    #expect(relaunched.profiles == hosts.profiles && f.writes == 3)
  }

  @Test func externalConflictInvalidatesUnchangedBlockAndPermitsRepairOrOff() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    await hosts.saveText("192.0.2.1 api keep", to: .common)
    await hosts.activate(.common)
    f.outside += "192.0.2.2 api\n"
    await hosts.refresh()
    #expect(!hosts.isVerified && hosts.errorMessage != nil && f.writes == 1)
    await hosts.saveText("192.0.2.3 api", to: .common)
    #expect(!hosts.isVerified && hosts.errorMessage != nil && f.writes == 1)
    await hosts.saveText("192.0.2.1 keep", to: .common)
    #expect(hosts.isVerified && hosts.errorMessage == nil && f.writes == 2)
    f.outside += "192.0.2.2 keep\n"
    await hosts.activate(.off)
    #expect(hosts.selection == .off && hosts.isVerified && f.block == nil)
    #expect(f.system.hasSuffix("192.0.2.2 api\n192.0.2.2 keep\n"))
  }

  @Test func quickPingRequiresExactlyOneVerifiedDomain() async {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    await hosts.refresh()
    #expect(hosts.isVerified && hosts.quickPingDomain == nil)
    await hosts.saveText("192.0.2.1 API.\n2001:db8::1 api", to: .common)
    await hosts.activate(.common)
    #expect(hosts.quickPingDomain == "api")
    let relaunched = f.controller()
    await relaunched.waitUntilLoaded()
    #expect(relaunched.quickPingDomain == nil)
    await relaunched.refresh()
    #expect(relaunched.quickPingDomain == "api")
    f.outside += "192.0.2.2 api\n"
    await relaunched.refresh()
    #expect(!relaunched.isVerified && relaunched.quickPingDomain == nil)
    await relaunched.saveText("192.0.2.1 a b", to: .common)
    #expect(relaunched.isVerified && relaunched.quickPingDomain == nil)
  }

  @Test func conflictIntroducedAfterDispatchCannotVerifyReadback() async {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    await hosts.saveText("192.0.2.1 api", to: .common)
    f.afterWrite = { f.outside += "192.0.2.2 api\n" }
    await hosts.activate(.common)
    #expect(!hosts.isVerified && hosts.errorMessage != nil && hosts.selection == .off)
    let relaunched = f.controller()
    await relaunched.refresh()
    #expect(!relaunched.isVerified && relaunched.errorMessage != nil)
    f.afterWrite = nil
    await relaunched.activate(.off)
    #expect(relaunched.isVerified && relaunched.selection == .off && f.block == nil)
    #expect(f.writes == 2 && f.outside.hasSuffix("192.0.2.2 api\n"))
  }

  @Test func externalEditBetweenPreflightAndRemovalPreservesProfileAndForeignBytes() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    await hosts.createProfile(name: "A")
    let id = try #require(hosts.profiles.first?.id)
    await hosts.activate(.profile(id))
    let old = try #require(f.block)
    f.beforeWrite = { f.block = old + "\n# concurrent edit" }
    await hosts.removeProfile(id)
    #expect(hosts.selection == .profile(id) && hosts.profiles.map(\.id) == [id])
    #expect(!hosts.isVerified && hosts.errorMessage != nil)
    #expect(f.block == old + "\n# concurrent edit")
    f.beforeWrite = nil
  }

  @Test func largePasteAndInvalidTargetsLeaveRecentDomainsAndSystemUntouched() async {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    let names = (0..<50).map { "host-\($0).test" }.joined(separator: " ")
    await hosts.saveText("192.0.2.1 " + names, to: .common)
    await hosts.activate(.common)
    let recent = hosts.recentDomains
    #expect(recent.count == 12 && Set(recent).count == 12)
    #expect(hosts.expectedAddresses(for: "host-49.test") == ["192.0.2.1"])
    let original = f.block
    await hosts.saveText(String(repeating: "x", count: 65_537), to: .common)
    #expect(hosts.errorMessage != nil)
    await hosts.activate(.profile(UUID()))
    #expect(hosts.errorMessage != nil && hosts.selection == .common)
    #expect(hosts.recentDomains == recent && f.block == original && f.writes == 1)
  }

  @Test func cancellationDuringPreflightSkipsWriteAndCancellationAfterDispatchCompletesReadback()
    async
  {
    let f = HostsFixture()
    defer { f.clean() }
    let hosts = f.controller()
    let read = HostsTestGate()
    f.beforeRead = { await read.pause() }
    let cancelled = Task { await hosts.activate(.common) }
    await read.waitForPause()
    cancelled.cancel()
    read.release()
    await cancelled.value
    #expect(f.writes == 0 && hosts.selection == .off && !hosts.isBusy)
    f.beforeRead = nil
    let write = HostsTestGate()
    f.beforeWrite = { await write.pause() }
    let inFlight = Task { await hosts.activate(.common) }
    await write.waitForPause()
    inFlight.cancel()
    write.release()
    await inFlight.value
    #expect(f.writes == 1 && hosts.selection == .common && hosts.isVerified && !hosts.isBusy)
  }

  @Test(arguments: [false, true])
  func queuedSwitchesCoalesceWithoutDroppingLocalChanges(useJournal: Bool) async throws {
    let f = HostsFixture()
    defer { f.clean() }
    if useJournal {
      f.journalDirectory = FileManager.default.temporaryDirectory.appending(path: f.suite)
    }
    let hosts = f.controller()
    await hosts.createProfile(name: "A")
    let a = try #require(hosts.profiles.first?.id)
    let gate = HostsTestGate()
    f.beforeWrite = { await gate.pause() }
    let first = Task { await hosts.activate(.common) }
    await gate.waitForPause()
    let rename = Task { await hosts.renameProfile(a, to: "Renamed") }
    await withTaskGroup(of: Void.self) { group in
      for _ in 0..<8 { group.addTask { await hosts.activate(.profile(a)) } }
      // 首次写入仍挂起时，八次连按中有七次应当已经结束；不依赖执行器的调度顺序。
      for _ in 0..<7 { _ = await group.next() }
      #expect(f.writes == 1)
      let cancelled = Task { try await hosts.add("192.0.2.1 x", to: .common) }
      cancelled.cancel()
      do {
        try await cancelled.value
        Issue.record("Expected cancellation")
      } catch {
        #expect(error is CancellationError)
      }
      f.beforeWrite = nil
      gate.release()
    }
    await first.value
    #expect(await rename.value)
    #expect(f.writes == 2 && hosts.selection == .profile(a))
    #expect(hosts.title(for: .profile(a)) == "Renamed" && hosts.commonText.isEmpty && !hosts.isBusy)
  }
}

@MainActor
final class HostsFixture {
  enum Failure: Error { case refused, changed, unreadable, expectedConflict }
  let suite = "HostsControllerTests." + UUID().uuidString
  lazy var defaults = UserDefaults(suiteName: suite)!
  var journalDirectory: URL?
  var outside = "127.0.0.1 localhost\n"
  var block: String?
  var system: String {
    outside + (block.map { "# BEGIN XStats Hosts\n" + $0 + "\n# END XStats Hosts\n" } ?? "")
  }
  var reads = 0
  var writes = 0
  var settles = 0
  var rejectWrites = false
  var ignoreWrites = false
  var failRead = false
  var beforeRead: (() async -> Void)?
  var beforeSettle: (() async throws -> Void)?
  var replaceOverride: ((String?, String?) throws -> Void)?
  var beforeWrite: (() async -> Void)?
  var afterWrite: (() -> Void)?

  func diskRecord() throws -> [String: Any] {
    let directory = try #require(journalDirectory)
    let data = try Data(contentsOf: directory.appending(path: "hosts-journal.plist"))
    return try #require(
      try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
  }

  func controller(defaults: UserDefaults? = nil) -> HostsController {
    HostsController(
      defaults: defaults ?? self.defaults,
      journalDirectory: journalDirectory,
      settle: {
        self.settles += 1
        try await self.beforeSettle?()
      },
      readSystem: {
        self.reads += 1
        await self.beforeRead?()
        guard !self.failRead else { throw Failure.unreadable }
        return self.system
      },
      replace: { expected, next in
        self.writes += 1
        await self.beforeWrite?()
        if let replace = self.replaceOverride { return try replace(expected, next) }
        guard self.block == expected else { throw Failure.changed }
        guard !self.rejectWrites else { throw Failure.refused }
        if !self.ignoreWrites { self.block = next }
        self.afterWrite?()
      })
  }

  func clean() {
    afterWrite = nil
    beforeSettle = nil
    replaceOverride = nil
    defaults.removePersistentDomain(forName: suite)
    if let journalDirectory { try? FileManager.default.removeItem(at: journalDirectory) }
  }
}

@MainActor
private final class HostsTestGate {
  private var producer: CheckedContinuation<Void, Never>?
  private var observer: CheckedContinuation<Void, Never>?

  func pause() async {
    await withCheckedContinuation { continuation in
      producer = continuation
      observer?.resume()
      observer = nil
    }
  }

  func waitForPause() async {
    if producer == nil { await withCheckedContinuation { observer = $0 } }
  }

  func release() {
    producer?.resume()
    producer = nil
  }
}
