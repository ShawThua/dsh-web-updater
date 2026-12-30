# 单宿主网页端方案

三个小插件，为同一套用法而写：一台机器只跑一个常开、无头的 DSH 宿主，PC 浏览器和手机打开的是它上面同一批会话。三个包相互独立、不是捆绑包，可以只装其中一部分；但它们围绕一次宿主重启刚好互补。

## 这套用法

一台机器常开，跑着**唯一**的 DSH 宿主：

```bash
dsh web --profile web
```

桌面 App 刻意保持关闭：它自己也是一个宿主，两个宿主会互相覆盖会话名单。PC 上的浏览器和手机只是同一批会话的两个窗口。手机经架在宿主前面的 portal / 反向代理进来（例如 `tailscale serve`），用 `?go=1` 进入时会拿到一份新的 launch token。

这套用法平时很好，一旦事情发生在宿主**周围**就会卡住：更新它、把没发的草稿带过窗口切换、宿主重启后把已经开着的标签页救回来。三个插件各补一个缺口。

| 插件 | 补的缺口 | 平台 |
|---|---|---|
| [dsh-web-updater](https://github.com/ShawThua/dsh-web-updater) | 网页端宿主没有更新器。在 **设置 → 通用** 加一行「更新」：检查 nightly 更新源、下载并校验安装包、安装，最后按宿主自己的命令行把它拉起来。 | Windows |
| [dsh-draft-persistence](https://github.com/ShawThua/dsh-draft-persistence) | `localStorage` 只属于一个窗口、一个源，没发出的草稿带不到手机、另一个浏览器，也跨不过宿主重启。把输入框草稿按会话存到宿主，打开会话时恢复。 | DSH 网页端宿主 |
| [dsh-reconnect-guard](https://github.com/ShawThua/dsh-reconnect-guard) | 宿主重启后，已打开的标签页拿的还是旧 launch token，每个请求都回 `401`，页面变黑。检测到之后把标签页送到已配置的 portal 落地页换新 token。没有配置 `portalUrls` 时不动作。 | 有 portal（`?go=1`）的 DSH 网页端宿主 |

## 一次宿主重启前后怎么配合

以更新器的安装、看门狗重启或手动重启为例：

1. `dsh-web-updater` 装好新版本，把宿主拉起来。
2. 仍然开着的标签页还在发旧 token，收到 `401`。
3. `dsh-reconnect-guard` 把这个标签页送到 portal，portal 带着当前 token 把它送回来。
4. 页面重新载入同一个会话，`dsh-draft-persistence` 把最后存到宿主的未发送文字恢复出来。

三个插件各做一件事，彼此没有依赖：

- 不装更新器，另外两个照样工作，只是更新要手动做；
- 不装 reconnect-guard，重启后手动从 portal 重新进；
- 不装草稿持久化，整页跳转或刷新会丢掉只存在于输入框里的文字。

## 安装

每个插件一条命令，装完重启宿主：

```bash
dsh plugin --profile web add dsh-web-updater
dsh plugin --profile web add dsh-draft-persistence
dsh plugin --profile web add dsh-reconnect-guard
```

也可以在插件管理器界面（设置 → 插件）或 `plugin_manager` 工具里按包名添加。`dsh-reconnect-guard` 在配置好 `portalUrls` 之前不动作，配置方法见它的 README。

每个插件的要求、接口、配置和限制都在各自的 README 里：

- [dsh-web-updater](https://github.com/ShawThua/dsh-web-updater/blob/main/README.zh-CN.md) — Windows；在 DSH 网页端自己的界面里更新宿主。
- [dsh-draft-persistence](https://github.com/ShawThua/dsh-draft-persistence/blob/main/README.zh-CN.md) — 把输入框草稿存到宿主。
- [dsh-reconnect-guard](https://github.com/ShawThua/dsh-reconnect-guard/blob/main/README.zh-CN.md) — 宿主重启后经 portal 自动换 token。

English: [SETUP.md](SETUP.md)

## 许可证

MIT
