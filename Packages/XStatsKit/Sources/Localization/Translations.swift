// Copyright (c) 2026 GiantAccel, LLC
// XStats modifications Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later AND MIT
// See LICENSE, LICENSING.md and LICENSES/OpenStats-MIT.txt.

// 英文译文：每行“中文原文<Tab>English”，由 scripts/l10n_wrap.py 收集原文。
// 带插值的原文用 {} 表示插入的内容；译文可以用 {1}、{2} 调整顺序。

extension Translations {
  static var tables: [String] {
    [
      english, automationEnglish, captureEnglish, languagePickerEnglish, calendarEnglish,
      restEnglish,
      audioEnglish, networkObservationEnglish, monitoringEnglish, applicationManagementEnglish,
      appleIntelligenceEnglish, wellnessEnglish, magpieEnglish, applicationPresentationEnglish,
      hardwareDetailsEnglish, aiCleanupEnglish, networkPresentationEnglish, trioEnglish,
      portsEnglish, appServicesEnglish, maintenancePreviewEnglish, commandBarEnglish,
      designAuditEnglish, dnsBenchmarkEnglish, homebrewImpactEnglish, finderDocumentEnglish,
      dockIconEnglish, launcherEnglish, dashboardEnglish, appActivityEnglish, syncEnglish,
      hostsEnglish, clipboardHistoryEnglish, systemCheckEnglish,
    ]
  }

  static let systemCheckEnglish = #"""
    系统体检报告	System Health Report
    生成体检报告	Generate Health Report
    检查时间	Checked at
    分享	Share
    保存…	Save…
    无法保存报告	Couldn’t save the report
    系统更新（本机记录）	System updates (local record)
    网络扩展	Network extension
    屏幕录制权限	Screen recording permission
    DNS 服务器	DNS servers
    连接质量	Connection quality
    未检测到电池	No battery detected
    已授权	Granted
    未授权	Not granted
    后台代理 {} · 系统服务 {}	Background agents: {} · System services: {}
    """#

  static let automationEnglish = #"""
    自动化	Automation
    自动化规则	Automation Rules
    仅保存在本机，最多 20 条规则。	Up to 20 rules, stored only on this Mac.
    添加规则	Add Rule
    暂无规则	No rules yet
    测试	Test
    测试已记录，未执行动作。	Test logged. No action was run.
    删除规则？	Delete rule?
    上次触发 {}	Last triggered {}
    触发条件	Trigger
    CPU 高于 {}	CPU above {}
    CPU 低于 {}	CPU below {}
    高于	Above
    低于	Below
    请先开启 CPU 监控。	Turn on CPU monitoring first.
    定位权限…	Location Access…
    需要网络监控和定位权限。网络名称最多 32 字节。	Requires network monitoring and Location access. Network names can be up to 32 bytes.
    显示器数量变化	Display count changes
    每天	Every day
    重复	Repeat
    限时防休眠	Keep awake for a duration
    需启用 Hosts，且目标必须是下一个可切换的环境。	Enable Hosts. The selected profile must be next in the rotation.
    发送通知	Send Notification
    通知标题	Notification title
    通知正文	Notification body
    标题最多 60 字，正文最多 200 字。请勿填写敏感信息。	Title up to 60 characters, body up to 200. Omit sensitive information.
    最多 40 个字符	Up to 40 characters
    最小触发间隔	Minimum interval
    请填写所有字段并检查取值范围。	Complete all fields and check the allowed ranges.
    """#

  static let dashboardEnglish = #"""
    start 和 pause 都会在运行和暂停之间切换。	Both start and pause toggle between running and paused.
    指标	Metric
    时长	Duration
    页面	Page
    获取系统指标	Get System Metric
    读取所选指标的当前值。	Read the current value of the selected metric.
    下载 {}/s，上传 {}/s	Download {}/s, upload {}/s
    切换防休眠	Toggle Keep Awake
    按指定时长开启防休眠，已开启时则关闭。	Keep your Mac awake for the selected duration, or turn it off if active.
    开始或暂停	Start or Pause
    控制番茄钟	Control Pomodoro
    开始、暂停、重置或跳过当前阶段。	Start, pause, reset or skip the current phase.
    打开页面	Open Page
    在 XStats 主窗口打开所选页面。	Open the selected page in the main XStats window.
    查看剩余时间，开启或关闭防休眠。	See the time left and turn Keep Awake on or off.
    切换到下一个可用的 Hosts 环境。	Switch to the next available Hosts profile.
    监控大屏	Monitoring Dashboard
    同一局域网内可免登录查看这台 Mac 的只读监控数据。	Devices on the same local network can view this Mac’s read-only metrics without signing in.
    监听端口	Listening Port
    网页地址	Dashboard URL
    MCP 地址	MCP URL
    允许通过 Tailscale 访问	Allow Tailscale access
    没有可用的 Tailscale 监听地址，请检查连接。	No Tailscale listening address is available. Check the connection.
    输入 1–65535 之间的端口号。	Enter a port from 1 to 65535.
    浏览器会阻止访问此端口，请选择其他端口。	Browsers block this port. Choose another port.
    显示设置	Display settings
    看板模式	Kiosk mode
    退出看板	Exit kiosk mode
    按 CPU 或内存占用查看当前用户的进程排行。	List the current user’s top processes by CPU or memory usage.
    读取本机的电池健康度、循环次数、功耗、温度、可用磁盘空间和活跃告警。	Read this Mac’s battery health, cycle count, power usage, temperatures, available disk space and active alerts.
    读取指定指标的历史最小值、平均值、最大值和时间序列。	Read the historical minimum, average, maximum and time series for a metric.
    读取自动化规则的状态、条件和动作类型及触发时间。	Read automation rule status, condition and action types, and trigger times.
    读取当前活跃的告警类型。	List currently active alert types.
    系统资源	System resources
    1 / 5 / 15 分钟负载	1 / 5 / 15 min load
    近 5 分钟	Last 5 minutes
    无法监听此端口，请更换端口或重新开启。	Could not listen on this port. Change the port or turn the dashboard off and on.
    正在启动监控大屏…	Starting monitoring dashboard…
    等待采样	Waiting for metrics
    没有启用的监控指标	No monitoring metrics enabled
    连接中断，正在重试	Connection lost. Retrying…
    CPU 占用最高的进程	Top processes by CPU usage
    正在充电	Charging
    电源适配器	Power adapter
    跟随 XStats	Follow XStats
    农历：{}	Lunar {}
    补班	Makeup workday
    """#

  static let launcherEnglish = #"""
    应用目录	Application Folders
    保留系统默认目录；最多添加 16 个自定义目录，仅扫描目录及下一层。	System folders remain included. Add up to 16 folders; scans include one subfolder level.
    移除应用目录	Remove Application Folder
    刷新应用	Refresh Applications
    已请求刷新应用	Application refresh requested
    添加应用目录	Add Application Folder
    已添加目录，已请求刷新应用	Folder added; application refresh requested
    该目录已包含在应用扫描范围中	This folder is already included
    已移除目录，已请求刷新应用	Folder removed; application refresh requested
    请选择应用所在的文件夹，不能选择应用包	Select a folder containing applications, not an application bundle
    请选择文件夹	Select a folder
    无法读取该目录，请检查访问权限	Cannot read this folder. Check its permissions.
    最多添加 16 个自定义应用目录	You can add up to 16 application folders
    无法保存应用目录授权，请重新选择目录	Cannot save folder access. Select the folder again.
    网格	Grid
    列表	List
    分类	Categories
    浏览方式	View
    网格布局	Grid Layout
    小图标	Small Icons
    大图标	Large Icons
    工作效率	Productivity
    开发工具	Developer Tools
    创作与媒体	Creativity & Media
    实用工具	Utilities
    游戏	Games
    教育与参考	Education & Reference
    生活	Lifestyle
    """#

  static let dockIconEnglish = #"""
    程序坞图标	Dock Icon
    启动台与搜索图标	Launchpad & Search Icon
    自动（跟随菜单栏）	Automatic (Follow Menu Bar)
    手绘	Hand-drawn
    """#

  static let designAuditEnglish = #"""
    快捷键	Keyboard Shortcuts
    管理快捷键	Manage Shortcuts
    功能未启用，启用后生效	Available when the feature is enabled
    与「{}」的快捷键重复	Shortcut already assigned to “{}”
    独立版快捷键请在 XStats Capture 的设置中管理。	Manage standalone shortcuts in XStats Capture settings.
    录制快捷键：{}	Record shortcut: {}
    清除快捷键：{}	Clear shortcut: {}
    查看服务条款	View Terms of Service
    查看隐私政策	View Privacy Policy
    查看 {}	View {}
    更多操作：{}	More actions for {}
    已采集指标未见异常	No issues in available readings
    等待监控数据	Waiting for monitoring data
    预览日志	Preview Log
    仅预览，未应用更改	Preview only. No changes applied.
    正在预览…	Previewing…
    无样本	No sample
    使用左右方向键逐点查看历史数据	Use the Left and Right Arrow keys to explore historical data point by point
    正在更新采集状态…	Updating capture status…
    采集出错	Capture error
    等待新连接	Waiting for new connections
    所选时段没有连接记录	No connections in this time range
    继续采集	Resume capture
    暂无可定位的连接	No connections with location data
    地图数据读取失败，连接列表仍可使用。	Map data could not be read. The connection list is still available.
    网站出口：实测 {} · 推断 {}	Website exits: {} measured · {} inferred
    未取得可用出口	No usable exit result
    本次检测未取得可用于判断的出口。请查看下方各目标结果，并通过顶部“重新检测”重试。	This check found no exit data suitable for analysis. Review the target results below, then use “Check Again” at the top to retry.
    本次检测未见代理出口	No proxy exit observed in this check
    未检测到 VPN 或系统代理配置，本次已测得出口的请求均为直连。	No VPN or system proxy configuration was detected. Requests with measured exits in this check used direct connections.
    本次检测未见代理生效	Proxy use not observed in this check
    检测到 {}，但本次已测得出口的请求均为直连。	{} was detected, but requests with measured exits in this check used direct connections.
    本次国内直连、国际代理	Domestic direct, international proxied in this check
    本次实测国内请求直连，国际请求经代理；各目标的出口见下方。	In this check, measured domestic requests connected directly and international requests used a proxy. See each target’s exit below.
    本次检测存在分流	Split routing observed in this check
    本次实测请求中有直连与代理出口，各网站的测量与推断结果见下方。	Measured requests in this check used both direct and proxy exits. See the measured and inferred website results below.
    本次实测均经代理	All measured requests used a proxy in this check
    本次实测国内请求也经过代理，是否影响访问速度需以实际使用为准。	Measured domestic requests also used a proxy in this check. Any effect on speed depends on actual usage.
    本次已测得出口的请求均经过代理；各目标的出口及 WebRTC、DNS 结果见下方。	Requests with measured exits in this check all used a proxy. See target exits and the separate WebRTC and DNS results below.
    本次未测得物理网卡的基准出口，无法区分代理与直连。下方仍显示已取得的出口。	This check could not measure the physical interface’s baseline exit, so proxy and direct routes cannot be distinguished. Available exits are still shown below.
    本次 IPv6 直连测试读到了本机出口地址 {}，该请求未经过代理。	This IPv6 direct-connection test observed the local network’s exit address {}. That request did not use a proxy.
    本次 IPv6 直连测试未取得出口地址，无法据此确认是否存在地址泄漏。	This IPv6 direct-connection test returned no exit address, so it cannot establish whether an address leak exists.
    本次 IPv6 直连测试经过代理。	This IPv6 direct-connection test used a proxy.
    本次不读取系统代理设置的 IPv4 测试为直连。若希望代理接管此类连接，可检查代理的增强模式或 TUN 设置。	This IPv4 test, which does not use system proxy settings, connected directly. To route such connections through a proxy, check its enhanced or TUN mode settings.
    本次实测国内请求经过代理，是否影响访问速度需以实际使用为准。	Measured domestic requests used a proxy in this check. Any effect on speed depends on actual usage.
    """#

  static let commandBarEnglish = #"""
    离线翻译	Offline Translation
    源语言	Source language
    目标语言	Target language
    原文	Original
    译文	Translation
    翻译	Translate
    复制译文	Copy translation
    正在翻译…	Translating…
    首次使用需联网下载语言包。	Connect to the internet to download languages for first use.
    不支持此语言组合。	This language pair is not supported.
    无法识别源语言，请手动选择。	Could not detect the source language. Select it manually.
    翻译未完成。请确认语言包已下载后重试。	Translation did not finish. Check that the languages are downloaded and try again.
    翻译失败，请重试。	Translation failed. Try again.
    搜索文件	Search Files
    结束进程	End Process
    文件	File
    输入文件名以搜索	Enter a filename to search
    正在搜索…	Searching…
    动作	Actions
    ↑↓ 选择 · ↩ 结束	↑↓ Select · ↩ End
    快速查看	Quick Look
    打开方式	Open With
    其他…	Other…
    ↩ 在访达中显示 · ⌘Y 快速查看	↩ Show in Finder · ⌘Y Quick Look
    ↩ 打开 · ⌘Y 快速查看	↩ Open · ⌘Y Quick Look
    文件夹	Folder
    整理应用	Edit Apps
    返回	Back
    重命名	Rename
    仅移除应用，保留文稿和个人数据。	Only the app is removed. Documents and personal data are kept.
    无法移除应用	Unable to remove app
    请先退出应用，并检查安装来源和访问权限。	Quit the app first, then check its installation source and access permissions.
    启动台手势	Launchpad Gesture
    使用私有触控板接口；系统更新后可能不可用。	Uses a private trackpad interface; system updates may affect availability.
    四指捏合	Four-finger pinch
    五指捏合	Five-finger pinch
    启动台触发角	Launchpad Hot Corner
    停留片刻打开；系统已分配的触发角优先。	Pause in the corner to open. Existing system hot corners take priority.
    左上角	Top Left
    右上角	Top Right
    左下角	Bottom Left
    右下角	Bottom Right
    启动台	Launchpad
    命令栏与启动台	Command Bar & Launchpad
    无法读取应用，请关闭后重试。	Unable to load apps. Close and try again.
    搜索应用、功能与操作	Search apps, features and actions
    查找进程：{}	Find process: {}
    系统设置：网络	System Settings: Network
    系统设置：蓝牙	System Settings: Bluetooth
    系统设置：显示器	System Settings: Displays
    系统设置：声音	System Settings: Sound
    系统设置：键盘	System Settings: Keyboard
    系统设置：隐私与安全性	System Settings: Privacy & Security
    收藏	Favorite
    取消收藏	Unfavorite
    最近使用	Recent
    清除最近使用	Clear Recents
    清除收藏	Clear Favorites
    最多收藏 8 项	Save up to 8 favorites
    收藏 {}	Favorite {}
    取消收藏 {}	Unfavorite {}
    移到废纸篓 — {}	Move to Trash — {}
    正在读取应用…	Loading apps…
    port <端口号 1–65535>	port <port number 1–65535>
    brew <软件包名>	brew <package name>
    ps <进程名或 PID>	ps <process name or PID>
    ↑↓ 选择 · ↩ 打开	↑↓ Select · ↩ Open
    无法打开项目	Unable to open item
    项目可能已移动或不可用，请重新搜索后再试。	The item may have moved or become unavailable. Search again and retry.
    查询端口：{}	Find port: {}
    查找软件包：{}	Find package: {}
    命令栏	Command Bar
    搜索功能与操作	Search features and actions
    暂停专注	Pause focus
    开启防休眠	Start keeping awake
    停止防休眠	Stop keeping awake
    """#

  static let appServicesEnglish = #"""
    只读	Read Only
    后台守护进程	Background Daemons
    无法识别 Homebrew 服务列表	Unable to read the Homebrew service list
    服务已变化或不属于当前用户，请刷新后重试	The service has changed or belongs to another user. Refresh and try again.
    服务列表读取超时，操作尚未执行，请刷新后重试	Reading the service list timed out. The operation did not run. Refresh and try again.
    服务操作已完成，请以刷新后的状态为准	Service command completed. Check the refreshed status.
    管理当前用户的 Homebrew 服务；系统级服务只读。	Manage your Homebrew services. System-wide services are read-only.
    安装 Homebrew 后，可在这里管理服务。	Install Homebrew to manage services here.
    Homebrew 服务	Homebrew Services
    没有 Homebrew 服务	No Homebrew services
    管理服务	Manage Service
    管理服务“{}”	Manage service “{}”
    启动或重启可能同时开启登录时自动启动；停止会取消自动启动。	Starting or restarting may also enable automatic startup at login. Stopping disables automatic startup.
    启动服务	Start Service
    停止服务	Stop Service
    重启服务	Restart Service
    服务运行中	Running
    已安排定时运行	Scheduled
    服务已停止	Stopped
    服务未启动	Not Started
    服务异常（退出码 {}）	Error (exit code {})
    服务异常	Service Error
    应用服务	Apps & Services
    服务	Services
    搜索软件包	Search packages
    搜索启动项	Search startup items
    显示详情	Show Details
    在访达中显示配置	Show Configuration in Finder
    文件尚未生成	File not created yet
    日志文件不可用	Log file unavailable
    标准输出与错误日志	Combined output and error log
    无法读取配置文件	Could not read the configuration
    配置文件超过 1 MiB	Configuration exceeds 1 MiB
    配置文件不是有效的 plist 字典	Configuration is not a valid plist dictionary
    配置缺少有效的 Label	Configuration has no valid Label
    每 {} 运行	Run every {}
    每天 {} 运行	Run daily at {}
    每分钟运行	Run every minute
    日历计划	Calendar schedule
    月份 {}	Month {}
    日期 {}	Day {}
    小时 {}	Hour {}
    分钟 {}	Minute {}
    路径变化时运行	Run when paths change
    上次退出状态	Last exit status
    标准输出日志	Standard output log
    标准错误日志	Standard error log
    搜索服务	Search services
    1 项 · 可直接停用	1 item · can be turned off here
    1 项 · 需要管理员权限，只读	1 item · needs admin, read-only
    如果应用已卸载，但启动项仍在，可点击该项右侧的放大镜，在访达中手动删除对应的启动配置文件。	If an app has been uninstalled but its startup item remains, click the magnifying glass on that row to reveal its startup configuration file in Finder, then delete the file manually.
    后台守护进程（LaunchDaemons）只读展示，不会修改系统服务。	Background daemons (LaunchDaemons) are read-only; system services are not modified.
    登录后运行的代理（LaunchAgents）；当前用户的项目可启停，所有用户的项目只读。	Agents (LaunchAgents) run after login. Your own items can be enabled or disabled; items for all users are read-only.
    """#

  static let networkPresentationEnglish = #"""
    显示 NSFW	Show NSFW
    工作时段隐藏	Hide during work hours
    检测选项	Test options
    按本地时间，在中国大陆工作日（含调休）08:00–22:00 隐藏 NSFW 分类及站点；节假日安排未知时每天隐藏。	Hide the NSFW category and sites from 08:00 to 22:00 local time on mainland China workdays, including makeup workdays. Hide every day when holiday schedules are unavailable.
    地区	Regions
    连接地区分布	Connection regions
    近期连接地区分布	Regions of recent connections
    按城市、省份或国家聚合，非设备精确位置	Grouped by city, province or country; not a precise device location
    出口概览	Egress overview
    通过四个 STUN 服务检测公网地址，与 HTTP 出口对照	Check public addresses through four STUN services against the HTTP exit
    查看本次请求实际使用的 DNS 解析服务器	See the DNS resolvers used for this request
    未返回公网地址	No public address returned
    服务检测失败	Service test failed
    服务检测超时	Service test timed out
    检测说明	Test information
    检测 XStats 内 WebKit 暴露的地址，不代表其他浏览器。开始后连接 Cloudflare、Google、BlackBerry、Twilio STUN 与 ipify。	Test addresses exposed by WebKit in XStats, not other browsers. Starting connects to Cloudflare, Google, BlackBerry, Twilio STUN and ipify.
    通过 bash.ws 观察本次请求的 DNS 解析服务器；结果受系统代理与分流影响。	Use bash.ws to observe DNS resolvers for this request. System proxies and routing rules affect the result.
    点击开始检测，结果仅保留在当前窗口。	Start a test. Results stay in this window only.
    检测未完成，请检查网络或稍后重试。	The test did not complete. Check your connection or try again later.
    检测已取消	Test cancelled
    与 HTTP 出口一致	Matches the HTTP exit
    与 HTTP 出口不同，请核对代理路线	Differs from the HTTP exit; check proxy routing
    未取得 STUN 公网地址，无法判断是否存在泄漏。	No public STUN address was obtained. Leakage cannot be determined.
    检测超时，以下仅为已收到的部分结果。	The test timed out. Only partial results are available.
    仅比较同一地址族；地址不同可能来自分流，不直接代表泄漏。	Only addresses of the same family are compared. Different routes can produce different addresses without a leak.
    检测服务看到的出口	Exit seen by the test service
    实际解析服务器	Observed DNS resolvers
    请核对解析服务器是否符合你的 VPN 或 DNS 配置；多个服务器不代表泄漏。	Check whether these resolvers match your VPN or DNS setup. Multiple servers do not imply a leak.
    未获取到地址	Address unavailable
    开始检测	Start test
    检测完成	Test complete
    流量统计接口	Traffic Interface
    自动（物理接口）	Automatic (Physical Interface)
    {}（不可用）	{} (Unavailable)
    本地接口	Local Interfaces
    暂无已连接的本地接口	No connected local interfaces
    有线网络	Ethernet
    其他接口	Other Interface
    更多地址	More Addresses
    链路本地	Link-local
    本机 IP 查询	IP Address Lookup
    出口对比	Exit Comparison
    查看网站连通性与代理路线	Check website connectivity and proxy routes
    未获取到 IPv6 地址，请检查网络或稍后重试。	No IPv6 address received. Check your connection or try again later.
    查询次数已达上限，请稍后重试。	Query limit reached. Try again later.
    查询服务暂时不可用，请稍后重试。	The lookup service is temporarily unavailable. Try again later.
    查询服务返回了无效响应，请重试。	The lookup service returned an invalid response. Try again.
    按需连接第三方服务，查看它们看到的公网出口。不同来源可能经过不同代理路线。	Connect to third-party services on demand to see your public IP. Different services may use different proxy routes.
    隐藏 IP	Hide IP
    隐藏国内信息	Hide China Results
    隐藏国际信息	Hide International Results
    信息已隐藏	Information Hidden
    未获取到地址，请检查网络或稍后重试。	No address received. Check your connection or try again later.
    自定义弹窗内容	Customize Popover Content
    自定义展示位置	Customize Display Locations
    点击指标打开详情	Click Metrics to Open Details
    右键菜单可打开状态总览	Open the status overview from the right-click menu
    选择各指标弹窗显示的内容，并调整排列顺序。	Choose the content shown in each metric’s popover and adjust its order.
    弹窗内容	Popover Content
    恢复默认顺序	Restore Default Order
    拖动以调整顺序	Drag to reorder
    已显示 {} / {} 项	Showing {} of {} items
    链路速率	Link Rate
    频段 / 信道	Band / Channel
    无线详情	Wireless Details
    接入点地址	Access Point Address
    信道宽度	Channel Width
    无线协议	Wireless Protocol
    安全方式	Security
    噪声	Noise
    信噪比	Signal-to-Noise Ratio
    开放网络	Open Network
    已展开	Expanded
    已收起	Collapsed
    系统未提供网络名称或接入点地址，可能受定位权限限制。	The system did not provide the network name or access point address. Location permissions may restrict access.
    无线链路协商速率，不代表实际下载速度。	Negotiated wireless link rate, not actual download speed.
    """#

  static let aiCleanupEnglish = #"""
    已安装工具	Installed Tools
    AI 工具	AI Tools
    搜索 AI 工具	Search AI Tools
    未发现已安装的 AI 工具	No installed AI tools found
    尚未发现关联数据目录	No associated data folders found yet
    部分位置未完整扫描，数量与大小仅包含已确认的项目。	Some locations could not be fully scanned. Counts and sizes include confirmed items only.
    未完整统计	Not Fully Measured
    扫描未完成，请重试	Scan did not complete. Try again.
    """#

  static let hardwareDetailsEnglish = #"""
    管理应用…	Manage Apps…
    授权菜单栏应用列表	Allow Access to Menu Bar App List
    请选择 group.com.apple.controlcenter.plist，仅授权此文件，用于隐藏和恢复所选应用。	Select group.com.apple.controlcenter.plist. Access is limited to this file, to hide and restore selected apps.
    授权访问	Allow Access
    无法读取菜单栏应用列表，请重新授权该文件。	Cannot read the menu bar app list. Allow access to the file again.
    菜单栏应用尚未恢复，请重试恢复后退出。	Menu bar apps have not been restored. Retry restoring them before quitting.
    菜单栏应用尚未恢复	Menu bar apps have not been restored
    仍然退出会保留恢复记录，下次启动时重试；也可在系统设置的“菜单栏”中恢复显示。	Quitting anyway keeps the recovery record for another attempt at next launch. You can also restore app visibility in System Settings → Menu Bar.
    无法读取或更新菜单栏应用列表，请授权后重试；也可在系统设置中恢复显示。	Cannot read or update the menu bar app list. Allow access and retry; you can also restore visibility in System Settings.
    选择要隐藏的应用，点击菜单栏箭头收起或展开。同一应用的图标会一起变化。	Choose apps to hide, then click the menu bar arrow to collapse or expand. All icons from the same app change together.
    首次使用需授权访问菜单栏应用列表；仅访问选定文件，无需屏幕录制。	First, allow access to the menu bar app list. Only the selected file is accessed; screen recording is not required.
    数值位置	Value Position
    适用于双行文字及图形旁的双行文字	Applies to two-line text and two-line text beside charts
    上方	Above
    下方	Below
    基础折叠（实验性）	Basic Folding (Experimental)
    折叠菜单栏图标	Fold Menu Bar Icons
    按住 ⌘ 将不常用图标拖到透明分隔区左侧，保留箭头在右侧。点击箭头收起或展开；效果取决于屏幕空间。	Hold ⌘ and drag infrequently used icons to the left of the transparent separator, keeping the arrow on the right. Click the arrow to collapse or expand; results depend on screen space.
    收起菜单栏图标	Collapse Menu Bar Icons
    展开菜单栏图标	Expand Menu Bar Icons
    实验性功能	Experimental Features
    实验性功能仍在探索中，可能存在兼容性或稳定性问题，后续更新中可能调整或移除。	Experimental features are still being explored and may have compatibility or stability issues. They may change or be removed in future updates.
    点击系统双箭头可能出现空白或图标错位。请用 XStats 箭头展开；无法恢复时关闭此功能。	Clicking the system’s double chevron may leave blank space or misplace icons. Expand with the XStats arrow; if this does not help, turn this feature off.
    Microsoft Teams（旧版）	Microsoft Teams (classic)
    仅清理已确认的缓存目录，保留账号、设置和本地数据	Only clears verified cache folders; keeps accounts, settings and local data
    GPU 功耗	GPU Power
    虚拟内存	Virtual Memory
    工作频率	Active Frequency
    渲染器利用率	Renderer Utilization
    分块器利用率	Tiler Utilization
    GPU 内存占用	GPU Memory Usage
    设计容量	Design Capacity
    满充容量	Full Charge Capacity
    电压	Voltage
    电流	Current
    系统卷	System Volume
    数据卷	Data Volume
    其他系统数据	Other System Data
    """#

  static let applicationPresentationEnglish = #"""
    CPU 占用口径	CPU Percentage Scale
    单核	Per Core
    占整机：{}	Whole Mac: {}
    隐藏其他	Hide Others
    全部显示	Show All
    帮助	Help
    使用文档	User Guide
    启动时显示主窗口	Show Main Window at Launch
    关窗后保留程序坞图标	Keep Dock Icon After Closing Windows
    打开窗口时自动显示图标；关闭后仍可从程序坞与 ⌘Tab 找到 XStats	The icon appears automatically while a window is open. Keep it after closing windows to find XStats in the Dock and ⌘Tab.
    """#

  static let monitoringEnglish = #"""
    阻止睡眠	Preventing Sleep
    没有 App 阻止 Mac 进入睡眠	No apps are preventing Mac from sleeping
    {} 个系统服务正在阻止睡眠	{} system services are preventing sleep
    暂时无法读取睡眠阻止信息	Sleep prevention information is temporarily unavailable
    阻止系统闲置睡眠	Prevents idle system sleep
    阻止屏幕闲置关闭	Prevents the display from turning off while idle
    屏幕	Display
    能耗	Energy
    采集温度、功耗、App 能耗和电量历史；关闭后仍显示电池基础信息	Collect temperature, power, app energy and battery history; basic battery information remains visible when off
    App 能耗	App Energy
    CPU 能耗	CPU Energy
    暂时无法读取 App 能耗	App energy data is temporarily unavailable
    当前没有明显的 CPU 耗电活动	No noticeable CPU energy activity right now
    每 5 秒更新，合并应用及辅助进程。仅含可读取的 CPU 能耗，不含 GPU、屏幕等耗电。	Updates every 5 seconds and groups apps with their helpers. Includes readable CPU energy only, excluding GPU, display and other power use.
    仅显示电池信息，采集在功能设置中启用	Show battery information only; enable monitoring in Features
    电量记录已暂停，已有历史保留	Battery recording is paused; existing history is kept
    检测到相同应用的其他安装副本；本次只移除所选应用，共用的数据会保留。	Another copy of this app is installed. Only the selected app will be removed; shared data will be kept.
    检测到相同应用的其他安装副本；共用的数据已保留，未移动任何文件。	Another copy of this app is installed. Shared data was kept and no files were moved.
    无法完整检查应用安装位置；为避免影响其他副本，本次保留共用数据。	App installation locations could not be fully checked. Shared data will be kept to protect other copies.
    将{}向前移动	Move {} earlier
    将{}向后移动	Move {} later
    可清理	Available to clean
    无需清理（{}）	No cleanup needed ({})
    清理空间	Free up space
    已选 {}/{} 项	{1} of {2} selected
    类型	Type
    所有类型	All types
    排序	Sort
    按大小排序	By size
    按名称排序	By name
    没有匹配的项目	No matching items
    清除选择	Clear selection
    移到废纸篓…	Move to Trash…
    展开	Expand
    最近 7 天有修改	Modified in the last 7 days
    最近 7 天未修改	No changes in the last 7 days
    所选内容包含最近 7 天有修改的项目，清理后需要重新构建。	The selection includes items modified in the last 7 days. They will need to be rebuilt after cleanup.
    pip 缓存	pip Cache
    pip3 下载与 wheel 缓存，不涉及虚拟环境或已安装的包	pip3 download and wheel caches; leaves virtual environments and installed packages intact
    保留项目已达 50 项上限，请先移除不再需要的保留项。	The limit of 50 kept items has been reached. Remove items you no longer need to keep first.
    无法确认工具的清理范围，已停止清理	The tool’s cleanup scope could not be confirmed. Cleanup was stopped.
    部分位置未能读取，可能仍有残留。仅移除已确认的项目。	Some locations could not be read and leftovers may remain. Only confirmed items will be removed.
    已排除	Excluded
    部分项目未能读取，大小仅包含已完整扫描的项目。请检查权限后重新扫描。	Some items could not be read. Sizes include fully scanned items only. Check permissions and scan again.
    扫描不完整 · {} 项未能读取	Incomplete scan · {} unreadable items
    已跳过 {} 项	Skipped {} items
     · 已跳过 {} 项	 · Skipped {} items
    始终保留此项目	Always Keep This Item
    查看全部项目	View All Items
    保留项目	Kept Items
    由对应工具整体清理，不支持逐项勾选；保留其中任一项目会跳过整条规则。	This cache is cleaned as a whole by its tool. Individual selection is unavailable; keeping any item skips the entire rule.
    搜索名称或路径	Search names or paths
    已选 {} 项	{} selected
    更多操作	More Actions
    这些项目及其父目录不会被清理；仅保存在这台 Mac。	These items and their parent folders will not be cleaned. Saved on this Mac only.
    暂无保留项目	No kept items
    取消保留	Stop Keeping
    添加保留目录	Add Folder to Keep
    清理“{}”的残留？	Clean up leftovers for “{}”?
    所选残留共 {} 项（{}）。	Selected leftovers: {} items ({}).
    可能与其他应用共用，默认保留	May be shared with other apps; kept by default
    清理残留	Clean Up Leftovers
    查找应用数据、辅助组件和沙盒容器；可能共用的数据默认不勾选。所选项目移到废纸篓，应用移除后才清除程序坞图标。	Find app data, helper components and sandbox containers. Potentially shared data is not selected by default. Selected items move to Trash; the Dock icon is removed only after the app is removed.
    已将 {} 的 {} 项残留移到废纸篓，约 {}{}。需要时可以在废纸篓里放回。	Moved {2} leftovers for {1} to Trash, about {3}{4}. You can restore them from Trash.
    显示器参数控制	Display Parameter Controls
    允许调节亮度、对比度和音量	Adjust brightness, contrast and volume
    仅查看显示器信息，不读取或设置参数	Display information only; no parameter reads or changes
    只显示信息，参数控制在功能设置中启用	Shows information only. Enable parameter controls in Features.
    基础功能	Basic Features
    可选功能	Optional Features
    取消菜单栏显示不会关闭对应功能。系统小组件会继续独立刷新。	Hiding a menu bar item does not turn off its feature. System widgets continue to refresh independently.
    已启用，按需采集	Enabled, collected on demand
    启用监控功能	Enable monitoring
    没有启用监控功能	No monitoring features enabled
    加入菜单栏时会同时启用功能	Adding this item to the menu bar also enables its feature
    """#

  static let networkObservationEnglish = #"""
    域名排行	Domain Rankings
    近 7 天	Last 7 days
    近 30 天	Last 30 days
    按本地自然日聚合，保留最近 30 天。	Grouped by local calendar day and kept for 30 days.
    无法读取域名排行	Couldn’t load domain rankings
    仅显示前 200 个域名	Showing the top 200 domains only
    非常见端口	Uncommon port
    已导出部分域名，超出限制的记录已截断	Partial export. Records beyond the limit were omitted.
    域名排行已导出	Domain rankings exported
    无法导出域名排行	Couldn’t export domain rankings
    网络组件协议不兼容，请更新 XStats 和网络组件。	Network component protocol mismatch. Update XStats and the network component.
    请在系统设置中允许 XStats 网络组件的后台项目。	Allow the XStats network component in System Settings → Login Items.
    网络组件正在运行，请先停止查看。	The network component is running. Stop viewing first.
    网络组件压缩包无效。	The network component archive is invalid.
    网络组件签名或公证校验失败。	Network component signature or notarization verification failed.
    网络组件正在安装，请稍候。	The network component is being installed. Please wait.
    安装网络组件需要管理员账户。	Installing the network component requires an administrator account.
    管理组件	Manage component
    关闭面板	Close panel
    网络组件	Network component
    组件按需运行，负责扩展授权和独立更新；所有连接均放行。	The component runs on demand to manage extension permissions and independent updates. All connections are allowed.
    组件版本	Component version
    包内扩展	Bundled extension
    系统过滤配置	System filter configuration
    可用更新	Available update
    正在更新网络组件…	Updating network component…
    卸载组件	Uninstall component
    尚未安装网络组件	Network component not installed
    安装组件	Install component
    卸载网络组件？	Uninstall the network component?
    将停止查看、移除系统扩展和后台项目，并删除伴随应用。	Stops viewing, removes the system extension and background service, and deletes the companion app.
    网络组件有更新	Network component update available
    全部连接	All connections
    本机	This Mac
    展开地图	Expand map
    缩小地图	Zoom out
    放大地图	Zoom in
    复位地图	Reset map
    流量走势	Traffic trend
    时间范围	Time range
    暂无流量数据	No traffic data yet
    更新网络组件后可查看流量走势	Update the network component to view traffic trends
    时间	Time
    方向	Direction
    上一页	Previous
    下一页	Next
    第 {}–{} 条，共 {} 条	Connections {}–{} of {}
    近期连接国家或地域分布	Countries or regions of recent connections
    采集负载超过安全预算，历史可能不完整，请停止后重新开始	Capture load exceeded the safety limit. History may be incomplete. Stop monitoring and start again.
    无法保存网络历史，请检查磁盘空间后重试	Could not save network history. Check available disk space and try again.
    网络历史数据库版本不兼容	The network history database version is incompatible.
    网络历史超过磁盘安全预算，请清空记录或释放空间后重试	Network history has exceeded the safe disk usage limit. Clear the records or free up disk space and try again.
    国家或地域	Countries or regions
    国家或地域分布	Country or region distribution
    按国家或地域定位，非设备精确位置	Country or region location, not a precise device location
    查看应用连接、域名和国家或地域分布，不读取通信内容。	View app connections, domains and countries or regions without reading communication content.
    实时	Live
    查看方式	View mode
    停止采集	Stop capture
    开始采集	Start capture
    采集已停止	Capture stopped
    查看历史	View history
    中国大陆	Mainland China
    已结束	Ended
    未记录结束	No end recorded
    时段累计	Period total
    最近 1 分钟	Last minute
    连接明细保留 15 分钟，域名日汇总保留 30 天。	Connection details are kept for 15 minutes and daily domain totals for 30 days.
    中国香港	Hong Kong, China
    中国澳门	Macao, China
    中国台湾	Taiwan, China
    此时段无流量统计	No traffic statistics for this period
    协议 / 端口	Protocol / Port
    应用 / PID	App / PID
    下载速率	Download rate
    上传速率	Upload rate
    连接数	Connections
    累计流量	Total traffic
    协议	Protocol
    地址类型	Address type
    显示地图	Show map
    收起地图	Hide map
    进程路径	Process path
    复制域名	Copy domain
    复制 IP	Copy IP address
    复制连接信息	Copy connection details
    连接详情	Connection details
    更新地图数据库	Update map database
    正在更新地图数据库…	Updating map database…
    正在下载地图数据库…	Downloading map database…
    更新失败，继续使用已缓存的数据。	Update failed. Using the cached database.
    地图数据库未就绪，连接列表仍可使用。	Map database unavailable. The connection list is still available.
    下载地图数据库	Download map database
    网络扩展需要更新，请重新启用连接查看。	The network extension needs an update. Enable connection viewing again.
    网络监视器	Network Monitor
    域名	Domains
    国家	Countries
    目标	Destination
    更多	More
    继续监视	Resume monitoring
    暂停监视	Pause monitoring
    仅显示活动连接	Show active connections only
    汇总方式	Group by
    活动连接	Active connections
    暂停时保留当前画面；继续后更新观察到的连接。	Pausing keeps this view; resuming updates observed connections.
    显示观察期间的新连接；重新开始前已建立的连接不在此列。	Shows connections opened during observation; pre-existing connections are not included.
    请在系统设置中允许 XStats 网络扩展，然后返回此处。	Allow the XStats network extension in System Settings, then return here.
    错误详情	Error details
    正在监视	Monitoring
    内网地址	Local network address
    位置未知	Unknown location
    需要 macOS 15 或更新版本	Requires macOS 15 or later
    出站	Outbound
    入站	Inbound
    网络连接	Network Connections
    只读查看应用的新连接，所有连接均放行。	View new app connections; all connections are allowed.
    此构建未包含网络扩展。	This build does not include the network extension.
    需要包含网络扩展权限的签名构建。	A signed build with Network Extension entitlements is required.
    请先将 XStats 安装到应用程序文件夹。	Install XStats in the Applications folder first.
    无法连接网络扩展，请重试。	Could not connect to the network extension. Try again.
    网络扩展响应超时，请重试。	The network extension timed out. Try again.
    网络过滤配置与此扩展不匹配。	The network filter configuration does not match this extension.
    XStats 网络连接查看	XStats Network Connection Viewer
    只读观察 · 全部放行	Read-only observation · All allowed
    停止查看	Stop viewing
    启用连接查看	Enable connection viewing
    移除网络扩展	Remove network extension
    搜索应用、地址或端口	Search apps, addresses or ports
    清空记录	Clear records
    最近连接记录	Recent connection records
    扩展缓冲区已有 {} 条旧记录被淘汰。	The extension buffer has evicted {} older records.
    暂无连接记录	No connection records yet
    没有匹配的连接	No matching connections
    等待系统授权	Waiting for system approval
    采集已暂停	Collection paused
    未能启用	Could not enable
    需要重启系统	System restart required
    示例数据	Sample data
    目标未知	Unknown destination
    """#

  static let restEnglish = #"""
    迷你 HUD 样式	Mini HUD style
    数字倒计时	Digital countdown
    进度圆环	Progress ring
    进度条	Progress bar
    休息声音	Break sounds
    白噪音	White noise
    粉红噪音	Pink noise
    让眼睛休息一下	Give your eyes a break
    看看远处，轻轻眨眼，放松肩颈	Look into the distance, blink gently, and relax your shoulders
    长按跳过 · 或按 Esc 随时返回	Hold to skip · or press Esc to return
    休息中	On a break
    收起迷你 HUD	Hide Mini HUD
    收起到迷你 HUD	Collapse to Mini HUD
    番茄钟	Pomodoro Timer
    专注	Focus
    短休	Short break
    长休	Long break
    单次	Single
    循环	Cycle
    工作番茄	Workday
    待开始	Ready to start
    起身活动一下	Stand up and move
    走动几步，看看远处，让身体和眼睛都休息	Walk a little and look into the distance to rest your body and eyes
    计时中	Running
    已暂停	Paused
    暂停	Pause
    开始	Start
    继续	Continue
    重置	Reset
    跳过	Skip
    每完成 4 轮专注后进入长休	Take a long break after four focus sessions
    {} 轮	{} sessions
    再专注 5 分钟	Focus 5 more minutes
    专注中	Focusing
    护眼休息未开启	Eye breaks are off
    查看下一次休息或当前休息倒计时。	See the countdown to your next break or the end of this one.
    """#

  static let english = #"""
    保存配置	Save Configuration
    设置同步	Settings Sync
    永久删除所选项目？	Permanently delete selected items?
    将所选项目移到废纸篓？	Move selected items to Trash?
    确认清理所选项目？	Clean selected items?
    永久删除	Delete Permanently
    将永久删除 {} 个所选项目，共 {}。此操作无法撤销。	Permanently delete {} selected items, totaling {}. This cannot be undone.
    将把 {} 个所选项目移到废纸篓，共 {}。需要时可从废纸篓放回。	Move {} selected items to Trash, totaling {}. You can put them back from Trash.
    将永久删除废纸篓中选中的 {} 个项目，共 {}。此操作无法撤销。	Permanently delete {} selected items from Trash, totaling {}. This cannot be undone.
    正在运行的应用对应的项目会被跳过，实际处理数量可能少于上述数量。	Items belonging to running apps are skipped, so the actual number processed may be lower than the number above.
    未启用	Not enabled
    正在启用…	Enabling…
    重试	Retry
    输入	Input
    输出	Output
    磁盘可用 {}	Disk available {}
    4 小时	4 hours
    8 小时	8 hours
    12 小时	12 hours
    项目间距	Item spacing
    调整合并菜单栏中各项目之间的距离	Adjust the space between items in the combined menu bar
    丢包	Packet loss
    结束时间：{}	Ends at {}
    最近 {} 次探测	Last {} probes

    热压力：正常	Thermal pressure: Normal
    热压力：偏高	Thermal pressure: Elevated
    热压力：严重	Thermal pressure: Serious
    热压力：临界	Thermal pressure: Critical
    热压力：未知	Thermal pressure: Unknown
    高效处理多线程任务	Efficiently handles multithreaded work
    由 macOS 报告的系统热状态，与 CPU 温度读数独立。	System thermal state reported by macOS, independent of CPU temperature readings.
    核心最高温度；余量以 100°C 为参考，不代表设备实际降频阈值。	Highest core temperature; headroom uses 100°C as a reference, not the device’s actual throttling threshold.
    GitHub 项目	GitHub Repository
    Telegram 频道 @ysicing_channel	Telegram Channel @ysicing_channel
    赞助 XStats	Support XStats
    Apple 智能	Apple Intelligence
    设备不支持	Device not supported
    需要 macOS 15.1 或更新版本	Requires macOS 15.1 or later
    支持	Supported
    无法检测	Can't determine
    仅显示本机模型当前是否可用；设备兼容不代表当前可用。	Shows whether the on-device model is available now; a compatible device may still be unable to use it.
    {}后重置	Resets in {}
    即将重置	Resets soon
    AI 功能需要安装并运行 Magpie。	AI features require Magpie to be installed and running.
    无法连接 Magpie，请确认它已运行并开启本地接口。	Unable to connect to Magpie. Make sure it is running with its local API enabled.
    无法打开 Magpie，请手动启动后重试。	Unable to open Magpie. Start it manually and try again.
    安装 Magpie	Install Magpie
    打开 Magpie	Open Magpie
    活动走势	Activity trends
    费用	Cost
    请求	Requests
    速度	Speed
    Token 活动	Token activity
    每日	Daily
    每周	Weekly
    累计	Cumulative
    缓存创建 Token	Cache creation tokens
    AI	AI
    Token 用量	Tokens
    重置卡：{}	Reset credits: {}
    套餐剩余时间	Plan time remaining
    套餐有效期	Plan validity
    最早到期：{}	Earliest expiry: {}
    套餐：{}	Plan: {}
    套餐有效期至：{}	Plan valid until: {}
    可用重置次数：{}	Available resets: {}
    重置次数最早到期：{}	Earliest reset credit expiry: {}
    可手动恢复额度的剩余次数，不是已重置次数。	Remaining credits for manually resetting usage limits, not the number of past resets.
    30 天	30 days
    按小时统计	Hourly usage
    按天统计	Daily usage
    单日最高：{} Tokens	Daily peak: {} Tokens
    暂无小时明细，请刷新用量。	Hourly details unavailable. Refresh usage.
    额度显示	Quota display
    数字单位	Number units
    万 / 亿	10K / 100M
    货币	Currency
    美元	US dollar
    人民币	Chinese yuan
    估算费用	Estimated cost
    暂无汇率	Exchange rate unavailable
    暂无价格	Pricing unavailable
    按模型基础 API 单价估算，不含阶梯加价，非订阅账单。	Estimated from base API prices per model, excluding tiered surcharges; this is not a subscription bill.
    部分模型暂无价格	Pricing unavailable for some models
    价格更新：{}	Prices updated: {}
    参考汇率：1 USD ≈ {} CNY	Reference rate: 1 USD ≈ {} CNY
    汇率更新：{}	Exchange rate updated: {}
    价格来源：models.dev；人民币按缓存汇率换算。	Pricing source: models.dev; Chinese yuan amounts use the cached exchange rate.
    AI 用量与额度共用此间隔；新数据到达后更新菜单栏。	AI usage and quota share this interval; The menu bar updates when new data arrives.
    显示本地用量	Show local usage
    读取本机会话日志；关闭后停止扫描并隐藏 Token 统计。	Reads local session logs; turning this off stops scanning and hides token statistics.
    查看 Codex / Claude 的 Token 用量与订阅额度。	View Codex / Claude token usage and subscription quotas.
    从 Magpie 读取 Token 用量与订阅额度	Token usage and subscription quotas from Magpie
    今天	Today
    模型	Model
    全部模型	All models
    输入 Token	Input tokens
    输出 Token	Output tokens
    缓存 Token	Cached tokens
    缓存命中率	Cache hit rate
    用量记录	Usage records
    模型排行	Model ranking
    启用 AI	Enable AI
    订阅额度	Subscription usage
    今日消耗的 Token	Tokens used today
    累计 Token	Cumulative tokens
    最近 365 天	Last 365 days
    Magpie 全部记录	All Magpie records
    以四个圆环查看订阅额度	View subscription quotas in four rings
    查看累计 Token、输入输出与今日用量	View cumulative tokens, input, output, and today’s usage
    上次数据	Previous data
    暂无数据	No data yet
    共享数据不可用	Shared data unavailable
    主应用缓存	From XStats cache
    分	points
    显示主应用已查询的公网 IP 纯净度	Show IP cleanliness already checked by the main app
    查看公网 IP、归属地、ASN 和标记	View public IP, location, ASN, and tags
    服务端用量 · 与本机 Token 统计不同	Server usage · separate from local token statistics
    重置：	Resets:
    上次额度	Previous quota
    暂无额度数据	No quota data yet
    未检测到登录凭据，请先登录对应 CLI	No login credentials found; sign in with the corresponding CLI
    登录已失效，请在对应 CLI 重新登录	Login expired; sign in again with the corresponding CLI
    服务暂时限流，稍后会自动重试	Rate limited; will retry later
    暂时无法连接额度服务	Cannot connect to the quota service right now
    额度接口返回了无法识别的数据	The quota service returned unrecognized data
    本机 Token 统计不代表订阅账单或其他设备的用量	Local token statistics are not a subscription bill or usage from other devices
    缓存 Token 已包含在输入中，推理 Token 已包含在输出中。	Cached tokens are included in input; reasoning tokens are included in output.
    所选时间范围没有用量记录	No usage in this time range
    部分会话日志无法读取，统计可能不完整	Some session logs could not be read; statistics may be incomplete
    读取失败，显示上次统计结果	Read failed; showing previous statistics
    正在读取会话日志…	Reading session logs…
    暂无本机用量数据	No local usage data
     {} 英寸	 {}-inch
     · {} 项使用中	 · {} in use
     · 移到废纸篓	 · Moves to Trash
    # XStats 诊断信息	# XStats Diagnostics
    1 个传感器	1 sensor
    1 个进程	1 process
    1 分钟	1 min
    1 小时	1 hour
    1 项	1 item
    10 根柱子是最近 10 次采样（约 20 秒）的变化	10 bars show the last 10 samples (about 20 seconds)
    15 分钟	15 min
    2 小时	2 hours
    24 小时	24 hours
    5 分钟	5 min
    5 小时	5 hours
    60 秒峰值	Peak
    7 天	7 days
    Apple 智能暂时不可用。	Apple Intelligence is temporarily unavailable.
    Apple 智能模型还在下载或准备中，请稍后再试。	The Apple Intelligence model is still downloading or preparing. Try again later.
    Apple 智能没有给出回答：{}	Apple Intelligence didn't answer: {}
    Apple 智能解释	Apple Intelligence
    Apple（系统自带）	Apple (built in)
    Application Support 中只允许清理缓存目录	Only cache folders inside Application Support can be cleaned
    CPU 占用 {}，已持续超过 1 分钟。可以打开 CPU 详情，在“按应用汇总”里看看是哪个应用在占用。	CPU usage has been {} for over a minute. Open the CPU details and check By App to see which app is busy.
    CPU 总占用持续 1 分钟高于设定值，通常是某个应用卡住或在后台狂跑	Total CPU usage stays above the set level for 1 minute, usually an app that is stuck or running wild in the background
    CPU 持续高负载	CPU Under Sustained Load
    CPU 时间	CPU Time
    CPU 时间 {}	CPU time {}
    CPU 最高	CPU max
    CPU 核心最高温度	Hottest CPU core
    CPU 温度	CPU Temperature
    CPU 温度 {}	CPU temperature {}
    CPU 温度 {}，已持续超过 1 分钟。可以检查高占用进程，或在“风扇”里提高风扇转速。	CPU temperature has been {} for over a minute. Check busy processes, or raise the fan speed in Fans.
    CPU 温度偏高	CPU is warm
    CPU 温度持续 1 分钟高于设定值	CPU stays above the set temperature for 1 minute
    CPU 温度达到 {}，已恢复系统自动控制	CPU reached {}; fans returned to system control
    CPU 温度过高	CPU is too hot
    CPU 负载偏高	CPU load is high
    CPU 负载很高	CPU load is very high
    新版本更新	New version updates
    后台发现新版本时通知，每个版本仅提醒一次	Notify when a background check finds an update, once per version
    点击查看更新内容并安装。	Click to see what’s new and install.
    CPU 过热	CPU Overheating
    CPU：{}（以单核满载为 100%）	CPU: {} (100% = one full core)
    CPU、内存、磁盘与电池。每隔几分钟刷新一次。	CPU, memory, disk and battery. Refreshes every few minutes.
    Cloudflare 接入节点（机场代码）	Cloudflare edge location (airport code)
    Cloudflare（1.1.1.1）	Cloudflare (1.1.1.1)
    CoreSimulator 的动态库与运行时缓存	CoreSimulator dyld and runtime caches
    DNS 地址格式不正确	Invalid DNS address
    DNS 已设置为 {}	DNS set to {}
    DNS 缓存已刷新	DNS cache flushed
    DerivedData，下次编译时自动重建	DerivedData; rebuilt on the next build
    GPU 占用	GPU Usage
    Globalping 返回了错误（HTTP {}）	Globalping returned an error (HTTP {})
    Google（8.8.8.8）	Google (8.8.8.8)
    IP 地址	IP Addresses
    IP 类型	IP type
    IP 纯净度	IP cleanliness
    IPv6 没有经过代理：只走 IPv6 的连接会直接暴露本机地址 {}。	IPv6 isn't going through the proxy: IPv6-only connections expose your address {}.
    IPv6 连接也经过代理。	IPv6 connections also go through the proxy.
    XStats {} 已发布	XStats {} is available
    XStats 控制	Controlled by XStats
    XStats 控制中	Controlled by XStats
    XStats 的通知被关闭了，打开的提醒不会显示。	Notifications for XStats are turned off, so alerts won't appear.
    XStats 辅助工具	XStats Helper
    XStats 通知测试	XStats Test Notification
    XStats 防休眠	XStats Keep Awake
    XStats 需要管理员权限来修改“{}”的 DNS。	XStats needs administrator permission to change DNS for “{}”.
    XStats 需要管理员权限来删除 Time Machine 本地快照。	XStats needs administrator privileges to delete Time Machine local snapshots.
    XStats 需要管理员权限来刷新 DNS 缓存。	XStats needs administrator permission to flush the DNS cache.
    XStats 需要管理员权限来释放内存。	XStats needs administrator permission to free memory.
    XStats-诊断-{}	XStats-Diagnostics-{}
    XStats-诊断-{}.zip	XStats-Diagnostics-{}.zip
    SMC [{}] 不支持的数据类型 {}	SMC [{}] unsupported data type {}
    SMC [{}] 被固件拒绝 (0x{})	SMC [{}] rejected by firmware (0x{})
    SMC [{}] 写入后读回值不匹配	SMC [{}] readback does not match the written value
    SMC [{}] 写入后无法读取数值	SMC [{}] could not read back the value after writing
    SMC [{}] 调用失败 ({})	SMC [{}] call failed ({})
    SMC 通信与 Apple Silicon 风扇解锁流程移植自该项目 · MIT License	SMC access and the Apple Silicon fan unlock sequence are ported from this project · MIT License
    XStats 基于 OpenStats 开发，感谢原项目的开源贡献 · MIT License	XStats is based on OpenStats. Thanks to the original project for its open-source contributions · MIT License
    SSD 健康	SSD Health
    Time Machine 在备份之间会先在本机留下快照，它们占的空间计入“可清除”，系统缺空间时会自动删。手动删除不影响已完成的备份。	Between backups Time Machine keeps snapshots on this Mac. Their space counts as purgeable and macOS removes them when it runs low. Deleting them by hand does not affect completed backups.
    VPN / 代理	VPN / Proxy
    VPN / 隧道	VPN / Tunnel
    VPN 不允许绕开它连接	The VPN doesn't allow bypassing it
    VPN 不允许绕开它直连，TCP 建连会被本机代理提前应答，测不出真实延迟。关掉 VPN 再测	The VPN doesn't allow bypassing it, and its local proxy answers TCP handshakes itself, so real latency can't be measured. Turn off the VPN and try again
    VPN 不允许绕开它连接，读不到本机网络原本的出口。下方按出口列出各网站。	The VPN doesn't allow connections that bypass it, so your network's original exit can't be read. Sites are listed by exit below.
    VPN 隧道	VPN Tunnel
    Xcode 归档	Xcode Archives
    Xcode 编译缓存	Xcode Build Cache
    cleanip.io 对这次评分的把握：各数据源结论越一致越高	How sure cleanip.io is about this score: the more its sources agree, the higher
    macOS 系统目录（系统组件）	macOS system folder (system component)
    npm 缓存	npm Cache
    Go 缓存	Go Cache
    Rust 缓存	Rust Cache
    uv 缓存	uv Cache
    Yarn 缓存	Yarn Cache
    pnpm 缓存	pnpm Cache
    Bun 缓存	Bun Cache
    Homebrew 清理	Homebrew Cleanup
    由 Homebrew 清理旧版本与缓存，不自动移除依赖	Homebrew cleans old versions and caches without automatically removing dependencies
    npm 下载缓存，由 npm 自行清理	npm download cache; cleaned by npm
    Yarn 全局与离线镜像缓存，由 Yarn 自行清理	Yarn global and offline mirror caches; cleaned by Yarn
    pnpm 内容寻址存储，仅清理未被引用的包	pnpm content-addressable store; only unreferenced packages are removed
    Bun 下载的包缓存，由 Bun 自行清理	Bun package download cache; cleaned by Bun
    Go 编译与完整模块缓存，由 go clean 清理	Go build and complete module caches; cleaned by go clean
    Cargo 注册表与 Git 依赖缓存，需要 cargo-cache	Cargo registry and Git dependency caches; requires cargo-cache
    uv 下载的 Python 包与构建缓存，由 uv 自行清理	Python package and build caches downloaded by uv; cleaned by uv
    未找到 {}，无法安全清理	{} was not found, so it cannot be cleaned safely
    {} 命令执行失败（退出码 {}）	{} command failed (exit code {})
    {} 命令执行失败（退出码 {}）：{}	{} command failed (exit code {}): {}
    {}：未找到 {}，无法安全清理	{}: {} was not found, so it cannot be cleaned safely
    支持的缓存可以恢复；工具缓存始终由对应命令直接清理	Supported caches can be restored; tool caches are always cleaned directly by their commands
    {} {} 英寸	{} {}-inch
    {} · {} 个	{} · {}
    {} · {} 核	{} · {} cores
    {} · 约 {}	{} · about {}
    {} · 负载 {}/{}	{} · load {}/{}
    {} 个	{}
    {} 个传感器	{} sensors
    {} 个网站	{} sites
    {} 个进程	{} processes
    {} 分钟	{} min
    {} 可用 {} · 共 {}	{} {} free · {} total
    {} 天	{} d
    {} 天 {} 小时	{} d {} h
    {} 小时	{} h
    {} 小时 {} 分钟	{} h {} min
    {} 核	{} cores
    {} 核图形处理器	{}-core GPU
    {} 正在运行	{} is running
    {} 正在运行，卸载前需要先退出。	{} is running. Quit it before uninstalling.
    {} 测	at {}
    {} 秒	{}s
    {} 秒·{} MB	{}s · {} MB
    {} 组	{} groups
    {} 缓存	{} Cache
    {} 英寸	{}-inch
    {} 项	{} items
    {} 项 · 可直接停用	{} items · can be turned off here
    {} 项 · 需要管理员权限，只读	{} items · needs admin, read-only
    {} 项失败	{} failed
    {}%（阈值 {}%）	{}% (threshold {}%)
    {}/{} 个节点连得上	{}/{} nodes reachable
    {}{}只剩 {}%，记得充电。	{}{} is down to {}%. Time to charge.
    {}{}（{}）	{}{} ({})
    {}。系统会自动分配任务，不用你操心	{}. macOS assigns work between them automatically.
    {}中	{}
    {}前	{} ago
    {}前检测	Checked {} ago
    {}后充满	Full in {}
    {}电量低	{} battery low
    {}（{}）	{} ({})
    {}（代理接管）	{} (handled by proxy)
    {}，{}，健康 {}	{}, {}, health {}
    {}，后台{}	{}, background {}
    {}：{}	{}: {}
    {}：{}/{} 个节点连得上	{}: {}/{} nodes reachable
    ~/Library/Caches 中各应用的缓存，删除后会按需重建	App caches in ~/Library/Caches; rebuilt as needed
    ~/Library/Logs 中的日志和诊断报告	Logs and diagnostic reports in ~/Library/Logs
    · 结果反映 XStats 自己发出的请求，按应用分流的规则下其他应用可能走不同出口	· Results reflect requests sent by XStats; with per-app rules, other apps may use different exits
    “{}”只剩 {} 可用。可以用 XStats 的清理功能释放缓存。	“{}” has only {} free. Use XStats Cleanup to clear caches.
    “{}”（{}）会移到废纸篓，可以从废纸篓放回。	“{1}” ({2}) will be moved to the Trash; you can put it back from there.
    、	, 
    一般	Fair
    一键安装	Install Now
    上传	Upload
    CDN 后缀	CDN Suffix
    上传入口	Upload Shortcuts
    上传剪贴板图片	Upload Clipboard Image
    上传目录	Upload Folder
    上传目标	Upload Destinations
    上传队列已满，部分图片未加入。	The queue is full. Some images were skipped.
    请等待上一张截图上传完成。	Wait for the previous screenshot to finish uploading.
    请等待上一张剪贴板图片上传完成。	Wait for the previous clipboard image to finish uploading.
    保持原格式	Keep Original Format
    另有 {} 项等待上传	{} more queued
    图片上传设置	Image Upload Settings
    全局快捷键	Global Shortcuts
    系统分享	System Sharing
    iCloud 同步	iCloud Sync
    打开同步设置	Open Sync Settings
    服务商	Provider
    S3 兼容	S3 Compatible
    上传地址	Upload Endpoint
    S3 API 地址	S3 API Endpoint
    高级设置	Advanced Settings
    复制链接预览	Copy Link Preview
    HTTP 上传仅支持本机回环地址和 MinIO / RustFS 的内网 IPv4 地址。	HTTP uploads are only available for loopback addresses and private IPv4 addresses with MinIO / RustFS.
    会话令牌需要 HTTPS 上传地址。	Session tokens require an HTTPS upload endpoint.
    图床设置	Image Hosting Settings
    图床设置…	Image Hosting Settings…
    添加图床	Add Image Host
    添加图床…	Add Image Host…
    编辑图床	Edit Image Host
    当前图床	Current Destination
    待配置本机凭据	Local Credentials Needed
    尚无图床	No Image Hosts
    配置凭据…	Set Up Credentials…
    移除图床…	Remove Image Host…
    放弃未保存的更改？	Discard unsaved changes?
    放弃更改	Discard Changes
    继续编辑	Continue Editing
    图片处理	Image Processing
    在 macOS 系统设置中启用 XStats 系统分享扩展。	Enable the XStats sharing extension in macOS System Settings.
    对象与链接	Objects and Links
    打开快捷键设置	Open Shortcut Settings
    复制为 {}	Copy as {}
    日期分组	Date Folders
    不分组	No Grouping
    按年月	Year and Month
    按年月日	Year, Month, and Day
    按 UTC 日期在上传目录下创建子目录。	Creates subfolders in the upload folder using the UTC date.
    文件名模板	Filename Template
    短 ID	Short ID
    上传时间	Upload Time
    内容哈希	Content Hash
    自定义模板	Custom Template
    用 12 位短 ID 命名。	Uses a 12-character ID.
    用 UTC 上传时间命名。	Uses the upload time in UTC.
    用上传文件的 MD5 命名。	Uses the MD5 of the uploaded file.
    可组合文字与 {shortid}、{timestamp}、{md5}，扩展名会自动添加。	Combine text with {shortid}, {timestamp}, or {md5}. The extension is added automatically.
    显示菜单栏上传入口	Show Upload in Menu Bar
    显示访达右键上传	Show Upload in Finder Context Menu
    服务与访问地址	Service and URLs
    本机凭据	Local Credentials
    正在上传	Uploading
    正在处理图片	Processing Image
    添加目标	Add Destination
    目标上已有同名对象。重试将使用新文件名。	An object with this name already exists. Retrying will use a new name.
    原上传目标已移除或更改。请跳过此项，选好目标后重新添加图片。	The original destination was removed or changed. Skip this item, select a destination, then add the image again.
    上传目标设置已更改，请重试。	The upload destination settings changed. Try again.
    移除上传目标？	Remove this upload destination?
    移除位置和拍摄信息	Remove Location and Camera Details
    移除目标	Remove Destination
    编辑凭据…	Edit Credentials…
    请先选择上传目标。	Select an upload destination first.
    请先配置上传目标。	Set up an upload destination first.
    请在这台 Mac 为上传目标配置凭据。	Set up credentials for the destination on this Mac.
    质量	Quality
    输出格式	Output Format
    配置本机凭据…	Set Up Local Credentials…
    图片包含多个画面，不能转换或清除元数据。	This image has multiple frames. Conversion and metadata removal are unavailable.
    当前 Mac 不支持此输出格式。	This Mac does not support this output format.
    图片尺寸或大小超过限制。	The image exceeds the dimension or file size limit.
    图片编码失败。	Image encoding failed.
    图片上传	Image Upload
    请先完成或取消当前上传。	Finish or cancel the current upload first.
    拖入图片以上传	Drop an image to upload
    选取图片…	Choose Image…
    粘贴图片	Paste Image
    最近上传	Recent Uploads
    链接已复制	Link copied
    复制链接	Copy Link
    配置图床…	Set Up Image Hosting…
    管理图床…	Manage Image Hosting…
    显示的复制格式	Visible Copy Formats
    默认复制	Default Copy Format
    服务地址	Endpoint
    存储桶	Bucket
    签名区域（可选）	Signing Region (Optional)
    会话令牌（可选）	Session Token (Optional)
    公开访问地址	Public Base URL
    R2 上传目标需要有效的公开访问地址。	Enter a valid public base URL for the R2 target.
    公开访问地址（可选）	Public Base URL (Optional)
    R2 的签名区域填写 auto。私有存储桶生成的直链需要另外配置访问权限。	Use auto as the signing region for R2. Direct links to private buckets require access to be configured separately.
    请检查图床配置。	Check the image hosting configuration.
    请填写有效的图床名称。	Enter a valid name for this target.
    请输入有效的 S3 API 根地址。	Enter a valid S3 API base URL.
    请填写有效的存储桶名称。	Enter a valid bucket name.
    请填写有效的签名区域。	Enter a valid signing region.
    请填写有效的公开访问地址。	Enter a valid public base URL.
    公开访问地址只能填写一行 URL。	Enter the public access URL on one line.
    请检查 Access Key ID、Secret Access Key 和会话令牌。	Check the Access Key ID, Secret Access Key, and session token.
    上传地址或存储桶已更改，请重新配置本机凭据。	The upload endpoint or bucket changed. Set up local credentials again.
    无法读取或保存图床配置，请检查钥匙串访问权限。	Could not read or save the configuration. Check Keychain access.
    无法读取此图片。	Could not read this image.
    图片须小于或等于 20 MB。	The image must be 20 MB or smaller.
    剪贴板中没有图片。	There is no image on the clipboard.
    上传失败，请检查网络和图床配置。	Upload failed. Check the network and storage configuration.
    图床拒绝上传（HTTP {}）。	The storage service rejected the upload (HTTP {}).
    上传…	Upload…
    上传 {} · 下载 {}	Up {} · Down {}
    上传与下载速度、IP 地址、DNS	Upload and download speed, IP addresses, DNS
    上次更新：{}	Last updated: {}
    上次检查 {}，最新 {}	Last checked {}, latest {}
    上次检查发现问题	Last check found problems
    上次检查正常	Last check was fine
    上次检查：{}	Last checked: {}
    上次成功：{}	Last successful: {}
    最近刷新：{}	Last refresh: {}
    上行	Upload
    下行	Download
    下载	Download
    下载失败：{}	Download failed: {}
    下载目录中的 .dmg / .pkg / .xip / .iso，移到废纸篓	.dmg / .pkg / .xip / .iso files in Downloads; moved to Trash
    不可用	Unavailable
    不在允许清理的目录内	Not inside an allowed cleanup folder
    不在可卸载的位置：{}	Not in a location that can be uninstalled: {}
    不提供电量	No battery info
    不支持 IPv6	IPv6 not supported
    不是应用程序	Not an application
    不是绝对路径	Not an absolute path
    不经过代理	Without proxy
    不能删除清理目录本身	Can't delete the cleanup folder itself
    不限	No limit
    不限时	Indefinitely
    与 30 秒前持平	Same as 30s ago
    丢包 {}%	{}% loss
    严重	Critical
    中位延迟	Median
    中等负载	Moderate load
    中等风险	Medium risk
    中继	Relay
    主显示器	Main display
    主窗口与弹窗的配色；菜单栏始终跟随系统	Colors for the window and popovers; the menu bar always follows the system
    交换区	Swap
    仅系统不休眠	Keep system awake
    介质错误	Media errors
    从未	Never
    从这个节点下载测速，上限 {}	Download from this node, up to {}
    代理	Proxy
    代理出口	proxy exit
    代理出口不支持 IPv6，IPv6 连接也不会绕过代理泄露地址。	The proxy exit doesn't support IPv6, and IPv6 connections don't leak your address around the proxy.
    代理出口（{}）	proxy exit ({})
    代理方式	Proxy Setup
    代理没有生效	Proxy Not Working
    代理软件	Proxy Apps
    以单核满载为 100%	100% = one full core
    以后再说	Later
    以系统权限运行的后台服务，只接受本应用的请求	A background service with system privileges that only accepts requests from this app
    仪表盘	Dashboard
    企业	Business
    企业 IP	Business IP
    企业网络	Business network
    会结束这个应用的 {} 个进程，未保存的内容可能会丢失。强制退出会立即结束，不给应用保存的机会。	This ends {} processes of the app and unsaved work may be lost. Force Quit ends them immediately without letting the app save.
    传输速率	Link rate
    位置	Location
    位置：{}	Location: {}
    低负载	Light load
    低风险	Low risk
    住宅 IP	Residential IP
    住宅代理	Residential proxy
    住宅宽带	Residential
    住宅概率	Residential probability
    余量 {}	Headroom {}
    使用 {} 登录	Sign in with {}
    使用历史	Usage History
    使用电池	On battery
    使用电池且电量低于该值时，自动关闭合盖运行	Turn off lid-closed mode when on battery below this level
    例如 1.1.1.1, 8.8.8.8	e.g. 1.1.1.1, 8.8.8.8
    保持唤醒	Keep Awake
    保持运行	Keep alive
    信号强度	Signal
    修改 DNS 需要管理员权限：已安装辅助工具时直接修改，否则每次弹出系统授权框。	Changing DNS needs administrator permission: it's applied directly when the helper is installed, otherwise the system asks each time.
    修改地址	Edit addresses
    偏好设置	Preferences
    偏高	Elevated
    停止	Stop
    停用	Turn Off
    停用失败：{}	Failed to turn off: {}
    健康 {}	Health {}
    健康度	Health
    健康度是现在充满时的容量与出厂容量之比，低于 80% 时苹果建议更换电池	Health is today's full charge capacity versus the design capacity; Apple recommends a replacement below 80%
    充电上限可在系统设置中设为 80%–100%，长期接电源时有助于延缓电池老化	Set a charge limit of 80%–100% in System Settings to slow battery aging when you stay plugged in
    充电中	Charging
    充电盒	Case
    全局代理	Global Proxy
    全局快捷键（在任何应用中都能使用，需要包含 ⌘、⌥ 或 ⌃）	Global shortcuts (work in any app; must include ⌘, ⌥ or ⌃)
    窗口与导航	Windows & Navigation
    系统控制	System Controls
    计时与休息	Timers & Breaks
    全球探针看目标	Global Probes
    全球节点	Global Nodes
    全选	Select All
    全部	All
    全部删除	Delete all
    全部经代理	All Traffic Proxied
    公网 IP	Public IP
    公网 IP 查询	Public IP Lookup
    公网 IPv4	Public IPv4
    公网 IPv6	Public IPv6
    共 {}	{} total
    共 {}，{} 个条目 · {}	{1} in {2} items · {3}
    关	Off
    关于	About
    关于 XStats	About XStats
    关闭	Off
    其他	Other
    高级	Advanced
    其他位置	Other locations
    其他磁盘	Other disks
    其他程序手动控制	Controlled by another app
    其他程序控制	Another app
    内存	Memory
    内存 {}	Memory {}
    内存与图形	Memory & Graphics
    内存压力严重	Critical Memory Pressure
    内存压力严重的时段：{} 个（图上红色标记）	Critical memory pressure periods: {} (marked red)
    内存压力偏高	Memory pressure is elevated
    内存压力持续 30 秒处于严重，系统开始大量换页	Memory pressure stays critical for 30 seconds and the system starts heavy paging
    内存已整理	Memory cleaned up
    内存水位	Memory Levels
    内存类型	Memory type
    内存：{}	Memory: {}
    写入	Write
    出口	Exit
    出口与分流	Egress & Routing
    出口与分流：检查 VPN 与代理是否生效、各网站从哪个出口出去	Egress & Routing: check whether your VPN and proxy work and which exit each site uses
    出口依据	Basis
    出口未知	Exit unknown
    出现介质错误，建议备份	Media errors found; back up your data
    分别经物理网卡、系统代理与 VPN 隧道访问检测目标，约需 10 秒。	Reaching test targets through the network interface, the system proxy, and the VPN tunnel. This takes about 10 seconds.
    分流正常	Split Routing Works
    切换到浅色	Switch to Light
    切换到深色	Switch to Dark
    刚刚	Just now
    刚刚检测	Checked just now
    刚刚被使用	Recently used
    删除	Delete
    删除中…	Deleting…
    删除全部本地快照？	Delete all local snapshots?
    到时后自动恢复系统默认的睡眠行为。	Normal sleep behavior resumes when time runs out.
    刷新	Refresh
    刷新 DNS 缓存	Flush DNS Cache
    刷新 DNS 缓存、释放内存、为网络服务设置 DNS 服务器	Flush the DNS cache, free memory, set DNS servers for network services
    刷新状态	Refresh Status
    刷新间隔	Refresh Interval
    刷新频率	Refresh Rate
    剩余	Remaining
    距重置	Until reset
    剩余 {}	{} left
    剩余寿命	Life left
    剩余寿命 {}% · 已写入 {}	{}% life left · {} written
    剪切	Cut
    功耗	Power
    协议版本	Protocol version
    单个节点一次测速最多花的时间与流量，先到哪个停哪个	Time and data cap for one node's speed test, whichever comes first
    单行	Inline
    单行文字	Inline Text
    占整机 CPU 的比例：{} 个核心全部跑满为 100%	Share of total CPU: all {} cores fully busy is 100%
    占用	Usage
    占用偏高或电量偏低时用橙色、红色提示；电量 ≤20% 为橙色，≤10% 为红色	Orange or red when usage is high or battery is low; battery ≤20% is orange, ≤10% is red
    占用着色灵敏度	Usage Coloring Sensitivity
    标准	Standard
    灵敏	Sensitive
    占用 ≥80% 为橙色，≥90% 为红色	Orange at usage ≥80%, red at ≥90%
    占用 ≥60% 为橙色，≥85% 为红色	Orange at usage ≥60%, red at ≥85%
    占用高于	Usage above
    卷	Volume
    卸载	Uninstall
    将“{}”移到废纸篓？	Move “{}” to Trash?
    包含应用及所选残留，共 {} 项（{}）。	Includes the app and selected related items. Total: {} ({}).
    卸载失败：{}	Uninstall failed: {}
    卸载应用	Uninstaller
    卸载辅助工具	Uninstall Helper
    历史	History
    历史记录	History
    历史记录已关闭，下面是关闭前记录的数据。	History recording is off. Below is data recorded before it was turned off.
    压力 {}	Pressure {}
    压力{}	{}
    压力走势	Pressure Trend
    压缩	Compressed
    压缩与交换	Compression & Swap
    压缩为你省下	Saved by compression
    压缩比	Compression ratio
    原因	Reason
    原生 / 广播	Native / broadcast
    原生 IP	Native IP
    去批准	Approve
    去授权	Grant Access
    双行圆点	Dots
    双行文字	Stacked Text
    双行居中	Stacked, Centered
    双行箭头	Arrows
    反向解析	Reverse DNS
    反馈问题	Report a Problem
    发现新版本 {}	Version {} available
    发现问题	Problems found
    发现问题：{}	Problem found: {}
    发生这些状况时发送系统通知，点通知打开对应页面	Send a notification when these happen; click it to open the related page
    发送	Send
    发送反馈邮件	Send Feedback Email
    发送测试通知	Send Test Notification
    取消	Cancel
    受保护	Protected
    受保护的项目：{}	Protected item: {}
    另有 {} 个出口，见网站分流	{} more exits, see Site Routing
    另有 {} 移到废纸篓	Plus {} moved to Trash
    另有 {} 项	{} more
    只含当前用户的进程	Your processes only
    只在显示功耗时记录	Recorded only while power is displayed
    只在菜单栏显示 GPU 或打开 GPU 相关页面时记录	Recorded only when GPU is in the menu bar or a GPU page is open
    只在显示温度或开启过热通知时记录	Recorded only while temperature is displayed or overheating alerts are enabled
    只在显示电池信息时记录	Recorded only while battery information is displayed
    只显示菜单栏时的采样间隔；打开弹窗或主窗口时为 1 秒（进程页 2 秒）	Sampling interval when only the menu bar is shown; 1 second with a popover or window open (2 seconds on Processes)
    只设置了系统代理：浏览器等应用走代理，命令行工具、游戏等不读代理设置的程序仍在直连。要接管全部流量，可以开启增强模式或 TUN 模式。	Only a system proxy is set: browsers and most apps use it, but command-line tools, games, and other programs that ignore proxy settings still connect directly. To route all traffic, turn on enhanced mode or TUN mode.
    可在废纸篓中恢复。清空废纸篓后才会释放空间。	You can restore these items from the Trash. Space is freed after you empty the Trash.
    可执行文件：{}	Executable: {}
    可清理 · 已选 {} 项	Cleanable · {} selected
    可清除	Purgeable
    可清除是系统随时可以腾出的缓存；访达显示的“可用”把它算在内	Purgeable is cache the system can free at any time; Finder's “available” figure includes it.
    可用	Available
    可用 {}	{} available
    可用 {} / 共 {}	{1} free of {2}
    可用内存只剩 {}，系统正在压缩和交换内存。关闭不用的应用可以缓解。	Only {} of memory is available and the system is compressing and swapping. Quitting unused apps will help.
    可访问	Reachable
    右侧风扇	Right Fan
    右耳	Right
    各核心占用	Per-Core Load
    各核心负载	Core Load
    各项指标正常	Everything looks good
    合上屏幕时 Mac 不进入睡眠，下载、渲染、远程连接不中断。	Your Mac stays awake with the lid closed, so downloads, renders and remote sessions continue.
    聚合模式	Aggregated Mode
    合盖后继续运行	Keep Running with Lid Closed
    合盖电量下限	Lid Mode Battery Floor
    合盖睡眠	Lid sleep
    合盖运行	Lid Closed
    合盖运行时散热变差，请勿放入包中。使用电池且电量低于 {}% 时会自动关闭。	Cooling is worse with the lid closed, so don't put your Mac in a bag. Turns off automatically on battery below {}%.
    合盖运行设置	Lid Mode
    合盖运行需要修改系统睡眠设置，需安装辅助工具（管理员授权一次）。	Lid mode changes system sleep settings and needs the helper (one-time admin approval).
    同步	Sync
    后台低频探测	Background Probing
    启动于	Booted
    启动磁盘	Startup Disk
    启动磁盘可用空间低于 10% 或 10 GB，每 10 分钟检查一次	Startup disk has less than 10% or 10 GB free; checked every 10 minutes
    启动磁盘已用占比	Startup disk used
    启动项	Startup Items
    启用	Turn On
    启用 {}	Enable {}
    启用失败：{}	Failed to turn on: {}
    哔哩哔哩	Bilibili
    唤醒	Wakeups
    团队 {}	team {}
    国内	China
    国际	International
    国内分省三网延迟	Latency Across China
    国内网站也绕到了{}，访问会变慢，也可能触发风控。	Chinese sites also detour through the {}, which is slower and may trigger security checks.
    国内网站直连，国际网站经 {} 的{}。	Chinese sites connect directly; international sites go through {}'s {}.
    国内网站走了代理，访问会绕路变慢。	Chinese sites are going through the proxy, which takes a longer route and is slower.
    国内网络建议选阿里云或腾讯；选路由器只检测本地连接	In mainland China, Alibaba Cloud or Tencent work best; Router only checks the local link
    国内节点只能测 TCP 建连，经代理测不准，所以始终直连测	China nodes only allow TCP connect timing, which a proxy distorts, so they're always tested directly
    图形	Graphics
    图形处理器	GPU
    图形核心	GPU cores
    图标	Icon
    圆环	Ring
    圆环表示当前占用比例	A ring shows current usage
    在 GitHub 提交问题	Report a Problem on GitHub
    在 cleanip.io 查看这个 IP 的完整报告	Open this IP's full report on cleanip.io
    在主窗口打开“{}”	Open “{}” in the main window
    在线升级	Online Updates
    在菜单栏显示	Show in Menu Bar
    在菜单栏显示（最多 {} 个）	Show in Menu Bar (up to {})
    在菜单栏显示{}	Show {} in menu bar
    在访达中显示	Show in Finder
    型号	Model
    域名，例如 example.com	Domain, for example example.com
    处理器	Processor
    处理器核心	CPU cores
    备用空间	Available spare
    备用空间低于阈值，建议备份	Spare capacity below threshold; back up your data
    外置硬盘、U 盘、镜像与网络共享	External drives, USB sticks, disk images and network shares
    外观	Appearance
    存储	Storage
    它只做这几件事	It only does these things
    安全温度	Safety Temperature
    安装	Install
    安装包	Installers
    安装包内容不正确：{}	The update package is invalid: {}
    安装失败：{}	Install failed: {}
    安装辅助工具	Install Helper
    安静	Quiet
    定时 ping 一个地址，记录网络是否通畅	Pings an address regularly to record whether the network is reachable
    定时探测网络	Connectivity Probe
    实测	Measured
    家目录	Home folder
    容量	Capacity
    导出…	Export…
    导出失败：{}	Export failed: {}
    导出时间	Exported at
    导出诊断信息	Export Diagnostics
    寿命偏低，注意备份	Low remaining life; keep backups
    寿命按厂商估算的已用比例计算；写入量越大消耗越快，日常使用通常可用很多年	Life is based on the vendor's wear estimate. Heavy writes wear it faster; typical use lasts many years.
    将移到废纸篓	Will move to Trash
    小标签与数值分两行，靠右对齐，数值的右边不会跳	Label and value on separate lines, aligned right to keep the value’s edge fixed
    同双行文字，但两行各自居中；标签比数值宽时（风扇、温度）不会偏到一边	Like Stacked Text, but each line is centered so short values stay beneath wider labels
    尚未检查	Not checked yet
    屏幕保持常亮	Keep display on
    屏幕可按设置关闭，下载、编译等后台任务继续运行	The display can turn off as usual while downloads and builds keep running
    屏幕和系统都不会因闲置而关闭或休眠	Neither the display nor the system sleeps when idle
    展开{}	Expand {}
    峰值	Peak
    峰值 {}	Peak {}
    工具	Tools
    左侧风扇	Left Fan
    左耳	Left
    已{}“{}”	{} “{}”
    已使用 Developer ID 签名	Signed with Developer ID
    已停用	Off
    已充满	Charged
    已删除 {} 个快照，腾出的空间稍后会反映在“可清除”里	Deleted {} snapshots; the freed space will show up under purgeable shortly
    已到设定时间，防休眠已关闭	Time's up; Keep Awake is off
    已加载	Loaded
    已取消	Cancelled
    已启用	Enabled
    已导出 {}	Exported {}
    已将 {} 与 {} 项残留移到废纸篓，约 {}{}{}。需要时可以在废纸篓里放回。	Moved {} and {} leftovers to the Trash, about {}{}{}. You can put them back from the Trash.
    已恢复自动获取 DNS	DNS is automatic again
    已扫描 {} 个条目 · {}	Scanned {} items · {}
    已把“{}”移到废纸篓	Moved “{}” to the Trash
    已拷贝	Copied
    已推出“{}”	Ejected “{}”
    已是最新版本	Up to date
    已用	Used
    已用 {} · {}	{} used · {}
    已用内存占比	Memory used
    已记录的数据会从本机删除，无法恢复。	Recorded data will be deleted from this Mac and can't be recovered.
    已运行	Uptime
    已运行 	Up 
    已连接	Connected
    已连接的键盘、鼠标、耳机等电量低于 15%，每 10 分钟检查一次	A connected keyboard, mouse, headphones or similar drops below 15%; checked every 10 minutes
    已选 {} 项 · {}	{} selected · {}
    释放量未确认	Space unconfirmed
    部分结果未确认	Some results are unconfirmed
    已释放	Freed
    已释放 {} 缓存内存	Freed {} of cached memory
    布局	Layout
    干净	Clean
    平均	Average
    平均 {} · 峰值 {}{}	Avg {} · Peak {}{}
    平均 {} · 最高 {}	Avg {} · Max {}
    平均温度	Average temperature
    平均负载除以核心数：小于 1 表示任务不用排队，大于 1 表示有任务在等 CPU	Load average per core: below 1 means no waiting; above 1 means tasks are waiting for the CPU
    广播 IP	Broadcast IP
    序列号	Serial Number
    安装标识	Installation ID
    复制安装标识	Copy Installation ID
    应用	Apps
    应用 {} / 辅助工具 {}	App {} / Helper {}
    应用包内未找到辅助工具，请使用完整构建的 XStats.app	Helper not found in the app bundle. Use a complete XStats.app build.
    应用拒绝退出，可以试试强制退出	The app refused to quit. Try Force Quit.
    应用数据	App Data
    应用日志与崩溃报告	App Logs & Crash Reports
    应用本体	Application
    应用正在运行，请先退出	The app is running. Quit it first.
    应用程序文件夹	Applications folder
    应用缓存	App Caches
    其他应用缓存	Other App Caches
    应用退出或断开连接时，自动恢复风扇与睡眠设置	Restores fan and sleep settings when the app quits or disconnects
    废纸篓	Trash
    延迟	Latency
    开	On
    开关防休眠	Toggle Keep Awake
    开发	Developer
    开发构建不支持在线升级	Development builds can't update online
    开发构建不支持在线升级，请下载安装包	Development builds can't update online; download the installer instead
    开发版	Development
    开发者	Developer
    开启	On
    开启 / 关闭“合盖不睡眠”（等同 pmset disablesleep）	Turn lid-closed sleep prevention on or off (same as pmset disablesleep)
    开启后图标出现在菜单栏；按住 ⌘ 键拖动图标可以调整位置	Adds the icon to the menu bar; hold ⌘ and drag the icon to move it
    开始分析	Analyze
    开始探测	Run
    开机以来	Since boot
    开机后上传	Uploaded since boot
    开机后下载	Downloaded since boot
    开机后自动在菜单栏显示 XStats	Show XStats in the menu bar after you log in
    异常断电	Unsafe shutdowns
    弹窗显示	Popover Sections
    强冷	Max
    强制刷新：忽略缓存，立即重新查询公网 IP 与归属地	Force refresh: ignore the cache and look up the public IP and location again now
    强制退出	Force Quit
    归属地	Location
    归属地数据来自	Location data from
    当前 {} · 发布于 {} · {} · {}	Current {} · Released {} · {} · {}
    当前效果（实时数据）	Preview (live data)
    当前版本	Current version
    当前版本 {}	Current version {}
    当前版本 {} · {} · {}	Current version {} · {} · {}
    当前用户	Current User
    录制快捷键	Record Shortcut
    影音	Video
    循环 {} 次	{} cycles
    循环次数	Cycle count
    微信	WeChat
    忙	Busy
    快捷开关	Quick Toggles
    快照名称格式不认识，没有删除	Unrecognized snapshot names; nothing was deleted
    性能核	Performance
    总占用	Total
    总览	Overview
    恢复系统睡眠失败：{}	Failed to restore system sleep: {}
    我的	Mine
    截图已输出到 {}	Snapshots saved to {}
    所属应用：{}（{}）	App: {} ({})
    所有指标合成一个图标，点击弹出状态总览，可切到各项详情	All metrics in one icon; click for a status overview, with tabs for each metric's details
    所有检测目标都连不上。请检查网络连接，或者代理软件是否正常运行。	None of the test targets could be reached. Check your network connection and whether your proxy app is running properly.
    所有用户	All Users
    所有用户与系统级的启动项需要管理员权限，请在系统设置的登录项中管理	All-users and system items need admin rights; manage them in Login Items in System Settings
    所有磁盘合计	All disks
    手动	Manual
    手动下载	Download Manually
    打包版本、系统与辅助工具状态、主要设置、最近 3 天的运行日志和最新 5 份崩溃报告，反馈问题时附上；会去掉序列号、IP 与硬件地址	Bundles version, system and helper status, main settings, logs from the last 3 days, and the 5 most recent crash reports to attach to a bug report. Serial numbers, IP and hardware addresses are removed.
    打包生成的 .xcarchive，删除后无法重新符号化旧版本崩溃日志	.xcarchive bundles; without them old crash logs can't be symbolicated
    打开 XStats	Open XStats
    打开 XStats 主窗口	Open the XStats Window
    打开 SMC 失败 ({})	Failed to open SMC ({})
    打开登录项设置	Open Login Items Settings
    打开网络详情时向 Cloudflare（1.1.1.1）或 ipify 查询一次公网地址，10 分钟内不重复请求；归属地、ASN、网络类型与纯净度由这台 Mac 直接向 cleanip.io 查询，只发送公网地址	When network details open, asks Cloudflare (1.1.1.1) or ipify for your public address, at most once every 10 minutes; location, ASN, network type and cleanliness are looked up by this Mac directly at cleanip.io, sending only the public address
    打开进程页	Show Processes
    打开通知设置	Open Notification Settings
    托管	Hosting
    执行中	Working
    扫描中	Scanning
    扫描中…	Scanning…
    扫描于 	Scanned 
    抖动	Jitter
    抖音	Douyin
    折线历史	Line History
    折线是最近 30 次采样（约 1 分钟）的走势	The line shows the last 30 samples (about a minute)
    拷贝	Copy
    拷贝 PID	Copy PID
    拷贝 PID {}	Copy PID {}
    持续时间	Duration
    按下快捷键…	Press shortcut…
    按单核满载为 100% 计：{}	Per core (one full core = 100%): {}
    按应用	By App
    按应用汇总	By App
    按文件夹	By folder
    按系统代理访问国际网站	International sites via system proxy
    按系统休眠	System sleep
    按规则分流	Rule-Based Routing
    按进程	By Process
    换入 / 换出	Swap in / out
    掌托	Palm rest
    排队程度	Run Queue
    探测目标	Probe Target
    探针一直没有返回结果，稍后再试	The probes never returned a result; try again later
    探针数量，一个探针占一次额度	Number of probes; each probe uses one test from the quota
    接入 Cloudflare 的网站能实测出口，其余按国内 / 国际规则推断	Exits are measured for sites behind Cloudflare and inferred for the rest
    接口	Interface
    接通电源	Plugged in
    推出	Eject
    推出中…	Ejecting…
    推断	Inferred
    搜索名称、PID 或用户	Search name, PID or user
    搜索应用	Search apps
    撤销	Undo
    收起	Collapse
    改回开机后累计	Back to since-boot totals
    政府	Government
    教育网	Education
    散热模式	Cooling
    数据	Data
    数据来源	Source
    整体风格	Overall style
    整机	System
    整机 {}	System {}
    整机功耗	System Power
    文件系统检查	File system check
    文件系统结构完好，没有发现错误	The file system structure is intact; no errors found
    新版本需要 macOS {} 或更高版本	The new version requires macOS {} or later
    无	None
    无 Bundle ID	No bundle ID
    无法创建电源断言（{}）	Couldn't create power assertion ({})
    无法打开	Couldn't open
    无法推出“{}”：{}	Couldn't eject “{1}”: {2}
    无法确认是否经过代理	Can't Confirm Proxy Use
    无法移到废纸篓：{}	Couldn't move to the Trash: {}
    项目已移动或被替换，请重新分析。	This item was moved or replaced. Run the analysis again.
    无法读取	Unreadable
    无法连接辅助工具	Couldn't connect to the helper
    无法连接辅助工具：{}	Couldn't connect to the helper: {}
    无需清理	Nothing to clean
    日志与崩溃报告	Logs & Crash Reports
    显卡信息	GPU info
    显示 / 隐藏主窗口	Show / Hide Main Window
    显示 {} 项	{} shown
    显示为 {}×{}	Looks like {}×{}
    显示名称：{}	Display name: {}
    显示器	Displays
    显示序列号	Show Serial Number
    显示项目	Items
    暂时没有拿到评分，稍后会再试	No score yet; it will try again later
    更新内容	What's New
    仅显示最近 {} 个版本	Showing only the latest {} releases
    新增功能	New Features
    功能改进	Improvements
    问题修复	Bug Fixes
    已废弃	Deprecated
    已移除	Removed
    更省电，负责后台和轻量任务	More efficient; handles background and light work
    替换应用失败：{}	Failed to replace the app: {}
    最低 {} · 最高 {} · 目标 {} RPM	Min {} · Max {} · Target {} RPM
    最大的文件	Largest files
    最小化	Minimize
    最强	Strongest
    最忙的核心	Busiest core
    最快，重活优先交给它们	Fastest; heavy work goes here first
    最近 24 小时	Last 24 hours
    最近 60 秒	Last 60 seconds
    最近没有应用在读写磁盘	No apps are reading or writing right now
    最近的内存压力走势	Recent memory pressure
    最近错误	Last error
    最高	Max
    最高 / 平均	Max / Avg
    最高温度	Max temperature
    未使用	Unused
    未使用代理	No Proxy in Use
    未保存的内容可能会丢失。强制退出会立即结束，不给应用保存的机会。	Unsaved work may be lost. Force Quit ends it immediately without letting it save.
    未发现	None found
    未安装	Not Installed
    未完成的下载	Incomplete Downloads
    未开启，Mac 按系统设置休眠	Off; your Mac sleeps as usual
    未找到 AppleSMC 服务	AppleSMC service not found
    未检出	None detected
    未检测到可调节的风扇	No adjustable fans found
    未检测到风扇	No fans detected
    未知状态	Unknown status
    未签名或临时签名	Unsigned or ad-hoc signed
    未签名（开发构建）	Unsigned (development build)
    未设置	Not set
    未连接	Not connected
    未连接网络	No network
    本地 IPv4	Local IPv4
    本地 IPv6	Local IPv6
    本地快照	Local snapshots
    本地用量	Local usage
    本机 IP 这一小时还剩 {}/{} 次探针额度	{}/{} probe tests left this hour for this Mac's IP
    本机信息	This Mac
    本机宽带	Your Connection
    本机网络	Your Network
    本次用掉 {}	{} used
    机型	Model
    机型标识符	Model Identifier
    机房	Data center
    机房 IP	Data center IP
    极好	Excellent
    极高风险	Very high risk
    构建	Build
    查看	View
    查看{}详情	Show {} details
    查看全部进程	All Processes
    查看包含的项目	Show items
    查看完整更新日志	Full Changelog
    XStats {} 新版亮点	What's New in XStats {}
    XStats 最近版本亮点	Recent XStats Highlights
    实验性	Experimental
    查看清理日志	View Cleanup Log
    查询中…	Looking up…
    查询公网 IP	Look Up Public IP
    查询已关闭	Lookup off
    柱状历史	Bar History
    标签与数值同一行，最易读	Label and value on one line; easiest to read
    标识	Identifier
    核心	Cores
    核心 {}	Core {}
    核心 {}（{}）· {}	Core {} ({}) · {}
    核心分工	Core Types
    核心数	Cores
    核心热力图	Core Heatmap
    核心负载	Core Load
    检查	Check
    检查 VPN 与代理是否生效、各网站从哪个出口出去	Check whether your VPN and proxy work and which exit each site uses
    检查中…	Checking…
    检查完成，但没有得到明确结论	The check finished without a clear verdict
    检查更新	Check for Updates
    检查更新…	Check for Updates…
    检查更新失败	Update check failed
    检查未能完成（退出码 {}）	The check didn't complete (exit code {})
    检测中 {}/{}	Checking {}/{}
    检测到 {}。直连会绕开它，测的是本机宽带；经 {} 测的是代理线路	{} detected. Direct bypasses it to test your own connection; via {} tests the proxy route
    检测到 {}，但测试的网站都在直连，没有经过代理出口。	{} was detected, but all tested sites connect directly without going through a proxy exit.
    模式	Mode
    模拟器	Simulators
    模拟器缓存	Simulator Caches
    正在下载	Downloading
    正在使用	In use
    正在修改 DNS…	Changing DNS…
    正在安装，完成后 XStats 会自动重启。	Installing. XStats will relaunch when it's done.
    正在导出…	Exporting…
    正在导出诊断信息…	Exporting diagnostics…
    正在汇总系统信息…	Summarizing system information…
    正在收集运行日志…	Collecting runtime logs…
    正在收集清理记录…	Collecting cleanup records…
    正在处理崩溃报告…	Processing crash reports…
    正在压缩打包…	Compressing the archive…
    第 {}/{} 步	Step {1} of {2}
    正在收集走势…	Collecting trend…
    正在本机生成…	Generating on this Mac…
    正在查找残留…	Finding leftovers…
    正在查询…	Looking up…
    正在核对启动盘的文件系统结构，通常几秒到几十秒	Verifying the startup disk's file system structure; this usually takes seconds to a minute
    正在验证更新包与开发者签名…	Verifying update archive and developer signature…
    正在检查…	Checking…
    正在检查更新	Checking for updates
    更新已变为 {}（构建 {}），请确认后安装。	The update has changed to {} (build {}). Confirm to install it.
    正在检测出口与分流…	Checking egress and routing…
    正在测 {}/{}	Testing {}/{}
    正在测上行	Measuring upload
    正在测下行	Measuring download
    正在测延迟	Measuring latency
    正在清理…	Cleaning…
    已处理 {}/{} 步	Processed {}/{} steps
    正在停止清理…	Stopping cleanup…
    正在核对剩余项目…	Checking remaining items…
    正在跳过核对…	Skipping verification…
    跳过核对	Skip verification
    停止清理	Stop cleanup
    清理已结束，正在更新可清理空间	Cleanup is finished. Updating remaining cleanable space.
    第 {}/{} 项	Item {} of {}
    已处理 {}/{} 项	Processed {} of {} items
    正在准备清理…	Preparing cleanup…
    正在处理当前项目	Processing current item
    已停止，已清理部分不会恢复	Stopped. Already cleaned items cannot be restored.
    扫描大小约 {}	Scanned size: about {}
    正在移除…	Removing…
    正在统计…	Counting…
    正在统计各进程流量…	Measuring per-process traffic…
    正在计算可清理空间	Calculating cleanable space
    正在读取 SMART 信息；外置磁盘或不支持 NVMe SMART 的磁盘不显示	Reading SMART data; external disks and disks without NVMe SMART aren't shown
    正在读取…	Loading…
    正在读取传感器…	Reading sensors…
    正在读取进程…	Reading processes…
    正在读取风扇…	Reading fans…
    正在释放…	Freeing…
    正常	Normal
    此刻各核心的占用；偏高时变橙色或红色	Current load of each core; turns orange or red when high
    此设备没有可调节的风扇	This Mac has no adjustable fans
    每个指标一个图标，点击弹出该项详情	One icon per metric; click for its details
    主要指标每分钟写入本机数据库并保留 7 天	Key metrics are written to a local database every minute and kept for 7 days.
    每核 {}	{} per core
    每根柱子一个核心，按核心类型着色	One bar per core, colored by core type
    每点 {}	{} per point
    每秒让 CPU 从空闲中唤醒的次数，越高越耗电	Times per second the CPU is woken from idle; higher uses more power
    每秒读写磁盘的字节数	Bytes read and written per second
    每行一个核心（共 {} 个），每列一次采样，颜色越深越忙；右侧粗条是此刻的占用	One row per core ({} in total), one column per sample, darker means busier; the wide bar on the right is the current load
    每项独立	Separate
    比 30 秒前低 {}%	{}% lower than 30s ago
    比 30 秒前高 {}%	{}% higher than 30s ago
    永久删除废纸篓中的内容，无法恢复	Permanently deletes items in the Trash; can't be undone
    沙盒容器	Containers
    没有匹配的进程	No matching processes
    没有启动项	No startup items
    没有已连接的蓝牙设备	No connected Bluetooth devices
    没有检测到 VPN 或系统代理，所有流量都从本机网络直接出去。	No VPN or system proxy detected. All traffic leaves directly from your network.
    没有检测到显示器	No displays detected
    没有电池	No battery
    没有移动任何文件{}	Nothing was moved{}
    没有超过 50 MB 的文件	No files over 50 MB
    流量历史	Traffic History
    流量经过 {}，系统 DNS 可能由它接管，修改后不一定生效。	Traffic goes through {}, which may take over system DNS, so changes might not apply.
    浅色	Light
    浅色菜单栏预览	Light menu bar preview
    测延迟	Latency
    测本机宽带、国内分省三网延迟与全球节点	Test your broadband, per-province latency in China and global nodes
    测试的网站都经 {} 的{}，没有暴露本机网络的地址。	All tested sites go through {}'s {}, so your network's own address isn't exposed.
    测速	Test
    浏览器	Browsers
    淘宝	Taobao
    深色	Dark
    深色菜单栏预览	Dark menu bar preview
    清理	Cleanup
    清理中…	Cleaning…
    清理可回收的缓存内存（需要管理员授权或辅助工具）	Frees reclaimable cached memory (needs admin approval or the helper)
    清理所选 {}	Clean Selected {}
    清空废纸篓	Empty Trash
    清除	Clear
    清除…	Clear…
    清除全部历史记录？	Clear all history?
    清除历史	Clear History
    清除快捷键	Clear shortcut
    清除搜索	Clear search
    温度	Temperature
    温度与风扇	Thermals
    温度传感器	Temperature sensors
    温度单位	Temperature Unit
    满载	Maxed out
    滥用记录	Abuse reports
    点击拷贝	Click to copy
    版本	Version
    版本 {}	Version {}
    版本 {}{}	Version {}{}
    版本清单格式不正确	Invalid version manifest
    更新源已发布其他版本，请重新检查更新后再安装	A different version has been published. Check for updates again before installing.
    物理地址	Hardware address
    状态	Status
    状态圆点	Status Dot
    状态总览	Status Overview
    状态正常	Healthy
    状态良好	Healthy
    现在	Now
    现在没有本地快照	No local snapshots right now
    用 Apple 智能解释	Explain with Apple Intelligence
    用户	User
    用户 {}	User {}
    用户资源库	User Library
    用系统图标代替文字标签	System icons instead of text labels
    由 Apple 智能在这台 Mac 上生成，不联网；内容可能不准确，结束进程前请自行确认。	Generated on this Mac by Apple Intelligence, offline. It may be inaccurate; double-check before ending a process.
    由 SMC 与系统能耗统计读取；新款芯片不提供可靠的 CPU 单独功耗	Read from the SMC and system energy stats; newer chips don't report reliable CPU-only power
    由 macOS 调节	Managed by macOS
    由辅助工具执行	Handled by the helper
    电池	Battery
    电池 {}	Battery {}
    电池供电	On battery
    电池健康	Battery health
    电池健康度下降	Battery Health Low
    电池充电	Battery charging
    电池放电	Battery discharging
    电池最大容量为 {}，续航会明显缩短。可以在“系统设置 › 电池”查看是否建议维修。	Battery maximum capacity is {}, so battery life will be noticeably shorter. Check System Settings › Battery for service recommendations.
    电池最大容量低于 80%，每 30 天最多提醒一次	Battery maximum capacity drops below 80%; at most once every 30 days
    电池温度	Battery temperature
    电池电量	Battery level
    电池设置	Battery Settings
    电源	Power
    电源供电	On power adapter
    电源输入	Adapter input
    电源适配器{}	Power adapter{}
    电量	Battery
    电量下限	Battery floor
    电量与充电状态；没有电池的 Mac 显示蓝牙设备电量	Charge level and charging state; Macs without a battery show Bluetooth device batteries
    电量低于 {}%，已关闭合盖运行	Battery below {}%; lid mode turned off
    电量历史	Charge history
    电量条	Meter
    登录启动项	Launch Agents
    登录时启动	Launch at Login
    登录时运行	Runs at login
    登录项设置	Login Items
    百度	Baidu
    监控	Monitor
    目标转速	Target speed
    直连	Direct
    相当于“磁盘工具”里的急救，但只检查不修改：核对启动盘的目录结构、文件分配与快照元数据是否一致。	Like First Aid in Disk Utility, but read-only: checks that the startup disk's directory structure, allocation and snapshot metadata are consistent.
    省份	Province
    确认清理	Clean
    确认通知能正常显示	Check that notifications appear
    磁盘	Disk
    磁盘已用 {}	Disk {} used
    磁盘报告了严重警告，建议尽快备份	The disk reported a critical warning; back up soon
    磁盘清理	Disk Cleanup
    磁盘空间不足	Low Disk Space
    磁盘空间偏紧	Disk space is tight
    社交	Social
    移到废纸篓	Move to Trash
    移到废纸篓？	Move to the Trash?
    移动网络	Mobile
    移动网络 IP	Mobile IP
    移动运营商	Mobile carrier
    空	empty
    空格	Space
    空闲	Idle
    空间占用	Space usage
    窗口	Window
    窗口状态	Saved State
    立即切换；显示器、应用名称等由系统提供的文字在下次启动时切换	Applies right away; names supplied by macOS, such as displays and apps, switch at next launch
    竖向电量条表示当前占用比例	A vertical meter shows current usage
    等待批准	Waiting for Approval
    签名团队	Signing team
    签名方：{}	Signed by: {}
    粘贴	Paste
    系统	System
    系统概览	System Overview
    系统代理	System Proxy
    系统或其他用户的进程，XStats 不提供结束	A system or other user's process; XStats can't end it
    系统服务	System Services
    系统正在把内存写到磁盘，可能会变慢。可以关掉占用大的应用。	The system is swapping memory to disk and may slow down. Quit apps that use a lot of memory.
    系统版号	Build
    系统电池设置…	System Battery Settings…
    系统级资源库（第三方驱动、辅助工具或后台服务）	System Library (third-party drivers, helpers or background services)
    系统维护	Maintenance
    系统自动	Automatic
    系统自带的应用不能卸载	Built-in apps can't be uninstalled
    系统调节	System
    累计写入	Data written
    累计读取	Data read
    繁忙	Busy
    纯净度 {} 分	Cleanliness score {}
    纯净度看信誉、来路、邻居与网络类型四项；机房 IP 常见信誉高、来路和类型偏低。数据来自 cleanip.io	Cleanliness weighs reputation, origin, neighbors and network type; data-center IPs often score high on reputation but low on origin and type. Data from cleanip.io
    线程	Threads
    线程 {}	Threads {}
    线程数（只能读取自己的进程）	Thread count (your processes only)
    经 Cloudflare {} 边缘节点	Via the Cloudflare {} edge
    经 {}	Via {}
    经 {} 直接连接	Direct via {}
    经代理	Proxied
    结束 {} 失败：{}	Failed to end {}: {}
    结束“{}”？	End “{}”?
    结束它会注销当前用户，已禁止	Ending it would log you out, so it's blocked
    结束进程…	End Process…
    统一内存（CPU 与 GPU 共享）	Unified memory (shared by CPU and GPU)
    统计家目录里每个文件夹占多少空间，并找出最大的文件；只读取大小，不改动任何文件。文件多时需要几十秒。	Measures how much space each folder in your home folder takes and finds the largest files. It only reads sizes and changes nothing; with many files it can take a minute.
    继续运行	Keep running
    开启高负载着色后，圆点提示占用偏高或电量偏低	With high-load coloring enabled, dots indicate high usage or low battery
    缓存	Caches
    缓存也先移到废纸篓	Move caches to Trash too
    编辑	Edit
    网站	Site
    网站分流	Site Routing
    网站没有接入 Cloudflare，读不到出口，按国内 / 国际规则归到对应出口	This site isn't behind Cloudflare, so its exit can't be read. It's grouped by the China / international rule.
    网络	Network
    网络不通	No Connection
    网络名称	Network name
    网络已恢复	Network Restored
    网络断开	Network Down
    网络测速	Network Speed Test
    网络工具	Network Tools
    返回网络页	Back to Network
    网络环境变了，下面是之前的结果，正在重新检测。	The network changed. These are the previous results; checking again.
    网络类型	Network type
    网络详情打开时每秒 ping 一次，通了是绿格、不通是红格，显示最近 60 次	Pings once a second while network details are open: green when reachable, red when not, showing the last 60
    网络运营方	Network operator
    网络连接中断超过 20 秒，恢复后再提示一次	Network has been down for over 20 seconds; notifies again when it's back
    网络连接已中断超过 20 秒。可以打开网络详情查看接口与路由器状态。	The network has been down for over 20 seconds. Open network details to check the interface and router.
    网络连接已经恢复。	The network connection is back.
    网络：{}	Network: {}
    网页数据	Web Data
    网页缓存与脚本缓存，不涉及 Cookie、历史记录和密码	Web and script caches; cookies, history and passwords are untouched
    置信度	Confidence
    联动	Wired
    能效核	Efficiency
    腾讯 DNSPod	Tencent
    腾讯（119.29.29.29）	Tencent (119.29.29.29)
    自 {} 起	Since {}
    自动	Auto
    自动代理配置	Auto proxy config
    自动检查更新	Check Automatically
    运行时静默	Check quietly while running
    启动时	At launch
    每日一次	Once a day
    每周一次	Once a week
    每月一次	Once a month
    从不	Never
    自动（由路由器分配）	Automatic (from router)
    自定义	Custom
    自定义模式下 CPU 达到 {}°C 会自动交还系统控制；退出应用时风扇恢复自动。	In Custom mode, fans return to system control when the CPU reaches {}°C, and to automatic when you quit.
    自定义转速时，CPU 达到该温度自动恢复系统控制	With a custom speed, fans return to system control at this CPU temperature
    自己的进程为实际占用内存，系统进程为常驻内存	Footprint for your processes, resident memory for system processes
    致谢	Acknowledgements
    更多应用	More Apps
    了解更多	Learn More
    轻量开源的 Git 桌面客户端，Sourcetree 的开源替代。	A lightweight, open-source Git desktop client. An open-source alternative to Sourcetree.
    良好	Good
    节点	Edge
    芯片	Chip
    菜单栏	Menu Bar
    菜单栏图标	Menu Bar Icons
    菜单栏布局	Menu Bar Layout
    菜单栏里的图标可以调整顺序：按住 ⌘ 键拖动任意一个，松开后位置会一直保留。新开启的项目由系统安排位置，可能离其他图标较远，拖一下就能挪到一起。	You can reorder the icons in the menu bar: hold ⌘ and drag any of them, and the position sticks. macOS picks where a newly enabled item first appears, sometimes away from the others; just drag it over.
    状态总览中还没有开启任何项目。	No items are turned on in the status overview yet.
    菜单栏项目	Menu Bar Items
    菜单栏风格	Menu bar style
    蓝牙设备	Bluetooth Devices
    蓝牙设备电量 {}%	Bluetooth device battery {}%
    蓝牙设备电量低	Bluetooth Battery Low
    蓝牙设备电量低时提示	Low Bluetooth battery hint
    记录历史数据	Record History
    设置	Settings
    设置 · {}	Settings · {}
    设置…	Settings…
    设置风扇目标转速，或恢复系统自动控制	Set fan target speeds, or return them to automatic
    评分由 cleanip.io 提供，点击查看完整报告	Score by cleanip.io. Click to open the full report
    该项目在菜单栏里的实时效果	Live preview of this item in the menu bar
    详情关闭时，菜单栏显示网络项期间每 {} 秒探测一次，打开详情就能看到最近的连接情况；关闭后只在打开详情时探测，更省电	While details are closed and the network item is in the menu bar, probes every {} seconds so recent results are ready when you open details. Turn off to probe only while details are open and save power.
    语言	Language
    请从菜单退出 XStats	Quit XStats from its menu
    请先在“系统设置 → Apple 智能与 Siri”中开启 Apple 智能。	Turn on Apple Intelligence in System Settings → Apple Intelligence & Siri first.
    请在“系统设置 › 通用 › 登录项”中允许 XStats 的后台项目。	Allow XStats in System Settings › General › Login Items.
    请填写一个域名，例如 example.com	Enter a domain, for example example.com
    请打开系统自带的“磁盘工具”，选择启动盘运行“急救”进行修复	Open the built-in Disk Utility, select the startup disk and run First Aid to repair it
    读 {} · 写 {}	Read {} · Write {}
    读写最多的应用	Top Disk Activity
    读写速度	Read & Write
    读到了这次连接的出口	The exit of this connection was read directly
    读取	Read
    读取中	Loading
    调节风扇需要安装辅助工具，仅需管理员授权一次。	Fan control needs the helper, which requires one-time admin approval.
    调速模式	Fan Mode
    负载在上升	Load rising
    负载在下降	Load falling
    负载平稳	Load steady
    账号	Account
    走势图显示最近多长时间	How far back the trend chart shows
    走势时长	Trend duration
    超时	Timed out
    超级核	Super
    超过 1 天未更新的 .crdownload / .part / .download	.crdownload / .part / .download files untouched for over a day
    跟随整体	Follow global
    跟随整体（{}）	Follow overall ({})
    跟随系统	System
    路径不可读	Path not readable
    路径包含 ..	Path contains ..
    路径包含控制字符	Path contains control characters
    路由器	Router
    路由器（网关）	Router (gateway)
    跳过 {} 项	{} skipped
    跳过此版本	Skip This Version
    转速 {}	Speed {}
    转速最高的风扇	Fastest fan
    软件更新	Software Update
    开源的 macOS 原生系统监控工具箱，支持自定义菜单栏、AI 用量统计、应用管理、命令栏和启动台等，并集成 Mole。	An open-source, native macOS system monitoring toolkit with a customizable menu bar, AI usage statistics, app management, Command Bar, Launchpad and Mole integration.
    较弱	Weak
    辅助工具	Helper
    辅助工具未启用	Helper is not enabled
    辅助工具版本比应用旧，部分功能可能无法使用，请重新安装一次（需要管理员授权）。	The helper is older than the app and some features may not work. Reinstall it (admin approval required).
    过热温度	Overheat Threshold
    运行中 · PID {}	Running · PID {}
    还可用	Available
    还有 {} 个	{} more
    还没有足够的记录。菜单栏显示电池或打开这个页面时，每分钟记录一次电量	Not enough records yet. The level is recorded every minute while Battery is in the menu bar or this page is open
    还能用 {}	{} left
    这一类没有检测结果	No results in this category
    这个小时的免费额度用完了，{} 分钟后可以再试	The free quota for this hour is used up; try again in {} minutes
    这个小时的免费额度用完了，过一会儿再试	The free quota for this hour is used up; try again later
    这个快捷键已被其他应用或系统占用，请换一个	This shortcut is used by another app or the system. Choose another.
    这台 Mac 不提供功耗读数	This Mac doesn't report power
    Apple 智能本机模型当前不可用。	The on-device Apple Intelligence model is currently unavailable.
    这台 Mac 没有电池	This Mac has no battery
    这台 Mac 没有电池：菜单栏显示电量最低的蓝牙设备，弹窗只列蓝牙设备	This Mac has no battery: the menu bar shows the Bluetooth device with the lowest battery, and the popover lists Bluetooth devices only
    这段时间没有记录	No records for this period
    这段时间还没有记录。XStats 运行时每分钟记录一次，睡眠与锁屏期间不记录。	No records for this period yet. XStats records once a minute while running, except during sleep and lock.
    这里列出资源库里的 LaunchAgents 与 LaunchDaemons。停用只写入系统的停用记录并卸载，不删除文件，随时可以重新启用；登录时打开的应用与后台权限在系统设置里管理。	Lists LaunchAgents and LaunchDaemons from your Library folders. Turning one off records it as disabled and unloads it without deleting files, so you can turn it back on anytime. Login apps and background permissions are managed in System Settings.
    进程	Processes
    进程 {} · 线程 {}	Processes {} · Threads {}
    进程名：{}	Process name: {}
    进程启动以来累计占用的 CPU 时间	Total CPU time since the process started
    进程页刷新频率调整为每 2 秒	Processes page now refreshes every 2 seconds
    连不上	Unreachable
    连接探测	Connectivity
    连接探测历史	Probe History
    退出	Quit
    退出 XStats	Quit XStats
    退出应用	Quit App
    退出应用…	Quit App…
    适中	Moderate
    选择显示项目	Choose Items
    通用	General
    功能	Features
    发现新版本，查看更新	New version available. View update.
    通电时间	Power-on hours
    通电次数	Power cycles
    通知	Notifications
    通知可以正常显示。发生你打开的状况时，会像这样提醒你。	Notifications are working. You'll be alerted like this when something you turned on happens.
    通过 {} 登录	Signed in with {}
    部分网站直连、部分经代理，每个网站走哪个出口见下方。	Some sites connect directly and some go through a proxy. See below for the exit each site uses.
    部分项目需要“完全磁盘访问权限”才能扫描（Safari 缓存、废纸篓）。	Some items need Full Disk Access to scan (Safari caches, Trash).
    配置方式	Configuration
    释放内存	Free Memory
    重做	Redo
    重新分析	Analyze again
    重新安装	Reinstall
    重新扫描	Rescan
    重新查询公网 IP	Look Up Public IP Again
    重新检测	Check Again
    重新生成	Regenerate
    重新读取蓝牙设备电量	Read Bluetooth device batteries again
    重置上传与下载统计：从现在起重新累计。重启后自动回到开机后的累计；右键可改回	Reset the upload and download totals and count from now on. After a restart they go back to since-boot totals; right-click to switch back
    重置后上传	Uploaded since reset
    重置后下载	Downloaded since reset
    键盘、鼠标、耳机等低于 20% 时，在菜单栏的电池项目旁显示该设备的图标与电量；需要开启电池项目	When a keyboard, mouse, headphones or similar drops below 20%, show its icon and level next to the Battery item in the menu bar; requires the Battery item
    闲	Idle
    防休眠	Keep Awake
    防休眠已开启	Keep Awake is on
    拔掉电源后停止防休眠	Stop Keep Awake when power is unplugged
    已拔掉电源，防休眠已关闭	Power was unplugged; Keep Awake is off
    低电量保护	Low Battery Protection
    低电量时停止防休眠	Stop Keep Awake on low battery
    用于合盖运行保护和低电量停止防休眠	Used for lid-closed protection and stopping Keep Awake on low battery
    电量低于 {}%，防休眠已关闭	Battery below {}%; Keep Awake is off
    阿里云	Alibaba Cloud
    阿里云（223.5.5.5）	Alibaba Cloud (223.5.5.5)
    降温	Cooling
    隐私	Privacy
    隐私政策	Privacy policy
    法律与隐私	Legal & Privacy
    服务条款	Terms of Service
    了解 XStats 的使用条件与责任边界	Read XStats's terms of use and responsibilities
    了解本机数据、联网功能与信息处理方式	Learn how local data and online features are handled
    无法读取法律文件	Unable to load legal document
    关闭文档	Close
    隐藏 XStats	Hide XStats
    隐藏序列号	Hide Serial Number
    需要 macOS 26 及以上，并在系统设置中开启 Apple 智能。	Requires macOS 26 or later with Apple Intelligence turned on in System Settings.
    需要完全磁盘访问权限	Needs Full Disk Access
    需要注意	Needs attention
    需要管理员授权	Needs admin approval
    需要管理员权限。已完成的 Time Machine 备份不受影响，只是本机上这些快照对应的时间点无法再从本地恢复。	Requires administrator privileges. Completed Time Machine backups are unaffected; you just won't be able to restore these points in time from this Mac.
    非常干净	Very clean
    风扇	Fans
    风扇 {}	Fan {}
    风扇安全温度	Fan Safety Temperature
    风扇模式	Fan mode
    风扇设置	Fan Settings
    风扇转速	Fan Speed
    风格	Style
    风险标记	Risk flags
    风险评分	Risk score
    饼图	Pie
    饼图表示当前占用比例	A pie shows current usage
    尚未启用	Not enabled
    正在刷新	Refreshing
    立即刷新	Refresh Now
    默认关闭	Off by default
    首次发送时系统会询问是否允许通知	The system asks for permission the first time
    高占用进程	Top Processes
    高负载	Heavy load
    高负载时着色	Color High Load
    高风险	High risk
    默认只在菜单栏运行；打开后，主窗口开着时图标出现在程序坞与 ⌘Tab 中	XStats lives in the menu bar by default. Turn this on to show its icon in the Dock and ⌘Tab while the main window is open
    （{}）	 ({})
    ，	, 
    ，{} 项未能移动	, {} couldn't be moved
    ，充电中	, charging
    ，已从程序坞移除	, removed from the Dock
    ：{}	: {}
    清除本机记录的指标历史	Clear locally recorded metric history.
    项目产物	Project Artifacts
    按需扫描项目构建产物，逐项选择后移到废纸篓。	Scan project build artifacts on demand, then move selected items to Trash.
    正在扫描项目…	Scanning projects…
    扫描项目	Scan Projects
    移到废纸篓 {}	Move {} to Trash
    将 {} 项移到废纸篓，清空前可以恢复。	Move {} items to Trash; they can be restored until Trash is emptied.
    已移到废纸篓 {} 项 · {}	Moved {} items to Trash · {}
    跳过 {} 项 · 失败 {} 项	Skipped {} · Failed {}
    {} 个目录未完成扫描，结果已排除	{} directories could not be fully scanned; their results were excluded
    没有发现可清理的项目产物	No project artifacts to clean
    云盘	Cloud storage
    Agent 工作树	Agent worktree
    {} 项 · {}	{} items · {}
    尚未扫描项目	Projects not scanned yet
    扫描位置	Scan Locations
    扫描目录	Scan Folders
    仅扫描列表中的目录。移除后可通过“恢复默认”找回默认位置。	Only folders in this list are scanned. Restore Defaults brings back removed default locations.
    没有扫描目录	No scan folders
    移除目录	Remove Folder
    目录无效或已经添加	The folder is invalid or already added
    添加目录…	Add Folder…
    恢复默认	Restore Defaults
    圆点颜色	Dot Colors
    完成	Done
    选择项目目录	Choose Project Folders
    添加	Add
    云盘项目可能同步删除。	Cloud projects may be deleted on other devices too.
    {} 项含手写或被 Git 跟踪的内容，已保护	{} items contain hand-written or Git-tracked files and are protected
    未安装 Xcode 命令行工具，无法确认 Git 仓库中的 {} 项是否被跟踪，已保留	Xcode Command Line Tools are not installed, so {} items in Git repositories could not be checked for tracked files and were kept
    {} 项无法确认，已保留	{} items could not be verified and were kept
    预览失败：{}	Preview failed: {}
    {} 执行超时，请稍后重试	{} timed out; try again later
    {} 输出过大，请在终端检查	{} produced too much output; check it in Terminal
    无法识别 Homebrew 清理预览，请在终端检查命令输出	Unrecognized Homebrew cleanup preview; check the command output in Terminal
    Homebrew 将按执行时的状态清理旧版本与缓存，不自动移除依赖。	Homebrew will clean old versions and caches based on their state at execution time, without automatically removing dependencies.
    尚未扫描	Not scanned yet
    点击重新扫描以计算可清理空间	Click Rescan to calculate reclaimable space
    按需扫描缓存、日志与项目产物，清理前逐项确认。	Scan caches, logs, and project artifacts on demand. Review items before cleaning.
    “{}”只剩 {} 可用。请检查不再需要的文件。	“{}” has only {} available. Check files you no longer need.
    不显示	Off
    国旗	Flag
    地区文字	Region name
    与网络详情中的 IP 归属地共用查询结果和刷新，不额外联网。需开启公网 IP 查询。	Shares the location result and refresh with network details; no extra requests. Requires public IP lookup.
    查看全部进程、搜索排序与结束进程。	View all processes, search, sort, and end processes.
    刷新进程列表会增加 CPU 等资源消耗。	Refreshing the process list increases CPU and other resource usage.
    活动监视器	Activity Monitor
    打开系统活动监视器	Open macOS Activity Monitor
    进程功能开启时打开 XStats 进程页，关闭时打开系统活动监视器。	Opens XStats Processes when enabled, or macOS Activity Monitor when the feature is off.
    不能在 XStats 内卸载或退出 XStats 自身	XStats cannot uninstall or quit itself from this tool
    应用本体未能移动；已将 {} 项残留移到废纸篓，约 {}。请解决错误后重试。	The app could not be moved. Related items moved to Trash: {} (about {}). Resolve the error and try again.
    仅图标	Icon only
    面板项目	Panel metrics
    所选项目显示在弹出面板中，原有图标风格会保留。	Selected metrics appear in the popover. Your icon styles are preserved.
    启动中…	Starting…
    正在启动风扇…	Starting fans…
    打开进程监控	Open process monitor
    IP 归属地	IP location
    显示器信息与支持的亮度、音量、对比度控制	Display information and supported brightness, volume and contrast controls
    显示器 {} 台	{} displays
    重新检测显示器控制	Detect display controls again
    内置显示器请在系统设置中调节	Adjust the built-in display in System Settings
    松开滑杆后应用到显示器	Release the slider to apply the setting to the display
    正在检测…	Detecting…
    显示器不支持此控制	Not supported by this display
    暂时无法读取，请检查 DDC/CI 与连接	Cannot read now; check DDC/CI and the connection
    显示器响应超时	Display response timed out
    显示器通信繁忙	Display communication is busy
    修改未确认，请重新检测	Change not confirmed; detect again
    尚未检测	Not yet detected
    亮度	Brightness
    对比度	Contrast
    音量	Volume
    显示链路正在恢复…	Display connection is recovering…
    """#
}

extension Translations {
  static let applicationManagementEnglish = #"""
    应用分身	App Clones
    应用分身风险提醒	App Clone Risks
    了解风险并开启	Acknowledge Risks and Enable
    搜索应用分身	Search app clones
    新建分身	New Clone
    飞书	Feishu
    企业微信	WeCom
    网易云音乐	NetEase Cloud Music
    Telegram（原生 Swift）	Telegram (Native Swift)
    分身名称	Clone Name
    未运行	Not Running
    更新分身	Update Clone
    代理设置	Proxy Settings
    代理地址	Proxy Address
    请输入 HTTP、HTTPS 或 SOCKS5 代理地址和端口。	Enter an HTTP, HTTPS, or SOCKS5 proxy address and port.
    请更新分身后再配置代理。	Update the clone before configuring its proxy.
    已保存的代理地址无效，请重新设置。	The saved proxy address is invalid. Configure it again.
    退出并重新打开分身后生效。	Quit and reopen the clone to apply the change.
    显示分身资料	Show Clone Data
    分身操作	Clone Actions
    {} 个分身	{} clones
    暂无应用分身	No App Clones
    没有匹配的分身	No Matching Clones
    正在创建分身	Creating Clone
    正在更新	Updating
    正在打开	Opening
    正在移除	Removing
    找不到受支持的原应用	No supported source app found
    无法验证原应用的发布者或签名。	The source app’s publisher or signature could not be verified.
    请先退出分身	Quit the clone first
    另一个分身正在构建，请稍后重试。	Another clone is being built. Try again later.
    分身名称过长，请缩短后重试。	The clone name is too long. Shorten it and try again.
    分身操作失败。请检查 Xcode 命令行工具。	The clone operation failed. Check the Xcode Command Line Tools.
    部分分身会重新签名并移除原沙盒。分身应用仍可能访问当前用户的资料。	Some clones are re-signed without their original sandbox. Cloned apps may still access the current user’s data.
    仅移除应用	Remove App Only
    连同资料移到废纸篓	Move App and Data to Trash
    仅移除应用会保留分身资料，也可以将应用和资料一起移到废纸篓。	Removing only the app keeps the clone’s data. You can also move both to the Trash.
    权限不足，无法完成卸载	Insufficient permissions to finish uninstalling
    请在访达中移到废纸篓，按提示输入管理员密码。	Move the item to the Trash in Finder and enter an administrator password if prompted.
    打开访达	Open Finder
    正在核对应用身份…	Checking app identity…
    正在核对其他安装副本…	Checking other installations…
    正在统计大小（{} / {}）…	Measuring size ({} / {})…
    待统计	Pending
    检查 App Store 更新	Check for App Store updates
    在 App Store 更新	Update in App Store
    无法打开 App Store，请手动打开后更新	Could not open the App Store. Open it manually to update.
    刷新本地清单	Refresh local inventory
    检查 Homebrew 更新	Check for Homebrew updates
    安装日期	Installed
    描述	Description
    手动安装	Manually installed
    依赖	Dependency
    未知	Unknown
    名称	Name
    来源	Source
    最新版本	Latest Version
    正在运行	Running
    打开	Open
    Homebrew 操作尚未完成	Homebrew Operation Is Still in Progress
    已计量 {}	Measured {}
    无法识别 Homebrew 来源，由 Homebrew 安装的应用请在终端卸载	Couldn't identify Homebrew sources. Uninstall apps installed by Homebrew in Terminal.
    Homebrew 操作超过 1 小时仍未结束，请在终端核对其状态	The Homebrew operation has been running for over an hour. Check its status in Terminal.
    等待完成	Wait
    仍然退出	Quit Anyway
    合计	Total
    退出后，已启动的 Homebrew 命令可能继续在后台运行；尚未启动的操作不会执行，请稍后在终端核对状态。	After quitting, Homebrew commands that have already started may keep running in the background. Operations that haven't started won't run. Check their status in Terminal later.
    Apple 芯片	Apple Silicon
    iPhone 与 iPad	iPhone and iPad
    上次打开	Last Opened
    了解 Homebrew	About Homebrew
    卸载“{}”？	Uninstall “{}”?
    卸载…	Uninstall…
    在 Finder 中显示	Show in Finder
    大小	Size
    尚未安装 Homebrew	Homebrew Is Not Installed
    安装 Homebrew 后，可在这里管理 Formula 与 Cask。	Manage formulae and casks here after installing Homebrew.
    已固定版本	Pinned
    应用类型	Application Type
    搜索应用或软件包	Search apps or packages
    无法读取应用列表，请重新扫描	Could not read the application list. Scan again.
    更新“{}”？	Update “{}”?
    更新软件包	Update Package
    更新软件包…	Update Package…
    更新	Update
    更新中…	Updating…
    有可用更新	Update Available
    正在卸载软件包…	Uninstalling package…
    正在更新软件包…	Updating package…
    浏览应用信息，管理 Homebrew，并预览卸载残留。	Browse app information, manage Homebrew, and review uninstall leftovers.
    将通过 Homebrew 从电脑中卸载此项目。	Homebrew will uninstall this item from your Mac.
    Homebrew 会更新所选项目及必要的依赖。	Homebrew will update the selected item and any required dependencies.
    Homebrew 操作失败，请在终端检查后重试	Homebrew operation failed. Check in Terminal and try again.
    已更新“{}”	Updated “{}”
    已卸载“{}”	Uninstalled “{}”
    “{}”的更新命令已完成，但未检测到新版本	The update command for “{}” completed, but no new version was detected.
    “{}”的卸载命令已完成，但仍在安装清单中	The uninstall command for “{}” completed, but it is still listed as installed.
    “{}”的命令已完成，暂时无法核实结果，请刷新后检查	The command for “{}” completed, but the result could not be verified. Refresh to check.
    暂时无法读取清单	Inventory temporarily unavailable
    尚未安装软件包	No packages installed
    没有可用更新	No updates available
    当前清单中没有需要更新的软件包，可点击“检查更新”刷新。	No packages in the current inventory need updating. Click “Check for Updates” to refresh.
    没有匹配的软件包	No matching packages
    尝试选择其他筛选条件。	Try selecting a different filter.
    没有找到应用	No apps found
    筛选	Filter
    通用架构	Universal
    """#
}

extension Translations {
  static let trioEnglish = #"""
    电池图标	Battery Icon
    显示顶部内容	Show Top Content
    电源状态显示	Power Status Display
    始终显示电量	Always Show Battery Level
    充电时显示闪电，其余显示电量	Show Bolt While Charging, Otherwise Battery Level
    充电时显示闪电，接电时显示插头	Show Bolt While Charging, Plug on External Power
    电量数字与符号大小	Battery Number and Symbol Size
    网络图标	Network Icon
    蓝牙图标	Bluetooth Icon
    Wi-Fi 图标大小	Wi-Fi Icon Size
    临时连接使用 Wi-Fi 图标	Use Wi-Fi Icon for Ad Hoc Connections
    互联网共享使用 Wi-Fi 图标	Use Wi-Fi Icon for Internet Sharing
    蓝牙设备替换网络图标	Replace Network Icon with Bluetooth Device
    替换图标使用的设备	Device for Replacement Icon
    仅改变图标，音量仍跟随当前输出；指定设备断开后显示网络图标。	Only changes the icon. Volume follows the current output; the network icon returns when the selected device disconnects.
    自动跟随音频输出	Follow Audio Output Automatically
    所选设备不可用	Selected Device Unavailable
    蓝牙图标大小	Bluetooth Icon Size
    自由搭配三合一图标，点击查看状态总览	Customize a three-in-one icon; click for the status overview
    三合一内容	Three-in-One Content
    外环与顶部	Outer Ring and Top
    中部	Center
    底部	Bottom
    图标外观	Icon Appearance
    顶部显示数值	Show Value at Top
    外环状态颜色	Ring Status Colors
    接通电源时显示数值	Show Value When Plugged In
    底部样式	Bottom Style
    圆点	Dots
    圆弧	Arc
    连接与音频	Connection and Audio
    蓝牙音频替换网络图标	Replace Network Icon with Bluetooth Audio
    网络异常时优先显示网络	Prioritize Network Issues
    有线连接使用 Wi-Fi 图标	Use Wi-Fi Icon for Ethernet
    个人热点使用 Wi-Fi 图标	Use Wi-Fi Icon for Personal Hotspot
    蓝牙播放时使用蓝色	Use Blue During Bluetooth Playback
    额度来源	Quota Source
    自动选择	Automatic Selection
    Wi-Fi 信号：{} 格	Wi-Fi signal: {} bars
    Wi-Fi 已开启，未连接	Wi-Fi On, Not Connected
    Wi-Fi 已关闭	Wi-Fi Off
    Wi-Fi 不可用	Wi-Fi Unavailable
    无可用网络路由	No Available Network Route
    有线连接	Ethernet Connection
    个人热点	Personal Hotspot
    临时连接	Ad Hoc Connection
    互联网共享	Internet Sharing
    已连接电源，未充电	Plugged In, Not Charging
    防止休眠	Keep Awake
    静音	Muted
    """#
}
