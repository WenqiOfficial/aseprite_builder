# Aseprite 自动构建

[English](./README.md) · 简体中文

使用 GitHub Actions 从 Aseprite 官方源码构建 Windows x64、Linux x64、macOS Apple Silicon 和 macOS Intel 版。Windows ZIP 解压后可直接运行，macOS ZIP 内含 `Aseprite.app`，Linux ZIP 内含 `aseprite` 和资源目录。Linux 包基于 Ubuntu 24.04 构建。

## 使用方法

1. Fork 或克隆本仓库，在 GitHub 的 **Actions** 页面启用 **Build Aseprite**。
2. 点击 **Run workflow** 发起构建。`tag` 留空会选用上游最新稳定版，也可以填写发布标签，例如 `v1.3.18.6`。历史版本需提供含 LAF 的官方源码 ZIP，并兼容当前构建工具链。
3. 可用逗号指定平台，例如 `windows-x64,macos-arm64`。`all` 会构建四个平台。选中 `force_rebuild` 可重新编译已有产物的平台。

流程每天北京时间 08:37 检查上游。在 `master` 或 `fix` 分支推送工作流、构建脚本或发布说明的改动也会触发检查。

## 仓库默认值

在 **Settings → Secrets and variables → Actions → Variables** 设置。手动运行时填写的值优先。

| 变量 | 默认值 | 可选值 |
| --- | --- | --- |
| `ASEPRITE_PLATFORMS` | `all` | `all`，或由 `windows-x64`、`linux-x64`、`macos-arm64`、`macos-x64` 组成的逗号分隔列表 |
| `ASEPRITE_DELIVERY` | `draft` | `draft`、`release`、`artifacts` |

| 交付方式 | 下载位置和行为 |
| --- | --- |
| `draft` | 到 **Releases** 的 `aseprite-draft-<版本>` 草稿中下载。有仓库推送权限的用户可访问。各平台的 ZIP 在构建成功后分别加入草稿。 |
| `release` | 到 **Releases** 的上游版本标签中下载。新 Release 在所选平台的 ZIP 齐备后公开发布。已有公开 Release 可补传缺失平台。 |
| `artifacts` | 到对应 **Actions** 运行的 **Artifacts** 区下载 ZIP。仓库读者可下载，文件按仓库的保留期过期。自动检查会补建已过期或缺失的产物。 |

Aseprite 的标准许可允许为个人用途编译，对向第三方分发有明确限制。公开仓库的 Actions 产物也可被仓库读者下载。公开交付仅适用于已获得相应分发授权的情况。[Aseprite 官方许可说明](https://www.aseprite.org/faq/#can-i-redistribute-aseprite)

## 使用翻译和字体主题

下载文件名以 `-pixel-theme.zip` 结尾的版本。解压启动后，在 **编辑 → 首选项 → 常规 → 语言** 选择语言，再到 **首选项 → 主题** 选择相应的 **Universal Pixel Theme**。内置主题均有亮色和暗色版本。

| 语言 | 主题名称中的字样 |
| --- | --- |
| 简体中文 | Simplified Chinese |
| 繁體中文 | Traditional Chinese |
| 日本語 | Japanese |
| 한국어 | Korean |
| 英语及其他使用拉丁字形的语言 | Latin |

切换语言后，如果主页仍显示旧文案，重启 Aseprite。

## 构建与打包

- **增量执行**。按版本和平台检查实际 ZIP。相同版本只构建缺失平台，失败后也能复用已上传的平台产物。旧流程的固定版本缓存键无法区分上游发布，也无法代表各平台的成功状态。
- **复用上游依赖**。普通版和 Pro 合并为一个矩阵。源码 ZIP 中的 LAF 脚本决定该版本应使用的 Skia。每个平台只在相应缓存未命中时下载预编译 Skia。Linux 和 macOS 还复用 C/C++ 编译缓存。Ninja 根据运行器资源调度并行编译。
- **Windows 加密依赖**。使用系统 Schannel 和 CNG，避免 cURL 或 libarchive 引入运行器上的 OpenSSL 动态库。打包前检查 EXE 的导入表，如果发现 `libcrypto*.dll` 或 `libssl*.dll`，构建会失败并打印依赖清单。
- **官方翻译与字体主题**。翻译使用固定版本的官方词条。主题使用 TakWolf 的 `1.3.18.1-build-2` 发布文件，按 SHA-256 校验，并为各语言变体分配独立的扩展名称和主题 ID。包内保留翻译、主题和字体的许可及署名。[Aseprite 官方翻译](https://github.com/aseprite/strings) · [TakWolf 字体主题](https://github.com/TakWolf/aseprite-universal-pixel-theme/releases/tag/1.3.18.1-build-2)

[Aseprite 上游构建说明](https://github.com/aseprite/aseprite/blob/main/INSTALL.md) · [购买 Aseprite](https://www.aseprite.org/#buy)
