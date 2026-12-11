// SPDX-License-Identifier: AGPL-3.0-or-later

import Darwin

// mach_host_self() 每次调用都会增加发送权引用，常驻采样器在进程内共享一次获取的端口。
let metricsHostPort: mach_port_t = mach_host_self()
