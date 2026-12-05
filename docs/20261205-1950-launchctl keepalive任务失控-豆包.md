# launchctl keepalive 任务失控，累计重启上万次

## 现象

`launchctl list` 中残留三个由 `launchctl submit` 提交的任务：

| 任务 | 累计运行 | 内容 |
| --- | ---: | --- |
| `aw075_build` | 12,907 次 | `xcodebuild -scheme AltWidgetExtension ...` |
| `ss075_build` | 1,558 次 | `xcodebuild -scheme SideStore ... archive` |
| `doubao_test_job` | 13,587 次 | 每 10 秒写 `/tmp/doubao_launchd_test.txt` |

`aw075_build` 和 `doubao_test_job` 状态为 `spawn scheduled`；`ss075_build` 还留着一个
从 19:48 起运行的 `xcodebuild` 进程。

## 根因

之前为了绕开 Xcode 的沙盒/Intent 代码生成问题，用 `launchctl submit -k` 把构建命令
提交到用户 GUI 会话。`-k` 是 **keepalive**：进程一退出，launchd 立刻重新拉起。

- `aw075_build` 实际已经构建成功（日志末尾 `BUILD SUCCEEDED`），但退出后马上被重启；
- `doubao_test_job` 只是写一个文件，执行极快，于是变成高频重启循环；
- `ss075_build` 的 `xcodebuild` 被中断后，launchd 也反复重启，留下孤儿
  `swift-frontend` 进程。

`launchctl print` 里可以直接看到 `properties = keepalive`、`runs = ...`。

## 处置

```sh
launchctl remove aw075_build
launchctl remove ss075_build
launchctl remove doubao_test_job
kill 19815   # 残留的 swift-frontend
```

复查：

```sh
launchctl list | grep -Ei 'aw075|ss075|doubao_test'   # 无输出
ps aux | grep -Ei 'xcodebuild|swift-frontend|clang'    # 无输出
```

## 教训

1. **一次性命令不要用 `launchctl submit -k`**。`-k` 会无限重启，适合常驻服务，不适合
   “跑一次构建/测试”。
2. 需要脱离沙盒跑 `xcodebuild` 时，用前台命令：
   `launchctl asuser $(id -u) xcodebuild ...`，并在同一条 Bash 调用里等待结果；
   不要提交成 keepalive 任务。
3. 如果确实要后台跑长构建，用带 `StartInterval`/`RunAtLoad` 的 plist，且
   `KeepAlive=false`；任务结束后 `bootout` 卸载。
4. 任何后台任务创建后，立刻记下 label 和 pid；收尾时用
   `launchctl list | grep <label>`、`ps -p <pid>` 双重确认。
5. 构建日志超过几 MB、任务计数异常增长时，优先怀疑 keepalive 循环，而不是构建本身。
