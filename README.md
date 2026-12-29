<p align="center">
  <img src="Resources/AppIcon-1024.png" alt="IPA Decryption app icon" width="160">
</p>

<h1 align="center">IPA Decryption</h1>

面向 Apple 芯片 Mac 的 iOS App Store IPA 解密工具。应用会下载目标 IPA、验证本机 enrollment 模型并执行解密，完成后检查输出 IPA 的结构与主程序加密状态。

## 系统要求

- Apple 芯片 Mac（arm64）
- macOS 13 或更新版本
- IPA Decryption 应用内登录与 Mac App Store 登录使用同一个 Apple Account

## 下载与安装

1. 打开 [GitHub Releases](https://github.com/1070824493/DecryptionIPA/releases/latest)，下载 `IPA-Decryption-arm64.dmg`。
2. 打开 DMG，将 `IPA Decryption.app` 拖到旁边的「Applications」图标完成安装。
3. 首次打开时，macOS 会提示应用来自未认证开发者。请在 Finder 的「应用程序」中按住 Control 键点按 `IPA Decryption.app`，选择「打开」，并在确认对话框再次选择「打开」。
4. 如果右键打开后仍被阻止，前往「系统设置」>「隐私与安全性」，在安全性区域选择「仍要打开」或「允许打开」，再确认启动。

此应用没有 Developer ID 签名或 Apple 公证。Apple Silicon 的链接器会为可执行文件写入 ad-hoc 签名，但这不等同于开发者身份签名。Gatekeeper 首次启动拦截属于预期行为；只从本项目的 GitHub Releases 获取安装包。

## 使用流程

1. 使用与 IPA Decryption 应用内登录相同的 Apple Account 登录 Mac App Store，然后安装并打开一款可在此 Mac 运行的 iPhone 或 iPad App。该 App 无需与待处理的 App 相同。
2. 启动 IPA Decryption 并登录 Apple Account。
   搜索和下载会自动使用登录账号的商店地区；界面显示账号地区，不支持手动切换国家。无法识别地区时会提示错误，避免混用其他地区的应用。
3. 按界面中的设置步骤导出 enrollment。快照和解密模型会按应用内登录的 Apple Account 分开保存在当前 Mac 用户的应用支持目录中。
4. 搜索或选择需要处理的 App，下载目标 IPA 并开始验证与解密。目标 IPA 需要与 enrollment 模型匹配。
5. 切换 Apple Account 后，应用会自动加载该账号自己的 enrollment 和模型。完成砸壳后检查解密报告，并在输出目录中使用生成的 IPA。

如果尚未获取目标免费 App，内置的 ipatool 2.8.3 在自动获取时可能接受更新的 App Store 条款。如需先阅读条款，请在 App Store 中手动获取。登录和环境检查不会获取 App。

## 登录环境与网络排查

应用内置 [Unicorn 2.1.4](https://github.com/unicorn-engine/unicorn/tree/2.1.4) 的 macOS arm64 运行库。首次检查或登录前，应用会校验并从本地安装运行库，缓存损坏时会自动修复，无需访问 Python 软件包服务器。原始运行库来自 [PyPI 官方发行包](https://pypi.org/project/unicorn/2.1.4/#files)，对应源码、作者名单和 GPLv2 许可随附在应用的 `Contents/Resources/Tools/Unicorn` 目录中。

GitHub Release 默认提供完整版，额外内置 7 个通用静态文件。首次检查或登录时会从 App 安装缺失的缓存，并按 ipatool 2.8.3 指定的大小和 SHA-256 校验。看到「Apple 认证资源已校验（7/7）」即表示该组文件已在本机准备好，无需为此分段下载 macOS 固件。获取当前登录配置、设备认证和账号验证仍需联网。

在登录页点「检查环境与网络」，无需输入账号或密码。应用会检查 ipatool 能否运行、状态目录权限、硬件网络接口和钥匙串条目，再读取 Apple 登录配置并检查认证服务器是否可达。钥匙串检查不读取密码，也无法保证后续写入成功。硬件网络接口检查只判断有无候选接口，实际设备识别由 ipatool 完成。

登录前会重新检查。每个网络请求限时 12 秒，等待密码提示和读取会话各限时 30 秒，账号认证限时 5 分钟，提交验证码后的验证限时 3 分钟。等待用户输入验证码不限时。若 ipatool 请求独立的存储解锁口令，登录会停止，请检查系统钥匙串，勿将 Apple 密码用作解锁口令。

密码输入错误时，ipatool 也可能请求验证码。只有在受信任设备或手机号上收到本次登录的验证码后，才点「已收到，输入验证码」。如果没有收到，可以直接核对账号并重新输入密码。修改账号或密码会结束上一次登录。

如果只有部分 Mac 登录失败，请在出问题的 Mac 上分别用原网络和手机热点检查，比较失败步骤和代理提示。ipatool 使用进程中的 `HTTPS_PROXY` 和 `NO_PROXY`（也支持小写），从 Finder 启动的应用可能没有终端里的变量。系统代理或 PAC 已开启也不代表 ipatool 使用了它。VPN 和透明代理仍可能影响连接。

检查结束或登录失败后，点「复制脱敏诊断」即可复制系统版本、芯片、工具版本、本机检查结果、代理类型和本次结果。诊断只写入剪贴板，不自动发送，不含账号、密码、验证码、网卡地址、文件路径或代理地址。请在再次检查前复制本次失败信息。

## 从源码构建

仓库包含所需的 arm64 命令行工具。运行开发版：

```bash
Scripts/run-dev.sh
```

运行测试：

```bash
swift test
```

生成与 GitHub Actions 相同的完整版 DMG：

```bash
Scripts/build-full-dmg.sh
```

输出为 `dist/IPA-Decryption-arm64.dmg`。构建脚本从 [固定版本的完整版镜像](https://github.com/1070824493/DecryptionIPA/releases/download/build-17787e097d1a/IPA-Decryption-full-arm64.dmg) 获取静态文件，先验证镜像的 SHA-256，再逐项校验并打包。请保留该 Release 附件。更新资源时需同步更新构建脚本中的地址、摘要和对应的 ipatool 文件清单。若资源缺失或成品校验失败，自动发布会停止。

本地已有 7 个完整缓存文件时，仍可用 `IPADESK_INTERNAL=1 Scripts/build-dmg.sh` 离线打包为 `dist/IPA-Decryption-internal-arm64.dmg`。仅运行 `Scripts/build-dmg.sh` 可生成不含这组文件的精简版，首次登录可能需要下载。打包不会收集账号、Cookie、钥匙串、设备身份或 enrollment。

## 隐私

Enrollment 快照和本地模型保存在当前 Mac 用户目录中。请勿公开或分享这些文件；处理 IPA 前应确认自己有权访问和使用相关应用。
