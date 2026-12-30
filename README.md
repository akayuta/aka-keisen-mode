# aka-keisen-mode (`aka-keisen-mode.el`)

テキストエディタで罫線を上手にひきたい！という欲求は、特にエンジニアの方にはあるあるだと思います。思い返すと私のテキスト罫線ラブな思いはOASYSというワープロから始まっています。
`Ctrl+矢印` 描画 / `Ctrl+Alt+矢印`・`Ctrl+Shift+矢印` 消去 という操作方法、罫線が崩れないように保護される機能等、本当に重宝していました。
で、津田 伸秀氏作成のvivi/viMarkdown の罫線モードがOASYSの罫線機能を彷彿させ、実装があまりにも素晴らしく、これをEmacs でつかいたい！という思いでAIに作成させました。
Emacs のマイナーモードです（外部パッケージ依存なし、Emacs 28.1+ 対応）。  
GUI 版 Emacs（Windows / macOS / Linux）および端末版 `emacs -nw`（Windows Terminal / tmux / SSH 等）の両方で、**端末や tmux の特別な設定なし**で動作するように設計されています。

## 主な機能
- **直感的な罫線描画・消去**
  - `C-<矢印>` で上下左右に罫線を描画（角 `┌ ┐ └ ┘`・T字 `├ ┤ ┬ ┴`・交差 `┼`・細線/太線の混在交差 `┯ ┷ ┠ ┨ ╂` を自動接続）
  - **`C-M-<矢印>`（`Ctrl+Alt+矢印`）** または `C-S-<矢印>` で罫線を消去（隣接する角・交差を自動修復し、通常文字は保護）。`C-M-<矢印>` は Windows Terminal や tmux の既定設定でも追加設定なしで動作し、`Shift+矢印`（範囲選択や tmux ペイン移動）とも競合しません
- **3種類の線種切替**
  - Unicode 細線 (`─ │ ┌ ┐ └ ┘ ├ ┤ ┬ ┴ ┼`)
  - Unicode 太線 (`━ ┃ ┏ ┓ ┗ ┛ ┣ ┫ ┳ ┻ ╋`) ※細線と組み合わせ可能
  - ASCII (`- | +`)
- **viMarkdown 準拠の罫線保護 (`aka-keisen-protect-mode`)**
  - `aka-keisen-mode` ON 時に自動で有効化（個別トグルも可能）
  - 半角・全角（日本語）の表示幅を正確に計算し、入力・削除時に右側罫線直前の空白を増減して桁位置を維持
  - 余白が不足した場合は可能な範囲で空白を消費したうえで右への押し出しを許容
  - Markdown テーブルの `|` も自動で保護（`aka-keisen-protect-ascii-pipe`）
  - BackSpace / Delete による罫線文字の誤削除ガード（`C-k` は通常の行削除として動作するため、行ごと消したいときもそのまま使えます）
  - 複数行編集・Undo・Emacs IME 変換中（Quail / Mozc / SKK）を安全にバイパス
- **ステータスバー（モードライン）表示**
  - `[罫線:細/保護]`, `[罫線:太/消去/保護]`, `[罫線:ASCII]` などの状態をハイライト表示
  - `aka-keisen-protect-mode` 単体有効時は `[罫線保護]` を表示
- **`emacs -nw`（ターミナル・tmux・SSH）完全対応**
  - Unicode 罫線文字の東アジア曖昧幅（幅1 / 幅2）を `char-width` から動的判定
  - 端末や tmux の既定設定でも動く `C-M-<矢印>` 消去、`C-c k e`（ペン描画/消去切替）、および完全環境非依存の `C-c k` プレフィックス（`p/n/b/f`・`P/N/B/F`、`repeat-mode` 対応）を提供

## インストール / 設定

`init.el` に以下を追加してください。

```elisp
(add-to-list 'load-path "/path/to/aka-keisen-mode")
(require 'aka-keisen-mode)

;; 任意のトグルキー（例: F8）
(global-set-key (kbd "<f8>") #'aka-keisen-mode)

;; -nw で C-c k p/n/b/f 等を連続入力しやすくしたい場合（Emacs 28+ 標準・任意）
(repeat-mode 1)
```

### WSL / Windows Terminal / tmux（`emacs -nw`）利用時のヒント

端末や tmux の設定を変更しなくてもそのまま利用できます。

- **消去キー（設定不要）**: Windows Terminal 既定では `Ctrl+Shift+↑/↓` がスクロールに割り当てられており、また tmux 既定でも `Ctrl+Shift+矢印` が透過しないことがあります。そのままの環境で **`C-M-<矢印>`（`Ctrl+Alt+矢印`）** で消去できるほか、**`C-c k e`**（ペンを消去モードに切替）＋ `C-<矢印>` や **`C-c k P/N/B/F`** でも消去できます（`Shift+矢印` は上書きしないため、tmux のペイン移動等とも競合しません）。
- **`Ctrl+Shift+矢印` も端末で使いたい場合（任意設定）**:
  - Windows Terminal の `settings.json` の `"actions"` に `ctrl+shift+up/down/left/right` の `"command": "unbound"` を追加
  - tmux 利用時は `tmux.conf` に `set -g extended-keys on` を設定
- **全角/半角幅の自動調整（`aka-keisen-box-char-width`）**: 日本語ロケール（`ja_JP.UTF-8`）では Emacs が `─│┌` などの Unicode 罫線文字を幅 2 と解釈する一方、Windows Terminal や現代的な tmux 環境は幅 1 で描画するため、そのままだと描画ズレや `-nw` の画面崩れが起きます。`aka-keisen-mode` はバッファローカルで `U+2500..U+257F` の表示幅を自動で `1` に合わせます（日本語文字の幅 2 は維持）。幅 2 表示の端末・フォントをお使いの場合は `C-c k w`（または `(setq aka-keisen-box-char-width 2)`）で切り替えられます。

### Windows 版 GUI Emacs で罫線がズレる場合

バッファの中身は正しい（端末にコピーすると揃う）のに Windows GUI 版 Emacs 上だけズレて見える場合、Emacs が `U+2500..U+257F`（罫線文字）の描画に日本語フォールバックフォント（MS ゴシック等・幅 2 相当）を使っているのが原因です。

WSL `-nw` や Markdown とファイル互換を保ったまま直すには、`init.el` に以下を追加して罫線ブロックを半角等幅フォント（`Cascadia Mono` や `Consolas`、あるいは半角罫線対応の日本語プログラミングフォント）に割り当ててください。

```elisp
;; Windows GUI Emacs で罫線文字を 1 桁幅の等幅フォントで描画する
(when (display-graphic-p)
  (set-fontset-font t '(#x2500 . #x257f)
                    (font-spec :family "Cascadia Mono"))) ; または "Consolas"
```

※ Emacs 上から `M-x aka-keisen-check-font-width` でスペース・`─`・`あ` の実測ピクセル幅を確認でき、`M-x aka-keisen-setup-gui-box-font` でその場ですぐにフォント割り当てを試せます。  
※ 逆に、Windows GUI Emacs 専用で日本語フォントの 2 桁幅罫線として扱いたい場合は `C-c k w`（または `(setq aka-keisen-box-char-width 2)`）で切り替えられます。

## キーバインド一覧

| キー | コマンド | 動作 |
| --- | --- | --- |
| `M-x aka-keisen-mode` | `aka-keisen-mode` | 罫線モードの ON/OFF トグル |
| `M-x aka-keisen-protect-mode` | `aka-keisen-protect-mode` | 罫線保護のみ単独トグル |
| `C-<up/down/left/right>` | `aka-keisen-arrow-*` | 罫線を描画（消去ペン時は消去） |
| `C-M-<up/down/left/right>` | `aka-keisen-erase-*` | 罫線を消去（Windows Terminal・tmux で設定不要） |
| `C-S-<up/down/left/right>` | `aka-keisen-erase-*` | 罫線を消去（viMarkdown / GUI 互換） |
| `C-c k p` / `n` / `b` / `f` | `aka-keisen-draw-*` | 環境非依存の描画（`repeat-mode` 対応） |
| `C-c k P` / `N` / `B` / `F` | `aka-keisen-erase-*` | 環境非依存の消去（`repeat-mode` 対応） |
| `C-c k <矢印>` / `S-<矢印>` | `aka-keisen-draw-*` / `erase-*` | プレフィックス経由の描画 / 消去 |
| `C-c k e` | `aka-keisen-toggle-pen` | `C-<矢印>` の動作を描画 ⇔ 消去で切替 |
| `C-c k s` | `aka-keisen-cycle-style` | 線種を切替（細線 → 太線 → ASCII） |
| `C-c k 1` / `2` / `3` | `aka-keisen-set-style-*` | 細線 / 太線 / ASCII を直接選択 |
| `C-c k t` | `aka-keisen-protect-mode` | 罫線保護の ON/OFF トグル |
| `C-c k d` | `aka-keisen-toggle-prevent-rule-deletion` | BackSpace / Delete による誤削除ガード ON/OFF |
| `C-c k w` | `aka-keisen-toggle-box-char-width` | 罫線文字の表示幅（1桁 ⇔ 2桁）を切替 |
| `C-c k x` | `aka-keisen-draw-box` | 幅・高さを指定して矩形を描画 |
| `C-c k k` | `aka-keisen-mode` | 罫線モードを終了 |
| `C-c k ?` | `aka-keisen-help` | エコーエリアに簡易ヘルプ表示 |

## カスタマイズ変数

- `aka-keisen-default-style`: 初期線種（`'thin` / `'thick` / `'ascii`、既定: `'thin`）
- `aka-keisen-box-char-width`: Unicode 罫線文字の表示桁幅（`1` / `2` / `nil`、既定: `1`）
- `aka-keisen-auto-enable-protect`: `aka-keisen-mode` 有効化時に罫線保護を自動ONにするか（既定: `t`）
- `aka-keisen-protect-prevent-rule-deletion`: BackSpace / Delete による罫線文字の誤削除を防ぐか（既定: `t`）
- `aka-keisen-protect-ascii-pipe`: 全線種で `|`（Markdown テーブル等）を保護対象にするか（既定: `t`）
- `aka-keisen-mode-line-language`: モードライン表示言語（`'japanese` / `'english`、既定: `'japanese`）
- `aka-keisen-keymap-prefix`: 端末向けプレフィックスキー（既定: `"C-c k"`）

## テストの実行

```bash
emacs --batch -Q -L . -l aka-keisen-mode-test.el -f ert-run-tests-batch-and-exit
```

## ライセンス・免責事項

本ソフトウェアは **[GNU General Public License v3.0 or later (GPL-3.0-or-later)](LICENSE)** のもとで公開しています（ライセンス全文: [GNU GPL v3.0](https://www.gnu.org/licenses/gpl-3.0.html)）。

- **利用・改変・再配布**: GPL v3.0（またはそれ以降のバージョン）の条件に従い、どなたでも自由に利用・改変・再配布していただけます（フォークや独自の改版も歓迎します）。
- **無保証・免責**: 本ソフトウェアは「現状有姿（AS IS）」かつ**無保証**で提供されます。不具合の修正義務を含め、本ソフトウェアの利用・改変・再配布によって生じたいかなる損害についても、作者は一切の責任を負いません。詳細は [LICENSE](LICENSE) をご確認ください。
