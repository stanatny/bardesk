# HANDOFF.md — 当前交接快照

更新：2026-12-08

**本轮交接**：单硕已确认双皮肤、B 搭配背景和网络状态方案。开发以[本期定稿](docs/视觉设计方案-v2.md)为准。OpenCode 独立实现，在原话题向单硕交付运行结果及截图。当前尚待正式交付。

以下为 M0 阶段交接存档。

## 当前阶段

需求与交互设计 **v1.0 已冻结**，视觉 v2（双皮肤 A 刻度台 / B 点阵刻度 + 网络状态格）已实现。开发分支 `dev`（贴屏置顶窗口 / 实时指标 / ⌥Esc 回桌键 / 紧凑+常规布局 / 偏好面板），代码待用户 review 后提交。全部原始问题已关闭；HF 链路已打通，背景候选与设计图已产出；剩余 Q11–Q13（内置背景清单、动效层、GPU/电池阶段）。飞书文档版：https://bytedance.larkoffice.com/docx/JiaVdWcY2orRaaxD3EecEpIJnyd。未开始开发。

## 当前目标

用户 review M0 代码并提交到 dev；解锁后做 T1 与热键手测；继续 M1（开机启动、多屏切换打磨、缩放验证 T8）。

## 主路线

设计依据：`docs/视觉设计方案-v1.md`（第一版设计方案，开发以此为准）。

macOS 原生应用：SwiftUI 默认桌面（紧凑/常规两套布局，以屏高为基准单位）+ AppKit 置顶窗口（`.floating` + `.canJoinAllSpaces + .fullScreenAuxiliary`）+ DisplayProfileStore 适配档 + MetricsService 1 s 轮询 + Carbon 热键。详见 `docs/技术调研底稿.md` §3。

## 本机环境（仅本机参考）

- 工作目录：`~/Developer/GitHub/bardesk`
- Apple M4 Max，macOS 27.2.1；ZeroMOD 1920×480 @1x，Rotation 90
- HF token 已就位（`~/.cache/huggingface/token`）；出图用 `uv run --with huggingface_hub --with pillow python tools/gen_backgrounds.py`

## 默认下一步

1. 技术实施方案（docs/03）
2. T1 / T3 / T8 验证
3. MVP 开发

## 阻塞项

无。
