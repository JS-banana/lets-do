# Mac 分发、存储与验收

## 范围与配置

MacDistribution 包含主应用和今日、周、月三个 Widget。构建不需要付费开发者团队。分发应用使用 `com.panion.letsdo` 与 `letsdo`，Widget 使用 `com.panion.letsdo.widget`。主应用非沙盒，Widget 保留沙盒。[开发配置](DEVELOPMENT.md#配置与-scheme)

## 应用内更新的进程与权限

打包器把独立的 `Update.app` 放入主应用的 `Contents/Helpers`。只有助手链接 Sparkle。主应用通过私有管道发起检查，进程结束时管道关闭。助手只更新包含它的宿主应用。[应用内更新与验签](RELEASING.md#mac-应用内更新)

主应用和打包配置都默认开启 `SUEnableAutomaticChecks`，保留显式关闭的选择。助手通过 [Sparkle 的更新提醒委托](https://sparkle-project.org/documentation/gentle-reminders/)处理定期检查。普通新版通过标准输出通知主应用在工具栏搜索入口左侧显示更新图标，点击后由 Sparkle 展示同一次更新，结束会话或助手退出时清除提示。用户手动检查和关键更新沿用标准窗口。没有内置助手时隐藏更新入口。

助手观察 `canCheckForUpdates`，后台检查期间主应用显示「正在检查…」并禁用手动入口。若忙碌通知与点击同时经过两条管道，助手保留一次手动请求，待 Sparkle 可用时再处理。后台未发现新版时无需等待窗口关闭事件即可恢复入口。

ad hoc 签名没有 Team ID，Hardened Runtime 默认的库校验会拒绝加载独立签名的 Sparkle。打包时保留 Sparkle 官方签名，只给助手设置库校验例外。macOS 14 的库加载约束将允许的第三方代码限定为固定发行包中两个架构的 Sparkle CDHash，打包器分别检查两个切片的签名约束。主应用和 Widget 沿用各自的权限。[打包脚本](../scripts/package-mac.py) · [Apple 库加载约束说明](https://developer.apple.com/videos/play/wwdc2023/10266/)

## 覆盖安装后的 Widget 刷新

应用内更新和手动替换都可能留下旧扩展进程。即使磁盘和系统登记已是新版，旧进程生成的时间线、图库快照和占位内容仍可能被 `chronod` 以 `Bundle version did not match` 拒收。单看扩展的 `widget.timeline` 或刷新请求无法证明桌面已更新。

分发版启动阻断扩展写入后，[WidgetExtensionRecovery](../App/WidgetExtensionRecovery.swift) 只检查当前用户的同名进程。核对宿主与扩展身份、原始启动路径和可执行映射，确认映射文件与当前安装的文件设备号或 inode 不同，才向该进程发送一次 `SIGTERM`。信息不足时跳过，不按名称批量退出。进程检查依赖 macOS SDK 中标为私有的 [libproc 接口](https://github.com/apple-oss-distributions/xnu/blob/main/libsyscall/wrappers/libproc/libproc.h)，系统升级后需复验。任务库就绪后，主应用最多再等约一秒让旧进程退出，随后请求刷新，不强制终止或重置系统登记。

## 单库与共享门禁

分发任务库位于 Widget 自身 Application Support 下的 `LetsDo/MacDistribution/<命名空间>/`。Widget 使用系统提供的目录，非沙盒主应用按固定 Widget 身份定位同一目录。任务库目录或其直接父目录为符号链接时拒绝开库。命名空间选择与测试用户设置见[隔离运行](DEVELOPMENT.md#隔离运行)。[StoreSession](../Shared/StoreSession.swift)

主应用启动时先阻断扩展，关闭旧连接并打开目标库。在会话锁内核对阻断记录、读取持久化历史和首批任务，检查通过后才发布就绪会话。读取失败、任务全部不可读或会话被替换时，不发布这次启动的就绪状态。会话须通过命名空间和模型版本校验。旧时间线、旧命名空间或启动失败时，保留原库和草稿，拒绝向其他库写入。扩展读写遵循共享的[数据规则](DEVELOPMENT.md#数据规则)。[TaskStore](../Shared/TaskStore.swift)

macOS 14 起，容器访问与代码签名关联，非沙盒应用访问 Widget 容器可能需要授权。不同 ad hoc 构建即使 Bundle ID 和安装路径相同，也要实测覆盖安装后的访问结果。保留 Widget 沙盒和系统保护，容器拒绝时记录错误并验证恢复路径。不得为绕过共享容器问题而移除权限验证、关闭系统保护或重置全局系统登记。[Apple 容器访问说明](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox) · [TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)

## 候选资产验收

在 GitHub 托管的临时 Mac 上，[启动检查](../scripts/check_mac_launch.py)会解压、验签并运行同一 ZIP 两次，核对进程、隔离库和就绪会话。它不操作任务或真实桌面组件。

按[发布说明](RELEASING.md#验收同一份候选)取得候选和 manifest，使用[隔离环境](DEVELOPMENT.md#隔离运行)中的合成任务验收。记录源码、资产散列、系统、硬件和实际覆盖。每版的结果与未覆盖项写在对应的 [Release 说明](https://github.com/JS-banana/lets-do/releases)。

| 项目 | 在同一候选上观察 |
|---|---|
| 安装与冷启 | 从 DMG 拖放安装，按[首次打开步骤](USAGE.md#安装与首次打开)启动，通过系统搜索找到应用。新建测试任务并重启，核对 UUID、安排和草稿。 |
| 系统放置与链接 | 检查系统图库中今日、周、月共七种尺寸组合可显示示例任务。分别放入通知中心和桌面，核对已切换为所选库的任务、日期和快速记链接。两种放置位置分别记录。 |
| 完成与时间线 | 分别在主应用前台、关窗仍运行、进程完全退出时勾选并连点。核对 Intent 的进程、PID、动作 ID、提交和实际显示。重启主应用，按原任务 UUID 读回完成状态。 |
| 冷启与过期操作 | 验证快速记冷启能恢复草稿。已删除任务、旧时间线、切库、缺库及不兼容模型必须拒绝误写。 |
| 覆盖安装与权限 | 保留已放置的小组件和旧进程，分别用应用内更新和 DMG 覆盖安装。确认新版扩展接手、`chronod` 接收时间线、桌面与通知中心显示新内容。重开同一版本应保留当前扩展。单独核对同一容器访问、授权提示、拒绝与恢复。 |
| 支持范围 | 分开记录实测的系统、硬件和编译目标。没有条件执行的项目标明未验证。 |

完成后仅按本轮精确路径清理临时应用、Widget 登记和测试数据，保留其他应用与日常库。待复验项目见[当前验证边界](DEVELOPMENT.md#当前验证边界)。
