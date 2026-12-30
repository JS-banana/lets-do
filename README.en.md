<div align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/mac-128@2x.png" width="88" alt="Let’s Do app icon">
  <h1>Let’s Do</h1>
  <p><a href="README.md">简体中文</a> · <strong>English</strong></p>
  <p>A native Mac task planner for ideas that don’t have a date yet.</p>
  <p>
    <a href="https://github.com/JS-banana/lets-do/releases/latest"><strong>Download for Mac</strong></a> ·
    <a href="docs/USAGE.md">User guide (中文)</a> ·
    <a href="CHANGELOG.md">What’s new (中文)</a>
  </p>
  <p><sub>macOS 14 or later · Apple silicon and Intel · Chinese interface · AGPL-3.0 license</sub></p>
</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/search.png">
  <img src="docs/images/readme/writing.png" alt="Today’s task list with a floating detail card holding the opening scene and shot list for a cycling film">
</picture>

<p align="center"><sub><a href="docs/images/readme/writing.png">Today in light mode</a> · <a href="docs/images/readme/search.png">Search in dark mode</a> · Sample tasks in the built-in handwriting style</sub></p>

## Capture the idea while it’s fresh

Press `⌃⌥N` in any app while Let’s Do is running. Write the title, press Return, and keep writing. For a short film, that might be a shot list. For a product idea, start with the built-in brief. Close an existing task to save your edits, or copy its title and note in one click from the More menu.

Flag larger ideas as projects to browse them with two-line note previews in [**项目**](docs/images/readme/projects.png). Schedule them for a week or a day when you’re ready.

Remember a line from a note? Press `⌘F` in the main window to search titles and saved notes, including completed tasks. Narrow the results to projects or search Trash separately. Press `Esc` to pick up where you left off.

## Plan a week in the context of the month

![December in the monthly calendar with the 暖纸 (Warm Paper) theme, showing a multi-day task, completed tasks and four tasks awaiting a day](docs/images/readme/month.png)

The calendar opens on the current month. Choose a week from **待安排** and drag a task onto a day. Today keeps earlier unfinished tasks in view. When you check one off or move it to Trash, you can undo it from the toolbar.

- **On your desktop**, preview sample tasks in the widget gallery before adding Today, Week or Month. Open Let’s Do after an update to refresh your [desktop widgets](docs/USAGE.md#添加桌面小组件).
- **On your phone**, [connect Apple Reminders](docs/USAGE.md#与手机上的提醒事项配合) to add, rename and complete tasks. Your Mac remembers the list. If macOS asks again after an update, allow access to resume syncing. When you [restore a backup](docs/USAGE.md#备份与恢复) and reconnect to the original reminders, titles you changed on your phone sync back to your Mac.
- **On this Mac**, titles, notes and navigation default to [Handwriting](docs/USAGE.md#外观和字体). Switch color themes and their canvas textures, font scope, or the system font in **设置 → 外观**. Your library stays local and can be exported as JSON.

## Get started

Drag Let’s Do from the DMG to Applications. This ad hoc signed preview is not notarized. macOS may ask you to [approve the first launch](docs/USAGE.md#安装与首次打开).

Update checks are on by default. When a new version is available, click the update icon just left of Search in the toolbar to review it before installing. Use **设置 → 关于** to turn off automatic checks or check manually.

**Before upgrading from 0.4.x**, save open drafts and [export a JSON backup](docs/USAGE.md#备份与恢复) first. Version 0.5 upgrades your library when it opens. Older versions can’t reopen it.

[Update notes](docs/USAGE.md#更新与反馈) · [Report an issue](https://github.com/JS-banana/lets-do/issues) · [Development guide (中文)](docs/DEVELOPMENT.md) · [Code license](LICENSE) · [Font licenses](docs/DEVELOPMENT.md#内置字体)

## License

New versions from this license transition use [AGPL-3.0-only](LICENSE). Previously MIT-licensed versions remain available under their original terms; the [original MIT copyright and license notice](LICENSE-MIT) is preserved. Bundled fonts and Sparkle retain their own licenses. See the [code and third-party license notes](docs/DEVELOPMENT.md#代码与第三方许可).
