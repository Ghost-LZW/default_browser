# LinkCatcher

一个隐私优先的 macOS 菜单栏应用。把它设为「默认浏览器」后，所有从其他 app（微信、Mail、Slack、终端…）甩出来的网页链接，都会被**捕获并停住**——**绝不自动访问任何 URL**，把"是否打开"的控制权完全交回给你。

灵感来自 Android 的「意图拦截器」。与 Velja / Finicky / Choosy 等浏览器选择器相反：它们默认就帮你打开某个浏览器，本应用默认**什么都不打开**。

> **配套的 Chrome 扩展见 [`extension/`](extension/)**：macOS app 拦"别的 app 把链接甩进浏览器"，Chrome 扩展拦"你已经在浏览器里之后的页内/地址栏/JS 跳转"，两者互补、合起来才完整。扩展支持白名单/黑名单两种模式。

## 它能拦什么 / 不能拦什么

| 场景 | 能否拦截 |
|------|---------|
| 在 Mail / Slack / 微信 / 备忘录里点链接 | ✅ |
| 终端 `open https://…` | ✅ |
| **已经在 Chrome/Safari 里浏览**，点页面内的链接 | ❌（浏览器内部导航不经过系统默认 handler，任何此类工具都拦不了） |

定位：拦住"链接从别处被甩进浏览器"的那一刻——隐私上最该被控制的环节。

## 默认行为（均可在菜单里开关）

捕获到链接后：
- **复制到剪贴板**（想用时自己粘贴）
- **记入历史**（菜单里看完整 URL，含追踪参数）
- **发系统通知**

需要放行时：在菜单展开该链接 → 看清完整 URL → 选一个浏览器手动打开（这是唯一会触发网络访问的路径，且只由你点击触发）。

## 构建

需要 Swift 工具链（Xcode 或 Command Line Tools 均可，无需打开 Xcode）：

```bash
./build.sh
open build/LinkCatcher.app
```

然后点菜单栏图标 → 「设为默认浏览器…」，在系统弹窗里确认。
或到「系统设置 → 桌面与程序坞 → 默认网页浏览器」选择 LinkCatcher。

## 工作原理

- `Info.plist` 用 `CFBundleURLTypes` + `CFBundleDocumentTypes` 声明 http/https 与 web-browser UTI，让系统把它列入默认浏览器候选。
- 运行时注册 `kAEGetURL` Apple Event 处理器（外加现代的 `application(_:open:)` 兜底）接收 URL。
- 处理器**只**做：复制 / 通知 / 存历史。代码里**没有任何**在捕获路径上调用 `NSWorkspace.open` 的地方——只有你点"放行"按钮时才会调用一次。
- `LSUIElement=true` → 仅菜单栏，无 Dock 图标。

## 验证"不访问"

```bash
PID=$(pgrep -f MacOS/LinkCatcher)
lsof -nP -a -p "$PID" -i   # 应为空：进程无任何网络连接
```

## 文件

- `Sources/main.swift` — 全部逻辑（模型 / 存储 / 菜单栏 / 捕获）
- `Resources/Info.plist` — bundle 与 handler 声明
- `build.sh` — swiftc 编译 + 组装 .app + 签名 + 注册 LaunchServices
