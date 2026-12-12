// SPDX-License-Identifier: AGPL-3.0-or-later

import Localization
import Metrics
import NetworkObservation
import SwiftUI

extension NetworkAppOrder {
  func title(live: Bool) -> String {
    switch self {
    case .received: live ? tr("下载速率") : tr("下行")
    case .sent: live ? tr("上传速率") : tr("上行")
    case .total: tr("累计流量")
    case .connections: tr("连接数")
    }
  }
}

extension NetworkConnectionOrder {
  var title: String {
    switch self {
    case .newest: tr("开始时间")
    case .received: tr("下行")
    case .sent: tr("上行")
    case .total: tr("累计流量")
    case .duration: tr("持续时间")
    }
  }
}

struct NetworkConnectionControls: View {
  @Binding var criteria: NetworkConnectionCriteria
  @Binding var order: NetworkConnectionOrder
  let live: Bool

  var body: some View {
    HStack(spacing: DS.Space.s2) {
      Picker(tr("排序"), selection: $order) {
        ForEach(NetworkConnectionOrder.allCases, id: \.self) { option in
          Text(option.title).tag(option)
        }
      }.pickerStyle(.menu).labelsHidden().fixedSize()
      Menu {
        Picker(tr("方向"), selection: $criteria.direction) {
          Text(tr("全部")).tag(ConnectionDirection?.none)
          Text(tr("出站")).tag(Optional(ConnectionDirection.outbound))
          Text(tr("入站")).tag(Optional(ConnectionDirection.inbound))
        }
        Picker(tr("协议"), selection: $criteria.transport) {
          Text(tr("全部")).tag(ConnectionTransport?.none)
          Text("TCP").tag(Optional(ConnectionTransport.tcp))
          Text("UDP").tag(Optional(ConnectionTransport.udp))
          Text(tr("其他")).tag(Optional(ConnectionTransport.other))
        }
        Picker(tr("地址类型"), selection: $criteria.family) {
          Text(tr("全部")).tag(NetworkConnectionCriteria.Family?.none)
          Text("IPv4").tag(Optional(NetworkConnectionCriteria.Family.ipv4))
          Text("IPv6").tag(Optional(NetworkConnectionCriteria.Family.ipv6))
        }
        Picker(tr("网络"), selection: $criteria.scope) {
          Text(tr("全部")).tag(NetworkConnectionCriteria.Scope?.none)
          Text(tr("内网地址")).tag(Optional(NetworkConnectionCriteria.Scope.local))
          Text(tr("公网 IP")).tag(Optional(NetworkConnectionCriteria.Scope.internet))
        }
        if !live {
          Picker(tr("状态"), selection: $criteria.status) {
            Text(tr("全部")).tag(NetworkConnectionCriteria.Status?.none)
            Text(tr("已结束")).tag(Optional(NetworkConnectionCriteria.Status.closed))
            Text(tr("未记录结束")).tag(Optional(NetworkConnectionCriteria.Status.unfinished))
          }
        }
        Picker(tr("累计流量"), selection: $criteria.traffic) {
          Text(tr("全部")).tag(NetworkConnectionCriteria.Traffic?.none)
          ForEach([1, 10, 100], id: \.self) { megabytes in
            let bytes = megabytes * 1024 * 1024
            let threshold = "≥ \(Format.bytes(Double(bytes)))"
            Text(verbatim: "\(tr("累计流量")) \(threshold)")
              .tag(Optional(NetworkConnectionCriteria.Traffic.total(bytes)))
            Text(verbatim: "\(tr("下行")) \(threshold)")
              .tag(Optional(NetworkConnectionCriteria.Traffic.received(bytes)))
            Text(verbatim: "\(tr("上行")) \(threshold)")
              .tag(Optional(NetworkConnectionCriteria.Traffic.sent(bytes)))
          }
        }
        Picker(tr("持续时间"), selection: $criteria.minimumDuration) {
          Text(tr("全部")).tag(TimeInterval(0))
          ForEach([10, 60, 300], id: \.self) { seconds in
            let duration = Duration.seconds(seconds).formatted(
              .units(allowed: [.minutes, .seconds], width: .abbreviated).locale(L10n.locale))
            Text(verbatim: "≥ \(duration)").tag(TimeInterval(seconds))
          }
        }
        Divider()
        Button(tr("清除筛选")) { criteria = .init() }.disabled(criteria == .init())
      } label: {
        Label(
          tr("筛选"),
          systemImage: criteria == .init()
            ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
      }.fixedSize()
    }.controlSize(.small)
  }
}
