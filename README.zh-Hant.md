<div align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Dockit 的 app 圖示">
  <h1>Dockit</h1>

[English](README.md) · 繁體中文 · [简体中文](README.zh-Hans.md) · [日本語](README.ja.md)

[![需要 macOS 14 以上](https://img.shields.io/badge/macOS-14%2B-blue?logo=apple)](https://github.com/chenghsj/Dockit/releases/latest)

**[chenghsj.github.io/Dockit](https://chenghsj.github.io/Dockit/)**

</div>

把 macOS Dock 上的 app 依類別排好，類別之間加上分隔線或間隔。
改的是系統內建的 Dock，不是另一個替代品。

![主視窗：Dock 的預覽、類別，以及還沒放上 Dock 的 app](docs/screenshots/arrange.png)

## 功能

- **類別**：第一次打開時會自動分好類。拖曳 app 和類別，看過上方的預覽，再按「套用」。
- **一鍵分類**：按工具列的魔術棒，app 就分到你自己建的類別，由 Mac 上的 Apple Intelligence 判斷（macOS 26 以上，並開啟 Apple Intelligence）。新增自己的類別後才會出現。資料不會離開這台 Mac。你換過類別的 app 和子群組不會動。
- **分隔**：細線、寬線，或可以調整寬度的間隔；可以整體設定，也可以只改某一處。
- **區塊**：Dock 在間隔處斷開，每個類別自成一塊。
- **子群組**：幾個 app 在 Dock 上只佔一格，滑鼠移上去就彈出。
- **資料夾**：把整個類別收成一個資料夾，放在 Dock 右側。
- **備份**：每次套用前都會備份 Dock，使用這個 app 之前的 Dock 會永久保留。

![分隔設定，Dock 已分成區塊](docs/screenshots/separators.png)

## 安裝

下載[最新版本](https://github.com/chenghsj/Dockit/releases/latest)，把 `Dockit.app` 移到「應用程式」。需要 macOS 14 以上，之後會自己更新。

目前還沒有公證，第一次打開會被 macOS 擋下：到「系統設定 › 隱私權與安全性」按「強制打開」。

## 需要知道的事

- 細線、區塊和彈出的子群組是 app 畫上去的，所以 app 要開著，只留選單列圖示也可以。
- **輔助使用**（選用）讓 app 知道 Dock 每一格的位置，以及 Dock 滑入滑出時的位置。沒有允許時改用 Dock 的設定估算，只適用於放在底部、沒開放大效果、沒顯示最近使用的 app 的 Dock，而且自動隱藏的 Dock 自己出現時（例如在指揮中心）畫不出來。第一次打開時會說明，兩項權限都列在「設定 › 一般」。
- **螢幕與系統錄音**只有分成區塊時需要。間隔處蓋上的是 Dock 後面的畫面，只在 Dock 出現時錄，只用來顯示，不會存下來。
- 設定和備份放在 `~/Library/Application Support/Dockit`。
- 視窗的深淺色跟隨系統，也可以在「設定 › 一般 › 外觀」固定用淺色或深色。app 在 Dock 上顯示的東西和 Dock 一樣，一律跟隨系統。
- 「設定 › 關於」有版本號、自動檢查更新的開關，以及網站、原始碼和回報問題的連結。
- 介面有英文、繁體中文、簡體中文、日文、韓文、法文、德文和西班牙文。

## 建置

Xcode 27.3，macOS 14 以上。

```sh
./script/build_and_run.sh          # 建置並打開 dist/Dockit Dev.app
./script/build_and_run.sh --test   # 使用 Dock 設定的副本，不會動到真正的 Dock
swift test
```

程式裡的文字是繁體中文，同時也是翻譯的 key。翻譯放在 `Resources/Localizations`，改過文字後執行 `./script/check_localizations.py`。

`./script/release.sh <版本>` 會建置、簽章並發布給 [Sparkle](https://sparkle-project.org) 用的新版本，設定在 `script/release.conf`。

## 授權

[MIT](LICENSE)
