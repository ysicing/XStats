// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

extension Translations {
  static let webDAVEnglish = #"""
    请输入有效的 HTTPS WebDAV 目录地址，不要包含账号、查询参数或片段	Enter a valid HTTPS WebDAV directory URL without credentials, query parameters or fragments
    请输入 WebDAV 用户名，不能包含冒号或控制字符	Enter a WebDAV username without colons or control characters
    请输入 WebDAV 密码或应用专用密码	Enter your WebDAV password or app password
    请先保存 WebDAV 配置	Save your WebDAV configuration first
    WebDAV 认证失败，请检查用户名和密码	WebDAV authentication failed. Check your username and password
    WebDAV 拒绝访问，请检查目录读写权限	WebDAV access denied. Check the directory's read and write permissions
    远端尚无设置文件，请先上传本机设置	No remote settings file exists yet. Upload local settings first
    WebDAV 目录不存在，请先在服务器上创建该目录	The WebDAV directory does not exist. Create it on the server first
    远端文件已锁定，请稍后重试	The remote file is locked. Try again later
    WebDAV 存储空间不足	WebDAV storage is full
    WebDAV 地址发生重定向，请填写最终目录地址	The WebDAV address redirects. Enter the final directory URL
    设置文件超过 1 MB，已停止同步	The settings file exceeds 1 MB. Sync stopped
    远端文件不是有效的 XStats 设置备份，本机设置未更改	The remote file is not a valid XStats settings backup. Local settings are unchanged
    设置备份版本不受支持，请先更新 XStats	This backup version is not supported. Update XStats first
    无法连接 WebDAV，请检查网络、地址和 HTTPS 证书	Cannot connect to WebDAV. Check the network, URL and HTTPS certificate
    WebDAV 返回错误：{}	WebDAV returned an error: {}
    WebDAV 目录地址	WebDAV directory URL
    用户名	Username
    密码或应用专用密码	Password or app password
    密码仅保存在这台 Mac 的钥匙串中	The password is stored only in this Mac's Keychain
    保存配置	Save Configuration
    设置同步	Settings Sync
    下载并应用	Download and Apply
    将应用 {} 保存的设置，覆盖本机对应偏好。	Apply settings saved at {}, overwriting the corresponding local preferences.
    """#
}
