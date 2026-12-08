# 打包与发版规则

本文是 bardesk 打包与发版的唯一事实源。规则之外的任何"我记得上次是这么发的"都不算数。

## 1. 产物

每次发版产出两类文件，文件名格式固定：

| 产物 | 文件名 | 用途 |
| --- | --- | --- |
| DMG | `bardesk-<版本>-macOS-arm64.dmg` | 主推：拖入 Applications 的安装窗口 |
| ZIP | `bardesk-<版本>-macOS-arm64.zip` | 备选：解压后手动拖入 |
| 校验 | 上述两者各一份 `.sha256` | 只记录裸文件名，可直接 `shasum -a 256 -c` |

版本号 = git tag 去掉 `v` 前缀（如 `v0.1.1` → `0.1.1`）。`CFBundleShortVersionString`、`CFBundleVersion`、产物文件名三者必须一致。

## 2. 脚本

| 脚本 | 做什么 | 依赖 |
| --- | --- | --- |
| `scripts/make-app.sh` | `swift build -c release` → 组装 `build/bardesk.app`（Info.plist、资源包、AppIcon.icns）→ ad-hoc 签名 | Command Line Tools（`codesign`） |
| `scripts/package.sh` | `ditto` 打 zip + sha256 → `dist/` | make-app |
| `scripts/package-dmg.sh` | `dmgbuild` 生成带窗口布局的 DMG + sha256 → `dist/` | make-app；`dmgbuild`（`uvx --from dmgbuild` 自动获取，或已安装的 `dmgbuild`） |
| `scripts/install.sh` | 本机安装到 `/Applications` 并启动（不是发版步骤） | make-app |

硬性规则：
- **AppIcon.icns 必须存在**。`make-app.sh` 先在构建出的资源包里找，找不到用 `Sources/bardesk/Resources/AppIcon.icns` 兜底，仍缺则直接失败——不允许再出现"无图标的 CI 包"。
- zip 用 `ditto -c -k --sequesterRsrc --keepParent`，不要用 `zip -r`（会丢 bundle 结构与签名）。
- 签名固定为 ad-hoc（`codesign --sign -`），不使用任何证书；这是有意的，见第 5 节。
- 版本号只从 git tag 读取；未打 tag 的构建一律是 `0.1.0`，仅限本地使用。

## 3. DMG 窗口

- 布局配置：`packaging/dmg/settings.py`（dmgbuild 格式），背景图：`packaging/dmg/background.png`（660×400）。
- 窗口 660×400，图标 128 px；`bardesk.app` 在左（165, 205），`Applications` 快捷方式在右（495, 205），背景含箭头与提示文字。
- 布局通过直接写 `.DS_Store` 实现，**不依赖 Finder 自动化**，因此能在 CI runner 上运行。改布局只改 settings.py 和背景图，不要手工调 Finder。

## 4. 自动发版流程（GitHub Actions）

工作流：`.github/workflows/release.yml`，触发条件：推送 `v*` tag（或手动 `workflow_dispatch`）。

步骤：checkout → `swift --version` → `astral-sh/setup-uv@v5` 安装 uv → `uvx --from dmgbuild dmgbuild --version` 预热 → `./scripts/package.sh` + `./scripts/package-dmg.sh` → `gh release create` 上传 `dist/*.zip *.dmg *.sha256`（tag 已存在 Release 时改为 upload --clobber）。

已踩过并已固化的 runner 约束（不要改回去）：
- runner 用 `macos-latest`。`macos-14` 已不可用（报 "configuration 'macos-14-arm64-us-default' is not supported"）。
- runner 上的 `pip3` 是受管环境（PEP 668），`pip3 install` 会失败；`uvx` 也不是预装的，必须先 `astral-sh/setup-uv@v5`。
- GitHub 提示 macOS arm64 runner 可能排队较久，正常。

## 5. 签名与用户安装

不发 Developer ID、不公证（需要 Apple Developer Program，当前不做）。用户首次启动走 **系统设置 → 隐私与安全性 → 仍要打开**（macOS 15+ 唯一途径；macOS 14 及更早可右键 → 打开）。README 的安装步骤必须与此一致。调研全文见 [distribution.md](distribution.md)。

## 6. 发版步骤（维护者）

1. 确认 `dev` 上要发的提交已通过：`swift build -c release` 零错误、本地 `./scripts/install.sh` 真机可运行、菜单栏与副屏显示正常。
2. 本地预演：`./scripts/package.sh && ./scripts/package-dmg.sh`，挂载 DMG 检查图标与 Applications 快捷方式存在。
3. 打 tag 并推送：`git tag -a vX.Y.Z -m "bardesk vX.Y.Z — <一句话>" && git push origin vX.Y.Z`。
4. 等待 Actions：`gh run watch <id> --exit-status`，然后 `gh release view vX.Y.Z`。
5. 回收校验：`gh release download vX.Y.Z` → `shasum -a 256 -c *.sha256` → `hdiutil attach` 检查 `bardesk.app/Contents/Resources/AppIcon.icns`、`Contents/Info.plist` 版本号、`codesign -dv` 为 ad-hoc。
6. 以上任一失败：删除 Release 与 tag（`gh release delete` + `git push :refs/tags/...`），修复后重新打同一版本号；不要发一个"已知有缺陷"的版本号再去补。

当前状态：`v0.1.1` 打在 `dev`（预发布质量）。正式版从 `main` 打 tag。

## 7. 变更本文的时机

runner 标签、工具安装方式、签名策略、DMG 布局、产物命名任一变化，必须同步修改本文与对应脚本，在同一次提交里完成。
