<div align="center">
  <img src="docs/icon.png" width="128" height="128" alt="The Dockit app icon">
  <h1>Dockit</h1>

English · [繁體中文](README.zh-Hant.md) · [简体中文](README.zh-Hans.md) · [日本語](README.ja.md)

[![Requires macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-blue?logo=apple)](https://github.com/chenghsj/Dockit/releases/latest)

**[chenghsj.github.io/Dockit](https://chenghsj.github.io/Dockit/)**

</div>

Sorts the apps in your macOS Dock into categories, with lines or gaps between them.
It arranges the Dock that comes with macOS and does not replace it.

![The main window: a preview of the Dock, the categories and the apps that are not in the Dock](docs/screenshots/arrange.png)

## What it does

- **Categories**: apps are sorted when you first open it. Drag apps and categories around, look at the preview, then press **Apply**.
- **Sort at one click**: the wand in the toolbar puts apps in the categories you made yourself, as judged by Apple Intelligence on your Mac (macOS 26 or later, with Apple Intelligence turned on). It is there once you have made one. Nothing leaves the Mac. Groups and apps you moved to another category stay put.
- **Separators**: a thin line, a wide line or a gap as wide as you like, for the whole Dock or one place at a time.
- **Blocks**: the Dock breaks at its gaps, so each category is a block of its own.
- **Groups**: several apps in one place of the Dock, which pop up under the pointer.
- **Folders**: a whole category as one folder at the right of the Dock.
- **Backups**: the Dock is backed up before every apply, and the Dock from before you used the app is kept for good.

![The separator settings, with the Dock split into blocks](docs/screenshots/separators.png)

## Install

Download the [latest release](https://github.com/chenghsj/Dockit/releases/latest) and move `Dockit.app` to Applications. It needs macOS 14 or later, and updates itself.

The app is not notarized yet. The first time, macOS refuses to open it: allow it under System Settings › Privacy & Security › Open Anyway.

## Good to know

- Thin lines, blocks and pop-up groups are drawn by the app, so it has to be running. The menu bar icon is enough.
- **Accessibility** (optional) tells the app where each item of the Dock is, and where the Dock is while it slides in or out. Without it the places are worked out from the Dock's settings, which only works for a Dock at the bottom without magnification or recent apps, and not while a Dock that hides comes out by itself, as in Mission Control. The app explains it the first time it opens, and “Settings › General” shows both permissions.
- **Screen Recording** is only needed for blocks. The gaps are covered with what is behind the Dock; this is recorded only while the Dock is there, shown and never saved.
- Settings and backups are in `~/Library/Application Support/Dockit`.
- The window is light or dark like the system, or always one of the two: Settings › General › Appearance. What the app shows at the Dock follows the system, as the Dock does.
- Settings › About has the version, the switch for automatic updates, and links to the website, the source code and the issues, where problems can be reported.
- The interface is in English, Traditional Chinese, Simplified Chinese, Japanese, Korean, French, German and Spanish.

## Build

Xcode 27.3, macOS 14 or later.

```sh
./script/build_and_run.sh          # build and open dist/Dockit Dev.app
./script/build_and_run.sh --test   # use a copy of the Dock's settings, not the real Dock
swift test
```

The texts in the code are Traditional Chinese and are the translation keys as well. Translations are in `Resources/Localizations`; run `./script/check_localizations.py` after changing a text.

`./script/release.sh <version>` builds, signs and publishes a release for [Sparkle](https://sparkle-project.org). Its settings are in `script/release.conf`.

## License

[MIT](LICENSE)
