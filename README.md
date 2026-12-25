# frp iOS 客户端

[![iOS Build](https://github.com/discipline19810128/frp-ios/actions/workflows/ios-build.yml/badge.svg)](https://github.com/discipline19810128/frp-ios/actions/workflows/ios-build.yml)

## 背景与动机

本项目是基于 [fatedier/frp v0.72.1](https://github.com/fatedier/frp/releases/tag/v0.72.1) 的 iOS 扩展：
复用其 frpc 客户端核心（`github.com/fatedier/frp/client`），为 iPhone 提供原版没有的客户端。

frp 官方提供了 Windows、Linux、macOS 等平台的客户端，但一直没有 iOS（iPhone）客户端。日常使用中，
我需要在 iPhone 上也能使用 frpc 的功能（如通过 frps 访问内网服务、端口转发、stcp/sudp/xtcp 等），
因此基于 v0.72.1 的客户端核心做了这个项目：用 gomobile 把 frpc 核心封装成 XCFramework，再配合
SwiftUI 界面，让 iPhone 也可以直接运行 frpc。

## 项目简介

本仓库包含基于 frpc 核心（`github.com/fatedier/frp/client`）的 iPhone 客户端：
Go 侧用 gomobile 可绑定的导出包封装 `client.Service`，iOS 侧是 SwiftUI 源码 + 可直接打开的 Xcode 工程。

> **独立仓库说明**：本仓库从 frp 仓库的 `ios/` 目录拆出，文件位于仓库根目录。构建 Go module 前请把
> `fatedier/frp` 克隆到本仓库的同级目录 `../frp`（`go.mod` 中 `replace github.com/fatedier/frp => ../frp`）；
> 下文路径按仓库根目录（即原 `ios/` 目录）理解。

> 结论先行：**前台形态可行**。frpc 核心是纯 Go（无 cgo）、可直接用 `gomobile bind -target=ios`
> 打成静态 XCFramework，在 App 内复用真实的 frpc 登录/代理/访问者逻辑；已完成 Go 侧交叉编译与
> 端到端测试，并在 macOS + Xcode 上完成 `gomobile bind`、Xcode 编译及模拟器 / iPhone 真机运行验证。

## 截图

iPhone 真机运行效果（iPhone 17 Pro Max，iOS 27.3.1）：

| 服务器与规则配置 | 控制、状态与日志 |
| --- | --- |
| <img src="docs/screenshots/config.png" width="300" alt="服务器与规则配置"> | <img src="docs/screenshots/control.png" width="300" alt="控制、状态与日志"> |

真实使用：在 iPhone 上用 STCP 访问者接入 Windows 桌面主机。其中「STCP 访问者配置」为 frp-ios 界面截图，「编辑主机」「正在连接」「已连接」为 Orca 软件（Orca iOS 客户端）界面截图。

| frp-ios：STCP 访问者配置 | Orca：编辑主机 | Orca：正在连接 | Orca：已连接（直连 · LAN） |
| --- | --- | --- | --- |
| <img src="docs/screenshots/usage-visitor-stcp.png" width="200" alt="frp-ios：STCP 访问者配置"> | <img src="docs/screenshots/usage-host-edit.png" width="200" alt="Orca：编辑主机"> | <img src="docs/screenshots/usage-host-connecting.png" width="200" alt="Orca：正在连接"> | <img src="docs/screenshots/usage-host-connected.png" width="200" alt="Orca：已连接（直连 · LAN）"> |

## GitHub Actions 自动构建

推送到 `main`、提交 tag（`v*`）、提交 PR 或在 Actions 页面手动触发（workflow_dispatch）时，
`.github/workflows/ios-build.yml` 会在 GitHub 托管的 `macos-latest` runner 上自动执行：

1. 检出本仓库，并把 `fatedier/frp` `v0.72.1` 检出到同级 `../frp`（满足 `go.mod` 的 `replace`）
2. 安装 Go 1.27.5 + gomobile，运行 `gomobile bind -target=ios` 生成 `FrpCore.xcframework`（设备 arm64 + 模拟器）
3. `go vet ./... && go test -count=1 ./...`
4. `xcodebuild` 编译真机版 `FrpMobile.app`（未签名）并打包成 `FrpMobile-unsigned.ipa`
5. `xcodebuild` 编译模拟器版 `FrpMobile.app`

构建完成后在 Actions run 页面下载 artifact **`FrpMobile-build`**，包含：

- `FrpMobile-unsigned.ipa`：未签名真机 IPA，用 Sideloadly 等工具自签后安装（免费 Apple ID 7 天有效）
- `FrpCore.xcframework`：gomobile 生成的 Go 框架
- `FrpMobile.app`：模拟器版 App（解压后用 `xcrun simctl install` 安装到模拟器）

### 发布到 Releases

推送 `v*` 格式的 tag 时，workflow 会自动创建 GitHub Release 并附上以下下载文件（也可在 Actions 页面
手动运行 workflow_dispatch 并填写 `release_tag`）：

- `FrpMobile-unsigned.ipa`
- `FrpCore.xcframework.zip`
- `FrpMobile-simulator.zip`

```bash
git tag v0.1.0
git push origin v0.1.0
```

> GitHub Packages 只支持容器/ npm / Maven 等包格式，不适配 IPA / XCFramework，因此 iOS 构建产物放在
> **Releases** 里；未签名的 IPA 仍需自签或 Apple 开发者签名后才能装到真机。

> 说明：未签名 IPA 无法直接装到未越狱的 iPhone，需要 Apple 签名；如果以后有付费开发者账号，
> 可以在 repository secrets 里配置证书和描述文件，在 workflow 里加一步签名 / TestFlight 上传。

---

## 1. 仓库调研

### 1.1 现有 mobile / iOS / Android 相关代码

仓库里**没有任何** gomobile、iOS 或 Android 客户端代码/文档，只有两处 Android 兼容逻辑：

- `pkg/util/system/system_android.go:32`：Android 上的时区/DNS 兼容补丁（`fixTimezone`、`fixDNSResolver`）。
- `pkg/util/system/system.go:15`：`//go:build !android`，非 Android 平台 `EnableCompatibilityMode()` 为空实现。
- `Makefile.cross-compiles:5`：交叉编译矩阵里有 `android:arm64`（纯 `CGO_ENABLED=0 go build` 的 CLI 二进制）。

没有 `ios` 构建标签、没有 `golang.org/x/mobile` 依赖、仓库内无 `import "C"` / `#cgo`（全仓 grep 命中 0）。

### 1.2 frpc 入口与可复用 API

frpc 的实际启动链路非常薄，核心 API 可以直接复用：

| 位置 | 内容 |
| --- | --- |
| `cmd/frpc/main.go:23` | CLI 入口，仅调用 `system.EnableCompatibilityMode()` + `sub.Execute()` |
| `cmd/frpc/sub/root.go:137` | `runClientWithAggregator`：加载配置、建 `ConfigSource`/`Aggregator`、校验、启动 |
| `cmd/frpc/sub/root.go:185` | `startServiceWithAggregator`：`client.NewService(...)` + `svr.Run(ctx)` |
| `client/service.go:67` | `ServiceOptions`：`Common`、`ConfigSourceAggregator`、`UnsafeFeatures` 等 |
| `client/service.go:168` | `NewService(options)` |
| `client/service.go:247` | `Run(ctx)`：登录、重连、Web/指标服务、vnet、`defer svr.stop()` |
| `client/service.go:453` | `UpdateConfigSource(common, proxies, visitors)`：只热更新代理/访问者，**不切换服务器/token** |
| `client/service.go:495` | `GracefulClose(d)`：取消 `Run` 并释放连接/本地监听 |
| `client/service.go:566` | `StatusExporter()`：按代理名查询运行时状态（`WorkingStatus`） |
| `client/service.go:48` | `init()`：设置 `crypto.DefaultSalt` 与 quic-go 环境变量 |
| `pkg/config/load.go:346` | `LoadClientConfigResult(path, strict)`：解析 YAML/JSON/TOML + 模板 + legacy INI |
| `pkg/config/v1/validation/client.go:197` | `ValidateAllClientConfig`：与 frpc CLI 相同的校验 |
| `pkg/config/source/config_source.go:32` / `aggregator.go:35` | 内存配置源与聚合器（`NewService` 必需） |
| `pkg/util/log/log.go:35` | 全局 `log.Logger`，可替换输出 writer 与级别，用于把日志回传 App |

因此 Go 绑定层不需要重写协议，只做：配置解析/校验 → 构造 `source.Aggregator` →
`client.NewService` → 后台 `Run` / `GracefulClose`，并把 `pkg/util/log.Logger` 的输出重定向到内存环形缓冲 + 回调。

### 1.3 依赖与 cgo / iOS 构建影响

| 依赖 | 结论 | 依据 |
| --- | --- | --- |
| quic-go v0.65.0 | 纯 Go，无 cgo；用 UDP socket + crypto/tls | 模块缓存中 `import "C"` 命中 0；本机 `GOOS=ios go build ./pkg/...` 通过 |
| kcp-go/v5 v5.6.73 | 纯 Go（UDP），无 cgo | 同上 |
| gorilla/websocket | 纯 Go | 同上 |
| fatedier/golib | 纯 Go（日志/IO/网络工具） | 同上 |
| wireguard/tun（仅 `pkg/vnet`） | darwin 实现使用 utun `ControlSocket`，**能编译但 iOS 沙盒不可用** | `pkg/vnet/tun_darwin.go:31`；`GOOS=ios go list ./pkg/vnet` 选中 `tun_darwin.go`；绑定层已显式拒绝 `virtualNet` 配置 |
| `vishvananda/netlink` | 仅 Linux | `pkg/vnet/tun_linux.go` 仅 `linux` 构建 |
| `pkg/util/system` | iOS 走空实现 | `system.go:15` `!android` |
| 标准库 net/TLS | iOS 上 gomobile 使用 Xcode clang 做 cgo 链接，正常可用 | gomobile 对 Apple 平台强制 `CGO_ENABLED=1`，见 `x/mobile/cmd/gomobile/bind_test.go:199-202` |

关键点：

- 仓库自身 0 处 cgo；`GOOS=ios GOARCH=arm64 CGO_ENABLED=0 go build ./client/... ./pkg/...` 在本机
  Windows 上直接通过（见第 5 节），说明平台相关文件在 iOS 构建标签下都能编译。
- `gomobile bind` 在 Apple 平台会用 `iphoneos-clang` / `iphonesimulator-clang` 以
  `CGO_ENABLED=1 -buildmode=c-archive` 编译 `gobind` 生成的 ObjC 桥接代码，因此需要 macOS + Xcode；
  在非 macOS 上直接报 `-target=ios requires Xcode`（`x/mobile/cmd/gomobile/bind.go:145-147`）。
- `-target=ios` 会同时产出 `ios/arm64`（真机）与 `iossimulator/arm64`、`iossimulator/amd64`
  （模拟器）三个静态切片并合成 `.xcframework`（`x/mobile/cmd/gomobile/build.go:452-455`）。
- 运行时注意：`quic`/`kcp` 走 UDP，iOS 前台 App 可以发 UDP，但部分蜂窝/企业网络会限制 UDP；
  默认 UI 选择 TCP + TLS 最稳妥。
- `transport.tls` 默认开启；frps 没配证书时会自动生成自签证书，frpc 默认不校验证书（与 frpc CLI 行为一致）。

---

## 2. iOS 平台限制与可行产品形态

### 2.1 前台 / 后台

- iOS 会在 App 进入后台后很快挂起进程，TCP/UDP 连接和本地监听随之失效。
  `beginBackgroundTask` 只能额外争取几十秒；`BGAppRefreshTask` 不能维持长连接。
- 本骨架**不声明任何 `UIBackgroundModes`**：App 在前台时连接并转发；切后台后连接断开，
  回到前台需手动重新 `Start`（可后续在 `scenePhase == .active` 时自动启动）。
- 想要"常驻 VPN/代理"必须做 **Network Extension**（见 2.3）。

### 2.2 本地监听端口

- App 沙盒内监听 `127.0.0.1:<port>` 是允许的（无需特殊 entitlement）；visitors 绑定的本地端口
  供本机其他 App 连接（如 SSH 客户端、支持自定义地址的浏览器/工具）。
- 监听 `0.0.0.0` 或访问局域网地址会触发 iOS 14+ 的本地网络权限弹窗，因此 `Info.plist`
  已提供 `NSLocalNetworkUsageDescription`。
- 模拟器/真机上的端口与 Mac 本机不互通（模拟器共享 Mac 网络栈，真机独立）。

### 2.3 Network Extension（Packet Tunnel）是否必要

- **只是"连接 frps + 配置代理/访问者规则 + 端口转发"**：不需要 Network Extension，普通 App 即可，
  本骨架采用此形态。
- **想要系统级 VPN/全局代理（所有 App 流量走 frp、提供本地 SOCKS/HTTP 或 TUN）**：需要
  `NEPacketTunnelProvider`（或 `NEAppProxyProvider`）：
  - 需要付费开发者账号 + Apple 审批的 `com.apple.developer.networking.networkextension`
    entitlement（`packet-tunnel-provider`）；App Store 对 VPN 类应用审核严格（中国大陆区更受限）。
  - Extension 是独立进程，内存上限很紧（Packet Tunnel 约 15 MB 量级），Go 运行时 + frp 在这种
    限额下需要实测。
  - frp 自带 `virtualNet` 依赖 `golang.zx2c4.com/wireguard/tun` 的 utun ControlSocket，
    **在 App 沙盒 / NE 中不可用**；要做全局 VPN 必须把 vnet 改成基于 `NEPacketTunnelProvider.packetFlow`
    + 用户态 TCP/IP 栈（如 gVisor netstack / wireguard-go netstack），工作量和风险都大，本骨架未做。
- 结论：NE 不是本客户端第一版的必要条件；先做前台 App 验证需求。

### 2.4 App Store 审核与分发风险

- 前台联网工具本身通常可过审（需隐私政策、隐私清单、`ITSAppUsesNonExemptEncryption` 声明；
  标准 TLS 属豁免加密，`Info.plist` 已设为 `false`）。
- 风险点：带有代理/VPN 能力描述的 App 在中国区 App Store 可能被拒/下架；审核可能要求说明用途。
  个人自用可考虑 TestFlight 或自签（免费 Apple ID 签名 7 天有效，付费账号 1 年）。
- 不要把 frps 或任何服务器凭据打进 App；让用户自行填写 serverAddr/token。
- 当前 token/secretKey 存在 `UserDefaults`，正式发布前应迁移到 Keychain。

### 2.5 可行的产品形态

1. **推荐 —— 配置编辑 + 前台 frpc（已实现骨架）**
   - 填 serverAddr / serverPort / token / 传输协议 / TLS；
   - `proxies`：tcp/udp/http/https，把 frps 上暴露的端口或域名转发到本机/指定地址；
   - `visitors`（iPhone 上最实用）：stcp/sudp/xtcp 在手机 `127.0.0.1:bindPort` 监听，经 frps
     访问远端 frpc 发布的服务（例如家里 NAS 的 SSH/HTTP、内网管理页）；
   - 启动/停止/重载 + 状态 + 日志；前台运行有效。
2. **本地 SOCKS/HTTP 代理（需额外设计，未实现）**
   - 注意：frpc 的 `socks5` / `http_proxy` 插件（`pkg/plugin/client/socks5.go:38`、
     `pkg/plugin/client/http_proxy.go:74`）是在**服务端转发回来的 work conn 上**处理连接的，
     也就是"让 frps 暴露的端口变成 SOCKS/HTTP 代理"，并不是在手机本地监听 SOCKS。
   - 想在本机得到 SOCKS/HTTP 代理，有两条路：
     a) 在远端 frpc 上配 `type = stcp` + `plugin = socks5`（或 `http_proxy`），手机端加一个
        stcp visitor 绑定 `127.0.0.1:1080`；手机连 1080 即可经 frp 得到由远端 frpc 出网的
        SOCKS5/HTTP 代理（需要一台配合的服务器侧 frpc）；
     b) 在 App 内自己实现本地 HTTP CONNECT/SOCKS5 监听，再通过 visitors/xtcp 拨号（或直接把
        代理流量转给 a)）。这属于下一步工作。
   - iOS 不允许 App 自动改系统代理；可让用户手动把 Wi-Fi 的 HTTP 代理指向 `127.0.0.1:<port>`
     （仅前台有效、并非所有流量都走代理），或做 Network Extension。
3. **Network Extension 全局 VPN**：面向"手机全局翻墙/内网穿透"的终极形态，成本最高（entitlement、
   netstack、内存、审核），建议在形态 1 验证后再评估。

---

## 3. Go 绑定包设计（`ios/core`）

`go.mod` 是**独立 module**（`replace github.com/fatedier/frp => ../frp`），frp 仓库的
`go.mod` / `go.sum` 未改动；`golang.org/x/mobile/cmd/gobind` 以 Go `tool` 指令声明在本 module 中。

导出 API（全部只使用 gomobile 支持的 string/bool/接口类型，错误以字符串返回，避免 Swift 对
`NSError**` C 函数的导入差异）：

| Go 函数 | 生成的 ObjC 符号（`-prefix Frp`） | 说明 |
| --- | --- | --- |
| `Version() string` | `FrpCoreVersion` | 内嵌 frp 版本（当前 0.72.1） |
| `ValidateConfig(json) string` | `FrpCoreValidateConfig` | 用 frp 自己的 loader/validator 校验；空串=成功 |
| `Start(json) string` | `FrpCoreStart` | 校验后后台启动；空串=成功 |
| `Stop()` | `FrpCoreStop` | `GracefulClose` 并等待退出（最多 5s） |
| `Reload(json) string` | `FrpCoreReload` | 校验后完整 stop+start（因 `UpdateConfigSource` 不切服务器/token） |
| `Status() string` | `FrpCoreStatus` | `stopped/starting/connecting/connected/reconnecting/stopping/error` |
| `IsRunning() bool` | `FrpCoreIsRunning` | 是否有活跃 service |
| `LastError() string` | `FrpCoreLastError` | 最近一次非预期退出的错误 |
| `Logs() string` / `ClearLogs()` | `FrpCoreLogs` / `FrpCoreClearLogs` | 最近 500 行环形缓冲 |
| `SetLogHandler(h)` | `FrpCoreSetLogHandler` | 回调接口 `FrpCoreLogHandler.onLog:`，可在任意 goroutine 调用 |
| `ProxyStatusJSON() string` | `FrpCoreProxyStatusJSON` | 各代理运行时状态（JSON 数组） |

移动端定制与保护（`parseConfig`）：

- 强制 `loginFailExit=false`：服务器暂时不可达时持续重试，而不是直接退出；
- 关闭 `webServer` / `metricsServer` 监听；
- 日志强制 `console`（实际由进程内 writer 捕获，不写沙盒文件）；
- 拒绝 `virtualNet`、`includes`、`store`（iOS 沙盒/TUN 不适用）；
- 使用与 frpc CLI 相同的 `security.NewUnsafeFeatures(nil)` 与 `ValidateAllClientConfig`；
- 配置在 App 沙盒临时目录落一个短命 `frpc.json` 再走 `LoadClientConfigResult`，完整复用
  模板/默认值/legacy 解析/严格模式/重名检查逻辑。

> 未做 `UpdateConfigSource` 热重载：frp 的该方法只替换 proxies/visitors，不会重连新 server/token，
> 因此 `Reload` 采用 stop+start，行为对所有字段一致。后续可在"仅规则变更"时走 hot reload 减少断线。

---

## 4. 目录结构与文件清单

```
ios/
├── .gitignore
├── README.md                              # 本文件（调研 + 构建说明）
├── go.mod / go.sum                        # 嵌套 module（不污染根 go.mod）
├── core/
│   ├── bridge.go                          # gomobile 可绑定导出包（FrpCore* API）
│   └── bridge_test.go                     # 校验/端到端测试（内嵌真实 frps + echo）
├── scripts/
│   └── build-framework.sh                 # macOS 上生成 FrpCore.xcframework
└── FrpMobile/
    ├── FrpMobile.xcodeproj/
    │   └── project.pbxproj                # Xcode 工程（iOS 16+，自动签名占位）
    ├── Frameworks/
    │   └── .gitkeep                       # 生成物 FrpCore.xcframework 放这里（已 gitignore）
    └── FrpMobile/
        ├── FrpMobileApp.swift             # @main SwiftUI App
        ├── Models.swift                   # frp 配置 JSON 模型 + 持久化 + 状态模型
        ├── ClientViewModel.swift          # 调 FrpCore* API、日志回调、状态轮询
        ├── ContentView.swift              # 主界面：服务器/代理/访问者/控制/状态/日志
        ├── ProxyRuleEditorView.swift      # 代理规则编辑（tcp/udp/http/https）
        ├── VisitorRuleEditorView.swift    # 访问者规则编辑（stcp/sudp/xtcp）
        ├── LogView.swift                  # 等宽日志滚动视图
        ├── Info.plist                     # 本地网络说明、导出合规、无后台模式
        ├── FrpMobile.entitlements         # 空 entitlements（将来 NE 在此扩展）
        └── Assets.xcassets/               # AppIcon / AccentColor 占位
```

界面生成给 Go 的 JSON 示例（Swift `FrpClientConfig` 编码）：

```json
{
  "serverAddr": "frps.example.com",
  "serverPort": 7000,
  "auth": {"method": "token", "token": "..."},
  "transport": {"protocol": "tcp", "tls": {"enable": true}},
  "log": {"to": "console", "level": "info"},
  "proxies": [
    {"name": "proxy-1", "type": "tcp", "localIP": "127.0.0.1", "localPort": 22, "remotePort": 6000}
  ],
  "visitors": [
    {"name": "visitor-1", "type": "stcp", "serverName": "ssh", "secretKey": "...", "bindAddr": "127.0.0.1", "bindPort": 2222}
  ]
}
```

---

## 5. 本机（Windows）已跑通的验证

环境：Windows 11 + 临时下载的便携 Go 1.27.5（`go.mod` 要求 `go 1.26.0`；本机原无 Go）。
因本机访问 `proxy.golang.org` 超时，使用 `GOPROXY=https://goproxy.io,direct` 下载依赖。
以下命令均在 `ios/` 目录执行（除特别说明）：

| 命令 | 结果 |
| --- | --- |
| `go build ./...` | 通过 |
| `go vet ./...` | 通过（无告警） |
| `gofmt -l .` | 无输出（已格式化） |
| `go test -count=1 -timeout 120s -v ./...` | 全部通过（5 个测试，约 0.5s） |
| `GOOS=ios GOARCH=arm64 CGO_ENABLED=0 go build ./core` | 通过（真机切片编译） |
| `GOOS=ios GOARCH=amd64 CGO_ENABLED=0 go build ./core` | 通过（Intel 模拟器切片编译） |
| `GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go run golang.org/x/mobile/cmd/gobind -lang=objc -outdir <tmp> -prefix Frp ./core` | 通过，生成 `FrpCore.objc.h`，确认导出符号为 `FrpCoreStart/Stop/Reload/Status/Logs/SetLogHandler/...` 与 `FrpCoreLogHandler.onLog:` |
| 仓库根目录 `GOOS=ios GOARCH=arm64 CGO_ENABLED=0 go build ./client/... ./pkg/...` | 退出码 0（frpc 核心包在 iOS 构建标签下全部可编译） |

`go test` 覆盖内容（`core/bridge_test.go`）：

- `TestValidateConfig`：合法配置通过；空配置、坏 JSON、非法 protocol、未知代理类型、virtualNet、
  store、字段类型错误均返回预期错误。
- `TestParseConfigMobileOverrides`：验证 `loginFailExit=false`、web/metrics 监听关闭、日志落 console。
- `TestStartStopEndToEnd`：进程内启动**真实 frps**（`server.NewService`）与 echo 服务 →
  `Start` → 等待 `connected`、日志回调收到 `login to server success`、代理状态 `running` →
  通过 frps `remotePort` 打通 TCP 回显 → `Reload` 新配置后新端口可用 → `Stop` 后状态 `stopped`、
  `ProxyStatusJSON()=="[]"`。
- `TestReloadWhenStoppedOnlyValidates`、`TestStartInvalidConfigDoesNotRun`。

**本机无法验证的部分**：

- `gomobile bind -target=ios`：必须在 macOS + Xcode（已从 x/mobile 源码确认非 macOS 会报
  `-target=ios requires Xcode`；本机 `gobind` 在 `GOOS=ios` 下因缺 clang 失败）。
- `GOOS=ios go vet`：Windows 上报 `ios/arm64 requires external (cgo) linking, but cgo is not enabled`。
- Swift 代码编译、Xcode 工程链接、模拟器/真机运行、iOS 上 QUIC/KCP/WebSocket/TLS 实际连通性、
  后台挂起行为、App Store 审核，均未验证。

---

## 6. 在 macOS 上完成的步骤

前置：macOS + Xcode（15/16+，含命令行工具）、Go ≥ 1.26（`go version`）、可访问 Go module proxy。

```bash
# 1. 进入仓库根目录并拉依赖（需先把 fatedier/frp 克隆到 ../frp）
cd <repo>
go mod download

# 2. 生成 FrpCore.xcframework（脚本会安装 gobind/gomobile 到 $(go env GOPATH)/bin）
chmod +x scripts/build-framework.sh
./scripts/build-framework.sh
# 等价手动命令（在仓库根目录下）：
#   go install golang.org/x/mobile/cmd/gomobile golang.org/x/mobile/cmd/gobind
#   export PATH="$(go env GOPATH)/bin:$PATH"
#   gomobile bind -target=ios -prefix Frp -o FrpMobile/Frameworks/FrpCore.xcframework ./core

# 3. 可选：在 Mac 上再跑一次 Go 侧检查
go vet ./... && go test -count=1 ./...

# 4. 打开 Xcode
open FrpMobile/FrpMobile.xcodeproj
```

Xcode 内：

1. 选中 `FrpMobile` target → Signing & Capabilities → 选择你的 Team；
2. 把 Bundle Identifier 从 `com.example.frpmobile` 改成自己的；
3. 确认 `Frameworks/FrpCore.xcframework` 在 "Frameworks, Libraries, and Embedded Content" 中，
   Embed 选项为 **Do Not Embed**（gomobile 产出的是静态 c-archive framework）；
4. 选择模拟器（Apple Silicon 用 arm64 切片）或真机（需签名）运行，iOS 16+；
5. 命令行构建（无签名模拟器）：
   ```bash
   xcodebuild -project FrpMobile/FrpMobile.xcodeproj -target FrpMobile \
     -sdk iphonesimulator -configuration Debug CODE_SIGNING_ALLOWED=NO build
   ```
   或真机：
   ```bash
   xcodebuild -project FrpMobile/FrpMobile.xcodeproj -target FrpMobile \
     -sdk iphoneos -configuration Debug DEVELOPMENT_TEAM=<TEAM_ID> build
   ```

启动后在 App 里填 frps 地址/端口/token、添加规则，点"启动"；日志与状态实时刷新。
可用 `ios/` 下 `go test` 或在本机起一个 frps（`make frps && ./bin/frps -c conf/frps.toml`）做联调。

---

## 7. 风险点与后续工作

1. **未在 Mac 上实际构建**：`gomobile bind` 的 cgo 编译/链接、Go 1.27 与 x/mobile 的组合、
   Swift 侧符号导入（`FrpCoreLogHandler.onLog(_:)`、C 函数名）均需首次 Mac 构建确认。
   `project.pbxproj` 已预加 `-framework Foundation/UIKit/Security/CoreFoundation`；若链接报缺符号，
   按报错补充系统 framework（常见还有 `SystemConfiguration`、`Network`）。
2. **Swift 未编译**：工程文件为手写，若 Xcode 提示签名/路径问题，检查
   `INFOPLIST_FILE=FrpMobile/Info.plist`、`FRAMEWORK_SEARCH_PATHS=$(PROJECT_DIR)/Frameworks`。
3. **iOS 运行时**：前台 TCP+TLS 是最稳路径；QUIC/KCP 走 UDP 在部分网络受限；切后台/锁屏连接会断，
   需要前台恢复时自动重启或后续接 Network Extension。
4. **安全**：token / secretKey 目前明文存 `UserDefaults`，建议迁移 Keychain；建议后续增加
   "仅允许 loopback bindAddr" 等约束（当前依赖 frp 校验，用户可填 0.0.0.0 触发本地网络权限）。
5. **热重载**：`Reload` 目前是完整重启；若规则变化频繁，可在桥接层比较 common 配置未变时调用
   `Service.UpdateConfigSource` 保留控制连接。
6. **App Store**：VPN/代理类审核与地区合规风险、隐私政策、加密出口合规需在提审前确认；
   建议先 TestFlight/自签验证。
7. **Network Extension 形态**（可选远期）：需要 entitlement、NE 扩展 target、用户态 TCP/IP 栈，
   并将 frp vnet 从 utun 改为 `packetFlow`，不建议作为第一版范围。
