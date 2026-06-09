# LinkCatcher for Chrome

拦截 **Chrome 内部**的网页跳转。与 macOS 版互补：

| 组件 | 拦什么 |
|------|--------|
| macOS app（根目录） | 别的 app（微信/Mail/终端）把链接甩进浏览器的那一刻 |
| **本扩展** | 你已经在 Chrome 里之后的所有顶级导航：地址栏、点链接、JS 跳转、302/追踪重定向 |

核心做法：用 `declarativeNetRequest` 在请求**发出网络之前**把顶级导航重定向到扩展内的本地拦截页。原始 URL（含追踪参数）在你点"放行"之前**绝不会被联网请求**。

## 两种模式

- **白名单模式（默认，default-deny）**：拦住所有顶级导航，只放行白名单域名。隐私最强。
- **黑名单模式（default-allow）**：默认放行，只拦黑名单域名。最不打扰。

在扩展设置页或弹窗里切换；改动即时重建 DNR 规则。

## 地址栏放行（默认开）

你**自己在地址栏输入或粘贴**的网址被视为主动行为，会自动放行——只有页面链接、JS 跳转、追踪重定向才真正停在拦截页。

实现：DNR 仍把地址栏导航重定向到拦截页（所以原始网址在放行前**始终不联网**），扩展用 `webNavigation.onCommitted` 读到这次导航的来源是 `typed`/`generated` 或带 `from_address_bar` 限定符时，立即放行并把标签页导航回原始网址。视觉上是极短暂闪过拦截页再自动跳走。可在设置页关闭。

> 注：DNR 重定向后 `transitionType`/`from_address_bar` 是否一定可读，因环境而异——代码对两个字段都做了判断兜底。若你的 Chrome 上地址栏没有自动放行，关掉该选项即可回到"一律拦截"。

## 拦截页能做什么

- 显示**完整原始 URL**（不联网）
- 一键复制
- **仍然访问**（放行原始链接）
- **清洗参数后访问**（去掉 utm_*/fbclid/gclid 等约 40 种追踪参数）
- 把该域名**加入白名单**后访问

放行通过一条一次性 session allow 规则实现，优先级最高，确保该次导航不被再次拦截，且 15 秒后自动清除。

## 安装（开发者模式）

1. Chrome → `chrome://extensions`
2. 打开右上角「开发者模式」
3. 「加载已解压的扩展程序」→ 选择本 `extension/` 目录
4. 点工具栏图标可切换模式 / 打开设置

## 已知限制

- 仅拦 `main_frame`（顶级导航）。如需拦 iframe，在 `background.js` 的 `resourceTypes` 加 `sub_frame`。
- `chrome://`、扩展页、PDF 查看器等浏览器保留页拦不到（系统限制）。
- 动态规则数量有上限（数千条），域名列表别堆太大。
- MV3 下无法用 blocking webRequest 做逐请求 JS 决策；重定向到本地页是 MV3 可行的等价方案。

## 文件

- `manifest.json` — MV3 声明（declarativeNetRequest + storage）
- `background.js` — 规则引擎：按模式生成 DNR 规则 + 放行用 session 规则
- `intercept.html/js/css` — 本地拦截页
- `options.html/js` — 模式与域名列表设置
- `popup.html/js` — 工具栏快捷切换
