# SideStore

> SideStore is an *untethered, community driven* alternative app store for non-jailbroken iOS devices 

[![License: AGPL v3](https://img.shields.io/badge/License-AGPL%20v3-blue.svg)](https://www.gnu.org/licenses/agpl-3.0)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](https://makeapullrequest.com)
[![Nightly SideStore build](https://github.com/SideStore/SideStore/actions/workflows/nightly.yml/badge.svg)](https://github.com/SideStore/SideStore/actions/workflows/nightly.yml)
[![.github/workflows/beta.yml](https://github.com/SideStore/SideStore/actions/workflows/beta.yml/badge.svg)](https://github.com/SideStore/SideStore/actions/workflows/beta.yml)
[![Discord](https://img.shields.io/discord/949183273383395328?label=Discord)](https://dis.sidestore.io)

![Alt](https://repobeats.axiom.co/api/embed/3a329ce95955690b9a9366f8d5598626a847d96c.svg "Repobeats analytics image")

SideStore is an iOS application that allows you to sideload apps onto your iOS device with just your Apple ID. SideStore resigns apps with your personal development certificate, and then uses a [specially designed VPN](https://github.com/jkcoxson/em_proxy) in order to trick iOS into installing them. SideStore will periodically "refresh" your apps in the background, to keep their normal 7-day development period from expiring.

SideStore's goal is to provide an untethered sideloading experience. It's a community driven fork of [AltStore](https://github.com/rileytestut/AltStore), and has already implemented some of the community's most-requested features.

(Contributions are welcome! 🙂)

## Requirements
- Xcode 15
- iOS 14+
- Rustup (`brew install rustup`)

Why iOS 14? Targeting such a recent version of iOS allows us to accelerate development, especially since not many developers have older devices to test on. This is corrobated by the fact that SwiftUI support is much better, allowing us to transistion to a more modern UI codebase.
## Project Overview

### SideStore
SideStore is a just regular, sandboxed iOS application. The AltStore app target contains the vast majority of SideStore's functionality, including all the logic for downloading and updating apps through SideStore. SideStore makes heavy use of standard iOS frameworks and technologies most iOS developers are familiar with.

### EM Proxy
[EM Proxy](https://github.com/jkcoxson/em_proxy) powers the defining feature of SideStore: untethered app installation. By leveraging a custom-built App Store app with additional entitlements ([LocalDevVPN](https://github.com/jkcoxson/LocalDevVPN)) to create the VPN tunnel for us, it allows SideStore to take advantage of [Jitterbug](https://github.com/osy/Jitterbug)'s loopback method without requiring a paid developer account.

### Minimuxer
[Minimuxer](https://github.com/jkcoxson/minimuxer) is a lockdown muxer that can run inside iOS’s sandbox. It replicates Apple’s usbmuxd protocol on macOS to “discover” devices to interface with LocalDevVPN on-device.

### Roxas
[Roxas](https://github.com/rileytestut/roxas) is Riley Testut's internal framework from AltStore used across many of their iOS projects, developed to simplify a variety of common tasks used in iOS development.

We're hoping to eventually eliminate our dependency on it, as it increases the amount of unnecessary Objective-C in the project.

## Contributing/Compilation Instructions

Please see [CONTRIBUTING.md](./CONTRIBUTING.md)

## 文档与开发进度

文档总览见 [文档索引.md](./文档索引.md)，分类经验见 [经验/](./经验/)。

【当前开发进度】
- v0.7.6：修复 SideBackup 启动报 `App Group is not configured`。内嵌 `SideBackup.ipa`
  在 `CODE_SIGNING_ALLOWED=NO` 归档里未签名，SideSign 会删掉 App 二进制中不存在的
  `application-groups`；现在 Makefile 在打包前用 `ldid` 预签
  `group.com.SideStore.SideStore`，并修正 `ipa-sidebackup` 从已签名目录复制。
  重打 `LiveContainer+SideStore-0.7.6-ent.ipa`。详见
  [docs/20261203-1739-SideBackup缺少AppGroup权限-豆包.md](./docs/20261203-1739-SideBackup缺少AppGroup权限-豆包.md)。
- v0.7.5：配对协议兜底。lockdown 握手失败且设备上存在 RPPairing 配对文件时，启动/刷新会自动
  切换 `.rppairing` 重连一次；`migratePairingFiles()` 改为“迁移成功才删 legacy 原文件”，
  避免解析失败把唯一配对记录删掉。重打 `LiveContainer+SideStore-0.7.5-ent.ipa`。
  四层失败完整复盘见
  [docs/20261203-1357-四层失败完整复盘与0.7.5协议兜底-豆包.md](./docs/20261203-1357-四层失败完整复盘与0.7.5协议兜底-豆包.md)。
- 2026-12-03：修复安装后刷新/装 App 报 `VPN Connection Error: Lockdown session failed`
  （BrokenPipe / early eof）。设备上 `PairingFile_RemoteRP.plist` 丢失，只剩 9581 字节
  `ALTPairingFile.mobiledevicepairing`，SideStore 因此从 `.rppairing` 切到 `.lockdown`
  走 62078，被对端断开。恢复 439 字节 RPPairing 配对文件后连接恢复正常。
  详见 [docs/20261203-1341-配对文件协议错配导致VPN连接报错-豆包.md](./docs/20261203-1341-配对文件协议错配导致VPN连接报错-豆包.md)。
- v0.7.4：修复重签包启动即弹 `App Group Container Inaccessible`。运行时权限取自主程序
  entitlements，重签后拿不到 `group.com.SideStore.SideStore` 时 `containerURL(...)` 为 nil，
  而上游已拒绝私有兜底库。现改为“优先 App Group，缺失则降级 `Application Support/Database`”，
  `loadPersistentStores()` 只告警不中断。重打 `LiveContainer+SideStore-0.7.4.ipa`。
- v0.7.4-ent：更正实际安装方式为 SideStore 自签。SideStore 只读主程序代码签名里的
  entitlements，未签名 IPA 不会申请 App Group；打包时改用 `ldid` 预签
  `application-groups=group.com.SideStore.SideStore`，让 SideStore 安装时能申请共享组。
- v0.7.2：卸载“假失败”修复。`installation_proxy` 卸载成功，但收尾的
  `RemoveBackupDataOperation`（删 `<AppGroup>/Backups/<bundleID>`）失败会把整条流水线判失败，
  列表记录也不摘除。现改为非致命：失败只记 `[WARN]`，并递归 `chflags(0)`/`chmod(0755)` 兜底再删。
  同步变基上游 `044bd72a`（SDK 27.2）。
- v0.7.1：修复 YouTube 等把 `.appex` 放在非标准目录（`Extensions/`）的 IPA 安装失败问题
  （`IXErrorDomain Code=8 Mismatched bundle IDs`）。
- 详细记录：[docs/20261203-0505-当前开发进度-豆包.md](./docs/20261203-0505-当前开发进度-豆包.md)

【下一步待实现】
- 真机回归 0.7.6：验证备份流程能正常启动 SideBackup、完成备份/恢复；
  验证内嵌 SideBackup.ipa 的 App Group entitlement 在安装后仍存在。
- 真机回归 0.7.5：验证“只剩 lockdown 配对文件”时能自动切 RPPairing 并恢复刷新；
  验证 legacy 迁移失败时原文件仍在。
- 配对协议：`fetchPairingFile()` 在无显式偏好时保持 RPPairing 优先；显式选择
  `.lockdown` 时仍尊重用户设置，由失败兜底负责切换。
- 真机验证 0.7.5 启动/登录/安装/卸载；启动时打印实际 entitlements 与数据库目录；
  设置页提示“共享库/私有库”；签名侧 App Group 根治；私有库→共享库迁移；打包脚本化。
- 详细记录：[docs/20261203-0505-下一步待实现-豆包.md](./docs/20261203-0505-下一步待实现-豆包.md)、
  [docs/20261203-1357-四层失败完整复盘与0.7.5协议兜底-豆包.md](./docs/20261203-1357-四层失败完整复盘与0.7.5协议兜底-豆包.md)

## Licensing

This project is licensed under the **AGPLv3 license**.
