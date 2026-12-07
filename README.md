<p align="center">
  <img src="Resources/AppIcon-1024.png" alt="IPA Decryption app icon" width="160">
</p>

<h1 align="center">IPA Decryption</h1>

面向 Apple 芯片 Mac 的 iOS App Store IPA 解密工具。应用会下载目标 IPA、验证本机 enrollment 模型并执行解密，完成后检查输出 IPA 的结构与主程序加密状态。

## 系统要求

- Apple 芯片 Mac（arm64）
- macOS 13 或更新版本
- 使用与目标 App 相同 Apple Account 的 Mac App Store 账号

## 下载与安装

1. 打开 [GitHub Releases](https://github.com/1070824493/DecryptionIPA/releases/latest)，下载 `IPA-Decryption-arm64.dmg`。
2. 打开 DMG，将 `IPA Decryption.app` 拖入「应用程序」文件夹。
3. 首次打开时，macOS 会提示应用来自未认证开发者。请在 Finder 的「应用程序」中按住 Control 键点按 `IPA Decryption.app`，选择「打开」，并在确认对话框再次选择「打开」。
4. 如果右键打开后仍被阻止，前往「系统设置」>「隐私与安全性」，在安全性区域选择「仍要打开」或「允许打开」，再确认启动。

此应用没有 Developer ID 签名或 Apple 公证。Apple Silicon 的链接器会为可执行文件写入 ad-hoc 签名，但这不等同于开发者身份签名。Gatekeeper 首次启动拦截属于预期行为；只从本项目的 GitHub Releases 获取安装包。

## 使用流程

1. 使用与目标 App 相同的 Apple Account 登录 Mac App Store，并安装、打开一款可在此 Mac 运行的 iPhone 或 iPad App。
2. 启动 IPA Decryption，按界面中的设置步骤导出 enrollment。快照保存在当前 Mac 用户的应用支持目录中。
3. 在应用中登录 Apple Account，搜索或选择需要处理的 App。
4. 下载目标 IPA 并开始验证与解密。目标 IPA 需要与 enrollment 模型匹配。
5. 完成后检查解密报告，并在输出目录中使用生成的 IPA。

## 从源码构建

仓库包含所需的 arm64 命令行工具。运行开发版：

```bash
Scripts/run-dev.sh
```

运行测试：

```bash
swift test
```

本地生成未使用 Developer ID 签名的 DMG：

```bash
Scripts/build-dmg.sh
```

构建结果写入 `dist/IPA-Decryption-arm64.dmg`。将其挂载后，DMG 中包含应用和本安装说明。

## 自动构建

向 `master` 推送代码时，GitHub Actions 会先运行 `swift test`，再使用公开 macOS arm64 runner 构建未使用 Developer ID 签名或 Apple 公证的 DMG，并将 DMG 附加到以提交号命名的 GitHub Release。工作流不上传 Actions artifact，也不启用 Actions cache。

## 隐私

Enrollment 快照和本地模型保存在当前 Mac 用户目录中。请勿公开或分享这些文件；处理 IPA 前应确认自己有权访问和使用相关应用。
