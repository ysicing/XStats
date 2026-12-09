// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit

enum ActivityKeys {
  static func localKey(createIfMissing: Bool) throws -> SymmetricKey {
    try SyncKeys.key(account: "database", createIfMissing: createIfMissing)
  }
}
