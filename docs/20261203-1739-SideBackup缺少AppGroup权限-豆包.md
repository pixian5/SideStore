# SideBackup 缺少 App Group 权限，启动即报错

## 现象

在 LiveContainer 内触发 SideStore 的备份流程后，SideBackup 启动页直接显示：

```
SideBackup could not start
App Group is not configured. Bundle has no AppGroups entitlement
containing 'group.com.SideStore.SideStore'.
SideBackup was likely not resigned with the SideStore App Group entitlement.
```

App 本身没有崩溃，但 `ConsoleLog` 的 `determineLogFileURL()` 在第一步
`Bundle.main.altstoreAppGroup` 就返回 nil，备份/恢复完全无法进行。

## 根因

不是 SideStore 主程序没有 App Group，而是 **内嵌的 `SideBackup.ipa` 本身没有签名**。

1. `SideBackup.ipa` 由 Xcode 的 `Build SideBackup.ipa` 脚本阶段调用
   `make -B clean-sidebackup copy-sidebackup ipa-sidebackup` 生成。
2. 原来的 `ipa-sidebackup` 只把 `SideBackup.app` 复制进 Payload 并 `zip`，
   没有执行 `ldid` 预签；`CODE_SIGNING_ALLOWED=NO` 的归档里也没有 Xcode 签名。
3. SideSign 的 `AppBundleSigner.prepare()` 以 **provisioning profile 的 entitlements**
   为起点，但会删掉“App 二进制里不存在”的键；未签名的 SideBackup 没有任何
   entitlements，于是 `com.apple.security.application-groups` 被一起删掉。
4. 安装后的 SideBackup 二进制里没有 App Group，`Bundle.main.altstoreAppGroup` 为 nil，
   启动即抛 `appGroupNotConfigured`。

关键证据：

```sh
# 修复前：归档内 SideBackup.ipa 的主二进制
ldid -e SideBackup.app/SideBackup
# ldid.cpp(3434): _assert(): signature != NULL

# 修复后：
ldid -e SideBackup.app/SideBackup
# com.apple.security.application-groups = [group.com.SideStore.SideStore]
```

## 修复

### 1. Makefile 增加 SideBackup 预签

`Makefile`：

- 新增 `APP_GROUP_IDENTIFIER ?= com.SideStore.SideStore`。
- 新增 `sign-sidebackup`：把 `SideBackup/SideBackup.entitlements` 里的
  `$(APP_GROUP_IDENTIFIER)` 替换为真实值，写入 `build/SideBackup.entitlements`，
  再对 `SideBackup.app/SideBackup` 执行 `ldid -S`。
- `ipa-sidebackup` 依赖 `sign-sidebackup`，并且改为从已签名的
  `$(ALT_APP_DST)` 复制到 Payload（原实现从 `$(ALT_APP_SRC)` 复制，会把签名覆盖掉）。
- 打包前先 `rm -f` 旧 `build/SideBackup.ipa`，避免 zip 更新旧条目。

### 2. 版本与打包

- `Build.xcconfig`：`MARKETING_VERSION 0.7.5 → 0.7.6`，
  `CURRENT_PROJECT_VERSION 0705 → 0706`。
- 重新归档 SideStore 0.7.6；归档阶段日志出现
  `Pre-signing SideBackup with App Group group.com.SideStore.SideStore`。
- 单独编译 `AltWidgetExtension` 并植入 `SideStore.app/PlugIns/`，再打
  `LiveContainer+SideStore-0.7.6-ent.ipa`，避免 0.7.6 丢小组件。

## 校验

- 包内 SideStore：`0.7.6 (0706)`。
- 小组件：`com.kdt.livecontainer.LiveWidget` 存在。
- 内嵌 `SideBackup.ipa`：
  `com.apple.security.application-groups = [group.com.SideStore.SideStore]`。
- LC 主程序同样带 `group.com.SideStore.SideStore` + `get-task-allow`。
- `_CodeSignature` 目录数：0；`unzip -t` 通过。
- 产物：`/Users/x/code/LiveContainer/dist/LiveContainer+SideStore-0.7.6-ent.ipa`
- 大小：35 MB
- SHA-256：`85bcf492951080618ca70b837c7aa3e2f39a56dff9f68cbf1eaa170a144b11ca`

## 经验

- 任何会被 SideStore 二次签名的内嵌 helper IPA，都必须在打包时先 `ldid` 预签
  entitlements；SideSign 不会凭空给未签名 App 补 App Group。
- `ipa-sidebackup` 这类“签名后打包”的流程，打包源必须是签名后的目标目录，
  否则前面签完、后面又复制回未签名文件。
- 归档构建用 `CODE_SIGNING_ALLOWED=NO` 时，Xcode 不会处理
  `CODE_SIGN_ENTITLEMENTS` 里的 `$(APP_GROUP_IDENTIFIER)` 占位符，必须在 Makefile
  或打包脚本里显式替换。
