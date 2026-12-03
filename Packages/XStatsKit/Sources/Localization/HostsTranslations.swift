// SPDX-License-Identifier: AGPL-3.0-or-later

extension Translations {
  static let hostsEnglish = #"""
    管理 Hosts	Manage Hosts
    切换 Hosts 环境	Switch Hosts Environment
    独立图标	Separate Icon
    跟随指标布局	Follow Metrics Layout
    关闭入口后，已应用的 hosts 映射仍然生效。	Applied hosts mappings remain in effect when you hide these controls.
    关闭窗口	Close Window
    快速添加 Hosts	Quick Add to Hosts
    快速 Ping	Quick Ping
    快速 Ping…	Quick Ping…
    打开 Hosts 选择器	Open Hosts Switcher
    Hosts 方案	Hosts Profiles
    系统 hosts	System hosts file
    公共配置	Shared configuration
    仅公共配置	Shared configuration only
    停用 XStats Hosts	Disable XStats Hosts
    恢复上次 Hosts 配置	Restore Last Hosts Configuration
    未知环境	Unknown environment
    搜索环境	Search environments
    环境	Environments
    环境名称	Environment name
    新建环境	New Environment
    删除环境	Delete Environment
    Hosts 映射	Hosts mappings
    撤销上次切换	Undo Last Switch
    保存并应用	Save and Apply
    重新载入	Reload
    配置已更改，请重新载入后编辑。	The configuration has changed. Reload it before editing.
    放弃未保存的更改？	Discard unsaved changes?
    继续编辑	Keep Editing
    放弃更改	Discard Changes
    目标配置	Target configuration
    辅助工具设置	Helper Settings
    添加并应用	Add and Apply
    保存到配置	Save to Configuration
    验证此域名	Verify This Domain
    替换已有映射？	Replace the existing mapping?
    替换	Replace
    每次添加一行 Hosts 映射。	Add one line of hosts mappings at a time.
    %@ 已映射到 %@，是否替换为 %@？	%@ already maps to %@. Replace it with %@?
    请输入 IP 地址和域名。	Enter an IP address and a domain name.
    请选择有效的 Hosts 配置。	Select a valid Hosts configuration.
    请输入环境名称。	Enter an environment name.
    Hosts 配置超出大小或数量限制。	The size or number of Hosts configurations exceeds the limit.
    无法读取本机 Hosts 配置。	Couldn’t read the local Hosts configuration.
    无法保存本机 Hosts 配置。	Couldn’t save the local Hosts configuration.
    映射已更改，请重新提交。	The mapping has changed. Submit it again.
    Hosts 条目无效，请检查 IP 地址和主机名。	Invalid hosts entry. Check the IP address and hostname.
    Hosts 托管块格式无效，请检查起止标记和正文。	Invalid managed block in the hosts file. Check the start and end markers and the contents between them.
    Hosts 文件或托管块超过大小限制。	The hosts file or its managed block exceeds the size limit.
    Hosts 文件已更改，请重新读取后再试。	The hosts file has changed. Reload it and try again.
    托管块与系统 Hosts 中已有的主机名映射冲突。	The managed block conflicts with an existing hostname mapping in the system hosts file.
    系统 Hosts 文件无法安全访问。	Can’t safely access the system hosts file.
    无法读取系统 Hosts 文件。	Couldn’t read the system hosts file.
    无法写入系统 Hosts 文件。	Couldn’t write to the system hosts file.
    尚未确认 Hosts 写入结果，请重新载入。	The result of the write to the hosts file is still unknown. Reload the file.
    等待 Hosts 辅助工具响应超时，请重试。	Timed out waiting for the Hosts helper to respond. Try again.
    最近域名	Recent Domains
    请输入有效的域名。	Enter a valid domain name.
    请输入有效的 IP 地址。	Enter a valid IP address.
    Hosts 预期地址	Expected addresses from Hosts
    无记录	No records
    正在解析	Resolving
    解析超时	Lookup timed out
    解析失败	Lookup failed
    与 Hosts 完全匹配	Exact match with Hosts
    与 Hosts 部分匹配	Partial match with Hosts
    与 Hosts 不匹配	No match with Hosts
    解析不完整，无法确认匹配	Lookup incomplete. Couldn’t confirm a match.
    探测地址	Address to ping
    第 {} 次	Attempt {}
    未收到应答	No reply
    ICMP 应答	ICMP replies
    系统解析 · {}	System lookup · {}
    本机 Hosts 区块已被修改。请先备份，将需保留的映射移到区块外，再移除本机区块及起止标记并重新载入。	The local hosts block has changed. Back up the file, move any mappings you want to keep outside the block, then remove the local block and its start and end markers and reload.
    系统 Hosts 区块不属于当前配置。请由创建该区块的账户停用后重新载入。	The system hosts block belongs to a different configuration. Disable it using the account that created it, then reload.
    系统 Hosts 区块已移除，请重新载入。	The system hosts block has been removed. Reload the file.
    公共配置和所选环境为 %@ 指定了不同的同族地址。	The shared configuration and the selected environment specify different addresses in the same IP family for %@.
    """#
}
