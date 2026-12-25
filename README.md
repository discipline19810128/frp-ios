# frp iOS 客户端

[![iOS Build](https://github.com/discipline19810128/frp-ios/actions/workflows/ios-build.yml/badge.svg)](https://github.com/discipline19810128/frp-ios/actions/workflows/ios-build.yml)

在 iPhone 上直接运行 [frp](https://github.com/fatedier/frp)（v0.72.1）的客户端：复用 frpc 核心
（`github.com/fatedier/frp/client`），用 SwiftUI 做界面，支持配置服务器、代理规则与访问者规则
（tcp/udp/http/https、stcp/sudp/xtcp），可查看状态与日志。

> 说明：本 App 只在前台运行时保持连接，切到后台后连接会断开，回到 App 重新点「启动」即可。
> App 不内置任何服务器或凭据，全部由使用者自行填写。

## 真机示例（截图）

iPhone 17 Pro Max（iOS 27.3.1）真机运行效果：

| 服务器与规则配置 | 控制、状态与日志 |
| --- | --- |
| <img src="docs/screenshots/config.png" width="300" alt="服务器与规则配置"> | <img src="docs/screenshots/control.png" width="300" alt="控制、状态与日志"> |

真实使用：在 iPhone 上用 STCP 访问者接入 Windows 桌面主机。其中「STCP 访问者配置」为 frp-ios 界面截图，「编辑主机」「正在连接」「已连接」为 Orca 软件（Orca iOS 客户端）界面截图。

| frp-ios：STCP 访问者配置 | Orca：编辑主机 | Orca：正在连接 | Orca：已连接（直连 · LAN） |
| --- | --- | --- | --- |
| <img src="docs/screenshots/usage-visitor-stcp.png" width="200" alt="frp-ios：STCP 访问者配置"> | <img src="docs/screenshots/usage-host-edit.png" width="200" alt="Orca：编辑主机"> | <img src="docs/screenshots/usage-host-connecting.png" width="200" alt="Orca：正在连接"> | <img src="docs/screenshots/usage-host-connected.png" width="200" alt="Orca：已连接（直连 · LAN）"> |

## 安装

App 提供的是**未签名 IPA**，装到未越狱的 iPhone 前需要用自己的 Apple ID 自签。
下面三种方式任选其一。

### 方式一：下载 Release 里的 IPA（推荐）

1. 打开 [Releases](https://github.com/discipline19810128/frp-ios/releases) 页面，下载最新版本的
   `FrpMobile-unsigned.ipa`。
2. 在电脑上用自签工具安装到 iPhone，例如 [Sideloadly](https://sideloadly.io/)、AltStore 等：
   - 连接 iPhone，把 `FrpMobile-unsigned.ipa` 拖进工具，填入自己的 Apple ID，点 Start；
   - 第一次需要在 iPhone 的「设置 → 通用 → VPN 与设备管理」里信任对应的开发者证书；
   - 免费 Apple ID 签名的 App 7 天有效，到期后重新签名安装即可（付费开发者账号为 1 年）。
3. 安装完成后，在 iPhone 上打开 **FrpMobile**。

### 方式二：从 GitHub Actions 下载构建产物

没有 Release 时，也可以在 [Actions](https://github.com/discipline19810128/frp-ios/actions/workflows/ios-build.yml)
页面点开最近一次成功的构建，在页面底部 **Artifacts** 下载 `FrpMobile-build`，解压后得到：

- `FrpMobile-unsigned.ipa`：真机安装包，按方式一用 Sideloadly 等工具自签安装；
- `FrpMobile.app`：模拟器版 App（仅 Xcode 模拟器用）；
- `FrpCore.xcframework`：Go 侧的框架产物。

### 方式三：自行构建（macOS + Xcode）

需要 macOS、Xcode（15/16+，含命令行工具）和 Go ≥ 1.26：

```bash
# 1. 把 fatedier/frp 克隆到本仓库的同级目录 ../frp
git clone --branch v0.72.1 https://github.com/fatedier/frp.git ../frp

# 2. 生成 FrpCore.xcframework
./scripts/build-framework.sh

# 3. 打开 Xcode 工程
open FrpMobile/FrpMobile.xcodeproj
```

在 Xcode 里选中 `FrpMobile` target → Signing & Capabilities 选择自己的 Team，把 Bundle Identifier
从 `com.example.frpmobile` 改成自己的，然后选择真机运行即可。更详细的构建说明见
[TECHNICAL.md](TECHNICAL.md)。

## 使用步骤

1. 打开 App，在「服务器」里填写 frps 地址、端口和 token，选择传输协议（默认 `tcp`）和 TLS
   （默认开启），可点右上角「校验配置」检查。
2. 按需添加规则：
   - **代理规则**：把 frps 上暴露的端口（tcp/udp 的 remotePort）或域名（http/https）转发到本机服务；
   - **访问者规则**：在 iPhone 本机 `127.0.0.1:bindPort` 监听，经 frps 访问远端 stcp/sudp/xtcp 服务。
3. 点「启动」建立连接，在「状态」和「日志」里查看结果；修改配置后点「应用配置并重载」。

### 真机示例：用 STCP 访问者连到 Windows 桌面主机

1. 远端（Windows）的 frpc 配一个 stcp 代理，指向桌面主机上的服务；
2. 在 iPhone 的 frp-ios 里添加访问者规则：类型 `stcp`、填对应的 serverName 和 secretKey，
   bindPort 填 `6768`（本机监听 `127.0.0.1:6768`）；
3. 点「启动」，在 Orca iOS 客户端里编辑主机，地址填 `127.0.0.1:6768`；
4. 连接成功后显示「已连接 · 直连 · LAN」，如上文截图所示。

## 已知限制

- 只在前台运行有效；切后台/锁屏后连接会断开。
- 部分蜂窝或企业网络会限制 UDP，推荐使用 `tcp` + TLS。
- token / secretKey 目前保存在 App 的 UserDefaults 中。

---

技术细节（架构、Go 绑定层、构建流程、已验证项与待办）见 [TECHNICAL.md](TECHNICAL.md)。
