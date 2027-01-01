<div align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Dockit のアプリアイコン">
  <h1>Dockit</h1>

[English](README.md) · [繁體中文](README.zh-Hant.md) · [简体中文](README.zh-Hans.md) · 日本語

[![macOS 14 以降が必要](https://img.shields.io/badge/macOS-14%2B-blue?logo=apple)](https://github.com/chenghsj/Dockit/releases/latest)

**[chenghsj.github.io/Dockit](https://chenghsj.github.io/Dockit/)**

</div>

macOS の Dock にあるアプリをカテゴリごとに並べ、カテゴリの間に線や間隔を入れます。
macOS 標準の Dock を並べ替えるもので、Dock の代わりになるものではありません。

![メインウインドウ：Dock のプレビュー、カテゴリ、Dock にないアプリ](docs/screenshots/arrange.png)

## できること

- **カテゴリ**：最初に開いたときに自動で分類されます。アプリやカテゴリをドラッグし、上のプレビューを確かめてから「適用」を押します。
- **ワンクリックで分類**：ツールバーの杖を押すと、アプリが自分で作ったカテゴリに分かれます。Mac 上の Apple Intelligence が判断し（macOS 26 以降で Apple Intelligence がオンのとき）、データは Mac の外に出ません。カテゴリを変えたアプリとグループは動きません。
- **区切り**：細い線、太い線、または幅を変えられる間隔。全体にも、1 か所だけにも設定できます。
- **ブロック**：Dock が間隔のところで分かれ、カテゴリごとにひとつのブロックになります。
- **グループ**：複数のアプリを Dock の 1 か所にまとめ、ポインタを重ねると開きます。
- **フォルダ**：カテゴリ全体をひとつのフォルダにして、Dock の右側に置きます。
- **バックアップ**：適用するたびに Dock をバックアップし、このアプリを使う前の Dock はずっと残します。

![区切りの設定。Dock はブロックに分かれています](docs/screenshots/separators.png)

## インストール

[最新のリリース](https://github.com/chenghsj/Dockit/releases/latest)をダウンロードし、`Dockit.app` を「アプリケーション」に移します。macOS 14 以降が必要で、その後は自動でアップデートされます。

まだ公証されていないため、最初は macOS に開くのを止められます。「システム設定 › プライバシーとセキュリティ」の「このまま開く」で許可してください。

## 知っておくこと

- 細い線、ブロック、グループのポップアップはアプリが描いているので、アプリを開いたままにしておく必要があります。メニューバーのアイコンだけでも構いません。
- **アクセシビリティ**（任意）は、Dock の各項目の位置と、Dock が出入りする間の位置を知るために使います。許可しない場合は Dock の設定から位置を割り出しますが、それは画面下にあり、拡大がオフで、最近使ったアプリを表示していない Dock に限られ、自動的に隠れる Dock がひとりでに出るとき（Mission Control など）には描けません。初めて開いたときに説明が出て、2 つの許可は「設定 › 一般」にまとまっています。
- **画面収録とシステムオーディオ録音**はブロックにだけ必要です。間隔の部分を Dock の後ろの画面で覆うためで、収録するのは Dock が表示されている間だけです。表示するだけで保存はしません。
- 設定とバックアップは `~/Library/Application Support/Dockit` にあります。
- ウインドウの外観はシステムに合わせます。「設定 › 一般 › 外観」でライトかダークに固定することもできます。アプリが Dock に表示するものは、Dock と同じく常にシステムに合わせます。
- 「設定 › 情報」には、バージョン、アップデートを自動的に確認するスイッチ、Webサイト・ソースコード・問題の報告へのリンクがあります。
- 表示言語は英語、繁体字中国語、簡体字中国語、日本語、韓国語、フランス語、ドイツ語、スペイン語です。

## ビルド

Xcode 27.3、macOS 14 以降。

```sh
./script/build_and_run.sh          # ビルドして dist/Dockit Dev.app を開く
./script/build_and_run.sh --test   # Dock の設定のコピーを使い、実際の Dock には触れない
swift test
```

コード内の文言は繁体字中国語で、翻訳のキーも兼ねています。翻訳は `Resources/Localizations` にあり、文言を変えたら `./script/check_localizations.py` を実行します。

`./script/release.sh <バージョン>` は [Sparkle](https://sparkle-project.org) 用のリリースをビルドし、署名して公開します。設定は `script/release.conf` にあります。

## ライセンス

[MIT](LICENSE)
