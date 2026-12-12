// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import OSLog
import SwiftUI
import UniformTypeIdentifiers

struct NetworkDomainRankingSheet: View {
  let store: NetworkHistoryStore
  @Environment(\.dismiss) private var dismiss
  @State private var query = NetworkDomainRanking.Query()
  @State private var snapshot: NetworkDomainRanking?
  @State private var loadFailed = false
  @State private var saving = false
  @State private var saveMessage: String?

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Space.s3) {
      Text(tr("域名排行")).dsFont(.lg, weight: .semibold)
      HStack {
        Picker(tr("时间范围"), selection: $query.period) {
          Text(tr("今天")).tag(NetworkDomainRanking.Period.today)
          Text(tr("近 7 天")).tag(NetworkDomainRanking.Period.week)
          Text(tr("近 30 天")).tag(NetworkDomainRanking.Period.month)
        }.pickerStyle(.segmented).labelsHidden()
        Spacer()
        Picker(tr("排序"), selection: $query.order) {
          Text(tr("下载")).tag(NetworkDomainRanking.Order.download)
          Text(tr("上传")).tag(NetworkDomainRanking.Order.upload)
          Text(tr("连接数")).tag(NetworkDomainRanking.Order.connections)
        }.pickerStyle(.menu).fixedSize()
      }.disabled(saving)
      Text(tr("按本地自然日聚合，保留最近 30 天。"))
        .dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
      Group {
        if let snapshot, snapshot.query == query {
          if snapshot.rows.isEmpty {
            Text(tr("暂无数据")).foregroundStyle(DS.Palette.textSecondary)
          } else {
            rankingTable(snapshot)
          }
        } else if loadFailed {
          Text(tr("无法读取域名排行"))
        } else {
          ProgressView().controlSize(.small)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
      HStack {
        if let saveMessage {
          Text(saveMessage).dsFont(.xs)
        } else if snapshot?.truncated == true {
          Text(tr("仅显示前 200 个域名")).dsFont(.xs)
        }
        Spacer()
        Menu(tr("导出…")) {
          ForEach(NetworkDomainRanking.Format.allCases, id: \.self) { format in
            Button(format.rawValue.uppercased()) { save(format) }
          }
        }.fixedSize().disabled(
          saving || snapshot?.query != query || snapshot?.rows.isEmpty != false)
        Button(tr("完成")) { dismiss() }.keyboardShortcut(.defaultAction).disabled(saving)
      }
    }
    .padding(DS.Space.s4).frame(width: 640, height: 480)
    .interactiveDismissDisabled(saving)
    // 只持有当前面板的一份快照，不订阅每批采集的 historyRevision。
    .task(id: query) { [query] in
      snapshot = nil
      loadFailed = false
      saveMessage = nil
      do {
        let result = try await store.domainRanking(query)
        guard !Task.isCancelled, query == self.query else { return }
        snapshot = result
      } catch {
        guard !Task.isCancelled, query == self.query else { return }
        loadFailed = true
      }
    }
  }

  private func rankingTable(_ ranking: NetworkDomainRanking) -> some View {
    Table(ranking.rows) {
      TableColumn(tr("域名")) { row in
        HStack(spacing: DS.Space.s1) {
          Text(verbatim: row.domain).lineLimit(1).truncationMode(.middle).help(row.domain)
          if row.uncommonPort {
            Image(systemName: "exclamationmark.triangle")
              .foregroundStyle(DS.Palette.warning)
              .accessibilityLabel(tr("非常见端口")).help(tr("非常见端口"))
          }
        }
      }.width(min: 160, ideal: 240)
      TableColumn(tr("下载")) { row in
        Text(verbatim: NetworkTrafficAmount.formatted(row.downloadBytes)).monospacedDigit()
      }
      TableColumn(tr("上传")) { row in
        Text(verbatim: NetworkTrafficAmount.formatted(row.uploadBytes)).monospacedDigit()
      }
      TableColumn(tr("连接数")) { row in
        Text(verbatim: row.connections.formatted(.number.locale(L10n.locale))).monospacedDigit()
      }
    }
  }

  private func save(_ format: NetworkDomainRanking.Format) {
    guard !saving, let snapshot, snapshot.query == query, !snapshot.rows.isEmpty else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [format == .csv ? .commaSeparatedText : .json]
    panel.nameFieldStringValue = snapshot.filename(format)
    guard panel.runModal() == .OK, let url = panel.url else { return }
    saving = true
    saveMessage = nil
    Task {
      defer { saving = false }
      do {
        let result = try await Task.detached(priority: .userInitiated) {
          let result = try snapshot.export(format)
          try result.data.write(to: url, options: .atomic)
          return result
        }.value
        saveMessage = result.truncated ? tr("已导出部分域名，超出限制的记录已截断") : tr("域名排行已导出")
        // 导出由用户显式触发，频率有界，不另设限频状态。
        Log.network.info("域名排行导出成功，行数 \(result.count)，截断 \(result.truncated)")
      } catch {
        saveMessage = tr("无法导出域名排行")
        Log.network.error("域名排行导出失败")
      }
    }
  }
}
