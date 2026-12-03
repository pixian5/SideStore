# SideStore 自签包缺少 App Group 权限（0.7.4-ent）

- 时间：2026-12-03 12:15
- 模型：豆包
- 更正：上一轮把安装方式判断成 Impactor，实际是 **SideStore 直接自签安装**。

## 链路

1. SideStore 安装 App 时走 `FetchProvisioningProfilesOperation.updateAppGroups`：
   ```swift
   var entitlements = context.customEntitlementsByBundleID[bundleID]
       ?? targetAppBundle.entitlements
   guard let applicationGroups = entitlements["com.apple.security.application-groups"] as? [String],
         !applicationGroups.isEmpty else { return appID }   // 直接跳过申请
   ```
2. `targetAppBundle.entitlements` 由 `CodeSignKit.MachOParser.entitlements(at:)` 从**主程序代码签名**
   的 `CSSLOT_ENTITLEMENTS` 读取，不读 `Info.plist` 的 `ALTAppGroups`。
3. 我们的归档是 `CODE_SIGNING_ALLOWED=NO` 产出，主程序**没有任何签名/entitlements**；
   于是 SideStore 认为这个 App 不需要 App Group，profile 里自然也没有
   `com.apple.security.application-groups`。
4. 运行时 `containerURL(forSecurityApplicationGroupIdentifier:)` 返回 nil →
   `altstoreSharedDirectory` 为 nil → 0.7.2 上游代码直接抛 `missingAppGroup`，卡在启动页。

`Info.plist` 的 `ALTAppGroups` 只对 Impactor 这类签名工具有意义，对 SideStore 无效——这是上一轮
判断错的关键点。

## 修复（打包层，不改代码）

打包时给主程序预签一份最小 entitlements：

```xml
<key>com.apple.security.application-groups</key>
<array><string>group.com.SideStore.SideStore</string></array>
<key>get-task-allow</key><true/>
```

```sh
ldid -S/tmp/lc-adhoc-ent.plist Payload/LiveContainer.app/LiveContainer
```

SideStore 安装时会读到这个组，走 `adjustedGroupIdentifier` 追加团队后缀
（`group.com.SideStore.SideStore.<TEAMID>`），在开发者后台创建/分配并写进 profile，
最终签出来的 App 就能访问共享容器，0.7.2 之前的共享库数据也能继续用。

0.7.4 里的“无 App Group 时降级私有库”保留为兜底：签名环境再出问题也不会卡启动。

## 产物

- `dist/LiveContainer+SideStore-0.7.4-ent.ipa`（34 MB）
- SHA-256 `74106d6287332f26c6c3472ddd8f6229bd449cb70c7e40729d40f9ba5499724d`
- 校验：`unzip -t` 通过、`_CodeSignature` 0 个、主程序 `ldid -e` 能看到
  `group.com.SideStore.SideStore`、内置 SideStore `0.7.4 / 0704`。

## 风险

- 若该团队在开发者后台无法创建/分配 App Group，SideStore 安装阶段会报错；此时回退到不带
  entitlements 的 0.7.4 包（私有库降级）仍可启动，只是数据不共享。
- 预签只用于“告诉 SideStore 需要哪些组”，最终签名仍由 SideStore 用 profile 重新完成。
