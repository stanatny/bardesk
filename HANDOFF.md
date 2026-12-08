# HANDOFF.md — 当前交接快照

更新：2026-12-08（第三版）

## 当前阶段

需求与交互设计 v0.7（视觉定稿 E · Device）。全部原始问题已关闭；HF 链路已打通，背景候选与设计图已产出；剩余 Q11–Q13（内置背景清单、动效层、GPU/电池阶段）。飞书文档版：https://bytedance.larkoffice.com/docx/Q1BJdOGVXorpR0xnBPLc54S1nTb。未开始开发。

## 当前目标

让用户在飞书文档中验收设计图并选择背景主题（Q11–Q13），然后冻结 v1.0，进入技术实施方案与 MVP。

## 主路线

macOS 原生应用：SwiftUI 默认桌面（紧凑/常规两套布局，以屏高为基准单位）+ AppKit 置顶窗口（`.floating` + `.canJoinAllSpaces + .fullScreenAuxiliary`）+ DisplayProfileStore 适配档 + MetricsService 1 s 轮询 + Carbon 热键。详见 `docs/02` §3。

## 本机环境（仅本机参考）

- 工作目录：`~/Developer/GitHub/bardesk`
- Apple M4 Max，macOS 27.2.1；ZeroMOD 1920×480 @1x，Rotation 90
- HF token 已就位（`~/.cache/huggingface/token`）；出图用 `uv run --with huggingface_hub --with pillow python tools/gen_backgrounds.py`

## 默认下一步

1. 收到 Q11–Q13 回复 → 更新 `docs/01` 至 v1.0
2. 技术实施方案 → T1/T3/T8 验证 → MVP 开发

## 阻塞项

无。
