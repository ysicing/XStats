// SPDX-License-Identifier: AGPL-3.0-or-later

extension Translations {
  static let appActivityEnglish = #"""
    应用活动	App Activity
    记录应用活动	Record App Activity
    应用活动记录已关闭	App Activity recording is off
    应用活动尚未保存	Unsaved App Activity
    仍然退出会丢失尚未写入本机的活动记录。	If you quit now, any activity records that haven’t been saved on this Mac will be lost.
    无法读取活动记录	Unable to read activity records
    正在读取活动记录	Loading activity records
    此时段无活动记录	No activity in this period
    设备	Device
    所有设备	All Devices
    设备 {}	Device {}
    本机（{}）	This Mac ({})
    存储设置	Storage Settings
    启用记录后默认同步到 iCloud 云盘。你可以先更改存储位置。	Recording syncs to iCloud Drive by default. You can choose a different storage location first.
    存储位置	Storage Location
    Google Drive 共享文件夹	Google Drive Shared Folder
    仅保存在本机	Store Only on This Mac
    共享文件夹	Shared Folder
    选择文件夹	Choose Folder
    立即同步	Sync Now
    暂时无法访问 iCloud 云盘，请在系统设置中确认已开启“同步此 Mac”。	iCloud Drive is unavailable. Check that “Sync this Mac” is on in System Settings.
    已请求下载同步文件，请稍后重试。	A download has been requested for the sync files. Try again later.
    已请求下载同步文件，XStats 会自动重试。	A download has been requested for the sync files. XStats will retry automatically.
    正在等待 iCloud 钥匙串同步活动密钥	Waiting for iCloud Keychain to sync the activity key
    活动同步失败，将自动重试	Activity sync failed. It will retry automatically.
    本轮同步完成	Sync complete
    无法保存同步配置	Unable to save sync settings
    无法打开共享文件夹	Unable to open the shared folder
    同步恢复密钥	Sync Recovery Key
    查看恢复密钥	View Recovery Key
    导入恢复密钥	Import Recovery Key
    在其他 Mac 导入同一密钥，即可读取加密的活动记录。请妥善保存。	Import this key on your other Macs to read the encrypted activity records. Keep it somewhere safe.
    恢复密钥格式无效	Invalid recovery key format
    无法读取或保存活动密钥，请检查钥匙串	Could not read or save the activity key. Check your Keychain.
    这台 Mac 的同步密钥已切换，但未能更新 iCloud 钥匙串。其他 Mac 需手动导入同一恢复密钥。	The sync key on this Mac has changed, but iCloud Keychain could not be updated. Manually import the same recovery key on your other Macs.
    无法验证同步数据，请核对恢复密钥和同步位置。	Could not verify the sync data. Check the recovery key and sync location.
    替换这台 Mac 的同步密钥？	Replace the sync key on this Mac?
    请先保存原恢复密钥，以便日后读取使用原密钥加密的云端记录。	Save the original recovery key first so you can still read cloud records encrypted with it.
    替换密钥	Replace Key
    HTTP 仅限内网或 Tailscale，WebDAV 登录凭据会通过 HTTP 发送。	HTTP is allowed only on internal or Tailscale networks. WebDAV sign-in credentials will be sent over HTTP.
    请输入有效的 WebDAV 目录地址。HTTP 仅支持私有局域网或 Tailscale，不允许账号、查询参数或片段。	Enter a valid WebDAV directory URL without credentials, query parameters or fragments. HTTP is allowed only on private local networks or Tailscale.
    统计周期	Time Range
    日	Day
    周	Week
    月	Month
    上一时段	Previous Period
    下一时段	Next Period
    应用排行	Top Apps
    分类排行	Top Categories
    活跃时长	Active Time
    活跃时长（设备累计）	Active Time (Device Total)
    各设备的活跃分钟分别计算后相加	Active minutes are counted on each device and added together
    活动时段	Activity Sessions
    昨天	Yesterday
    前天	2 days ago
    大前天	3 days ago
    回到今天	Back to Today
    回到本周	Back to This Week
    回到本月	Back to This Month
    返回周视图	Back to Week
    返回月视图	Back to Month
    设备累计	Device Total
    每小时活动	Hourly Activity
    每日活动	Daily Activity
    查看当天	View Day
    最常用应用	Most Used Apps
    分类占比	Category Breakdown
    编程	Programming
    办公	Office
    设计	Design
    学习	Learning
    音乐与视频	Music and Video
    系统工具	System Utilities
    待分类	Uncategorized
    未细分	Unspecified
    查看全部应用	View All Apps
    工作	Work
    娱乐	Entertainment
    沟通	Communication
    浏览	Browsing
    应用分类	App Category
    自动分类	Automatic Category
    本机活动保留期	Local Activity Retention
    永久保留	Keep Forever
    90 天	90 days
    缩短保留期会删除本机的过期记录，云端副本继续保留。	Shortening retention deletes expired records from this Mac. Cloud copies are retained.
    云端活动保留期	Cloud Activity Retention
    缩短云端活动保留期？	Shorten cloud activity retention?
    确认并同步	Confirm and Sync
    同步时会删除此空间内所有设备已上传的过期记录。使用此空间的 Mac 需要升级 XStats。	Sync will delete expired records uploaded by all devices in this space. Macs using this space need to update XStats.
    同步时会删除此空间内所有设备已上传的过期记录。	Sync will delete expired records uploaded by all devices in this space.
    云端保留期已变化，请同步后重试。	Cloud retention has changed. Sync and try again.
    此 WebDAV 服务不支持安全清理所需的条件写入和删除。	This WebDAV server does not support the conditional writes and deletes needed for safe cleanup.
    云端保留期同步未完成。	Cloud retention sync did not finish.
    导出报表	Export Report
    导出为 Markdown	Export as Markdown
    导出为 CSV	Export as CSV
    无法导出活动报表	Unable to export the activity report
    活动报表	Activity Report
    总活跃时长	Total Active Time
    分类汇总	Category Summary
    活跃时长（秒）	Active Time (seconds)
    """#
}
