# Apple GSA 登录与侧载经验

## -20970 不是账号密码错误

2026-12-25 起，Apple 的 GSA `init`/`complete` 密码交换请求若没有应用标识，直接返回 `-20970`（提示“账号信息输入错误”）。即使密码正确、Anisette provisioning 和 `get_headers` 都成功，也会在登录阶段卡住。

修复入口在 SideSign `Sources/DeveloperPortal/Authentication.swift` → `sendAuthenticationRequest`，为 `o == "init"` 和 `"complete"` 增加任意非空的应用标识头即可：

- `X-Apple-Client-App-Name`
- `X-Apple-I-Client-Bundle-Id`

不要把希望放在 SideStore 设置页的 `GrandSlam Auth App`（`X-Apple-App-Info`）上：它只用于后续 token/developer 请求，`sendAuthenticationRequest` 没有发送它。

## 排查顺序

1. 先看 Anisette：`/v3/client_info`、V3 provisioning、`/v3/get_headers` 是否成功；
2. 再看 SideSign 的 `init`/`complete` 是否带了应用标识头；
3. 若出现 `-29004`，再考虑 Apple 对新 macOS ADI identity 的接受率问题，不要和 `-20970` 混在一起排查。

## 本地构建

- SideStore 归档用 `CODE_SIGNING_ALLOWED=NO` 可成功产出未签名 `SideStore.app`；
- 组合包必须把 `SideStore.app` 改造成 `Frameworks/SideStoreApp.framework`（dylibify）并保留其 `OpenSSL.framework`、`SideBackup.ipa`、`LCAppInfo.plist`；
- 修完 SideSign 后，二进制里应能用 `strings` 搜到两个新 header 字符串，作为编译是否真正包含修复的硬校验。

## 0.7.2 补充（2026-12-29）

- 解析 p12 / ASN.1 数据时，长度字段必须检查非负、字节数上限和累加溢出，最后用 `length <= data.count - current` 判界，避免损坏数据导致 SIGTRAP。
- `useMainProfile` 模式下，扩展 Bundle ID 必须用“主 App 已签名 Bundle ID + 原扩展后缀”，且 Prepare 阶段映射表的键要和 Resign 阶段查询用的 ID 一致。
- 切换 Apple ID 或重建证书后，LiveContainer 的 `LCCertificateData` 仍是旧证书，启动任意 App 会报“已使用最新证书签名但签名无效”。到 LiveContainer 设置 → 免JIT模式 → 刷新来自SideStore的证书即可。

## 0.7.3 补充（2026-12-29）

- 归档构建使用 `CODE_SIGNING_ALLOWED=NO` 时，内嵌 `SideBackup.ipa` 的二进制没有签名，SideSign 会过滤掉 App Group 权限，SideBackup 启动报缺少 `group.com.SideStore.SideStore`。
- 归档后必须执行 `make fakesign-sidebackup`（或手动 `ldid -SSideBackup/SideBackup.entitlements` 对 `SideBackup.ipa/Payload/SideBackup.app/SideBackup` 假签名并回填 Zip）。

## 0.7.4 补充（2026-12-29）

- 组合包里 **主 App 自身**也必须先假签名带 App Group 与 keychain-access-groups entitlements，不只是扩展。归档 `CODE_SIGNING_ALLOWED=NO` 会导致主二进制完全无签名：
  1. SideStore 自更新时 `FetchProvisioningProfilesOperation.updateAppGroups` 读不到 `targetAppBundle.entitlements` 中的 app groups，直接跳过把 App Group 写进 profile；
  2. `ResignAppOperation` 的 SideSign 再按“原 App 有该 key 才保留”过滤，把 App Group 删掉；
  3. 覆盖升级后启动报 `missingAppGroup` / `App Group Container Inaccessible` 并 SIGABRT。
- 打包前用 `ldid -S` 给 `LiveContainer`、`LiveProcess`、`LaunchAppExtension`、`ShareExtension` 全部写入解析后的 entitlements（Team `F6T7TTHW2L`、`group.com.SideStore.SideStore`、`group.com.rileytestut.AltStore`、keychain 前缀 `F6T7TTHW2L.`）；解包后逐个 `ldid -e` 检查 App Group/Keychain 行，不能只看主 App 版本号。
- 覆盖升级失败后 SideStore 内置 Install from URL 已不可用，必须用同一 Team 的签名工具（iloader/Sideloadly 切到同一 Apple ID）覆盖安装；换 Team 会生成新 Bundle ID，撞免费账号 3 App 上限，不要用换 Team 或删既有 App 的方式绕过。
