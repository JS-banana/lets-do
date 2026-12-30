# 开发说明

## 环境与运行

使用 macOS 和支持 Swift 6 的完整 Xcode。打开 `Todo.xcodeproj`，选择 `LetsDo` 和 `My Mac` 运行。Mac 部署目标为 macOS 14，检查脚本记录实际使用的 Xcode 版本。常规编译使用系统框架，打包时另行下载并校验独立更新助手使用的固定版 Sparkle。

## 提交与合入

提交说明和 PR 标题用英文，采用 `type(scope): summary` 格式，范围 `scope` 可省略。新增功能用 `feat`，修复用 `fix`，文档用 `docs`，其他类型按实际改动选。遇到不兼容变更，在冒号前加 `!` 或在正文末尾写 `BREAKING CHANGE: <description>`。[Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/)

PR 用 squash 合入，沿用 PR 标题作为合入提交的标题，正文可补充英文背景及相关引用。GitHub Actions 检查 PR 标题格式，英文表达和类型由审阅时确认。

## 配置与 scheme

| 配置 | Mac scheme | 主应用 Bundle ID | URL scheme | 任务库 |
|---|---|---|---|---|
| `Local` | `LetsDo` | `com.panion.letsdo.dev` | `letsdo-dev` | 用户 Application Support 下的 `LetsDo/Local/` |
| `MacDistribution` | `LetsDoDistribution` | `com.panion.letsdo` | `letsdo` | 主应用与 Widget 共用分发库，见 [Mac 分发说明](MAC-DISTRIBUTION.md#单库与共享门禁) |

两个 scheme 的 Archive 都使用 `MacDistribution`。Run 和 Profile 都使用 `Local`，Xcode 里点运行不会打开日常的分发库，分发版通过打包候选验收。Test Action 使用 `Local`，通过 `LETSDO_UNIT_TEST_HOST=1` 跳过宿主自动开库，由测试创建临时 TaskStore。

## 隔离运行

手工运行 Local 时使用 `local-manual`，实际路径可在「设置 → 数据 → 存储详情」查看。自动运行或迁移试验一律使用新的隔离库。例如在 scheme 启动参数中填写 `-LetsDoRun example-01`，下轮换一个名称。名称以 ASCII 字母或数字开头，最多 70 个字母、数字或连字符，避开 `manual` 的所有大小写写法。

两个配置共用参数校验。缺值、重复参数、非法或保留名称均拒绝启动。Local 将显式名称映射为 `local-<名称>`，分发版使用 `dist-<名称>`。分发版无参数冷启会沿用已核验的会话，只有没有记录时才使用 `dist-manual`。保存的会话只接受这个手工库名称的精确拼写。

隔离名只区分任务库。同身份的分发应用会切换系统 Widget 的当前会话，无参数重启仍会沿用它；系统提醒事项与 TCC 授权也按系统身份生效。日常应用或 Widget 正在使用时，在独立 macOS 测试用户中验收同一候选，使用合成任务和测试清单。

## 检查与构建

在仓库根目录按改动范围运行。

| 命令 | 覆盖范围 |
|---|---|
| `python3 scripts/check.py unit` | Mac Local XCTest |
| `python3 scripts/check.py build` | 本机架构的 Mac Local 编译 |
| `python3 scripts/check.py distribution-build` | MacDistribution 主应用与 Widget 的无签名通用编译 |
| `python3 scripts/test_release.py` | 核对版本、更新记录、模型与中英文 README 的本地资源 |
| `python3 scripts/test_mac_update_feed.py` | 用临时密钥校验更新签名、历史候选与重复发布 |

分发编译和打包结束时会注销本次构建路径的临时系统登记。最终签名包的构建和校验见[发布说明](RELEASING.md#本机打包与留证)。远端检查见 [GitHub Actions](https://github.com/JS-banana/lets-do/actions)。

## 源码入口

| 路径 | 职责 |
|---|---|
| `App/TodoApp.swift`、`App/AppModel.swift` | 应用启动、会话绑定和任务操作 |
| `App/MainView.swift`、`App/TaskSidebar.swift` | 主窗口、分栏与导航 |
| `App/TaskSearch.swift`、`App/TaskSearchSession.swift` | 快照匹配、摘要与排序，窗口内的查询、选中、最近任务和返回位置 |
| `App/TaskSearchOverlay.swift`、`App/TaskSearchRow.swift`、`App/TaskSearchFocus.swift` | 搜索面板、只读结果行、输入法与焦点交接 |
| `App/AppMotion.swift` | 共用动效档位与「减少动态效果」下的退化，视图不直接写时长或 `.move` |
| `App/WeekView.swift`、`App/WeekLayout.swift`、`App/MonthView.swift` | 周历的单日列与跨日条、拖放和月历 |
| `App/TaskDetailView.swift`、`App/TaskEditSession.swift` | 已有任务详情、跨窗口编辑、历史恢复与提交 |
| `App/CaptureDraft.swift`、`App/QuickCaptureView.swift` | 主窗口与快速记录共用的新建草稿、标题日期识别 |
| `App/TaskWritingText.swift`、`App/TaskWritingEditor.swift`、`App/TaskEditorControls.swift` | 文本与选区规则、原生编辑器、日期与操作控件 |
| `App/ProjectList.swift`、`App/BriefTemplate.swift` | 项目列表、已完成与回收站排序及独立说明模板 |
| `App/SettingsView.swift`、`App/AppearanceSettings.swift`、`App/AppAppearance.swift`、`App/AboutView.swift` | 设置、字体范围、主题与画布质感、预览、备份、版本信息 |
| `App/MacReminderSource.swift`、`App/MacReminders.swift`、`App/MacRemindersView.swift` | EventKit 接口、同步与关联、操作界面 |
| `App/MacUpdates.swift`、`MacUpdater/` | 主应用的检查更新入口、运行 Sparkle 的独立助手 |
| `Shared/StoreSession.swift` | 配置、进程角色、路径、命名空间与共享会话 |
| `Shared/TaskSnapshot.swift`、`Shared/TaskStore.swift` | 任务值、版本和备份格式、Core Data 读写、锁、草稿与历史消费 |
| `Shared/Scheduling.swift`、`Shared/TodayTasks.swift` | 日期区间、今天和待办的分组规则 |
| `Shared/TaskIntents.swift`、`Widgets/` | Widget 完成动作、WidgetKit 扩展入口 |
| `Tests/`、`Config/`、`scripts/` | 工程检查用例、构建配置与权限、构建和发布脚本 |

## 代码与第三方许可

本项目自 AGPL 迁移提交起的项目代码采用 GNU Affero General Public License v3.0 only（SPDX: `AGPL-3.0-only`）。此前已按 MIT 发布的版本保留原许可，旧标签与发行包不改动。[LICENSE-MIT](../LICENSE-MIT) 是保留的旧代码版权及许可声明，不是对迁移后新增代码的 MIT 双重授权。主许可证见 [LICENSE](../LICENSE)。

- 小赖和 Excalifont 字体仍为 SIL OFL 1.1，原文件和许可不得改为 AGPL，见下节。
- 更新助手动态链接 [Sparkle](https://github.com/sparkle-project/Sparkle)，由 [scripts/sparkle.py](../scripts/sparkle.py) 固定版本和下载散列；Sparkle 的 MIT 及内含第三方许可原样保留在助手的 `Contents/Resources/Sparkle-LICENSE`。其源码对应固定版本标签，不修改上游源文件。
- macOS 系统框架沿用系统自身条款。项目许可证不更改第三方权利。
- 分发包内含主许可证、历史 MIT 声明及 `SOURCE.txt`，注明项目版权与精确源码提交、构建说明和 Sparkle 源码链接。发布只使用干净源码，保证同一位置可免费获取对应源码及构建脚本。未提交的本地测试包不是正式发行。

## 内置字体

主应用从 [App/Fonts](../App/Fonts) 加载两份原始字体文件。Excalifont 排在前面，小赖用于中文，其余缺字由系统补齐。使用 Core Text 文件描述符限定来源，不依赖字体册，也不给系统或小组件安装字体。只在绘制时应用字体、字号与粗体描边。

「手写体」沿用 `TaskTitleTypeface` 的原始值 `xiaolai`，范围单独存入 `XiaolaiScope`。两项偏好都不存在时，默认使用手写体，首次启动保存范围 `workspace`。已保存的字体和范围保持原样。旧版仅保存字体时，范围仍为仅标题。

| 字体来源 | 资源 | 许可 |
|---|---|---|
| [小赖 v3.126](https://github.com/lxgw/kose-font/releases/tag/v3.126) | [Xiaolai-Regular.ttf](../App/Fonts/Xiaolai-Regular.ttf) | [SIL OFL 1.1](../App/Fonts/Xiaolai-OFL.txt) |
| [Excalifont 1.000](https://plus.excalidraw.com/excalifont) | [Excalifont-Regular.woff2](../App/Fonts/Excalifont-Regular.woff2) | [SIL OFL 1.1](../App/Fonts/Excalifont-OFL.txt) |

字体按各自的许可分发。替换字体时核对上游文件、版权声明和 [SHA256 测试](../scripts/test_release.py)。分发检查会核对包中两套字体及许可证与源码一致。关于页可离线查看两份许可。

## 数据规则

- **任务提交。** TaskStore 是唯一可写的任务数据源，各入口共享它，不另建可写快照或多位置副本。按业务 UUID 幂等创建任务，标题、计划和项目标记在同一事务提交，有初始正文时一并保存文字和格式。编辑只改涉及的字段，本机提交后才反馈成功。完成动作设置目标状态，连点不会反转；需要按请求去重的调用另用动作 UUID。
- **搜索。** 只读已核验的任务快照。在后台匹配标题和当前正文，不读取草稿或其他版本，不保留关键词历史。新请求取消旧计算，发布结果及打开详情前核对库会话和快照代次。重新挂接同一路径也要清掉窗口状态。用 `TaskSearchTests` 和 `TaskSearchSessionTests` 检查匹配、跨窗口选择、异步刷新与保存失败。
- **正文版本。** 每次保存正文和格式都追加不可变版本，保留版本 UUID、父 ID 和所有分支。恢复旧文字也追加版本。只改标题时保留已有版本，逐字输入只写草稿。[字体偏好](#内置字体)不写入版本。
- **删除与重复。** 删除写入 tombstone，只能显式恢复。相同任务 UUID 的物理记录按 `recordKey` 稳定选主，显示一项，写入更新全部副本。任一副本的 tombstone 都生效。同名任务各自保留。正文按版本 UUID 归并，同一版本的文字、格式或父关系冲突时保留原记录并报错。物理清理需要单独的迁移设计和数据安全验证。
- **计划。** 类型、起止和时区编码为一个 JSON 标量，读写都要校验。并发改期的结果须是一个完整有效的计划。日期采用半开区间，界面结束日包含当天。零点、跨周／年和夏令时使用共享日期规则。`week` 表示该周待安排，排到具体日期时更新原任务 UUID。新版本须能读取既有计划、草稿与备份，无法解码时保留原库。
- **草稿。** 按任务库原子保存任务 ID、草稿 ID、基线父版本、文字、格式、捕获计划和项目标记选择。重启时可恢复，捕获复用草稿的业务 UUID，正文保存以草稿 ID 幂等追加。事务成功后才清理草稿，清理失败保留文件并按 UUID 核对。同一任务的多个详情窗口共享一份编辑会话。恢复历史版本时原位更新当前草稿，提交后才分配新 ID。标题最多 8 KB，正文最多 1 MB，转义后的整份草稿上限 8 MB。关闭详情前核实落盘，失败时保留编辑器和错误。切库后禁止旧详情写入新库。
- **进程与模型。** 主应用负责建库和模型迁移，扩展只打开已核验的现有库并独立消费历史。保留共享会话、模型租约和写锁，绑定时间线与命名空间。旧时间线、缺库或模型不兼容时拒绝写入并提示打开主应用。模型版本随工程、导出和证据记录。模型、授权、启动或迁移检查失败时保留原库和草稿，不删库重建，不静默回落空库或默认库；无效的隔离参数同样拒绝，不落入手工库。
- **读取异常。** 主应用与 Widget 按任务隔离显示。遇到字段缺失、正文版本冲突、父版本成环（包括跨任务的环）或计划无法解码时，略过受影响的任务并显示数量。正文缺任务 UUID 时按关系归属，无法归属时不计入任务。保留原记录。不可读任务对应的捕获草稿留在磁盘，不恢复到编辑器；指向该任务的待打开链接在任务可读后继续处理。会话或模型检查失败时整库拒绝访问，Widget 隐藏任务并提示打开应用。分发版启动时若只有不可读任务，也须阻断扩展。JSON 导出使用严格读取，遇异常即停止。提醒事项同步逐项跳过不可读任务，其余可读任务继续核对和回写。手动发送和 Widget 完成操作只拒绝不可读的目标任务。
- **迁移与恢复。** V3 的项目标记时间沿用 TaskItem 及旧备份的 `queuedForAIAt`，新建草稿的项目标记选择沿用 `captureForAI`。字段缺失时默认未标记，升级为独立「项目」视图无需再升级模型。主应用迁移 V1 和 V2 时保留纯文本及已有的正文格式和父版本。旧版应用不能使用升级后的库，升级前可先导出备份。从一致读取视图导出任务 JSON，不完整时拒绝导出。恢复验收使用空的隔离本地库，禁止覆盖已有任务或从扩展恢复。任务 JSON 保存业务任务、项目标记时间和正文版本，不含物理记录身份、草稿或持久化历史。验证两个独立 TaskStore 访问同一隔离库、写锁争用失败无部分提交，以及扩展遇缺库或不兼容模型时保留文件。恢复操作见[使用指南](USAGE.md#备份与恢复)。
- **隐私。** 日志只记录动作与对象标识、进程、耗时和错误类别，省略标题、正文及账户原始标识。公开截图与导出使用合成隔离数据。工程不承诺端到端加密。

分发版在会话锁内完成历史消费与首次读取，通过后才向扩展发布就绪状态。共享写入、进程门禁和完成操作分别见 [TaskStore](../Shared/TaskStore.swift)、[StoreSession](../Shared/StoreSession.swift) 和 [TaskIntents](../Shared/TaskIntents.swift)。

## 留证与日志

[构建输入清单](../scripts/build_inputs.py)供检查和打包共用，包含 `.xccurrentversion`、各版本模型、构建配置、脚本、工作流和更新记录。每次检查记录实际命令、退出状态、源码提交、逐文件和日志的 SHA256，以及包、系统、模型版本和隔离名称。源码在运行中变化时标记该次结果，重新运行后再作稳定版本验收。不同源码、配置或签名包分别记录。最终候选的资产身份和公开流程见[发布说明](RELEASING.md#验收同一份候选)。

构建、XCTest、签名、原生 GUI、系统 Widget 和系统提醒事项互操作分别报告。原生 GUI 要有实际操作、截图和数据读回，未运行就标「未验证」。工程没有 XCUITest 目标。Widget 要观察实际宿主、交互与时间线，双架构编译只说明能构建这两种架构。

报告、原始日志、`.xcresult`、合成截图与导出保存在被忽略的 `.build/`。交接时注明材料是否保留。保留失败记录，修复后补新证据。公开页只放脱敏摘要和覆盖边界，引用可访问的资料。

`events.jsonl` 格式 2 中，`actionID` 标识一次业务动作，`subjectID` 标识任务或正文版本，`eventID` 标识一行日志。事务作者含进程和动作 ID，Intent 成功时复用该动作 ID。历史格式 1 的 `actionID` 标识业务对象，应按格式版本解释。

## 当前验证边界

| 范围 | 当前候选仍需实测 |
|---|---|
| 原生窗口 | 六页搜索的一致性、组字与菜单退出、键盘跨组和详情返回、编辑选区与外部点击、侧栏高亮、待办分组、详情收起保存、设置内的 JSON 文件面板、小组件预览及链接。核对标题日期识别、全局快速记录（含主窗口全关）、提醒事项导入入口和坏记录提示。开发版与分发版同时安装时，`letsdo-dev://` 与 `letsdo://` 链接各自打开对应应用。 |
| 日历与编辑 | 周待安排拖到日期、月历溢出、深色模式、减少动态效果、辅助功能、输入法、窄于 840 pt 的窗口、多窗口、写盘失败与运行中切库。 |
| 系统 Widget | 同一候选上核对通知中心和桌面放置、链接、扩展冷启、Intent 落库与时间线。覆盖安装后确认实际执行的扩展版本和系统显示。[候选资产验收](MAC-DISTRIBUTION.md#候选资产验收) |
| 系统与存储 | macOS 14 与 Intel 的真实运行、容器拒绝授权及恢复、扩展在主应用迁移时启动、物理断电耐久性均待验。大数据量下的延迟须另测。 |
| 提醒事项 | 首次授权、撤销和 ad hoc 覆盖升级后的授权延续，以及系统清单变化到达主应用和 Widget 的时机，按[提醒事项验收步骤](MAC-REMINDERS.md#验收步骤)实测。 |

更换候选时重新记录实际覆盖。已公开包的运行结果见对应[发行说明](https://github.com/JS-banana/lets-do/releases)。
