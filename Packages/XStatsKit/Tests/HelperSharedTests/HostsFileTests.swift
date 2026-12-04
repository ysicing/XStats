// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import HelperShared

@Suite struct HostsFileTests {
  @Test func aliasesShareNormalizedNumericAddresses() throws {
    let text = """
      2001:0DB8:0000:0:0:0:0:1\tDemo.test Alias. # 注释
      192.0.2.3 demo.TEST
      2001:db8::1 demo.test. ALIAS
      """
    #expect(
      try HostsFile.mappings(in: text) == [
        "demo.test": ["192.0.2.3", "2001:db8::1"], "alias": ["2001:db8::1"],
      ])
  }

  @Test func underscoreAliasesNormalizeAndParticipateInExternalConflicts() throws {
    let body = "::1 _Service._TCP.Example. build_agent trailing_"
    #expect(
      try HostsFile.mappings(in: body) == [
        "_service._tcp.example": ["::1"], "build_agent": ["::1"], "trailing_": ["::1"],
      ])
    #expect(throws: HostsFileError.conflictingMapping) {
      try HostsFile.validateExternalMappings(in: "::2 Build_Agent.", block: body)
    }
  }

  @Test(arguments: [
    "example.com alias", "256.0.0.1 host", "::1", "::1 -name", "::1 bad..test",
    "::1 example/path", "::1 " + String(repeating: "a", count: 64),
    "::1\u{0}junk host", "# comment\u{0}", "::1 name\r::2 other", "::1 name\r\r",
    "::1 -_svc.test", "::1 svc_-.test",
  ])
  func rejectsInvalidManagedEntries(_ body: String) {
    #expect(throws: HostsFileError.invalidEntry) { try HostsFile.mappings(in: body) }
  }

  @Test(
    arguments: ["", "::1 demo", "# café \t\n", "# e\u{301}\r\n\r\n", "\n\n", "::1 demo\r"],
    ["", "# original", "# original\n", "# original\r\n", "# original\n\n"])
  func roundTripsBodyAndOriginalBytes(_ body: String, _ original: String) throws {
    let bytes = Array(original.utf8)
    let managedBody = HostsFile.managedOwnershipPrefix + "test configuration=common\n" + body
    for candidate in [body, managedBody] {
      let installed = try HostsFile.replacing(in: bytes, expected: nil, with: candidate)
      let actual = try #require(
        try HostsFile.managedBlock(in: String(decoding: installed, as: UTF8.self)))
      #expect(actual.utf8.elementsEqual(candidate.utf8))
      #expect(
        try HostsFile.replacing(in: installed, expected: candidate, with: candidate) == installed)
      #expect(try HostsFile.replacing(in: installed, expected: candidate, with: nil) == bytes)
    }
  }

  @Test(arguments: ["\n", "\r\n"])
  func placesOwnershipCommentDirectlyAfterBeginAndPreservesNeighbors(_ newline: String) throws {
    let before = "192.0.2.1 before.test" + newline
    let after = "192.0.2.2 after.test" + newline
    let mapping = "192.0.2.3 managed.test"
    let legacyBody = "# XStats owner=test selection=common\n\(mapping)"
    let body = "# Managed by XStats, library=test configuration=common\n\(mapping)"
    let formattedBody = "# Managed by XStats | library=test configuration=common\n\(mapping)"
    let formatted = [
      "", HostsFile.beginMarker, formattedBody, "", HostsFile.endMarker, "", "",
    ].joined(separator: newline)
    let previousLayouts = [
      ([HostsFile.beginMarker, legacyBody, HostsFile.endMarker, ""], legacyBody),
      ([HostsFile.beginMarker, body, HostsFile.endMarker, ""], body),
      (["", HostsFile.beginMarker, "", body, "", HostsFile.endMarker, "", ""], body),
    ]
    for (lines, expected) in previousLayouts {
      let original = before + lines.joined(separator: newline) + after
      let installed = try HostsFile.replacing(
        in: Array(original.utf8), expected: expected, with: body)
      let text = String(decoding: installed, as: UTF8.self)
      #expect(text.utf8.elementsEqual((before + formatted + after).utf8))
      #expect(try HostsFile.managedBlock(in: text)?.utf8.elementsEqual(body.utf8) == true)
      #expect(try HostsFile.replacing(in: installed, expected: body, with: body) == installed)
      #expect(
        try HostsFile.replacing(in: installed, expected: body, with: nil)
          == Array((before + after).utf8))
    }
    let withoutLeadingBlank = "\(before)\(formatted.dropFirst(newline.count))\(after)"
    #expect(
      try HostsFile.replacing(in: Array(withoutLeadingBlank.utf8), expected: body, with: nil)
        == Array((before + after).utf8))
  }

  @Test(arguments: ["\n", "\r\n"])
  func reusesExistingBlankLinesWithoutRemovingThem(_ newline: String) throws {
    let old = "192.0.2.3 managed.test"
    let body = "# Managed by XStats, library=test configuration=common\n\(old)"
    let legacy = [HostsFile.beginMarker, old, HostsFile.endMarker, ""].joined(separator: newline)
    for (above, below) in [("", newline), ("\t" + newline, ""), (newline, newline)] {
      let before = "192.0.2.1 before.test" + newline + above
      let after = below + "192.0.2.2 after.test" + newline
      let installed = try HostsFile.replacing(
        in: Array((before + legacy + after).utf8), expected: old, with: body)
      let text = String(decoding: installed, as: UTF8.self)
      let opening = HostsFile.beginMarker + newline + "# Managed by XStats | "
      #expect(text.hasPrefix(before + (above.isEmpty ? newline : "") + opening))
      #expect(
        text.hasSuffix(HostsFile.endMarker + newline + (below.isEmpty ? newline : "") + after))
      #expect(try HostsFile.managedBlock(in: text)?.utf8.elementsEqual(body.utf8) == true)
      #expect(
        try HostsFile.replacing(in: installed, expected: body, with: nil)
          == Array((before + after).utf8))
    }
  }

  @Test(arguments: ["\n", "\r\n"])
  func finalCarriageReturnRoundTripsWithinEitherMarkerStyle(_ separator: String) throws {
    let outside = "# original\r\n"
    let opening = outside + HostsFile.beginMarker + separator
    let closing = HostsFile.endMarker
    let original = Array((opening + "::1 old" + separator + closing).utf8)
    for ending in ["\r", "\r\n"] {
      let body = "1.2.3.4 api.test" + ending
      #expect(try HostsFile.mappings(in: body) == ["api.test": ["1.2.3.4"]])
      let installed = try HostsFile.replacing(in: original, expected: "::1 old", with: body)
      let delimiter = ending == "\r" ? "\r\n" : separator
      #expect(installed == Array((opening + body + delimiter + closing).utf8))
      let readback = try #require(
        try HostsFile.managedBlock(in: String(decoding: installed, as: UTF8.self)))
      #expect(readback.utf8.elementsEqual(body.utf8))
      #expect(
        try HostsFile.replacing(in: installed, expected: body, with: nil) == Array(outside.utf8))
    }
  }

  @Test func editsInPlaceWithinExistingCRLFMarkersAtEOF() throws {
    let open = "# preface\r\n" + HostsFile.beginMarker + "\r\n"
    let close = HostsFile.endMarker
    let original = Array((open + "::1 old\r\n" + close).utf8)
    let updated = try HostsFile.replacing(in: original, expected: "::1 old", with: "# note\n\n")
    #expect(updated == Array((open + "# note\n\n\r\n" + close).utf8))
    #expect(
      try HostsFile.replacing(in: updated, expected: "# note\n\n", with: nil)
        == Array("# preface\r\n".utf8))
  }

  @Test(arguments: [
    "\n# Managed by XStats, library=fixture\n\n",
    "# Managed by XStats | library=fixture\n\n",
  ])
  func rejectsPlainBodiesThatWouldBeReadAsManagedLayout(_ body: String) {
    let original = Array("127.0.0.1 localhost\n\n".utf8)
    #expect(throws: HostsFileError.invalidBlock) {
      try HostsFile.replacing(in: original, expected: nil, with: body)
    }
  }

  @Test func rejectsUnexpectedAbsenceAndCanonicallyEquivalentEdits() throws {
    let body = "# caf\u{e9}"
    let installed = try HostsFile.replacing(in: [], expected: nil, with: body)
    #expect(throws: HostsFileError.changed) {
      try HostsFile.replacing(in: installed, expected: "# cafe\u{301}", with: nil)
    }
    #expect(throws: HostsFileError.changed) {
      try HostsFile.replacing(in: installed, expected: nil, with: "")
    }
    #expect(throws: HostsFileError.changed) {
      try HostsFile.replacing(in: [], expected: "", with: nil)
    }
  }

  @Test func rejectsAmbiguousMarkersAndMarkerInjection() {
    let begin = HostsFile.beginMarker
    let end = HostsFile.endMarker
    for file in [
      begin, end, "\(end)\n\(begin)", "\(begin)\n\(begin)\n\(end)",
      "\(begin)\n\(end)\n\(begin)\n\(end)", " \(begin)\n\(end)", "\(begin)\n\(end)\t",
      "\(begin)\n\(end)\r",
    ] {
      #expect(throws: HostsFileError.invalidBlock) { try HostsFile.managedBlock(in: file) }
    }
    for marker in [begin, end, " \t" + end, end + "\r"] {
      #expect(throws: HostsFileError.invalidBlock) {
        try HostsFile.replacing(in: [], expected: nil, with: "::1 demo\n" + marker)
      }
    }
    #expect(throws: HostsFileError.invalidEntry) {
      try HostsFile.managedBlock(in: "\(begin)\nbroken line\n\(end)")
    }
  }

  @Test func outsideConflictsIncludeValidAliasesOnPartiallyMalformedLines() throws {
    let file = Array("invalid line\n2001:0db8::1 invalid/alias Demo. # ::1 other\n".utf8)
    let installed = try HostsFile.replacing(in: file, expected: nil, with: "2001:db8::1 demo")
    #expect(throws: HostsFileError.conflictingMapping) {
      try HostsFile.replacing(in: installed, expected: "2001:db8::1 demo", with: "::1 DEMO")
    }
    // 块外编辑发生在读取预期正文之后。即使正文无变化，也要重新检查同名映射。
    let later = installed + Array("2001:db8::2 demo\n".utf8)
    #expect(throws: HostsFileError.conflictingMapping) {
      try HostsFile.replacing(in: later, expected: "2001:db8::1 demo", with: "2001:db8::1 demo")
    }
    #expect(
      try HostsFile.replacing(in: later, expected: "2001:db8::1 demo", with: nil)
        == file + Array("2001:db8::2 demo\n".utf8))
  }

  @Test func verificationAndWritingUseIdenticalSameFamilyConflictRules() throws {
    let body = "192.0.2.7 host\n2001:db8::1 other"
    let external = "# old\nbroken\n2001:0db8:0::1 bad/alias HOST. Other"
    let installed = try HostsFile.replacing(in: Array(external.utf8), expected: nil, with: body)
    let display = String(decoding: installed, as: UTF8.self)
    try HostsFile.validateExternalMappings(in: display, block: body)
    let conflicting = display + "\n2001:db8::2 other\n"
    #expect(throws: HostsFileError.conflictingMapping) {
      try HostsFile.validateExternalMappings(in: conflicting, block: body)
    }
    #expect(throws: HostsFileError.conflictingMapping) {
      try HostsFile.replacing(in: Array(conflicting.utf8), expected: body, with: body)
    }
    try HostsFile.validateExternalMappings(in: conflicting, block: nil)
    #expect(throws: HostsFileError.invalidEntry) {
      try HostsFile.validateExternalMappings(in: display, block: "invalid line")
    }
  }

  @Test func conflictCheckCombinesMatchingAliasesOnBothSidesOfTheSnapshot() throws {
    let body = "192.0.2.1 host\n192.0.2.2 host"
    let system = """
      192.0.2.1 unrelated HOST.
      \(HostsFile.beginMarker)
      \(body)
      \(HostsFile.endMarker)
      192.0.2.2 bad/alias host
      192.0.2.3 other
      """
    let snapshot = try HostsFile.Snapshot(system)
    #expect(snapshot.managedBlock == body)
    try snapshot.validateExternalMappings(for: body)
    #expect(throws: HostsFileError.conflictingMapping) {
      try snapshot.validateExternalMappings(for: "192.0.2.1 host")
    }
  }

  @Test func fileLimitUsesActualBytesEvenWhenExternalCommentsExpandDuringDisplay() throws {
    let body = "::1 demo"
    var bytes = try HostsFile.replacing(in: [], expected: nil, with: body)
    bytes.append(35)
    bytes += Array(repeating: 255, count: HostsFile.systemByteLimit - bytes.count)
    let display = try HostsFile.systemText(from: bytes)
    #expect(display.utf8.count > HostsFile.systemByteLimit)
    #expect(try HostsFile.managedBlock(in: display) == body)
    try HostsFile.validateExternalMappings(in: display, block: body)
    #expect(throws: HostsFileError.tooLarge) { try HostsFile.systemText(from: bytes + [255]) }
  }

  @Test func preservesOpaqueExternalBytesAndRejectsBrokenUTF8InsideBlock() throws {
    let bytes: [UInt8] = [35, 32, 255]
    let body = "# sample"
    let installed = try HostsFile.replacing(in: bytes, expected: nil, with: body)
    #expect(try HostsFile.managedBlock(in: HostsFile.systemText(from: installed)) == body)
    #expect(try HostsFile.replacing(in: installed, expected: body, with: nil) == bytes)
    let invalid =
      Array((HostsFile.beginMarker + "\n").utf8) + bytes + Array(("\n" + HostsFile.endMarker).utf8)
    #expect(throws: HostsFileError.invalidBlock) { try HostsFile.systemText(from: invalid) }
  }

  @Test func checksBodyAndFinalSystemSize() {
    let oversized = "#" + String(repeating: "x", count: HostsFile.managedByteLimit)
    #expect(throws: HostsFileError.tooLarge) { try HostsFile.mappings(in: oversized) }
    let full = [UInt8](repeating: 35, count: HostsFile.systemByteLimit)
    #expect(throws: HostsFileError.tooLarge) {
      try HostsFile.replacing(in: full, expected: nil, with: "")
    }
  }
}
