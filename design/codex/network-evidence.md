# 为什么 Wi‑Fi 有下载，bardesk 的下行仍显示「—」

在这台 M4 Max（macOS 27.2.1，26B131）上连续做了两次 1 MiB HTTPS 下载。两次都能读到测试连接的接收字节，Wi‑Fi 接口的接收计数两次都没有增长。对普通权限、每秒刷新的 bardesk，当前已验证的采集路径不足以给出可靠的全机实时外网下行。

## 受控下载

2026-12-08 22:43:16（UTC+8）起，从公共 npm registry 获取同一归档的头 1,048,576 字节。服务端返回 HTTP 206 和正确的字节范围，客户端计数后丢弃响应体。按测试连接的实际对端查询路由，出接口为 en0。默认 IPv4 路由同样显示 en0。没有改代理、路由或系统设置。

| 观测对象 | 下载前 2.024 s | 下载窗口 2.147 s | 下载后 2.042 s |
| --- | ---: | ---: | ---: |
| IFMIB en0 接收 / 发送增量（B） | 0 / 124,912 | **0 / 152,826** | 0 / 39,234 |
| 路由接口列表 en0 接收 / 发送增量（B） | 0 / 124,928 | **0 / 152,576** | 0 / 39,936 |
| IFMIB lo0 接收增量（B） | 18,276 | 2,943 | 748 |
| 各 utun 接口接收增量（B） | 0 | 0 | 0 |

- **单连接正对照。** 同一个 socket 由系统的 `getsockopt(TCP_CONNECTION_INFO)` 报告累计 RX。TLS 握手后为 2,916 B，在程序读到一半响应体时为 941,320 B，读完时为 1,055,023 B。握手后增量为 **1,052,107 B**，包括应用正文之外的协议字节。内核可预先接收，采样时其读数可以大于应用当时读出的正文。
- **两个接口入口。** 表中的 IFMIB 通过 `PF_LINK / IFMIB_IFDATA / IFDATA_GENERAL` 读取，路由列表通过 `PF_ROUTE / NET_RT_IFLIST2 / RTM_IFINFO2` 读取；两者都直接取 64 位的接口字段。它们可能共享底层计数，单连接接收量才是独立对照。表中的发送增量包含同一时间其他进程的流量。
- **已复测。** 前一次测试始于 22:40:08，HTTP 206 正文同为 1,048,576 B。2.396 s 窗口内，socket RX 增量 1,052,127 B，IFMIB en0 接收增量 0 B、发送增量 221,615 B，lo0 接收增量 2,085 B。
- **适用范围。** 观察到 en0 漏报、环回与隧道增量不足以解释该下载。现有证据无法定位是驱动遗漏、系统导出口径还是该网络环境的其他原因，也不足以识别某个出口提供者。其他网卡、机器或系统版本需各自验证。

## 其他来源

本机 `net.inet.tcp.stats` 的返回长度与 SDK 的 `struct tcpstat` 一致（912 B），普通用户三次按秒采样得到的 `tcps_rcvbyte` 和 `tcps_sndbyte` 均为零。此时 `net.inet.tcp.disable_access_to_stats=1`。单连接 `TCP_CONNECTION_INFO` 能读到自己持有的 socket，无法直接计量浏览器和其他进程。

本机签名查询显示系统自带的 nettop 有 `com.apple.private.network.statistics` 权利。Skywalk 的 `skywalkctl netstat` 在普通权限下提示需要 root。Apple XNU 的公开版本中，接口级 `nstat_ifnet_counts` 仍使用接口的 `if_ibytes`；换用此入口还缺少修复本机计数的证据。前期交接所记的 nettop 147% CPU 来自上轮实测，本轮未重测。 [XNU 的 nstat 实现](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/net/ntstat.c)

## Network 格子的三个可用方案

| 显示 | 数据来源与成本 | 适用边界 |
| --- | --- | --- |
| **首选：路径状态 + 实测上行**。显示「Wi‑Fi 已连接」、上行速率与波形；为下行保留「—」。 | `NWPathMonitor` 接收状态变化，本机得到 satisfied、Wi‑Fi；每秒读取当前接口的 64 位 IFMIB 发送量，用两次单调时钟采样间隔算速率。接口改换或计数回退时重建基线。无需主动联网测试。 | 保留现有上下行阅读习惯。路径状态描述系统可用路径，不能保证特定网站可达。 |
| **Wi‑Fi 链路质量**。显示信号强度，可在详情并列展示噪声和协商发送速率。 | `CoreWLAN / CWInterface` 的三项 getter 本机读到 −53 dBm、−99 dBm、286 Mb/s，合计一次约 4.69 ms 墙钟时间。建议 5–10 秒采一次。 | 适用于 Wi‑Fi；明确标「链路速率」，反映无线链路的 PHY 速率。切到有线时回到路径状态。 |
| **TCP 套接字数量趋势**。用一条趋势线表示本机 TCP 对象数。 | `sysctlbyname("net.inet.tcp.pcbcount")`，本机三个读数 296、304、305。进程内连续读 10,000 次，平均 1.33 µs/次；实际界面可每 2–5 秒读一次。 | 数量含监听、关闭中的对象及本地通信，标签用「TCP 套接字」，不能解释为已建立的外部连接数。 |

调用耗时只覆盖对应 API；App 整体空闲 CPU、footprint 仍需在实现后按仓库标准实测。 [NWPathMonitor](https://developer.apple.com/documentation/network/nwpathmonitor) · [CWInterface](https://developer.apple.com/documentation/corewlan/cwinterface)

## 复现

在 macOS 上从仓库根目录运行。需要 Command Line Tools、Python 3 和 HTTPS 网络访问。每次读取 1 MiB 正文；临时编译产物写入忽略目录 `.build/network-audit/`，程序只打印计数、HTTP 状态、时间和接口名。

```sh
python3 design/codex/network_check.py
```

[采样与下载脚本](network_check.py) · [Darwin 原生计数探针](network_probe.c)
