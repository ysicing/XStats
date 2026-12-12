// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

struct NetworkDomainRankingTests {
  private func row(_ domain: String) -> NetworkDomainRanking.Row {
    .init(domain: domain, downloadBytes: 120, uploadBytes: 35, connections: 2, uncommonPort: true)
  }

  @Test func exportEscapesFieldsAndUsesSnapshotDate() throws {
    let ranking = NetworkDomainRanking(
      query: .init(period: .week), date: Date(timeIntervalSince1970: 0),
      rows: [row("a,\"b\"\r\n域名.test")])
    #expect(ranking.filename(.json) == "XStats-domains-7d-1970-01-01T00-00-00Z.json")
    let csv = try ranking.export(.csv)
    #expect(
      String(decoding: csv.data, as: UTF8.self)
        == "domain,downloadBytes,uploadBytes,connections,uncommonPort\r\n\"a,\"\"b\"\"\r\n域名.test\",120,35,2,true\r\n"
    )
    let json = try ranking.export(.json)
    let decoded = try JSONDecoder().decode([NetworkDomainRanking.Row].self, from: json.data)
    #expect(decoded == ranking.rows)
    let objects = try JSONSerialization.jsonObject(with: json.data) as? [[String: Any]]
    let object = try #require(objects?.first)
    #expect(
      Set(object.keys) == ["domain", "downloadBytes", "uploadBytes", "connections", "uncommonPort"])
  }

  @Test(arguments: [0, 200, 201])
  func exportLimitsRecordsBeforeEncoding(_ count: Int) throws {
    let ranking = NetworkDomainRanking(
      query: .init(), date: Date(), rows: (0..<count).map { row("host-\($0).test") })
    for format in NetworkDomainRanking.Format.allCases {
      let file = try ranking.export(format)
      #expect(file.count == min(count, 200))
      #expect(file.truncated == (count > 200))
      switch format {
      case .csv:
        let lines = String(decoding: file.data, as: UTF8.self).components(separatedBy: "\r\n")
        #expect(lines.count == file.count + 2)
      case .json:
        let rows = try JSONDecoder().decode([NetworkDomainRanking.Row].self, from: file.data)
        #expect(rows == ranking.rows)
      }
    }
  }

  @Test(arguments: NetworkDomainRanking.Format.allCases)
  func exportNeverSplitsAnOversizedUTF8Record(_ format: NetworkDomainRanking.Format) throws {
    let first = row("small.test")
    let ranking = NetworkDomainRanking(
      query: .init(), date: Date(), rows: [first, row(String(repeating: "界", count: 333_334))])
    let file = try ranking.export(format)
    #expect(file.count == 1)
    #expect(file.truncated)
    #expect(file.data.count <= 1_000_000)
    let small = NetworkDomainRanking(query: .init(), date: ranking.date, rows: [first])
    let expected = try small.export(format)
    #expect(file.data == expected.data)
  }
}
