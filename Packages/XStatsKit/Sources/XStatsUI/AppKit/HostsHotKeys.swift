// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Observation

/// 方案 UUID 属于本机 Hosts 库。选择器和方案绑定均独立于可同步的 AppSettings。
@MainActor @Observable
final class HostsHotKeys {
  private let defaults: UserDefaults
  private static let pickerKey = "hosts.hotKeys.picker"
  private static let profilesKey = "hosts.hotKeys.profiles"
  private(set) var picker: HotKey?
  private(set) var profiles: [UUID: HotKey]
  var conflicts: Set<ShortcutSettingsTarget> = []
  /// 编辑器和 Carbon 中心共用本机存储。只有正在运行的中心可以接受新的绑定。
  @ObservationIgnored var reserveKey: (@MainActor (HotKey, ShortcutSettingsTarget) -> Bool)?

  init(defaults: UserDefaults) {
    self.defaults = defaults
    picker = defaults.data(forKey: Self.pickerKey).flatMap {
      try? JSONDecoder().decode(HotKey.self, from: $0)
    }
    let stored = defaults.dictionary(forKey: Self.profilesKey) ?? [:]
    var profiles: [UUID: HotKey] = [:]
    for (key, value) in stored {
      guard let id = UUID(uuidString: key), let data = value as? Data,
        let binding = try? JSONDecoder().decode(HotKey.self, from: data)
      else { continue }
      profiles[id] = binding
    }
    self.profiles = profiles
  }

  func setPicker(_ key: HotKey?) {
    guard key != picker else { return }
    picker = key
    defaults.set(key.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.pickerKey)
  }

  func setProfile(_ key: HotKey?, for id: UUID) {
    guard profiles[id] != key else { return }
    profiles[id] = key
    persistProfiles()
  }

  /// 修复方案删除已提交、快捷键清理尚未落盘时进程退出留下的记录。
  func removeMissingProfiles(keeping ids: Set<UUID>) {
    guard !profiles.keys.allSatisfy(ids.contains) else { return }
    profiles = profiles.filter { ids.contains($0.key) }
    persistProfiles()
  }

  private func persistProfiles() {
    if profiles.isEmpty {
      defaults.removeObject(forKey: Self.profilesKey)
    } else {
      let encoder = JSONEncoder()
      var stored: [String: Data] = [:]
      for (id, key) in profiles {
        stored[id.uuidString] = try? encoder.encode(key)
      }
      defaults.set(stored, forKey: Self.profilesKey)
    }
  }
}
