# aka-keisen-mode 仕様・制約書

## 1. 概要・設計方針

Emacs 上で直感的に罫線を描画・消去でき、テキスト編集時にも罫線が崩れないマイナーモード（`aka-keisen-mode`）を提供する。
viMarkdown の罫線モードおよび OASYS の操作体系を参考にしつつ、**特定の端末・tmux・OS 設定に依存せず、誰でも標準設定のまま利用できること**を重視する。

- 参照: https://zenn.dev/vivisuke/articles/40b70a4f670844
- 対象 Emacs: GNU Emacs 28.1 以降（外部パッケージ依存なし、Emacs 標準ライブラリのみ使用）
- 対象環境: GUI Emacs（Windows / macOS / Linux）および端末版 `emacs -nw`（Windows Terminal / tmux / SSH / Linux 端末等）
- 名前空間: 既存の `keisen-mode` 等との衝突を避けるため、ファイル名・シンボル・カスタマイズグループをすべて `aka-keisen-mode` / `aka-keisen-*` / `aka-keisen` に統一する

## 2. 機能仕様

### 2.1 マイナーモード構成と状態表示
- `aka-keisen-mode`: 罫線描画・消去マイナーモード（トグル式）。ON 時に `aka-keisen-protect-mode` を自動で有効化し、OFF 時に自動有効化分を解除する（`aka-keisen-auto-enable-protect`）。
- `aka-keisen-protect-mode`: 罫線保護マイナーモード。Markdown テーブル編集等のため単独でも ON/OFF 可能。
- モードライン表示:
  - 日本語既定: `[罫線:細/保護]`, `[罫線:太/消去/保護]`, `[罫線:ASCII]`、保護単独時は `[罫線保護]`
  - 英語表示（`aka-keisen-mode-line-language` を `'english` に設定）: `[Keisen:thin/P]`, `[Keisen-P]` 等

### 2.2 罫線描画・消去仕様
- 線種は 3 種類を切り替え可能（`aka-keisen-default-style` / `C-c k s` / `C-c k 1..3`）:
  - Unicode 細線（`─ │ ┌ ┐ └ ┘ ├ ┤ ┬ ┴ ┼`）
  - Unicode 太線（`━ ┃ ┏ ┓ ┗ ┛ ┣ ┫ ┳ ┻ ╋`）※細線との混在交差（`┯ ┷ ┠ ┨ ╂` 等）に対応
  - ASCII（`- | +`）
- 隣接セルの接続状態を解析し、角・T 字・交差を自動生成し、隣接する別矩形同士が意図せず結合しないようにする。
- 消去時は対象方向の接続のみを解除し、残る接続に応じて角・T 字・直線を自動修復する。通常の文字は破壊しない。
- 全角文字を含む行を縦線で通過する場合、視覚列幅（`current-column` / `char-width`）を維持して右側の桁ズレを防ぐ。
- 描画対象行にタブ文字がある場合はスペース展開（`untabify`）して列位置を厳密に保つ。

### 2.3 キーバインド仕様（環境非依存の 3 層構成）

端末や tmux のデフォルト設定で修飾キーが横取りされる場合でも、追加設定なしですべての機能を使えるようにする。

1. **基本描画・消去キー（GUI / Windows Terminal + tmux 既定設定で動作）**
   - `C-<up/down/left/right>`: 描画（ペンが消去モードのときは消去）
   - `C-M-<up/down/left/right>`（`Ctrl+Alt+矢印`）: 消去（Windows Terminal・tmux 既定設定と競合せず、`S-<矢印>` の範囲選択や tmux ペイン移動も妨げない）
   - `C-S-<up/down/left/right>`（`Ctrl+Shift+矢印`）: 消去（viMarkdown / OASYS 互換。GUI Emacs や拡張キー透過設定済みの端末で動作）
2. **ペン切替（`C-<矢印>` が使える環境全般）**
   - `C-c k e`: `C-<矢印>` の動作を描画 ⇔ 消去で切替
3. **完全環境非依存プレフィックス（`C-c k`、カスタマイズ可: `aka-keisen-keymap-prefix`）**
   - 描画: `p` / `n` / `b` / `f`、または `<矢印>`
   - 消去: `P` / `N` / `B` / `F`、または `S-<矢印>`
   - 各種操作: `e`（ペン切替）、`s`（線種巡回）、`1`/`2`/`3`（線種直接選択）、`t`（保護トグル）、`d`（誤削除ガードトグル）、`w`（文字幅 1⇔2 切替）、`x`（矩形描画）、`k`（モード終了）、`?`（ヘルプ）
   - Emacs 28+ の `repeat-mode`（ユーザーが `(repeat-mode 1)` を有効化している場合）に対応

### 2.4 罫線保護仕様（`aka-keisen-protect-mode`）
- 単一行内で文字を挿入・削除した際、増減した表示幅（`string-width`）に応じて右側で最も近い保護対象罫線文字の直前にある空白（半角スペース・全角スペース）を増減し、縦の桁揃えを維持する。
- 全角スペースを 1 桁だけ削る必要がある場合は半角スペース 1 文字へ分割する。
- 消費可能な空白が足りない場合は、利用可能な空白を消費したうえで右側への押し出しを許容する。
- `aka-keisen-protect-ascii-pipe`（既定 `t`）により、全線種で `|`（Markdown テーブル区切り）も保護対象とする。
- **誤削除ガード（`aka-keisen-protect-prevent-rule-deletion`、既定 `t`）**:
  - **対象は BackSpace / Delete のみ**（リージョン選択中や `killflag` 指定時は通常削除を許可）。
  - **`C-k`（`kill-line`）はガード対象外**とし、通常の行削除として動作させる（罫線を含む行ごと削除したい操作を妨げないため）。

### 2.5 文字幅（East Asian Ambiguous Width）仕様
- `aka-keisen-box-char-width`（既定 `1`）により、バッファローカルの `char-width-table` で `U+2500..U+257F` の表示桁幅を 1 桁に調整する（日本語文字の幅 2 は維持）。
- 幅 2 で描画する端末・フォント向けには `C-c k w` で即時切替、または `(setq aka-keisen-box-char-width 2)` / `nil`（Emacs 既定維持）を選択可能。
- GUI Emacs のフォントフォールバック確認・調整用に `aka-keisen-check-font-width` / `aka-keisen-setup-gui-box-font` を提供する。

## 3. 環境別の制約・制限事項

### 3.1 端末・tmux・OS によるキー入力制約
- **`C-S-<矢印>`**:
  - Windows Terminal 既定では `Ctrl+Shift+↑/↓` がスクロールに割り当てられており、Emacs に届かない。
  - tmux 既定（`extended-keys` 無効）や多くの SSH 端末でも `C-S-<矢印>` は欠落または別キーとして解釈される。
  - これらの環境では、端末設定を変更せずに **`C-M-<矢印>`**（`Ctrl+Alt+矢印`）、**`C-c k e` + `C-<矢印>`**、または **`C-c k P/N/B/F`** を使用する。
- **`C-M-<矢印>`**:
  - Linux GUI デスクトップ環境（GNOME / KDE 等）ではワークスペース切替に割り当てられている場合がある。その場合は `C-S-<矢印>`、`C-c k e`、または `C-c k P/N/B/F` を使用する。
- **`C-<矢印>`**:
  - macOS 既定では Mission Control に奪われる場合がある。その環境では `C-c k p/n/b/f` を使用する。
- **`S-<矢印>` は未割当**:
  - Emacs の `shift-select-mode` や tmux のペイン移動設定と衝突しないよう、`aka-keisen-mode-map` では `S-<矢印>` を上書きしない。

### 3.2 罫線保護の適用境界
- **複数行編集**（改行の挿入・削除、複数行ペースト等）は安全のため保護補正をスキップする。
- **Undo 実行中**は二重補正を避けるため保護補正をスキップする。
- **Emacs 内 IME 変換中**（Quail / Mozc / SKK の未確定状態）は保護補正をスキップする（OS 側 IME は確定文字のみ Emacs に届くため確定時に正常動作する）。
- **文字幅の不整合**: Emacs 側の `char-width` と端末／tmux／GUI フォントの実際の描画幅が異なる場合、見た目がズレる。端末幅に合わせて `aka-keisen-box-char-width`（`C-c k w`）または GUI フォント設定を合わせる必要がある。

## 4. テスト方針
- Emacs バッチモードによる ERT 自動テスト（`aka-keisen-mode-test.el`）および `byte-compile-error-on-warn` での警告ゼロを確認する。
