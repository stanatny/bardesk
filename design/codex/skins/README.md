# 双皮肤定稿参考图

单硕已确认 B 搭配背景和本期网络状态设计。开发和验收以[第二版定稿](../../../docs/视觉设计方案-v2.md)为准。

A「刻度台」和 B「点阵刻度」都覆盖长条、常规两种布局。可行性原型生成了以下静态图，使用相同样例数据。皮肤与背景分开选择，沿用每块屏幕的背景偏好。B 使用暗底和低对比背景，三种搭配供选。

| 布局 | 对照图 |
| --- | --- |
| B · 长条 1920×480 | [素色](matrix-compact-solid.png) · [极光](matrix-compact-aurora.png) · [星云](matrix-compact-nebula.png) |
| B · 常规 1728×1117 | [星云](matrix-regular-nebula.png) |
| A · 两种布局 | [长条](dial-compact-nebula.png) · [常规](dial-regular-nebula.png) |
| Network · 状态样例 | [Wi-Fi、有线与断开](network-states.png) |

网络格保留图标和当前连接状态。Wi-Fi、有线、未连接、正在检测及等待连接均可由系统路径事件驱动。该状态说明系统是否有可用路径，无法保证具体网站可访问。断开时图形和文案同时变化。取数范围见[网络复测](../network-evidence.md)。

星云背景、每秒更新，在独立可见的原生验证窗口中，长条屏短测平均 CPU 为 A 0.67%、B 0.43%，footprint 分别为 27.1、27.9 MB；主屏平均 CPU 为 A 0.65%、B 0.73%，footprint 分别为 37.8、37.2 MB。取样分别为 6 秒和 20 秒，属于可行性验证。原型图用于对照。OpenCode 将独立开发，并用自己的运行截图交付。
