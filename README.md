# frp iOS Client

[![iOS Build](https://github.com/discipline19810128/frp-ios/actions/workflows/ios-build.yml/badge.svg)](https://github.com/discipline19810128/frp-ios/actions/workflows/ios-build.yml)

**English** | [简体中文](README.zh-CN.md)

Run [frp](https://github.com/fatedier/frp) (v0.72.1) directly on your iPhone: a frpc client that reuses the
frpc core (`github.com/fatedier/frp/client`) with a SwiftUI interface. Configure the server, proxy rules
and visitor rules (tcp/udp/http/https, stcp/sudp/xtcp), then check status and logs in the app.

> The app keeps the connection only while it runs in the foreground. When you leave the app or close it,
> the connection is closed — see [Known limitations](#known-limitations--why-the-connection-drops-when-the-app-is-closed)
> for the details and the plan. The app ships with no server or credentials; you fill them in yourself.

## Real-device examples (screenshots)

Running on an iPhone 17 Pro Max (iOS 27.3.1):

| Server and rules | Controls, status and logs |
| --- | --- |
| <img src="docs/screenshots/config.png" width="300" alt="Server and rule configuration"> | <img src="docs/screenshots/control.png" width="300" alt="Controls, status and logs"> |

Real use: connecting from an iPhone to a Windows desktop host through an STCP visitor. The "STCP visitor
config" screenshot is the frp-ios app; the "Edit host", "Connecting" and "Connected" screenshots are from
the Orca software (Orca iOS client).

| frp-ios: STCP visitor config | Orca: Edit host | Orca: Connecting | Orca: Connected (direct · LAN) |
| --- | --- | --- | --- |
| <img src="docs/screenshots/usage-visitor-stcp.png" width="200" alt="frp-ios: STCP visitor config"> | <img src="docs/screenshots/usage-host-edit.png" width="200" alt="Orca: Edit host"> | <img src="docs/screenshots/usage-host-connecting.png" width="200" alt="Orca: Connecting"> | <img src="docs/screenshots/usage-host-connected.png" width="200" alt="Orca: Connected (direct · LAN)"> |

## Installation

The app is distributed as an **unsigned IPA**, so it has to be signed with your own Apple ID before it
can be installed on a non-jailbroken iPhone. Pick one of the three ways below.

### Option 1: Download the IPA from Releases (recommended)

1. Open the [Releases](https://github.com/discipline19810128/frp-ios/releases) page and download the latest
   `FrpMobile-unsigned.ipa`.
2. Install it on your iPhone from a computer with a sideloading tool such as
   [Sideloadly](https://sideloadly.io/) or AltStore:
   - connect the iPhone, drag `FrpMobile-unsigned.ipa` into the tool, enter your Apple ID and click Start;
   - on the iPhone, trust the developer certificate under Settings → General → VPN & Device Management;
   - an app signed with a free Apple ID is valid for 7 days — re-sign and reinstall when it expires
     (1 year with a paid developer account).
3. Open **FrpMobile** on the iPhone.

### Option 2: Download the build artifact from GitHub Actions

If there is no Release yet, open the [Actions](https://github.com/discipline19810128/frp-ios/actions/workflows/ios-build.yml)
page, pick the latest successful run and download `FrpMobile-build` from **Artifacts** at the bottom.
It contains:

- `FrpMobile-unsigned.ipa`: device build — sideload it as in Option 1;
- `FrpMobile.app`: simulator build (for the Xcode Simulator only);
- `FrpCore.xcframework`: the Go framework produced by gomobile.

### Option 3: Build it yourself (macOS + Xcode)

You need macOS, Xcode (15/16+, with command-line tools) and Go ≥ 1.26:

```bash
# 1. Clone fatedier/frp as a sibling directory ../frp of this repo
git clone --branch v0.72.1 https://github.com/fatedier/frp.git ../frp

# 2. Generate FrpCore.xcframework
./scripts/build-framework.sh

# 3. Open the Xcode project
open FrpMobile/FrpMobile.xcodeproj
```

In Xcode select the `FrpMobile` target → Signing & Capabilities → choose your Team, change the Bundle
Identifier from `com.example.frpmobile` to your own, then run on a device. For more build details see
[TECHNICAL.md](TECHNICAL.md).

## Usage

1. Open the app and fill in the frps address, port and token under "Server". Choose the transport protocol
   (`tcp` by default) and TLS (on by default). Tap "Validate config" in the top-right corner to check it.
2. Add rules as needed:
   - **Proxy rules**: forward a port exposed on frps (tcp/udp `remotePort`) or a domain (http/https) to a
     service on the phone;
   - **Visitor rules**: listen on `127.0.0.1:bindPort` on the iPhone and reach a remote stcp/sudp/xtcp
     service through frps.
3. Tap Start to connect and watch "Status" and "Logs". After editing the configuration, tap
   "Apply config and reload".

### Real-device example: connect to a Windows desktop host with an STCP visitor

1. On the remote side (Windows) configure an stcp proxy in frpc that points to the service on the desktop host;
2. In frp-ios on the iPhone add a visitor rule: type `stcp`, the matching serverName and secretKey, and
   bindPort `6768` (listens on `127.0.0.1:6768` on the phone);
3. Tap Start, then in the Orca iOS client edit the host with address `127.0.0.1:6768`;
4. Once connected it shows "Connected · Direct · LAN", as in the screenshots above.

## Known limitations — why the connection drops when the app is closed

This is a real problem the author hit while using the app, and it is a limitation of iOS rather than a bug
that can be fixed in the current version:

- **What you see**: after tapping Start and connecting, if you leave the app (switch to another app, go to
  the home screen, or lock the screen), the connection drops within seconds. If you close the app
  (swipe it away), the connection is closed immediately. Reopening the app does not reconnect
  automatically — you have to tap Start again.
- **Why**: iOS suspends a regular app shortly after it enters the background. The process is frozen, so
  its network sockets (the frpc connection to frps and the local `127.0.0.1` listener) stop working.
  When the app is force-quit, iOS terminates the process and every connection with it. A regular iOS app
  has no way to keep a long-lived network client running in the background: background modes do not allow
  an app to keep an arbitrary TCP/UDP client alive, and iOS gives an app at most a short grace period
  (tens of seconds) after it leaves the foreground.
- **What this means today**: keep the app in the foreground while you use the connection. If you leave the
  app and the connection drops, open the app again and tap Start to reconnect.
- **What is planned**: keeping the connection alive after the app is closed needs a **Network Extension**
  (a VPN-capable app extension), which requires a paid Apple Developer account and an
  Apple-approved Network Extension entitlement, plus moving frpc into the extension process with a
  smaller memory budget. The author plans to register an Apple Developer account and then publish the
  first official version, in which this limitation will be improved.

Other limitations:

- Some cellular and corporate networks block UDP; `tcp` + TLS is the most reliable choice.
- The token and secretKey are currently stored in the app's UserDefaults.

---

Technical details (architecture, Go bridge, build process, verified items and to-do list) are in
[TECHNICAL.md](TECHNICAL.md) (Chinese).
