<div align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Dockit 的 App 图标">
  <h1>Dockit</h1>

[English](README.md) · [繁體中文](README.zh-Hant.md) · 简体中文 · [日本語](README.ja.md)

[![需要 macOS 14 或更高版本](https://img.shields.io/badge/macOS-14%2B-blue?logo=apple)](https://github.com/chenghsj/Dockit/releases/latest)

**[chenghsj.github.io/Dockit](https://chenghsj.github.io/Dockit/)**

</div>

把 macOS 程序坞上的 App 按类别排好，类别之间加上分隔线或间隔。
改的是系统自带的程序坞，不是另一个替代品。

![主窗口：程序坞的预览、类别，以及还没放上程序坞的 App](docs/screenshots/arrange.png)

## 功能

- **类别**：第一次打开时会自动分好类。拖移 App 和类别，看过上方的预览，再点“应用”。
- **一键分类**：点工具栏的魔术棒，App 就分到你自己建的类别，由 Mac 上的 Apple 智能判断（macOS 26 或更高版本，并打开 Apple 智能）。数据不会离开这台 Mac。你换过类别的 App 和子群组不会动。
- **分隔**：细线、宽线，或可以调整宽度的间隔；可以整体设置，也可以只改某一处。
- **区块**：程序坞在间隔处断开，每个类别自成一块。
- **子群组**：几个 App 在程序坞上只占一格，鼠标移上去就弹出。
- **文件夹**：把整个类别收成一个文件夹，放在程序坞右侧。
- **备份**：每次应用前都会备份程序坞，使用这个 App 之前的程序坞会永久保留。

![分隔设置，程序坞已分成区块](docs/screenshots/separators.png)

## 安装

下载[最新版本](https://github.com/chenghsj/Dockit/releases/latest)，把 `Dockit.app` 移到“应用程序”。需要 macOS 14 或更高版本，之后会自己更新。

目前还没有公证，第一次打开会被 macOS 拦下：到“系统设置 › 隐私与安全性”点“仍要打开”。

## 需要知道的事

- 细线、区块和弹出的子群组是 App 画上去的，所以 App 要开着，只留菜单栏图标也可以。
- **辅助功能**（可选）让 App 知道程序坞每一格的位置，以及程序坞滑入滑出时的位置。没有允许时改用程序坞的设置估算，只适用于放在底部、没开放大效果、没显示最近使用的 App 的程序坞，而且自动隐藏的程序坞自己出现时（例如在调度中心）画不出来。第一次打开时会说明，两项权限都列在“设置 › 通用”。
- **录屏与系统录音**只有分成区块时需要。间隔处盖上的是程序坞后面的画面，只在程序坞出现时录，只用来显示，不会存下来。
- 设置和备份放在 `~/Library/Application Support/Dockit`。
- 窗口的深浅色跟随系统，也可以在“设置 › 通用 › 外观”固定用浅色或深色。App 在程序坞上显示的东西和程序坞一样，一律跟随系统。
- “设置 › 关于”有版本号、自动检查更新的开关，以及网站、源代码和报告问题的链接。
- 界面有英文、繁体中文、简体中文、日文、韩文、法文、德文和西班牙文。

## 构建

Xcode 27.3，macOS 14 或更高版本。

```sh
./script/build_and_run.sh          # 构建并打开 dist/Dockit Dev.app
./script/build_and_run.sh --test   # 使用程序坞设置的副本，不会动到真正的程序坞
swift test
```

代码里的文字是繁体中文，同时也是翻译的 key。翻译放在 `Resources/Localizations`，改过文字后运行 `./script/check_localizations.py`。

`./script/release.sh <版本>` 会构建、签名并发布给 [Sparkle](https://sparkle-project.org) 用的新版本，设置在 `script/release.conf`。

## 许可

[MIT](LICENSE)
