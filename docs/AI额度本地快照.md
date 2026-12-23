# AI 额度的本地快照

已有定时任务或自建采集器时，可以让它写出一份 JSON。选用「本地快照」的来源只读取这份文件，由采集器负责查询服务和更新数据。同一块屏幕上的其他来源可以单独使用直连。

1. 将 UTF-8 快照保存为 `~/Library/Application Support/bardesk/usage.json`。文件须为当前用户所有的普通文件，不可使用符号链接，大小不超过 1 MiB，组和其他用户不能有写权限。建议将权限设为 `600`，先在同目录写好临时文件再原子替换。
2. 打开「设置 → 组件布局 → AI 额度 → 配置」，在「选择来源」中勾选要看的服务。点「完成」，在该来源的连接页选「本地快照」并测试。确认能读到该来源后，返回选择周期，保存并启用。其他连接方式见[AI 额度表盘](AI额度表盘.md)。
3. 默认每 15 分钟重新读取一次，可选 5、15、30 或 60 分钟。保存后也可点「立即刷新」。重新读取不会更新采集时间。读数超过两次刷新间隔或已过重置时刻时，表盘会提示数据过期。公共屏幕可开启「在本屏隐藏金额」。

文件只需要额度、时间和状态。请勿写入密钥、登录凭据、账号标识或原始响应。

## 示例

以下是虚构的历史数据，直接加载会触发过期提示。实际使用时填写真实采集时间和服务返回的重置时间，未订阅的服务可整项删除。7 个服务对应 8 个可选表盘，Antigravity 的两组模型可以单独选择。

```json
{
  "schema_version": 1,
  "fetched_at": "2026-01-01T10:00:00+08:00",
  "accounts": {
    "codex": {
      "ok": true,
      "fetched_at": "2026-01-01T09:59:58+08:00",
      "buckets": [{
        "limit_id": "codex",
        "primary": {"window_minutes": 10080, "remaining_percent": 61, "resets_at_local": "2026-01-06T11:00:00+08:00"}
      }]
    },
    "kimi": {
      "ok": true,
      "windows": [
        {"window_minutes": 300, "remaining_percent": 37, "resets_at_local": "2026-01-01T13:30:00+08:00"},
        {"window_minutes": 10080, "remaining_percent": 75, "resets_at_local": "2026-01-04T15:30:00+08:00"}
      ]
    },
    "antigravity": {
      "ok": true,
      "quota_buckets": [
        {"group": "Gemini Models", "window_minutes": 300, "remaining_percent": 80, "resets_at_local": "2026-01-01T14:00:00+08:00"},
        {"group": "Claude and GPT models", "window_minutes": 10080, "remaining_percent": 100, "reset_state": "untriggered"}
      ]
    },
    "zhipu": {
      "ok": true,
      "quota_limits": [
        {"type": "CREDIT_LIMIT", "window": "five_hours", "remaining_percent": 83, "resets_at_local": "2026-01-01T11:50:00+08:00"},
        {"type": "CREDIT_LIMIT", "window": "weekly", "remaining_percent": 43, "resets_at_local": "2026-01-05T10:10:00+08:00"}
      ]
    },
    "deepseek": {
      "ok": true,
      "is_available": true,
      "balances": [{"currency": "CNY", "total_balance": "23.45", "topped_up_balance": "20.00", "granted_balance": "3.45"}]
    },
    "openrouter": {
      "ok": true,
      "free_model_daily_requests": {"remaining": 18, "limit": 50, "resets_at_local": "2026-01-02T00:00:00Z"}
    },
    "huggingface": {
      "ok": true,
      "zero_gpu": {"remaining_seconds": 180, "base_seconds": 180, "resets_at_local": null}
    }
  }
}
```

## 字段约定

- 顶层的 `schema_version` 固定为数字 1，`accounts` 是对象。时间为带时区的 ISO 8601 字符串。每个服务可用自己的 `fetched_at` 覆盖顶层时间，混合新旧读数时应分别填写。
- 各服务用布尔值 `ok` 标记成功。失败时写 `false`，其他成功来源仍可显示。Kimi 部分成功时可同时传 `"ok": false, "partial": true`，保留有效窗口。缺少某个周期时可省略该周期。余额和重置时间未知时用 `null`，不要用 0 代替。
- `remaining_percent` 是 **剩余** 百分比，取 0 到 100 的数字。每个周期独立提供 `resets_at_local`，缺失时显示未知。Antigravity 可用 `reset_state: "untriggered"` 标记未触发。
- Codex、Kimi Code 和 Antigravity 用 `window_minutes` 区分 5 小时（300）和一周（10080）。Codex 的 `primary` 和 `secondary` 均按分钟数判断。GLM 仅识别 `TOKENS_LIMIT` 或 `CREDIT_LIMIT` 下的 `five_hours` 和 `weekly`，按近似值展示。
- DeepSeek 金额使用十进制字符串。必填总余额，可选充值、赠送余额和可用状态。只展示首条有效的 CNY 或 USD 余额，不合并币种。
- OpenRouter 只读每日免费请求次数，Hugging Face 只读 ZeroGPU 秒数，两者的剩余量均须介于 0 和上限之间。ZeroGPU 满额且重置时间显式为 `null` 时显示未触发。
- 其他服务名和额外字段会被忽略。本版不展示月度窗口、重置券、额外 Credits 或 OpenAI API 余额。
