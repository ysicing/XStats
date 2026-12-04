// SPDX-License-Identifier: AGPL-3.0-or-later

import Darwin
import Foundation
import HelperShared
import Localization
import Observation
import OSLog

enum HostsSelection: Codable, Hashable, Sendable {
  case off, common
  case profile(UUID)
}

struct HostsProfile: Codable, Identifiable, Equatable, Sendable {
  let id: UUID
  var name: String
  var text: String
}

struct HostsReplacementConfirmation: Equatable, Sendable {
  struct Conflict: Equatable, Sendable {
    let domain: String
    let existing: [String]
    let incoming: [String]
  }

  let target: HostsSelection
  let conflicts: [Conflict]
}

enum HostsAddError: LocalizedError, Equatable {
  case conflict(HostsReplacementConfirmation)

  var errorDescription: String? {
    switch self {
    case .conflict(let confirmation):
      confirmation.conflicts.map {
        String(
          format: tr("%@ 已映射到 %@，是否替换为 %@？"), $0.domain,
          $0.existing.joined(separator: ", "), $0.incoming.joined(separator: ", "))
      }.joined(separator: "\n")
    }
  }
}

enum HostsControlError: LocalizedError, Equatable {
  case target, name, limit, integrity, foreignBlock, missingBlock, localData, emptyMapping
  case sharedConflict(String)
  case staleConfirmation, journalWrite

  var logCategory: String {
    switch self {
    case .sharedConflict: "sharedConflict"
    case .target, .name, .limit, .integrity, .foreignBlock, .missingBlock, .localData,
      .emptyMapping,
      .staleConfirmation, .journalWrite:
      String(describing: self)
    }
  }

  var errorDescription: String? {
    switch self {
    case .target: tr("请选择有效的 Hosts 配置。")
    case .name: tr("请输入环境名称。")
    case .limit: tr("Hosts 配置超出大小或数量限制。")
    case .integrity:
      tr("本机 Hosts 区块已被修改。请先备份，将需保留的映射移到区块外，再移除本机区块及起止标记并重新载入。")
    case .foreignBlock: tr("系统 Hosts 区块不属于当前配置。请由创建该区块的账户停用后重新载入。")
    case .missingBlock: tr("系统 Hosts 区块已移除，请重新载入。")
    case .sharedConflict(let domain): String(format: tr("公共配置和所选环境为 %@ 指定了不同的同族地址。"), domain)
    case .localData: tr("无法读取本机 Hosts 配置。")
    case .emptyMapping: tr("请输入 IP 地址和域名。")
    case .staleConfirmation: tr("映射已更改，请重新提交。")
    case .journalWrite: tr("无法保存本机 Hosts 配置。")
    }
  }
}

private struct HostsConfiguration: Codable, Sendable {
  static let legacyOwnershipPrefix = "# XStats owner="
  var owner = UUID()
  var selection = HostsSelection.off
  var profiles: [HostsProfile] = []
  var commonText = ""

  func text(for target: HostsSelection) throws -> String {
    switch target {
    case .common: return commonText
    case .profile(let id):
      if let profile = profiles.first(where: { $0.id == id }) { return profile.text }
    case .off: break
    }
    throw HostsControlError.target
  }

  func block(legacy: Bool = false) throws -> String? {
    let identity: String
    var layers = [commonText]
    switch selection {
    case .off: return nil
    case .common: identity = "common"
    case .profile(let id):
      identity = id.uuidString
      layers.append(try text(for: selection))
    }
    // 即使两个账户或两个环境的映射完全相同，也不能接管对方的区块。
    let marker = ownershipPrefix(legacy: legacy) + identity
    return ([marker] + layers.filter { !$0.isEmpty }).joined(separator: "\n")
  }

  func ownsBlock(_ body: String) -> Bool {
    body.utf8.starts(with: ownershipPrefix(legacy: false).utf8)
      || body.utf8.starts(with: ownershipPrefix(legacy: true).utf8)
  }

  private func ownershipPrefix(legacy: Bool) -> String {
    if legacy { return "\(Self.legacyOwnershipPrefix)\(owner.uuidString) selection=" }
    return "\(HostsFile.managedOwnershipPrefix)\(owner.uuidString) configuration="
  }

  func mappings() throws -> [String: [String]] {
    guard selection != .off else { return [:] }
    var result = try HostsFile.mappings(in: commonText)
    guard case .profile = selection else { return result }
    for (domain, addresses) in try HostsFile.mappings(in: text(for: selection)) {
      if let shared = result[domain] {
        for ipv6 in [false, true] {
          let left = Set(shared.filter { $0.contains(":") == ipv6 })
          let right = Set(addresses.filter { $0.contains(":") == ipv6 })
          if !left.isEmpty && !right.isEmpty && left != right {
            throw HostsControlError.sharedConflict(domain)
          }
        }
        result[domain] = Set(shared + addresses).sorted()
      } else {
        result[domain] = addresses
      }
    }
    return result
  }

  mutating func setText(_ text: String, for target: HostsSelection) throws {
    switch target {
    case .common: commonText = text
    case .profile(let id):
      guard let index = profiles.firstIndex(where: { $0.id == id }) else {
        throw HostsControlError.target
      }
      profiles[index].text = text
    case .off: throw HostsControlError.target
    }
  }
}

// 撤销只恢复上次选择；只有删除活动环境时才需要保留被删除的配置。
private struct HostsUndo: Codable, Sendable {
  struct Deletion: Codable, Sendable {
    let profile: HostsProfile
    let index: Int
  }
  let selection: HostsSelection
  var deletion: Deletion?
}

private struct HostsCommit: Codable, Sendable {
  var config = HostsConfiguration()
  var undo: HostsUndo?
  var recentDomains: [String] = []
}

private struct HostsStorage: Codable, Sendable {
  var current = HostsCommit()
  // XPC 可能已经写入，但回包、读回或进程本身中断。只允许从已落盘的两个候选状态恢复。
  var pending: HostsCommit?

  // 与两种选择均无关的本机编辑同时写入两个候选，恢复时不会丢失，也不需要唤醒 Helper。
  @MainActor
  mutating func editLocal(_ edit: @MainActor (inout HostsCommit) throws -> Void) rethrows {
    try edit(&current)
    if var candidate = pending {
      try edit(&candidate)
      pending = candidate
    }
  }

  func inactiveInBoth(_ target: HostsSelection) -> Bool {
    guard target != .off else { return false }
    return [current, pending].compactMap { $0 }.allSatisfy { commit in
      let selected = commit.config.selection
      return selected == .off || (target != .common && selected != target)
    }
  }

  // 按实际文本限制配置，删除撤销所保留的环境也占用预算。开关只改选择，
  // 恢复删除只移动同一份环境，因此两种操作都不会因增写日志而超过配置上限。
  static let configurationLimit = 4 * 1024 * 1024
  // 二进制 plist 的字符串至多占 UTF-8 预算的两倍；另留出有界的名称、索引和最近域名开销。
  static let journalLimit = 2 * (2 * configurationLimit + 128 * 1024)

  func encoded() throws -> Data {
    for commit in [current, pending].compactMap({ $0 }) {
      var size = commit.config.profiles.reduce(commit.config.commonText.utf8.count) {
        $0 + $1.text.utf8.count + $1.name.utf8.count
      }
      if let deleted = commit.undo?.deletion?.profile {
        size += deleted.text.utf8.count + deleted.name.utf8.count
      }
      guard size <= Self.configurationLimit else { throw HostsControlError.limit }
    }
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    let data = try encoder.encode(self)
    guard data.count <= Self.journalLimit else { throw HostsControlError.limit }
    return data
  }
}

private struct HostsJournal: Sendable {
  let directory: URL
  private let name = "hosts-journal.plist"
  private let directoryFlags = O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW

  init(directory: URL) {
    self.directory = directory
  }

  func read() throws -> Data? {
    let folder = open(directory.path, directoryFlags)
    guard folder >= 0 else {
      if errno == ENOENT { return nil }
      throw HostsControlError.localData
    }
    defer { close(folder) }
    var info = stat()
    guard fstat(folder, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o022 == 0
    else { throw HostsControlError.localData }
    let fd = openat(folder, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else {
      if errno == ENOENT { return nil }
      throw HostsControlError.localData
    }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? file.close() }
    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
      info.st_uid == geteuid(), info.st_mode & 0o022 == 0,
      (1...Int64(HostsStorage.journalLimit)).contains(info.st_size)
    else { throw HostsControlError.localData }
    let size = Int(info.st_size)
    var data = Data()
    data.reserveCapacity(size)
    while let chunk = try file.read(upToCount: min(256 * 1024, size - data.count + 1)),
      !chunk.isEmpty
    {
      guard chunk.count <= size - data.count else { throw HostsControlError.localData }
      data.append(chunk)
    }
    guard data.count == size else { throw HostsControlError.localData }
    return data
  }

  func write(_ state: HostsStorage) throws {
    let data = try state.encoded()
    let parent = open(directory.deletingLastPathComponent().path, directoryFlags)
    guard parent >= 0 else { throw HostsControlError.journalWrite }
    defer { close(parent) }
    let child = directory.lastPathComponent
    if mkdirat(parent, child, 0o700) == 0 {
      guard fsync(parent) == 0 else { throw HostsControlError.journalWrite }
    } else if errno != EEXIST {
      throw HostsControlError.journalWrite
    }
    let folder = openat(parent, child, directoryFlags)
    guard folder >= 0 else { throw HostsControlError.journalWrite }
    defer { close(folder) }
    var info = stat()
    guard fstat(folder, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o022 == 0
    else { throw HostsControlError.journalWrite }
    let temporary = ".hosts-\(UUID().uuidString).tmp"
    let fd = openat(folder, temporary, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw HostsControlError.journalWrite }
    defer { unlinkat(folder, temporary, 0) }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? file.close() }
    try file.write(contentsOf: data)
    guard fsync(fd) == 0, renameat(folder, temporary, folder, name) == 0,
      fsync(folder) == 0, fcntl(fd, F_FULLFSYNC) == 0
    else { throw HostsControlError.journalWrite }
  }
}

@Observable
@MainActor
final class HostsController {
  typealias ReadSystem = @MainActor () async throws -> String
  typealias Replace = @MainActor (String?, String?) async throws -> Void
  typealias Settle = @MainActor () async throws -> Void

  private static let storageKey = "hosts.localConfiguration.v1"
  private static let maxTextBytes = 65_536
  private static let maxRecent = 12
  private static let logger = Logger(subsystem: Log.subsystem, category: "Hosts")

  @ObservationIgnored var didRemoveProfile: ((UUID) -> Void)?
  private let defaults: UserDefaults
  private let journal: HostsJournal?
  private let settle: Settle
  private let readSystem: ReadSystem
  private let replace: Replace
  private var initialLoad: Task<Void, Never>?
  private var storage = HostsStorage()
  private var expected: [String: [String]] = [:]
  @ObservationIgnored private var corruptStorage = false
  private(set) var isVerified = false
  private(set) var systemText = ""
  // 加载占用首个轮次，避免启动时的编辑或切换覆盖尚未读出的配置。
  private(set) var isBusy = true
  private(set) var errorMessage: String?

  /// 读取失败也会完成加载，调用方可通过 errorMessage 区分损坏与空配置。
  var isLoaded: Bool { initialLoad == nil }
  var profiles: [HostsProfile] { storage.current.config.profiles }
  var selection: HostsSelection { storage.current.config.selection }
  var commonText: String { storage.current.config.commonText }
  var recentDomains: [String] { storage.current.recentDomains }
  var canUndo: Bool { storage.current.undo != nil }
  var quickPingDomain: String? { isVerified && expected.count == 1 ? expected.keys.first : nil }

  private enum Turn {
    case waiting(UUID, activation: Bool, CheckedContinuation<Void, any Error>)
    case local(CheckedContinuation<Void, Never>)
  }
  @ObservationIgnored private var turns: [Turn] = []

  convenience init(helper: HelperClient, defaults: UserDefaults = .standard) {
    self.init(
      defaults: defaults,
      journalDirectory: defaults === UserDefaults.standard
        ? URL.applicationSupportDirectory.appending(path: "XStats") : nil,
      settle: { try await helper.settleHosts() },
      readSystem: {
        try await Task.detached(priority: .utility) { try HostsFile.readSystem() }.value
      },
      replace: { try await helper.replaceHosts(expected: $0, with: $1) })
  }

  init(
    defaults: UserDefaults, journalDirectory: URL? = nil, settle: @escaping Settle = {},
    readSystem: @escaping ReadSystem, replace: @escaping Replace
  ) {
    self.defaults = defaults
    self.journal = journalDirectory.map { HostsJournal(directory: $0) }
    self.settle = settle
    self.readSystem = readSystem
    self.replace = replace
    initialLoad = Task {
      defer {
        initialLoad = nil
        releaseTurn()
      }
      do {
        let read: @Sendable () throws -> Data?
        if let journal {
          read = { try journal.read() }
        } else {
          // 注入的偏好域留在主线程，只把不可变的配置数据交给后台解码。
          guard let value = defaults.object(forKey: Self.storageKey) else { return }
          guard let data = value as? Data, data.count <= HostsStorage.journalLimit else {
            throw HostsControlError.localData
          }
          read = { data }
        }
        let saved = try await Task.detached(priority: .utility) {
          () -> (HostsStorage, [String: [String]])? in
          guard let data = try read() else { return nil }
          let loaded = try PropertyListDecoder().decode(HostsStorage.self, from: data)
          return (loaded, try loaded.current.config.mappings())
        }.value
        if let saved { (storage, expected) = saved }
      } catch {
        corruptStorage = true
        errorMessage = HostsControlError.localData.localizedDescription
      }
    }
  }

  func waitUntilLoaded() async {
    await initialLoad?.value
  }

  func title(for target: HostsSelection) -> String {
    switch target {
    case .off: tr("停用 XStats Hosts")
    case .common: tr("仅公共配置")
    case .profile(let id): profiles.first { $0.id == id }?.name ?? tr("未知环境")
    }
  }

  func expectedAddresses(for domain: String) -> [String] {
    guard domain.utf8.count <= 512 else { return [] }
    let key = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return expected[key.hasSuffix(".") ? String(key.dropLast()) : key] ?? []
  }

  // 入口关闭期间系统文件可能被其他工具修改。再次展示时需重新核验，保留本机配置。
  func invalidateVerification() {
    isVerified = false
    if !corruptStorage { errorMessage = nil }
  }

  func refresh(when shouldRefresh: @MainActor () -> Bool = { true }) async {
    try? await perform(reconcilePending: false, when: shouldRefresh) {
      _ = try await self.checkSystem(acceptRemoval: true)
    }
  }

  func activate(_ target: HostsSelection) async {
    try? await perform(activation: true) {
      let old = self.storage.current.config
      if target == old.selection {
        _ = try await self.checkSystem()
        return
      }
      var next = old
      next.selection = target
      try await self.apply(next, undo: HostsUndo(selection: old.selection))
    }
  }

  func saveText(_ text: String, to target: HostsSelection) async {
    try? await perform(editing: target) { try await self.save(text, to: target) }
  }

  @discardableResult
  func createProfile(name: String) async -> UUID? {
    let id = UUID()
    let saved = await local { commit in
      let reserved = commit.undo?.deletion == nil ? 0 : 1
      guard commit.config.profiles.count + reserved < 64 else { throw HostsControlError.limit }
      commit.config.profiles.append(
        HostsProfile(id: id, name: try Self.profileName(name), text: ""))
    }
    return saved ? id : nil
  }

  @discardableResult
  func renameProfile(_ id: UUID, to name: String) async -> Bool {
    await local { commit in
      guard let index = commit.config.profiles.firstIndex(where: { $0.id == id }) else {
        throw HostsControlError.target
      }
      commit.config.profiles[index].name = try Self.profileName(name)
    }
  }

  private static func profileName(_ name: String) throws -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { throw HostsControlError.name }
    guard trimmed.utf8.count <= 256 else { throw HostsControlError.limit }
    return trimmed
  }

  func removeProfile(_ id: UUID) async {
    let target = HostsSelection.profile(id)
    try? await perform(editing: target) {
      if self.storage.inactiveInBoth(target) {
        var next = self.storage
        try next.editLocal { commit in
          guard let index = commit.config.profiles.firstIndex(where: { $0.id == id }) else {
            throw HostsControlError.target
          }
          commit.config.profiles.remove(at: index)
          if commit.undo?.selection == target { commit.undo = nil }
        }
        try await self.persist(next)
        return
      }
      var next = self.storage.current.config
      guard let index = next.profiles.firstIndex(where: { $0.id == id }) else {
        throw HostsControlError.target
      }
      let removed = next.profiles.remove(at: index)
      next.selection = .common
      let undo = HostsUndo(
        selection: self.selection, deletion: .init(profile: removed, index: index))
      try await self.apply(next, undo: undo)
    }
  }

  func undo(onlyWhenDisabled: Bool = false) async {
    try? await perform {
      guard !onlyWhenDisabled || (self.isVerified && self.selection == .off),
        let undo = self.storage.current.undo
      else { return }
      var next = self.storage.current.config
      next.selection = undo.selection
      if let deletion = undo.deletion {
        let profile = deletion.profile
        guard !next.profiles.contains(where: { $0.id == profile.id }) else {
          throw HostsControlError.localData
        }
        next.profiles.insert(profile, at: min(max(0, deletion.index), next.profiles.count))
      }
      try await self.apply(next, undo: nil)
    }
  }

  func add(
    _ text: String, to target: HostsSelection,
    confirming confirmation: HostsReplacementConfirmation? = nil
  ) async throws {
    try await perform(editing: target) {
      let existing = try self.storage.current.config.text(for: target)
      guard text.utf8.count <= Self.maxTextBytes else { throw HostsControlError.limit }
      let merged = try await Task.detached(priority: .userInitiated) {
        try Self.merging(text, into: existing, target: target, confirmation: confirmation)
      }.value
      try Task.checkCancellation()
      try await self.save(merged, to: target)
    }
  }

  private func save(_ text: String, to target: HostsSelection) async throws {
    guard text.utf8.count <= Self.maxTextBytes else { throw HostsControlError.limit }
    var next = storage.current.config
    let old = try next.text(for: target)
    let active = selection != .off && (target == .common || target == selection)
    if old.utf8.elementsEqual(text.utf8) {
      if active { _ = try await checkSystem() }
      return
    }
    if !active {
      _ = try await Task.detached(priority: .userInitiated) { try HostsFile.mappings(in: text) }
        .value
      try Task.checkCancellation()
      var local = storage
      try local.editLocal { try $0.config.setText(text, for: target) }
      try await persist(local)
      return
    }
    try Task.checkCancellation()
    try next.setText(text, for: target)
    try await apply(next, undo: storage.current.undo)
  }

  private func persist(_ next: HostsStorage) async throws {
    if let journal {
      try await Task.detached(priority: .userInitiated) { try journal.write(next) }.value
    } else {
      defaults.set(try next.encoded(), forKey: Self.storageKey)
    }
    publish(next)
  }

  private func publish(_ next: HostsStorage) {
    let previous = storage.current.config.profiles
    storage = next
    // 删除完成后立即释放该环境的本机快捷键，随后撤销删除也不会恢复旧绑定。
    if next.current.config.profiles.count < previous.count {
      let retained = Set(next.current.config.profiles.map(\.id))
      for profile in previous where !retained.contains(profile.id) { didRemoveProfile?(profile.id) }
    }
  }

  private func systemSnapshot() async throws -> HostsFile.Snapshot {
    do {
      let text = try await readSystem()
      try Task.checkCancellation()
      systemText = text
      return try await Task.detached(priority: .utility) { try HostsFile.Snapshot(text) }
        .value
    } catch {
      if !(error is CancellationError) { isVerified = false }
      throw error
    }
  }

  private func validateExternal(_ block: String?, in snapshot: HostsFile.Snapshot) async throws {
    guard let block else { return }
    try await Task.detached(priority: .utility) {
      try snapshot.validateExternalMappings(for: block)
    }.value
  }

  private func checkSystem(acceptRemoval: Bool = false, allowConflict: Bool = false) async throws
    -> HostsFile.Snapshot
  {
    if storage.pending != nil {
      // 超时、断线或上次进程退出后，旧正文可能仍在等待被覆盖。屏障成功之后才取快照。
      isVerified = false
      try await settle()
    }
    let snapshot = try await systemSnapshot()
    let actual = snapshot.managedBlock
    try Task.checkCancellation()
    let resolved: HostsCommit?
    let legacy = actual?.utf8.starts(with: HostsConfiguration.legacyOwnershipPrefix.utf8) == true
    if let pending = storage.pending, try Self.matches(actual, pending.config.block(legacy: legacy))
    {
      resolved = pending
    } else if try Self.matches(actual, storage.current.config.block(legacy: legacy)) {
      resolved = storage.pending == nil ? nil : storage.current
    } else {
      isVerified = false
      guard let actual else {
        guard acceptRemoval else { throw HostsControlError.missingBlock }
        // 显式重载已等待待定写入结束；区块确已移除时，保留已提交的配置并解除选择。
        var next = storage.current
        next.config.selection = .off
        next.undo = nil
        try await persist(HostsStorage(current: next))
        expected = [:]
        isVerified = true
        return snapshot
      }
      if storage.current.config.ownsBlock(actual) {
        throw HostsControlError.integrity
      }
      throw HostsControlError.foreignBlock
    }
    var verified = true
    do {
      try await validateExternal(actual, in: snapshot)
    } catch {
      isVerified = false
      guard allowConflict, error as? HostsFileError == .conflictingMapping else { throw error }
      verified = false
    }
    try Task.checkCancellation()
    if let resolved {
      let mappings = try await Task.detached(priority: .utility) { try resolved.config.mappings() }
        .value
      try Task.checkCancellation()
      try await persist(HostsStorage(current: resolved))
      expected = mappings
    }
    isVerified = verified
    return snapshot
  }

  // String 的规范等价可能掩盖注释中的 Unicode 字节改动；所有权比较使用原始 UTF-8。
  private static func matches(_ lhs: String?, _ rhs: String?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil): true
    case (let lhs?, let rhs?): lhs.utf8.elementsEqual(rhs.utf8)
    default: false
    }
  }

  private func apply(_ config: HostsConfiguration, undo: HostsUndo?) async throws {
    let old = storage.current
    let desired = try config.block()
    try Task.checkCancellation()

    let prior = expected
    let limit = Self.maxRecent
    let (mappings, recent) = try await Task.detached(priority: .userInitiated) {
      let mappings = try config.mappings()
      let changed = Set(prior.keys).union(mappings.keys).filter { prior[$0] != mappings[$0] }
      let recent =
        changed.sorted().prefix(limit) + old.recentDomains.filter { !changed.contains($0) }
      return (mappings, Array(recent.prefix(limit)))
    }.value
    try Task.checkCancellation()
    // 核验也接受旧版归属注释，写入仍须使用刚读到的正文作为比较值。
    let snapshot = try await checkSystem(allowConflict: true)
    let previous = snapshot.managedBlock
    try await validateExternal(desired, in: snapshot)
    let next = HostsCommit(config: config, undo: undo, recentDomains: recent)
    try Task.checkCancellation()
    try await persist(HostsStorage(current: old, pending: next))
    // 持久化期间也可能取消；确定还未派发时可以直接清除本次意图。
    do {
      try Task.checkCancellation()
    } catch {
      try await persist(HostsStorage(current: old))
      throw error
    }
    isVerified = false
    // 派发后的任何不确定结果都保留日志。只有收到确认且读回完整匹配时才直接提交。
    do {
      try await replace(previous, desired)
    } catch let error as HostsFileError
      where error == .helperUnavailable || error == .helperOutdated
    {
      // HelperClient 在派发写入前检查服务状态和协议版本。未派发时仍可离线编辑。
      try await persist(HostsStorage(current: old))
      throw error
    }
    try await Task { @MainActor in
      let snapshot = try await self.systemSnapshot()
      guard Self.matches(snapshot.managedBlock, desired) else { throw HostsFileError.writeFailed }
      try await self.validateExternal(snapshot.managedBlock, in: snapshot)
      try await self.persist(HostsStorage(current: next))
      self.expected = mappings
      self.isVerified = true
    }.value
    Self.logger.info("已应用并核对 Hosts 受管区块")
  }

  private func perform(
    activation: Bool = false, reconcilePending: Bool = true, editing target: HostsSelection? = nil,
    when shouldPerform: @MainActor () -> Bool = { true },
    _ action: @MainActor () async throws -> Void
  ) async throws {
    try await acquireTurn(activation: activation)
    defer { releaseTurn() }
    do {
      try Task.checkCancellation()
      // 自动核验等到自己的轮次再判断，保留在前一轮产生的结果或错误。
      guard shouldPerform() else { return }
      guard !corruptStorage else { throw HostsControlError.localData }
      errorMessage = nil
      if reconcilePending, storage.pending != nil, target.map(storage.inactiveInBoth) != true {
        _ = try await checkSystem(allowConflict: true)
      }
      try await action()
    } catch {
      if !(error is CancellationError) {
        errorMessage = error.localizedDescription
        if let error = error as? HostsFileError {
          Self.logger.error("Hosts 操作未完成，HostsFileError=\(error.rawValue, privacy: .public)")
        } else if let error = error as? HostsControlError {
          Self.logger.error("Hosts 操作未完成，HostsControlError=\(error.logCategory, privacy: .public)")
        } else if !(error is HostsAddError) {
          Self.logger.error("Hosts 操作未完成")
        }
      }
      throw error
    }
  }

  private func local(_ edit: @MainActor (inout HostsCommit) throws -> Void) async -> Bool {
    // 本机编辑不能被后续切换取代，须等本次写入成功或报错后再唤醒下一项。
    if isBusy {
      await withCheckedContinuation { turns.append(.local($0)) }
    } else {
      isBusy = true
    }
    defer { releaseTurn() }
    do {
      guard !corruptStorage else { throw HostsControlError.localData }
      var next = storage
      try next.editLocal(edit)
      try await persist(next)
      errorMessage = nil
      return true
    } catch {
      errorMessage = error.localizedDescription
      return false
    }
  }

  private func acquireTurn(activation: Bool) async throws {
    try Task.checkCancellation()
    guard isBusy else {
      isBusy = true
      return
    }
    if activation,
      let index = turns.firstIndex(where: {
        if case .waiting(_, true, _) = $0 { return true }
        return false
      }), case .waiting(_, _, let superseded) = turns.remove(at: index)
    {
      // 快捷键连按只保留最后一个尚未开始的切换，其余编辑仍按入队顺序执行。
      superseded.resume(throwing: CancellationError())
    }
    let id = UUID()
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        turns.append(.waiting(id, activation: activation, continuation))
      }
    } onCancel: {
      Task { @MainActor in
        guard
          let index = self.turns.firstIndex(where: {
            if case .waiting(let token, _, _) = $0 { return token == id }
            return false
          }), case .waiting(_, _, let waiter) = self.turns.remove(at: index)
        else { return }
        waiter.resume(throwing: CancellationError())
      }
    }
  }

  private func releaseTurn() {
    guard !turns.isEmpty else {
      isBusy = false
      return
    }
    switch turns.removeFirst() {
    case .waiting(_, _, let waiter): waiter.resume()
    case .local(let waiter): waiter.resume()
    }
  }
}

extension HostsController {
  /// 边界比较复用 Helper 的地址规范化。确认替换只影响同域名、同地址族的冲突项。
  nonisolated private static func merging(
    _ input: String, into original: String, target: HostsSelection,
    confirmation: HostsReplacementConfirmation?
  ) throws -> String {
    let additions = try HostsFile.mappings(in: input)
    guard !additions.isEmpty else { throw HostsControlError.emptyMapping }
    let existing = try HostsFile.mappings(in: original)
    var removed: [String: Set<String>] = [:]
    var conflicts: [HostsReplacementConfirmation.Conflict] = []
    for domain in additions.keys.sorted() {
      guard let old = existing[domain], let new = additions[domain] else { continue }
      for ipv6 in [false, true] {
        let before = Set(old.filter { $0.contains(":") == ipv6 })
        let after = Set(new.filter { $0.contains(":") == ipv6 })
        let stale = before.subtracting(after)
        guard !stale.isEmpty, !after.subtracting(before).isEmpty else { continue }
        conflicts.append(.init(domain: domain, existing: before.sorted(), incoming: after.sorted()))
        removed[domain, default: []].formUnion(stale)
      }
    }
    if !conflicts.isEmpty {
      let required = HostsReplacementConfirmation(target: target, conflicts: conflicts)
      guard confirmation == required else { throw HostsAddError.conflict(required) }
    } else if confirmation != nil {
      throw HostsControlError.staleConfirmation
    }
    var known = existing.mapValues { Set($0) }
    var appended: [String] = []
    for bytes in input.utf8.split(separator: 10) {
      if let line = try retainingAliases(
        in: String(decoding: bytes, as: UTF8.self), keepComment: false,
        where: {
          known[$0, default: []].insert($1).inserted
        })
      {
        appended.append(line)
      }
    }
    guard !appended.isEmpty else { return original }
    var result = original
    if !removed.isEmpty {
      var kept: [String] = []
      for bytes in original.utf8.split(separator: 10, omittingEmptySubsequences: false) {
        let line = String(decoding: bytes, as: UTF8.self)
        if let filtered = try retainingAliases(
          in: line, keepComment: true,
          where: {
            removed[$0]?.contains($1) != true
          })
        {
          kept.append(filtered)
        }
      }
      result = kept.joined(separator: "\n")
    }
    if !result.isEmpty && result.utf8.last != 10 { result += "\n" }
    return result + appended.joined(separator: "\n") + "\n"
  }

  nonisolated private static func retainingAliases(
    in line: String, keepComment: Bool, where keep: (String, String) -> Bool
  ) throws -> String? {
    // 与 Helper 一样按 ASCII 字节分隔。0x23 即使是 #️⃣ 的首字节，也已开始注释。
    let bytes = line.utf8
    let commentStart = bytes.firstIndex(of: 0x23) ?? bytes.endIndex
    let comment = bytes[commentStart...]
    let fields = bytes[..<commentStart].split { $0 == 0x20 || (9...13).contains($0) }
    guard let address = fields.first else { return keepComment ? line : nil }
    // 使用相同的数字地址解析器处理 IPv6 的多种写法；不把文本拼写当作地址身份。
    let addressText = String(decoding: address, as: UTF8.self)
    guard let ip = try HostsFile.mappings(in: "\(addressText) x")["x"]?.first else {
      throw HostsControlError.emptyMapping
    }
    let aliases = fields.dropFirst().filter { alias in
      let host = alias.last == 0x2E ? alias.dropLast() : alias
      return keep(String(decoding: host, as: UTF8.self).lowercased(), ip)
    }
    if aliases.count == fields.count - 1 { return line }
    let commentText = String(decoding: comment, as: UTF8.self)
    if aliases.isEmpty { return keepComment && !comment.isEmpty ? commentText : nil }
    let suffix = comment.isEmpty ? (bytes.last == 13 ? "\r" : "") : " " + commentText
    return ([addressText] + aliases.map { String(decoding: $0, as: UTF8.self) })
      .joined(separator: " ") + suffix
  }
}
