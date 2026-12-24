# AI 额度表盘

每页只显示一个来源。选了五个来源就有五页，换成一格或两格，页码和顺序都不变。同一服务按模型组分别计费时，可以单独选择模型组。

![Kimi Code 同页显示 5 小时、月度总额和月度代码的剩余比例，图中为示例数据](assets/ai-usage/kimi-monthly.png)

图中使用示例数据。左表显示 5 小时剩余 38%，右表显示月度总额剩余 57%，右表下方的 72% 是月度代码剩余比例。两个月度读数不能相加。它们在同一时刻重置时只显示一次时间，重置时刻不同时分别标注。

从 Alpha.4 起，Kimi Code 默认选择「全部额度」。也可以单看「5 小时」或选择「月度总额和代码」。浮屏只显示账号实际返回的窗口。旧配置若选了「周额度」，在账号未提供周额度时自动显示全部可用读数，保留原偏好。

## Alpha.5 新增来源

![六个额度页示例。第一行是火山方舟、Copilot 和小米 MiMo，第二行是 Moonshot、Z.ai 和腾讯云，均为模拟数据](assets/ai-usage/quota-providers.png)

选择器可按名称、别名、命令和站点搜索。试试「豆包」「混元」「GLM 国际」或「Kimi」。同一家服务的个人套餐、API 账户和不同站点可以分别添加。当前共有 25 个可连接来源，包括不同站点和模型组。图中将六页并排展示，实际轮播时每页只有一个来源。

**通过本机工具连接**

| 服务 | 连接方法 | 读数 |
| --- | --- | --- |
| [GitHub Copilot](https://docs.github.com/en/copilot/how-tos/copilot-sdk/features/usage-and-billing#account-quota-and-premium-interactions) | 使用支持额度查询的 GitHub Copilot CLI，执行 `copilot login` | 个人 Premium 月度剩余和可用的重置时间。SDK 查询接口仍处于实验阶段，不创建对话。 |
| [火山方舟](https://github.com/volcengine/ark-cli/blob/main/skills/arkcli-usage/references/arkcli-usage-plan.md) | 安装支持 `usage plan` 的 arkcli，登录后选择 Coding Plan 或 Agent Plan | 所选个人套餐返回的 5 小时、周和月额度。可同页显示，或只看一个周期。 |
| [腾讯云 TokenHub](https://cloud.tencent.com/document/api/1823/140967) | 配好 [tccli 默认配置](https://cloud.tencent.com/document/product/440/34012)，使用有个人套餐详情查询权限的账号及支持的地域。选择通用或混元。 | 整个套餐的剩余比例。只显示更新时间，当前周期截止日与套餐到期日都不能当成总额重置时刻。 |

**通过密钥连接**

| 服务 | 需要填写 | 读数 |
| --- | --- | --- |
| [Z.ai 国际站](https://github.com/zai-org/ZCode/blob/main/docs/coding-plan-quota-remaining-api.md) | 国际站 GLM Coding Plan 密钥，与国内智谱分开 | 5 小时和周额度，按返回的已用比例换算 |
| [小米 MiMo Token Plan](https://mimo.mi.com/docs/zh-CN/api/asset/credits-get) | 中国站个人套餐密钥（tp-） | 本期剩余积分、总额和周期结束时间，周期可能超过一个月 |
| [小米 MiMo API](https://mimo.mi.com/docs/zh-CN/api/asset/balance-get) | 普通 API 密钥（sk-） | 含可用授信、扣除冻结资金后的可用余额 |
| Moonshot [中国站](https://platform.kimi.com/docs/api/balance)和[国际站](https://platform.kimi.ai/docs/api/balance) | 对应站点的 API 密钥，独立于 Kimi Code 订阅 | 人民币或美元余额，双格可查看现金和代金券 |
| [OpenRouter 密钥预算](https://openrouter.ai/docs/api_reference/limits) | 已设置消费上限的普通 API 密钥 | 只看该密钥剩余预算和服务提供的重置时间，与每日免费次数、工作区上限或账户余额分开 |
| [Vercel AI Gateway](https://vercel.com/docs/ai-gateway/observability-and-spend/usage) | AI Gateway 密钥 | 团队美元余额，不含 Token Pass |
| [Tavily](https://docs.tavily.com/documentation/api-reference/endpoint/usage) | Tavily API 密钥 | 账户套餐剩余积分，不含按量付费 |
| [ElevenLabs](https://elevenlabs.io/docs/api-reference/user/subscription/get) | 有用户读取权限的 API 密钥 | 本期剩余字符和服务提供的重置时间 |

**仅官网查询**

[OpenAI API](https://platform.openai.com/usage)、[Anthropic API](https://platform.claude.com/usage)、[Google Gemini API](https://aistudio.google.com/usage)、Cursor、阿里百炼、硅基流动、xAI、Mistral、Groq、Perplexity、Together AI 和 Fireworks AI 提供官网入口。点击后在浏览器打开，部分页面需要登录或切换项目。浮屏不会读取网页、收集这些服务的密钥或把账单金额当作剩余额度。

本次使用模拟响应与隔离的命令行工具验证。不同地区、账户权限及客户端版本仍需实号核对。

## 连接第一个来源

1. 打开「设置 → 组件布局」，在「AI 额度」旁点「配置」。点「选择来源」，勾选想看的服务。勾选时不会登录或发起查询。
2. 点「完成」打开连接页。浮屏会按来源显示账号登录、状态栏同步或密钥输入框。已有来源可以点对应行的「配置」查看账号工具或更新密钥。
3. 选了多个服务时，返回列表，点「连接下一个来源」逐个测试。暂时用不到的来源可以移除。所有新来源连接完成后，点「保存并启用」或「保存」。

**用订阅账号登录**

Codex、Kimi Code 和 Antigravity 使用账号直连。浮屏会显示找到的官方命令行工具。已经登录就点「测试连接」。首次使用可点「打开终端登录」，按提示登录后回来测试。Codex 使用 ChatGPT 账号，无需填写 OpenAI API 密钥。

只装了普通 Kimi 桌面版时，浮屏无法直接使用它的登录状态。请按[官方指南](https://www.kimi.com/code/docs/kimi-code-cli/guides/getting-started.html)安装 Kimi Code CLI，用同一个 Kimi 账号完成授权，再回到浮屏点「重新检测」和「测试连接」。无需填写 API Key。

**终端能用，浮屏没找到怎么办？**

以下操作适用于有「选择位置」按钮的版本。以 Codex 为例，在终端运行 `command -v codex`。如果输出了文件路径，在浮屏点「选择位置…」，按 ⇧⌘G 粘贴路径，选中可信的 `codex` 文件或它所在的文件夹。Kimi Code 和 Antigravity 对应的命令为 `command -v kimi` 和 `command -v agy`。只有尚未安装时才需要查看官方安装说明。

测试连接成功后，浮屏会记住手选位置，供这台 Mac 上使用该工具直连的屏幕共用。登录和查询都会运行选中的程序。原文件移走后，浮屏会等你重新选择。点「恢复自动查找」再测试成功，就能清除手选位置。

**Claude Code 和 MiniMax（Alpha.5）**

![同一套表盘分别展示 Claude Code 双格、MiniMax 中国站单格和国际站单周窗口，使用模拟数据](assets/ai-usage/claude-minimax.png)

- **Claude Code**　选择「Claude Code · 状态栏」，点「启用状态栏同步」并确认。浮屏将自己的本机命令注册到 `~/.claude/settings.json` 的 `statusLine`。已有自定义命令时会保留原设置。当前支持默认配置目录，卸载或移动浮屏前请先在该连接页停用同步。
- 连接后可先保存。按平时的方式在终端使用 Claude Code，等[官方状态栏](https://code.claude.com/docs/en/statusline)提供订阅额度。首条读数到达前会显示「等待 Claude Code 更新」。只打开 Claude 桌面应用或填写 Anthropic API Key 无法提供这组读数。Antigravity 的 Claude/GPT 仍是独立来源。
- 表盘显示期间约每 30 秒读取一次本机缓存，不额外发起模型请求。终端状态栏仅缓存剩余比例、重置时刻和接收时间，各窗口到期后分别移除，缓存超过 24 小时不再展示。移除某块屏幕上的组件不会关闭终端同步。点「停用并清除读数」可移除浮屏添加的命令并清空缓存。
- **MiniMax**　按订阅所在站点选择[中国站](https://platform.minimax.cn/docs/m-plan/usage-rules)或[国际站](https://platform.minimax.io/docs/m-plan/usage-rules)，填写对应的 M Plan 订阅密钥。两站分别存储密钥、验证和查询。普通按量计费密钥不适用。默认显示账号提供的全部周期，只有周限制时只显示周额度。

**用密钥查询**

在连接页打开服务商的密钥管理页面，将密钥原文粘贴到安全输入框，无需加 `Bearer` 前缀。Alpha.4 起支持 ⌘V 粘贴，替换输入内容时可先按 ⌘A 全选。点「验证并保存密钥」，浮屏会向该服务查询一次，成功后把密钥保存到本机钥匙串。新密钥验证失败时，原密钥仍然保留。

| 来源 | 需要填写 | 表盘显示 |
| --- | --- | --- |
| MiniMax（中国站或国际站） | 所选站点的 M Plan 订阅密钥 | 5 小时和周剩余额度，或仅周额度 |
| GLM | 智谱国内版个人 Coding Plan 的 API 密钥 | 5 小时和周额度估算值 |
| DeepSeek | 开放平台 API 密钥 | 账户余额 |
| OpenRouter | 普通 API 密钥 | 当天剩余的免费模型请求次数 |
| Hugging Face | 个人访问令牌 | ZeroGPU 剩余秒数 |

同一 Mac 用户的各块屏幕共用同一服务的密钥。保存、更换或删除密钥会立即生效，取消本屏布局编辑也会保留这些操作。

移除表盘会保留密钥。要清除本机副本，请在该来源的连接页确认删除，其他依赖这把密钥的屏幕也会停止获取读数。要让密钥失效，还需到服务商页面撤销。

**升级后显示待连接怎么办？**

已经直连的来源继续使用原来的账号或密钥。其他来源仍保留顺序、周期和显示偏好。点对应行的「连接…」，按提示登录或验证密钥，再保存设置。待连接的来源不会自动查询。

## 选择宽度

在「设置 → 组件布局 → AI 额度 → 配置」选择宽度、来源、顺序和要看的周期。保存前可查看组件位置和放不下的项目。默认布局不启用 AI 额度。

| 每页内容 | 一格 | 两格（默认） |
| --- | --- | --- |
| Kimi 的 5 小时和月度额度 | 盘内显示 5 小时，下方列出月度总额和月度代码。上下排列时，两个月度读数都在下半格。 | 左侧为 5 小时，右侧为月度总额，下方列出月度代码。 |
| 5 小时和周额度 | 默认在盘内显示 5 小时读数和重置时刻，下方显示周读数和重置时刻。也可选上下两个小表盘。 | 左侧为 5 小时，右侧为本周，各有自己的重置时间。 |
| 只有一个周期 | 单个表盘 | 单个表盘居中 |
| API 余额 | 可用余额、币种和更新时间 | 服务提供明细时，同时显示充值和赠送余额。 |
| 每日用量 | 剩余次数或秒数、上限和剩余百分比 | 同一来源的每日读数居中 |

空间不足时，双表盘会合并，极小的格子会优先保留文字。未触发的周期、缺失的重置时刻和查询失败分别标注。GLM 的估算值标有「≈」。

## 数据和翻页

在「设置 → 组件布局 → AI 额度 → 配置 → 显示与刷新」中，可以分别设置翻页速度和额度查询间隔。

- **单击翻页**。有多个来源时，单击一格或双格表盘的任意位置即可查看下一个来源，末页回到首页。关闭自动翻页后也能点。解锁调整窗口时暂停点击翻页，方便拖动窗口。
- **自动翻页**。默认每 15 秒一页，可改为 30 秒、60 秒或关闭。首次查询完成后开始计时，手动翻页后重新计时。菜单栏的「AI 额度」中也可以选上一页或下一页。
- **额度查询间隔**。默认 15 分钟，可选 1、5、15、30 或 60 分钟。首次显示时查询已连接且没有有效读数的来源。点击、自动翻页和倒计时只使用已有读数。需要提前查询时，在「AI 额度」菜单中选「立即刷新」。
- 同一块屏幕上换皮肤、改布局、调整来源顺序或重新显示时，复用有效读数和正在进行的查询。修改查询间隔后，从上次查询完成时算起。两个 Antigravity 模型组都已连接时，共用一次查询，各自占一页。Claude Code 每 30 秒检查一次本地文件。
- 浮屏隐藏、休眠或锁屏期间暂停新查询。网络中断或超时时，已有读数标为旧数据，等到下个查询周期再试。失去登录或密钥授权时会清除该来源的旧读数。重置时刻已过且尚未拿到新值时显示「待刷新」。
- 自动翻页和「下一页」会让表盘向左转，「上一页」则向右转。两页交接处有一道扫光，整个过程约 0.8 秒。开启低电量模式或减弱动态效果时会直接换页。
- 显示偏好按屏保存。除上述 Claude Code 本机缓存外，读数只保留在内存。浮屏不会向偏好文件写入密钥、账号或原始响应。新屏继承布局时会移除额度组件和授权。共享屏幕时可按屏隐藏余额。
