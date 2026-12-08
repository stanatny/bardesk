# 不注册 Apple 开发者账号的分发方案（调研 + 已落地）

> 结论：**可行，而且不需要任何付费或注册。** 未签名（ad-hoc 签名）的 App 在 macOS 上仍可运行，只是首次启动要用户在「系统设置 → 隐私与安全性 → 仍要打开」里放行一次。仓库已内置打包脚本与 GitHub Actions 自动发布流程。

## 用户视角：安装步骤

1. 从 GitHub Releases 下载 `bardesk-<版本>-macOS-arm64.zip`，解压后拖到「应用程序」。
2. 双击 → macOS 提示无法验证、拒绝打开（这一步用于让系统记录该 App）。
3. 打开「系统设置 → 隐私与安全性」，在「安全性」一栏点击「仍要打开」，认证一次。
4. 再次双击 → 确认「打开」。之后不再询问。

macOS 14 及更早也可以右键 → 「打开」；macOS 15（Sequoia）起 Apple 移除了该快捷方式，必须走系统设置。终端用户可用 `xattr -dr com.apple.quarantine /Applications/bardesk.app` 直接去掉隔离标记。

来源：
- Apple 官方公告（移除右键打开）: https://developer.apple.com/news/?id=saqachfa
- TrozWare, App Permissions on macOS Sequoia: https://troz.net/post/2024/sequoia_app_permissions/
- flaviocopes, How to avoid the "Open Anyway" message: https://flaviocopes.com/macos-open-anyway

## 开源 Mac App 的通行做法

| 做法 | 说明 | 本仓库 |
| --- | --- | --- |
| ad-hoc 签名 | Apple Silicon 上 arm64 二进制必须有签名；`codesign --sign -` 无需证书即可满足 | `scripts/make-app.sh` |
| zip 而非 dmg | `ditto -c -k --sequesterRsrc --keepParent` 保留 bundle 结构、扩展属性与软链接；GitHub Releases 上 zip 更稳（dmg 需 hdiutil，偶尔 busy 失败） | `scripts/package.sh` |
| GitHub Actions 构建 | 公开仓库免费使用 macOS runner，打 tag 自动构建并上传 Release，不依赖个人机器 | `.github/workflows/release.yml` |
| 附带 sha256 | `*.zip.sha256` 供校验 | `scripts/package.sh` |
| 说明文档 | README 明确写出「仍要打开」步骤，减少 issue | `README.md` / `README.zh-CN.md` |

参考：
- Package macOS apps with GitHub Actions（ditto + ad-hoc codesign）: https://remarkablemark.org/blog/2026/10/16/package-macos-app
- Apple-Actions/create-dmg（如需 dmg 可选）: https://github.com/Apple-Actions/create-dmg

## 不做的事与原因

- **Developer ID 签名 + 公证**：需要 Apple Developer Program（99 美元/年）与审核流程；只有想做到「双击即开、零提示」时才需要。已列为后续可选事项。
- **自签证书**：在用户机器上仍不受信任，和 ad-hoc 相比没有收益。
- **Homebrew cask**：未签名/未公证的 cask 会被 Homebrew 拦截（需 `--no-quarantine`），等有签名后再考虑。

## 发布流程（维护者）

完整规则见 [RELEASING.md](RELEASING.md)（版本号来源、脚本、CI 约束、发版与回滚步骤），此处只保留最短路径。

```bash
git tag v0.1.0 && git push origin v0.1.0   # Actions 自动构建并创建 Release
```

或手动：`./scripts/package.sh` 后把 `dist/*.zip` 与 `.sha256` 上传到 Release。
