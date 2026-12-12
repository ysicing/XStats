// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import Metrics
import NetworkObservation
import SwiftUI

extension NetworkTrafficAmount {
  static func formatted(_ bytes: Double?, rate: Bool = false) -> String {
    guard let bytes else { return "—" }
    return Format.bytes(bytes) + (rate ? "/s" : "")
  }
}

extension NetworkHistoryRow {
  var elapsed: String {
    TimerFormat.clock(duration, countingDown: false)
  }
}

struct NetworkTrafficPair: View {
  let amount: NetworkTrafficAmount
  let rate: Bool

  var body: some View {
    HStack(spacing: DS.Space.s2) {
      Text(verbatim: "↓ \(NetworkTrafficAmount.formatted(amount.received, rate: rate))")
        .foregroundStyle(DS.Palette.primary)
      Text(verbatim: "↑ \(NetworkTrafficAmount.formatted(amount.sent, rate: rate))")
        .foregroundStyle(DS.Palette.success)
    }.dsFont(.xs).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
  }
}

/// 表头与记录共享列宽，窗口变窄时由页面切换为紧凑行。
struct NetworkConnectionColumns {
  let width: CGFloat
  private var available: CGFloat { max(0, width - 32 - DS.Space.s2 * 7) }
  var destination: CGFloat { available * 0.31 }
  var traffic: CGFloat { available * 0.125 }
  var duration: CGFloat { available * 0.12 }
  var location: CGFloat { available * 0.16 }
  var application: CGFloat { available * 0.16 }
}

struct NetworkConnectionTableHeader: View {
  let columns: NetworkConnectionColumns

  var body: some View {
    HStack(spacing: DS.Space.s2) {
      Color.clear.frame(width: 20, height: 1)
      Text(tr("目标")).frame(width: columns.destination, alignment: .leading)
      Text(tr("下行")).frame(width: columns.traffic, alignment: .trailing)
      Text(tr("上行")).frame(width: columns.traffic, alignment: .trailing)
      Text(tr("持续时间")).frame(width: columns.duration, alignment: .trailing)
      Text(tr("地区")).frame(width: columns.location, alignment: .leading)
      Text(tr("应用 / PID")).frame(width: columns.application, alignment: .leading)
    }.dsFont(.xs).foregroundStyle(DS.Palette.textTertiary)
      .padding(.vertical, DS.Space.s1)
      .accessibilityHidden(true)
  }
}

struct NetworkConnectionDetail: Identifiable {
  var id: String { row.id }
  var record: ObservedConnection { row.record }
  let row: NetworkHistoryRow
  let location: String
  let live: Bool

  var endpoint: String {
    [record.transport.rawValue.uppercased(), record.port.map(String.init)]
      .compactMap { $0 }.joined(separator: " ")
  }

  var direction: String { record.direction == .outbound ? tr("出站") : tr("入站") }

  var status: String {
    if live { return tr("活动连接") }
    return record.closedAt == nil ? tr("未记录结束") : tr("已结束")
  }
}

struct NetworkConnectionRow: View {
  let detail: NetworkConnectionDetail
  let columns: NetworkConnectionColumns?
  let availableWidth: CGFloat
  private var record: ObservedConnection { detail.record }

  var body: some View {
    let amount = detail.row.traffic
    HStack(spacing: DS.Space.s2) {
      Image(systemName: record.direction == .outbound ? "arrow.up.right" : "arrow.down.left")
        .foregroundStyle(DS.Palette.textSecondary).frame(width: 20)
        .accessibilityLabel(detail.direction)
      if let columns {
        destination.frame(width: columns.destination, alignment: .leading)
        Text(verbatim: NetworkTrafficAmount.formatted(amount.received))
          .frame(width: columns.traffic, alignment: .trailing)
        Text(verbatim: NetworkTrafficAmount.formatted(amount.sent))
          .frame(width: columns.traffic, alignment: .trailing)
        timing.frame(width: columns.duration, alignment: .trailing)
        location.frame(width: columns.location, alignment: .leading)
        application.frame(width: columns.application, alignment: .leading)
      } else {
        VStack(alignment: .leading, spacing: DS.Space.s1) {
          destination
          NetworkTrafficPair(amount: amount, rate: false)
        }.frame(maxWidth: .infinity, alignment: .leading)
        VStack(alignment: .trailing, spacing: DS.Space.s1) {
          application
          location
          timing
        }.frame(width: availableWidth * 0.36, alignment: .trailing)
      }
      Image(systemName: "chevron.forward").frame(width: 12)
        .foregroundStyle(DS.Palette.textTertiary).accessibilityHidden(true)
    }.dsFont(.xs).monospacedDigit().padding(.vertical, DS.Space.s2)
      .contentShape(Rectangle())
  }

  private var destination: some View {
    VStack(alignment: .leading, spacing: DS.Space.s1) {
      Text(verbatim: record.hostname ?? record.address ?? tr("目标未知"))
        .dsFont(.sm, weight: .medium).lineLimit(1).truncationMode(.middle)
        .help(record.hostname ?? record.address ?? tr("目标未知"))
      Text(
        verbatim: [detail.endpoint, record.hostname == nil ? nil : record.address]
          .compactMap { $0 }.joined(separator: "  ")
      )
      .lineLimit(1).foregroundStyle(DS.Palette.textSecondary)
    }
  }

  private var timing: some View {
    VStack(alignment: .trailing, spacing: DS.Space.s1) {
      Text(verbatim: detail.row.elapsed)
      if !detail.live {
        Text(detail.status).foregroundStyle(DS.Palette.textTertiary).lineLimit(2)
      }
    }
  }

  private var location: some View {
    Text(verbatim: detail.location).foregroundStyle(DS.Palette.textSecondary)
      .lineLimit(2).help(detail.location)
  }

  private var application: some View {
    Text(verbatim: "\(record.applicationName) · \(record.processID)")
      .lineLimit(2).help(record.applicationName)
  }
}

struct NetworkConnectionDetailSheet: View {
  let detail: NetworkConnectionDetail
  @Environment(\.dismiss) private var dismiss
  @State private var bundleIdentifier: String?
  private var record: ObservedConnection { detail.record }

  private var fields: [(String, String)] {
    let date = Date.FormatStyle.dateTime.month().day().hour().minute().second().locale(L10n.locale)
    let amount = detail.row.traffic
    var values = [
      (tr("应用 / PID"), "\(record.applicationName) · \(record.processID)"),
      ("Bundle ID", bundleIdentifier ?? "—"),
      (tr("进程路径"), record.executablePath),
      (tr("域名"), record.hostname ?? "—"),
      ("IP", record.address ?? "—"),
      (tr("协议 / 端口"), detail.endpoint),
      (tr("方向"), detail.direction),
      (tr("地区"), detail.location),
      (tr("状态"), detail.status),
      (tr("开始时间"), record.timestamp.formatted(date)),
    ]
    if let closed = record.closedAt { values.append((tr("结束时间"), closed.formatted(date))) }
    values.append((tr("持续时间"), detail.row.elapsed))
    values.append((tr("下行"), NetworkTrafficAmount.formatted(amount.received)))
    values.append((tr("上行"), NetworkTrafficAmount.formatted(amount.sent)))
    return values
  }

  var body: some View {
    let values = fields
    VStack(alignment: .leading, spacing: DS.Space.s4) {
      Text(tr("连接详情")).dsFont(.lg, weight: .semibold)
      ScrollView {
        Grid(alignment: .leading, horizontalSpacing: DS.Space.s4, verticalSpacing: DS.Space.s2) {
          ForEach(values.indices, id: \.self) { index in
            GridRow(alignment: .firstTextBaseline) {
              Text(values[index].0).foregroundStyle(DS.Palette.textSecondary)
              Text(verbatim: values[index].1).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
        }.dsFont(.sm)
      }
      HStack {
        Menu(tr("复制连接信息")) {
          Button(tr("复制连接信息")) {
            copy(values.map { "\($0.0)\t\($0.1)" }.joined(separator: "\n"))
          }
          if let hostname = record.hostname { Button(tr("复制域名")) { copy(hostname) } }
          if let address = record.address { Button(tr("复制 IP")) { copy(address) } }
        }.fixedSize()
        Spacer()
        Button(tr("完成")) { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(DS.Space.s4).frame(width: 520, height: 490)
      .task(id: record.id) {
        // 仅展开详情时读取本机应用信息，历史 PID 可能已被其他进程复用。
        guard let path = record.applicationPath else { return }
        let identifier = await Task.detached(priority: .utility) {
          Bundle(url: URL(fileURLWithPath: path))?.bundleIdentifier
        }.value
        if !Task.isCancelled { bundleIdentifier = identifier }
      }
  }

  private func copy(_ value: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value, forType: .string)
  }
}
