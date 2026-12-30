# 更新记录

记录影响使用和升级的变化。安装包、发布日期与各版实测范围见 [GitHub Releases](https://github.com/JS-banana/lets-do/releases)。

## 0.5.15

从 0.4.x 升级前，请先保存草稿并导出备份。升级后的任务库无法用旧版打开。

- 在主窗口任一页面按 ⌘F，搜索标题和已保存的正文，包括已完成的任务。可以只搜项目，也可以单独搜回收站。按 Esc 回到原处，从详情点「返回搜索结果」可继续浏览。
- 原来的「备选」移到侧栏「项目」。以前加过书签的任务会自动标为项目。在这里新建的项目，安排日期后仍会留在列表里。
- 完成、重开或移入回收站后，8 秒内可以从工具栏撤销最近一次操作。把任务移入回收站后及时撤销，原提醒和手机上的闹钟、备注都会保留。
- 点详情里的「更多」可以一起复制标题和正文。「已完成」和「回收站」分别按完成时间和删除时间排序，最近的排在前面。
- 恢复备份后重新连接原提醒事项清单，可以找回手机上改过的标题。修复了同步失败后重试时可能丢失改名或排期的问题。

If upgrading from 0.4.x, save drafts and export a backup first. Press ⌘F to search titles and saved notes from any page. Limit results to projects or search Trash separately. Your bookmarks are now in Projects. You have eight seconds to undo moving a task to Trash. You can also copy a title and note together. Retrying Reminders sync keeps recent title and date changes.

## 0.5.13

从 0.4.x 升级前，请先保存草稿并导出备份。升级后的任务库无法用旧版打开。

- 恢复 JSON 备份后，重新选择原清单并开启同步。找回原提醒时，手机上改过的标题会同步回 Mac。
- 在 Mac 上改名后如果同步失败，点「重新同步」会把新标题发到原提醒。若有多条提醒指向同一任务，应用会保留原关联，等你核对。
- 自动创建提醒失败后，关闭同步再手动重试，提醒会带上任务当前的日期和时间。即使发送后意外中断，下次同步也能识别你后来在手机上改的标题和日期。
- 个别任务暂时无法读取时，其他任务仍可手动发送到提醒事项。小组件不会把无法读取的任务标为完成。

After restoring a backup, reconnect to the original Reminders list to keep titles you changed on your phone. Retrying a sync preserves pending Mac edits and scheduled times. Unreadable tasks no longer block other tasks from being sent. If you’re upgrading from 0.4.x, save drafts and export a backup first.

## 0.5.10

- 在「设置 → 外观」选择配色主题（默认、暖纸、松雾、暮霞、石墨）和画布（纯净、质感、点阵）。每个主题自带一种质感，例如暖纸的纸纹、松雾的薄雾和石墨的细颗粒。侧栏、日历、按钮和输入框跟随主题，浅色模式下日历格、详情和输入框的底色也带上主题色调，主题色文字略深一些，更容易看清；桌面小组件保持默认配色。
- 底部输入框在聚焦、悬停和添加成功时有过渡动画，安排提示移到输入框上方。系统开启「减少动态效果」时，动画会相应减弱。
- 侧栏底部只保留设置图标。提醒事项同步需要处理时，图标带橙点，旁边显示提示，点提示可打开设置。
- 切换页面、翻月翻周和打开任务详情时有过渡：侧栏选中项滑到新位置，内容淡入淡出，详情从右侧滑入。侧栏文字和图标加大。系统开启「减少动态效果」时，移动类过渡直接完成。
- 任务详情、新建和日历清单改为浮在窗口右侧的圆角卡片。空页面换上随主题变色的小插图和一句说明，搜索无结果时可以直接清除搜索。「设置 → 外观」分为外观和字体两组，选中项改用淡色底，不再是大块实心色。

从 0.4.x 升级前，请先保存草稿并导出备份。升级后的任务库无法用旧版打开。

Pick a color theme in Settings → Appearance; each theme brings its own canvas texture and tints the cards and calendar. The quick entry bar, page changes, calendar paging and task details now move with smooth transitions. Details open in a floating card, and empty pages are friendlier. If you’re upgrading from 0.4.x, save drafts and export a backup first.

## 0.5.1

- 在「设置 → 外观」选用内置手写体，中英文自动搭配，无需另装。
- 原来的「小赖字体」更名为「手写体」，已选的应用范围不变。
- 更新内容直接显示在这里。安装后，标题和按钮会跟随系统语言。

从 0.4.x 升级前，请先保存草稿并导出备份。升级后的任务库无法用旧版打开。

Handwriting is now built in. If you’re upgrading from 0.4.x, save drafts and export a backup first.

## 0.5.0

**升级前**，建议在旧版「设置 → 数据」导出 JSON 备份，并保存正在编辑的任务。首次打开会升级原任务库，保留任务、计划、正文版本和草稿。升级后的任务库无法用旧版打开。JSON 不包含未提交草稿或提醒事项关联。

- 第一行写标题，回车接着写正文。收起已有任务时自动保存。可以插入通用、产品开发或视频制作模板。
- 给以后想做的事加书签，在「待办 → 备选」按标题或正文查找。添加书签会保留原来的排期。
- 从侧栏进入日历先看当月。月历按可用高度展示任务，优先显示未完成项。点「待安排」选择一周，再把任务拖到具体日期。
- 勾选任务后，任务行淡出，工具栏可以撤销。侧栏和列表的字号与间距做了调整。装有小赖字体的 Mac 可以选择只改标题，或把正文和导航一起切换。
- 设置按外观、快捷入口、提醒事项、数据和关于分组。可预览小组件，在「关于」查看版本、构建号和 GitHub 链接。
- 修复恢复历史版本后旧草稿重新出现、多窗口编辑相互覆盖和部分长正文无法重新读取的问题。主应用成功读取任务库后才允许小组件访问。

**Upgrading from 0.4.x** — Save open drafts and export a JSON backup before the first launch. Older versions cannot open an upgraded library. The backup excludes drafts and Reminders links.

This release adds a continuous title and note editor, reusable templates, bookmarks with note search, a month-first calendar, and optional Xiaolai typography.

## 0.4.7

修复了 Git 历史调整后对已有安装包的校验。已发布的文件和签名保持原样。[发行记录](https://github.com/JS-banana/lets-do/releases/tag/v0.4.7)

## 0.4.6

在 GitHub 发布正式版后同步应用内更新清单。应用菜单可检查已发布的更新。[发行记录](https://github.com/JS-banana/lets-do/releases/tag/v0.4.6)
