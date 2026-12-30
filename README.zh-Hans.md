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

- **类别**：第一次打开时会自动分好类。拖移 App 和类别，看过上方的预览，再点“应用到程序坞”。
- **自动分类**：点按工具栏的魔术棒，每个 App 就会放进你现有的类别。可以用内置的规则，也可以在“设置 › 通用”选 Claude、Codex、Antigravity（`agy`）或 Ollama，以及要用的模型和思考强度。
- **分隔**：细线、宽线，或三种宽度的间隔；可以整体设置，也可以只改某一处。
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
- **辅助功能**（可选）让 App 知道程序坞每一格的位置，以及程序坞滑入滑出时的位置。没有允许时改用程序坞的设置估算，只适用于放在底部、没开放大效果、没显示最近使用的 App 的程序坞。
- **录屏与系统录音**只有分成区块时需要。间隔处盖上的是程序坞后面的画面，只用来显示，不会存下来。
- 设置和备份放在 `~/Library/Application Support/Dockit`。
- **AI 分类**要先在设置选了工具才会用到。它用的是 Mac 上已经装好的工具和它们登录的账号。点按魔术棒时，会把程序坞上 App 的名称、标识符、App 自己声明的分类，以及你的类别和子群组的名称发给它。Antigravity 会把这次对话留在它的记录里。
- 界面有英文、繁体中文、简体中文和日文。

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
