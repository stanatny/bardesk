# HANDOFF.md — 当前交接快照

更新：2026-12-08（第二版）

## 当前阶段

需求与交互设计 v0.2。六项原始问题已关闭，剩余 Q7–Q10 待确认。未开始开发。

## 当前目标

让用户确认两套布局的指标清单（Q7）、背景风格（Q8）、视频背景阶段（Q9）、HF token 来源（Q10），然后冻结 v1.0，进入技术实施方案与 MVP。

## 主路线

macOS 原生应用：SwiftUI 默认桌面（紧凑/常规两套布局，以屏高为基准单位）+ AppKit 置顶窗口（`.floating` + `.canJoinAllSpaces + .fullScreenAuxiliary`）+ DisplayProfileStore 适配档 + MetricsService 1 s 轮询 + Carbon 热键。详见 `docs/02` §3。

## 本机环境（仅本机参考）

- 工作目录：`~/Developer/GitHub/bardesk`
- Apple M4 Max，macOS 27.2.1；ZeroMOD 1920×480 @1x，Rotation 90
- 本机无 `HF_TOKEN`、无 `huggingface_hub`；背景图待 token

## 默认下一步

1. 收到 Q7–Q10 回复 → 更新 `docs/01` 至 v1.0
2. 创建 `stanatny/bardesk`（public，MIT）并提交文档
3. 技术实施方案 → T1/T3/T8 验证 → MVP 开发

## 阻塞项

无技术阻塞。出图阻塞于 HF token（Q10），不阻塞开发。
