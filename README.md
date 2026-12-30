<div align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/mac-128@2x.png" width="88" alt="Let’s Do 图标">
  <h1>Let’s Do</h1>
  <p><strong>简体中文</strong> · <a href="README.en.md">English</a></p>
  <p>在 Mac 上随手记下想法，先放进这一周，再决定哪天做。</p>
  <p>
    <a href="https://github.com/JS-banana/lets-do/releases/latest"><strong>下载 Mac 版</strong></a> ·
    <a href="docs/USAGE.md">使用指南</a> ·
    <a href="CHANGELOG.md">更新记录</a>
  </p>
  <p><sub>macOS 14 及以上 · Apple 芯片与 Intel · 原生中文界面 · AGPL-3.0 开源</sub></p>
</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/search.png">
  <img src="docs/images/readme/writing.png" alt="今天的任务清单旁浮着一张详情卡片，写着骑行短片的开场构思和补拍清单">
</picture>

<p align="center"><sub><a href="docs/images/readme/writing.png">浅色 · 今天</a>　/　<a href="docs/images/readme/search.png">深色 · 全局搜索</a>　·　Mac 实拍，使用示例任务和内置手写体</sub></p>

## 想到多少，先写多少

Let’s Do 运行时，在任意应用按 `⌃⌥N`。第一行写标题，回车接着写。想剪一支短片，就把开场和要补拍的镜头列下来。想做一个产品，也可以从内置的需求模板写起。编辑已有任务时，收起详情就会保存；需要带到别处时，也可以在「更多」里一键复制标题和正文。

想留待有空再推进的想法，可以标为项目，在侧栏的 [**项目**](docs/images/readme/projects.png) 里集中浏览双行摘要。

只记得正文里的一句话？在主窗口按 `⌘F`，就能从标题和已保存的正文里找回任务，包括已完成的。可以只看项目，也能单独搜回收站。按 `Esc` 回到刚才的位置。

## 先看整个月，再安排这一周

![暖纸主题下的十二月月历，显示跨天的相册整理计划、已完成任务和四项还没定到具体日期的周计划](docs/images/readme/month.png)

打开日历先看当月。点「待安排」选一周，把任务拖到具体某天。「今天」也会列出之前没做完的事。勾选完成或移入回收站后，点工具栏的「撤销」可以找回来。

- **在桌面**，先在「编辑小组件」里预览示例，再添加今天、本周或月历。升级后打开新版，应用会检查并刷新[桌面小组件](docs/USAGE.md#添加桌面小组件)。
- **在手机上**，通过 [Apple 提醒事项](docs/USAGE.md#与手机上的提醒事项配合)新建、改名和完成任务。Mac 会记住同步清单，升级后若系统再次询问，允许访问即可继续。[恢复备份](docs/USAGE.md#备份与恢复)后重新连上原提醒，手机上改过的标题会同步回 Mac。
- **在这台 Mac 上**，标题、正文和导航默认使用内置[手写体](docs/USAGE.md#外观和字体)。在「设置 → 外观」可切换配色主题和画布质感、调整字体范围或切回系统字体。任务库保存在本机，支持导出 JSON 备份。

## 安装和升级

打开 DMG，把 Let’s Do 拖进「应用程序」。当前预览版使用 ad hoc 签名，尚未经过 Apple 公证。若系统拦截首次启动，参见[首次打开步骤](docs/USAGE.md#安装与首次打开)。

默认自动检查更新。有新版时，点窗口右上角搜索左侧的更新图标，阅读说明后再决定是否安装。在「设置 → 关于」可关闭自动检查或手动检查。

**从 0.4.x 升级时**，建议先保存草稿并[导出 JSON 备份](docs/USAGE.md#备份与恢复)。0.5 首次启动会升级原任务库，升级后旧版无法再打开该库。

[应用内更新](docs/USAGE.md#更新与反馈) · [反馈问题](https://github.com/JS-banana/lets-do/issues) · [参与开发](docs/DEVELOPMENT.md) · [代码许可](LICENSE) · [字体许可](docs/DEVELOPMENT.md#内置字体)

## 许可证

本项目自本次许可迁移起的新版本采用 [AGPL-3.0-only](LICENSE)。此前以 MIT 许可发布的版本仍按其原许可使用；[原 MIT 版权与许可声明](LICENSE-MIT)保留。第三方字体和 Sparkle 按各自许可分发。详见[代码与第三方许可](docs/DEVELOPMENT.md#代码与第三方许可)。
