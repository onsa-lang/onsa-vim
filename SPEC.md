# Onsa Vim プラグイン 詳細仕様

| 項目 | 内容 |
|---|---|
| 版 | 0.4、2026-12-03（0.3 からの変更: `:Onsa render` を採り、エフェクトの入力（音声ファイル・テスト信号）・A/B 再生・余韻・スイープを足した（Q-31・Q-32 の決定、§7.8）） |
| 元の要件 | [`RD.md`](RD.md) |
| 基準にした Onsa | `~/projects/onsalang` の言語仕様 Draft 0.3（`spec/`）と、コンパイラ `onsa 0.1.0`（`std 0.1.0`） |
| 状態 | 一部の確認事項（§14）が未決。未決のものは本文の **仮の決定** で進める |

本文の **[Q-nn]** は §14「確認事項一覧」の項目を指す。

---

## 1. 目的と範囲

### 1.1 目的

Onsa の使い方をプレゼンで見せるために、IDE の実装に先立って、Vim の上に Onsa の開発環境を作る（RD「概要」）。
デモで「書く → 検査する → 修正候補を当てる → テストする → 実行する → AI に書かせる」の流れを、Vim から出ずに見せられることを最優先にする。

### 1.2 範囲

| 区分 | 内容 |
|---|---|
| 対象（RD の機能） | シンタックスハイライト、AI チャット、`:Onsa init` / `fix` / `run` / `check` / `fmt` / `test` |
| 対象（RD に無いもの） | `:Onsa render`（flow の出力を WAV にして再生する。エフェクトには音声ファイルかテスト信号を通し、原音と聞き比べる。§7.8） |
| 対象（RD の機能を使うのに要るもの） | ファイルタイプの判定、ftplugin（コメントの書式・字下げ幅など）、診断の quickfix 表示、AI に渡す Onsa の要約版（§9）、ヘルプ（`:help onsa`） |
| RD にあるが今回は作らない | `:Onsa build`。動きの確認は `:Onsa check` と `:Onsa run` でできるので、未実装のままにする（Q-01 の決定）。検討した設計は付録 B に残す |
| 対象外 | 補完・定義へのジャンプ・ホバーなどの LSP 相当の機能（`onsa lsp` が未実装のため、§2.1）。Neovim [Q-16]。Windows。リアルタイムの試聴・プローブ・信号グラフなど DSP 向けの IDE の機能（WAV に書いて鳴らすのは §7.8） |

---

## 2. 前提: Onsa ツールチェーンの現状（調査結果）

プラグインは `onsa` コマンドの出力に依存する。RD を書いた時点の想定と現状に食い違いがあるので、先にまとめる。

### 2.1 RD のコマンドと `onsa 0.1.0` の対応

| RD のコマンド | `onsa 0.1.0` の状況 | プラグインの扱い |
|---|---|---|
| `:Onsa init` | `onsa init` / `onsa new` は無い（言語仕様 §18.2 にも無い） | プラグインがファイルを生成する（§7.7） |
| `:Onsa fix` | `onsa fix` は無い。`onsa check --json` の各診断が修正候補（`fixes`）を持つ | プラグインが候補を選ばせ、編集を当てる（§7.2） |
| `:Onsa build` | `onsa build --target <名前>` はあるが、対応する `kind` は `staticlib` と `source`（`lang = "c"`）だけで、`kind = "exe"` はビルドで E0200 になる | 作らない（§7.3） |
| `:Onsa run` | `onsa run` は無い（仕様にも無い）。ただしインタプリタ（`onsa test` が使うもの）は任意の関数を実行できる | `main` を呼ぶだけのテストを一時的に足して `onsa test` で走らせ、インタプリタで実行する（§7.4。`onsa 0.1.0` で動くことを確かめた） |
| `:Onsa check` | `onsa check [--json] [<経路>]` がある | そのまま使う |
| `:Onsa fmt` | `onsa fmt [--check] <ファイル>…` がある。ファイルの指定は必須で、パッケージ単位では動かない。`--json` は無い | 対象のファイルをプラグインが決める（§7.5） |
| `:Onsa test` | `onsa test [--json] [--filter <text>] [<経路>]` がある | そのまま使う |

ほかに分かったこと:

- `onsa lsp` は空の crate（`crates/onsa_lsp`）で、まだ動かない。`audit`・`play`・`probe`・`primer` も仕様にはあるが未実装。
- この版では、効果行（`uses {…}`）に `Alloc` 以外の効果を書くと E0200 になる。std の `Stdout`・`Stdin`・`Log` は操作も未定義（「Its operations come in phase 2」）。**今の Onsa のプログラムは文字を出力できない**ので、`:Onsa run` で見せられるのは、正常に終わったか、どこで panic したかだけである。
- flow ごとに生成される `render` はインタプリタで信号を計算できるが、`Fs` に操作が無いのでファイルに書けず、`render` は C にも出力されない。一方、`@export` の flow を `kind = "staticlib"` でビルドし、C のホストから `process` を呼べば WAV を書ける（`examples/voice_host` の形。§7.8 で確かめた）。
- 開発機の `onsa` は PATH に無い。`~/projects/onsalang/target/debug/onsa` と `target/release/onsa` がある [Q-15]。
- 開発機の Vim は 9.2（パッチ 1-250）。Neovim は入っていない。`claude`（Claude Code の CLI）は `~/.local/bin/claude` にあり、`--append-system-prompt <prompt>` を受け付ける。

### 2.2 プラグインが依存する `onsa` の約束

言語仕様 §15.1・§18.1・§18.2 と `spec/tools.md` §4、実際の出力で確かめた内容。

**JSON の形**（`--json`）: 標準出力に一つのオブジェクトを出す。

```json
{ "diagnostics": [ <診断>, ... ] }                      // check
{ "diagnostics": [ ... ], "tests": [ <テスト>, ... ] }  // test
```

| 診断の欄 | 内容 |
|---|---|
| `code` | 安定した診断コード（`E0302` など） |
| `message` | 文面（英語） |
| `span` | `{file, line, col, end_line, end_col}`。行と列は 1 から数え、**列は文字（Unicode のスカラー値）で数える**。`end_col` の文字は含まない（半開区間） |
| `found` | その範囲に書かれていたソース（無いこともある） |
| `fixes` | 修正候補の配列。一つの候補は `{title, edits: [{span, replace}]}`。挿入は空の範囲の置き換え。一つの候補の編集はまとめて当て、別のファイルにまたがることがある。同じ候補の編集の範囲は重ならない |
| `notes` | `{message, span?}` の配列 |

- `file` はパッケージのルートからの経路（区切りは `/`）。
- 診断には重さ（warning など）が無く、全てエラーである（テキストの出力も `error[…]` だけ）。
- 並び順は ファイル → 行 → 列 → 終わりの行 → 終わりの列 → コード → 文面 で決まっている。
- 修正候補には「一つだけ当てて検査し直すと、元の誤りが消え、同じ段かそれより前の段の新しい誤りを作らない」という約束がある（§18.1）。後の段の誤りが新しく出るのは構わない（隠れていた別の誤り）。auto fix が収束する根拠はこの約束である。
- 一つの単位（宣言）の中では最初の誤りしか報告されないことがある（実際に、一つの関数に三つの誤りを入れると一つずつ報告された）。候補を当てるたびに検査し直す必要があるのはこのためである。

| テストの欄（`test --json` の `tests`） | 内容 |
|---|---|
| `module` | モジュールの経路（`demo`、`dsp.voice`） |
| `name` | テストの名前 |
| `status` | `"ok"` か `"failed"` |
| `failure` | 失敗のとき: `{kind, message, span, calls, left?, right?}`。`kind` は `assert`・`panic` など。`calls` は呼び出し元の位置の並び（内側から） |

**終了コード**（全てのコマンドで共通）

| コード | 意味 | 標準出力の JSON |
|---|---|---|
| 0 | 成功 | 出る |
| 1 | 問題が見つかった（診断、`fmt --check` の未整形、テストの失敗） | 出る |
| 2 | 働けなかった（使い方・入出力の誤り、`onsa.toml` の誤り、`fmt` の入力の構文の誤り） | `onsa.toml` を指す診断のときだけ出る。ほかは何も出さず、標準エラーに文を出す |
| 101 | コンパイラの内部エラー | 出ない。標準エラーに文を出す |

**JSON の無いコマンドのテキストの出力**: 診断は標準出力に `<ファイル>:<行>:<列>: error[<コード>]: <文面>` の行で始まる（続く行の形は約束されていない）。`fmt --check` は `would reformat <経路>` を出す。

**パッケージ**: `onsa.toml` のあるディレクトリがパッケージのルートで、その下の `.onsa` を再帰的に集める（`.` で始まる名前と、ルート直下の `tests/`・`target/` を除く。子のディレクトリに `onsa.toml` があればそこは別のパッケージ）。パッケージを読むコマンドの最後の引数（省略可）に `.onsa` ファイル・ルートのディレクトリ・`onsa.toml` のどれか一つを渡す。ファイルを渡すと結果をそのファイル（モジュール）に絞る。`onsa.toml` が見つからない `.onsa` ファイルは、1 ファイル 1 モジュールのパッケージとして扱われる。

---

## 3. 動作環境

| 項目 | 内容 |
|---|---|
| エディタ | Vim 9.1 以上（`+job` `+channel` `+terminal` `+timers` `+popupwin` `+textprop`）。Neovim は対象外 [Q-16] |
| 実装言語 | Vim9 script（`plugin/` は起動を軽くするため最小にし、本体は `autoload/` に置く） |
| 外部コマンド | `onsa`（必須）、AI チャットのエージェント（既定は `claude`） |
| OS | macOS（開発機）。経路の区切りは `/` を前提にする。Windows は対象外 |
| 文字コード | UTF-8 |
| 依存プラグイン | 無し |

---

## 4. 全体構成

### 4.1 ファイル構成

```
onsa-vim/
├── ftdetect/onsa.vim     … *.onsa を filetype=onsa にする
├── syntax/onsa.vim       … シンタックスハイライト（§6）
├── ftplugin/onsa.vim     … バッファローカルの設定（§5.2）
├── indent/onsa.vim       … 字下げ（§5.3）
├── plugin/onsa.vim       … :Onsa コマンドの定義だけ
├── autoload/onsa.vim     … サブコマンドの振り分け、補完
├── autoload/onsa/
│   ├── util.vim          … onsa の解決、パッケージの特定、自動保存、ファイルの列挙
│   ├── job.vim           … 外部コマンドの非同期実行
│   ├── diag.vim          … JSON の解析、位置の変換、quickfix、サイン
│   ├── edit.vim          … 修正候補の編集の適用と取り消し
│   ├── check.vim  fix.vim  run.vim  fmt.vim  test.vim  init.vim
│   ├── render.vim        … flow の出力を WAV にする（§7.8）
│   └── chat.vim          … AI チャット（§8）
├── templates/render_host.c … render の C のホストのひな形（§7.8）
├── primer/onsa-primer.md … AI に渡す Onsa の要約版（§9）
├── doc/onsa.txt          … :help onsa（日本語）
└── test/                 … プラグインのテスト（§11.3）
```

`onsa.toml` は Vim 標準の `toml` のファイルタイプのままにする。

### 4.2 コマンド体系

コマンドは `:Onsa {サブコマンド} [引数…]` の一つにまとめる（`-nargs=+ -range`、サブコマンドと引数は `<Tab>` で補完する）。

| サブコマンド | 書式 | 補完 | 節 |
|---|---|---|---|
| `init` | `:Onsa init {名前}` | — | §7.7 |
| `check` | `:Onsa check [--file]` | `--file` | §7.1 |
| `fix` | `:Onsa fix [--auto]` | `--auto` | §7.2 |
| `run` | `:Onsa run` | — | §7.4 |
| `render` | `:Onsa render [--in {入力}] [--ab] [--tail {秒}] [--seconds {秒}] [{式}]`、`:Onsa render play [dry]`、`:Onsa render stop` | 操作名と `--` の付く引数、`--in` の後はファイル名と `noise` `impulse` `chirp` `sine:`、今のモジュールの flow の名前 | §7.8 |
| `fmt` | `:Onsa fmt [--all]` | `--all` | §7.5 |
| `test` | `:Onsa test [--file] [{フィルタ}]` | `--file`、パッケージのテスト名 | §7.6 |
| `chat` | `:Onsa chat [open\|send\|add\|diag\|log\|close\|restart]` | 操作名 | §8 |

- `:Onsa build` は補完に出さない。実行すると `:Onsa build はこの版では未実装です（検査は :Onsa check、実行は :Onsa run）` を出して何もしない。
- 知らないサブコマンドと、足りない引数・余分な引数は、使い方をエラーメッセージで示して何もしない。
- グローバルなキー割り当ては作らない。`<Plug>(onsa-check)` などの `<Plug>` 割り当てだけを用意する。fix 画面とチャットの入力欄にはバッファローカルの割り当てを置く [Q-21]。

### 4.3 共通処理

#### 4.3.1 `onsa` の解決

1. `g:onsa_command` があればそれを使う（文字列か、引数を含むリスト）。
2. 無ければ PATH の `onsa`。
3. どちらも実行できなければ、`g:onsa_command` の設定を促すエラーを出して止める。

`:Onsa` の最初の実行時に `onsa --version` を一度だけ実行し、版を記録する（`:Onsa` の各種メッセージと不具合の報告に使う）。

#### 4.3.2 パッケージの特定

起点は次の順に決める: (1) 今のバッファが `.onsa` か `onsa.toml` ならそのファイル、(2) fix 画面・チャット・出力バッファなどプラグインのバッファなら、最後に使ったパッケージ、(3) それ以外は `getcwd()`。

起点から上へ `onsa.toml` を探し（`findfile('onsa.toml', 起点 .. ';')`）、見つけたディレクトリをパッケージのルートとする。見つからず起点が `.onsa` ファイルなら **単一ファイルのパッケージ** とする（ルートはファイルのディレクトリ）。どちらでもなければ「Onsa のパッケージが見つかりません」と出して止める。

`onsa` に渡す `<経路>` は、パッケージ全体ならルートのディレクトリ、単一ファイルのパッケージか `--file` の指定ならそのファイルの絶対経路にする。ジョブの作業ディレクトリは常にルートにする。

#### 4.3.3 未保存のバッファ

`onsa` はディスクのファイルを読むので、`onsa` を呼ぶ前に、そのパッケージの下にある変更済みの `onsa` バッファ（と `onsa.toml`）を保存する（`g:onsa_autowrite`、既定 1）[Q-17]。0 のときは、未保存のバッファがあれば一覧を出して止める。

#### 4.3.4 外部コマンドの実行

- `job_start()` で非同期に実行し、標準出力と標準エラーを別々に集め、終了コードとともにコールバックに渡す。Vim の操作は止めない。
- 実行中は、`:Onsa` の各コマンドが `onsa check 実行中…` のようなメッセージを出す。statusline に置ける `onsa#Status()` を用意する。
- 同じ種類のコマンドがまだ動いていれば、古い方を止めて新しい方を始める。
- 終了コードの扱い:

| 終了コード | JSON | 扱い |
|---|---|---|
| 0 / 1 | 有り | 結果として解析する |
| 2 | 有り（`onsa.toml` の診断） | 診断として扱う（quickfix に入れ、fix の対象にもなる） |
| 2 | 無し | 使い方・入出力の誤り。標準エラーの文をエラーメッセージで出す |
| 101 | — | 「onsa の内部エラー（コンパイラの不具合）」として標準エラーの文を出力バッファに出す。診断としては扱わず、fix にも渡さない |
| その他 | — | 想定外の終了として標準エラーを出力バッファに出す |

- 標準出力が JSON として読めないとき（`json_decode()` が失敗）は、内容を出力バッファに出してエラーにする。

#### 4.3.5 位置の変換

JSON の列は文字（Unicode のスカラー値）で数える。Vim の quickfix と編集はバイトで数えるので、`byteidxcomp(行の文字列, 列 - 1) + 1` でバイトの列に変換する（`byteidx()` は合成文字を前の文字に含めて数えるため使わない）。
列が行の長さ + 1 のとき（行末）は、行のバイト長 + 1 にする。行が最終行の次を指すとき（ファイル末尾への挿入）は、最終行の末尾として扱う。
バッファが読み込まれていないファイルは `readfile()` で読んで変換する。

#### 4.3.6 診断の表示（quickfix とサイン）

- 診断を quickfix の項目にする: `filename` はルートと `file` をつないだ絶対経路、`lnum`/`col`/`end_lnum`/`end_col` は §4.3.5 で変換した値、`text` は ``[E0302] cannot find `Stdout` (fix: 1)`` の形（候補の数を添える）、`type` は `E`。`notes` は同じ位置に続く `type` 無しの項目として入れる。元の診断は `user_data` に持たせる。
- quickfix の題名は `Onsa check` / `Onsa test` / `Onsa run`。今の quickfix が Onsa の同じ題名のものなら置き換え、そうでなければ新しいリストを足す（利用者の grep の結果などを消さない）。
- 診断があれば quickfix ウィンドウを開く（`g:onsa_open_quickfix`、既定 1）。0 件なら、Onsa のリストを空にし、開いていた quickfix ウィンドウを閉じる。
- `g:onsa_signs`（既定 1）のとき、診断のある行にサイン（`>>`、強調は `OnsaErrorSign` → `ErrorMsg`）を置き、範囲をテキストプロパティ（`OnsaErrorRange` → `SpellBad`）で示す。次の検査で付け直す [Q-28]。

#### 4.3.7 出力バッファ

長い出力（内部エラー、テストと実行の結果など）は、下に開く `onsa://output` などのバッファ（`buftype=nofile`、読み取り専用、再利用）に出す。`q` で閉じる。
プラグインのバッファの名前は `onsa://fix`・`onsa://output`・`onsa://test`・`onsa://run`・`onsa-chat://prompt` とする（`[Onsa Fix]` のような名前は Vim が作業ディレクトリ付きの経路に展開し、名前で探せなくなるため）。探すときは名前でなく、作るときに付けたバッファ変数 `b:onsa_buffer_name` で探す。

#### 4.3.8 パッケージのファイルの列挙

`:Onsa fmt --all`・`:Onsa run`・テスト名の補完のために、プラグインがパッケージの `.onsa` を列挙する。規則は §2.2 のとおり（`.` で始まる名前、ルート直下の `tests/`・`target/`、`onsa.toml` を持つ子のディレクトリの下を除く。シンボリックリンクは辿らない）。

---

## 5. ファイルタイプ

### 5.1 判定

`*.onsa` を `filetype=onsa` にする（`ftdetect/onsa.vim`）。

判定には `setfiletype` ではなく `set filetype=onsa` を使う。`setfiletype` は、同じイベントの中で先に filetype が決まっていると何もしない。そのため、利用者の設定に `autocmd BufRead,BufNewFile * setfiletype txt` のような何にでも当てはまる判定があり、それが先に読まれると `txt` のままになり、強調が効かない（実際に起きた）。`.onsa` は Onsa 専用の拡張子なので、上書きしてよい。

### 5.2 ftplugin

| 設定 | 値 | 根拠 |
|---|---|---|
| `commentstring` | `// %s` | コメントは行コメントだけ（仕様 §2.1） |
| `comments` | `:///,://!,://` | doc コメントを含む |
| `formatoptions` | `+=croql` | コメントの継続 |
| `expandtab` `shiftwidth` `softtabstop` | 有効・2・2 | fmt の正規形は 2 空白の字下げでタブを使わない（`spec/tools.md` §3.2） |
| `suffixesadd` | `.onsa` | `gf` のため |
| `includeexpr` | `use` の経路をファイルに写す関数 | `use dsp.filters.{…}` の上で `gf` すると `<ルート>/dsp/filters.onsa` を開く。頭が `std` なら `g:onsa_std_dir`（設定されていれば）の下を探す |
| `b:undo_ftplugin` | 上の全てを戻す | |

### 5.3 字下げ（indent）

RD には無いが、デモでコードを打つときに要るので簡易なものを入れる [Q-23]。

- `{` `(` `[` で終わる行の次の行は 1 段（2 空白）深くする。`}` `)` `]` で始まる行は、その括弧を持つ形が始まる行と同じ段にする（`if a &&` 改行 `b {` の `}` は `if` の行にそろえる。`onsa fmt` の形）。
- 継続形の並び（開き括弧の後に要素が続く形）の次の行は、最初の要素の桁にそろえる。コメントだけの行は、次のコードの行の字下げに従う。
- 継続した行（行末が二項演算子・範囲の記号 `..<` `..=`・`=`・`->` のとき、次の行が `.` か `uses` で始まるとき。仕様 §2.5）は 1 段深くする。継続が重なっても段は重ねない（fmt の規則）。
- 属性だけの行（`@export` など）の次の行は段を足さない。
- コメントと文字列の中の括弧は数えない（構文グループで判定する）。
- 正確な整形は `:Onsa fmt` に任せる。字下げの規則は `onsa fmt` の出力と合うことを、primer・仕様の例・std の全てのファイルで確かめた。
- 性能のため、対応する開き括弧を上へ探すのは、0 桁目にある項目の行（`fn`・`impl`・`@…` など）か 0 桁目の `}` で止める。上の行が正しく字下げされている前提で、`gg=G` と入力の途中ではいつも成り立つ（字下げの無いファイルの一行だけに `==` をかけると、探すのを早く止めすぎることがある）。
- 扱わない形: 一行の形・継続形の並びの中で属性の後に改行する形（fmt は 1 段深くするが、最初の要素にそろえる）、継続行の `->` の後で開くブロック、`uses` で始まる名前（`uses_x`）を入力したときの継続の字下げ（`=` で直る）。

---

## 6. シンタックスハイライト

### 6.1 方針

- 言語仕様 Draft 0.3 の §2（字句）と `onsa 0.1.0` に合わせる [Q-26]。
- 強調は `hi def link` で標準のグループにつなぎ、配色はカラースキームに任せる。利用者は `onsa*` のグループを上書きできる。
- 書いても必ず誤りになる形のうち、字句で判定できるもの（ブロックコメント、予約語、不正なエスケープ）は `Error` で示す [Q-25]。それ以外の誤りの形（`1u8`、`017` など）は普通に強調し、判定はコンパイラの診断に任せる。
- 複数行にまたがる構文は、書けないブロックコメント `/* … */`（仕様 §2.1 で行をまたいでよい）だけなので、同期は `syn sync ccomment onsaBlockCommentError minlines=50` で足りる。

### 6.2 要素と強調グループ

| 要素 | 例 | グループ | 既定のリンク |
|---|---|---|---|
| 行コメント（`/` が 4 つ以上の区切り線を含む） | `// …`、`//////` | `onsaComment` | `Comment` |
| doc コメント | `/// …`、`//! …` | `onsaDocComment` | `SpecialComment` |
| コメント中の印 | `TODO` `FIXME` `XXX` `NOTE` | `onsaTodo` | `Todo` |
| ブロックコメント（書けない、E0020/E0002） | `/* … */` | `onsaBlockCommentError` | `Error` |
| 宣言・束縛のキーワード | `fn flow struct enum trait impl effect handler extern target test type const let var use` | `onsaKeyword` | `Keyword` |
| 分岐 | `if else match` | `onsaConditional` | `Conditional` |
| 繰り返し | `for in while` | `onsaRepeat` | `Repeat` |
| 脱出 | `break continue return` | `onsaStatement` | `Statement` |
| 修飾 | `pub priv rt inout move unsafe blocking` | `onsaStorageClass` | `StorageClass` |
| 効果のキーワード | `uses with handle` | `onsaEffectKeyword` | `Keyword` |
| その他のキーワード | `as at par assert` | `onsaKeyword` | `Keyword` |
| `extern` の見出しの文脈の語 | `extern "C" lib "m"` の `lib` | `onsaKeyword` | `Keyword` |
| `self` `Self` | | `onsaSelf` | `Constant` |
| 真偽値 | `true false` | `onsaBoolean` | `Boolean` |
| 予約語（構文として受け付けない、E0200） | `clock ser static` | `onsaReserved` | `Error` |
| インスタンスの修飾子 | `.when~(c)`、`.reset_if~(c)`、`.down~(N)`、`.up~(N)` の名前 | `onsaFlowModifier` | `Special` |
| クロック | `at sample` / `at block` / `at init` の後ろの語 | `onsaClock` | `Special` |
| 組込み型 | `I8 I16 I32 I64 U8 U16 U32 U64 F32 F64 Bool Char Str Bytes Array Map Set Buf Span Ptr FixedStr Option Result` | `onsaBuiltinType` | `Type` |
| 型・trait・効果の名前（`UpperCamel`） | `Voice`、`Ord` | `onsaType` | `Type` |
| 標準の効果 | `Fs Stdout Stdin Clock Random Log Alloc Block` | `onsaEffectName` | `PreProc` |
| prelude の列挙子 | `Some None Ok Err` | `onsaVariant` | `Constant` |
| 定数（`UPPER_SNAKE`、2 字以上） | `MAX_VOICES`、`LIMIT` | `onsaConstant` | `Constant` |
| 整数 | `42`、`0xFF`、`0b1010`、`1_000_000` | `onsaNumber` | `Number` |
| 浮動小数 | `1.0`、`2.5e-3`、`48e3` | `onsaFloat` | `Float` |
| 文字列 | `"…"` | `onsaString` | `String` |
| エスケープ | `\n \t \r \0 \\ \" \'`、`\u{1F600}`、文字列中の `{{` `}}` | `onsaEscape` | `SpecialChar` |
| 不正なエスケープ | `\x41`、`A`、`\b`、`\a` など上の一覧に無いもの | `onsaEscapeError` | `Error` |
| 文字列の補間 | `{n}`、`{p.x}`、`{self.gain}`、`{t.0}` | `onsaInterpolation` | `Special` |
| 文字 | `'a'`、`'\n'` | `onsaCharacter` | `Character` |
| 属性 | `@param` `@export` `@fp` `@mem` `@repr` `@latency` `@derive` `@host` | `onsaAttribute` | `PreProc` |
| 関数・flow の宣言の名前 | `fn wrap01`、`flow voice` の名前 | `onsaFuncName` | `Function` |
| 状態を持つ呼び出しの印 | `saw~(f0)`、`if~`、`match~`、`par~` の `~` | `onsaTilde` | `Special` |
| flow の呼び出し先 | `saw~(f0)` の `saw` | `onsaFlowCall` | `Function` |
| 組込みの遅延と flow の組込み名 | `prev delay vdelay sample_rate sample_tick` | `onsaBuiltinFlow` | `Function` |
| レシーバを変える呼び出しの印 | `buf.push!(x)` の `!` | `onsaMutMark` | `Special` |
| 帰還の参照 | `prev~(^y)` の `^y` | `onsaFeedback` | `Special` |
| `_`（ホール・使わない値） | `_` | `onsaUnderscore` | `Special` |
| メンバの名前（強調しない。`s.clock` の `clock`、`d.delay` の `delay`、`t.0` の `0` をキーワードや数にしないためのもの） | `.name`、`.0` | `onsaMember` | （無し） |
| 派生クロックの括弧（強調しない。`at (sample / 4)` の `sample` をクロックにするためのもの） | `(sample` | `onsaClockParen` | （無し） |
| 折り畳みのブロック（`g:onsa_fold` のときだけ） | `{ … }` | `onsaFoldBraces` | （無し） |
| 演算子 | `+ - * / %`、`+% -% *%`、`+\| -\| *\|`、`..< ..=`、`-> =>`、比較・論理・ビット、代入の `=` | `onsaOperator` | `Operator` |

flow の呼び出し（`~`）と効果（`uses {…}`）を目立たせるのは、Onsa の要点（状態を持つ呼び出しの見た目の区別、世界への接触がシグネチャに出ること）をデモで見せるためである。

### 6.3 字句の詳細

- **コメント**: `//` から行末まで。`///` と `//!` は doc コメント、`/` が 4 つ以上続くものは普通のコメント。文字列の中の `//` はコメントにしない。
- **数**: 仕様 §2.4 の形。`.` の直後の数字はタプルの添字（`t.0`、`t.0.1`）なので数として強調しない（`\.\@1<!` を前に置く）。
  - 10 進: `\<\d[0-9_]*\>`、16 進: `\<0[xX][0-9A-Fa-f_]\+\>`、2 進: `\<0[bB][01_]\+\>`
  - 浮動小数: `\<\d[0-9_]*\.\d[0-9_]*\%([eE][+-]\=[0-9_]*\d[0-9_]*\)\=\>` と `\<\d[0-9_]*[eE][+-]\=[0-9_]*\d[0-9_]*\>`
  - 上の形に合わない、数字で始まる英字・数字・`_` の並び（`1u8`、`0o17` など、数のトークン全体）も `onsaNumber` にする（§6.1 のとおり普通に強調し、誤りの判定はコンパイラに任せる）。
- **組込みの遅延の名前**: `prev`・`delay`・`vdelay`・`sample_rate`・`sample_tick` は fn の本体の局所の名前にも使えるが、字句では区別できないので、`.` の直後でなければどこでも `onsaBuiltinFlow` にする。
- **文字列**: `"` で始まり `"` で終わる。行をまたがない（閉じないときは行末までを文字列にする）。中に エスケープ・不正なエスケープ・`{{` `}}`・補間を含む。補間は `{` + 名前か `self`・`Self` + （`.` + 名前か 10 進の数字）の繰り返し + `}` の形だけを強調する。
- **文字**: `'` + 一字かエスケープ + `'`。
- **属性**: `@` の直後に `snake_case` の名前が空白を空けずに続く形（`@[a-z][a-z0-9_]*`）。パターンの `k @ LIMIT` は `@` の後に空白があるので属性にしない。
- **キーワードの優先**: `.` の直後のキーワードは名前として読む（仕様 §2.2）ので、`s.clock` の `clock` などは強調しない。
- **型と定数の字面**: 英大文字で始まる識別子のうち、英小文字を含むか 1 字のものを `onsaType`、英小文字を含まず 2 字以上のものを `onsaConstant` にする（`A`・`N`・`T` は型パラメータに多いので型として扱う。`OK` のように両方に合う名前は定数として表示されるが、意味の判定ではなく見た目の区別である）。`g:onsa_highlight_types_by_case` が 0 なら字面による強調をしない。

### 6.4 折り畳み

`g:onsa_fold`（既定 0）が 1 のとき、`{` … `}` のブロックを `foldmethod=syntax` で折り畳めるようにする。

---

## 7. コマンド仕様

### 7.1 `:Onsa check`

| 項目 | 内容 |
|---|---|
| 書式 | `:Onsa check [--file]` |
| 実行 | `onsa check --json <経路>`。`<経路>` はパッケージのルート。`--file` を付けると今のファイルだけ |
| 結果 | 診断を quickfix に入れる（§4.3.6）。0 件なら `onsa check: 問題なし` を出す。1 件以上なら `onsa check: 3 件（修正候補あり 2 件）。:Onsa fix で修正できます` を出す |
| 保持 | 最後の検査の結果（診断の配列、検査の時刻、各ファイルの `changedtick` と更新時刻）をパッケージごとに保持し、fix とチャットが使う |

### 7.2 `:Onsa fix`

#### 7.2.1 概要

`onsa check --json` の診断を一覧にし、修正候補を選んで当てる。当てるたびに検査し直し、一覧を更新する。auto fix は、候補が一つだけの診断を、収束するまで当て続ける。

「修正候補が一つだけの場合」は、**一つの診断の候補（`fixes`）が一つだけのとき** とする（Q-05 の決定）。

#### 7.2.2 書式と流れ

- `:Onsa fix`: 検査して fix 画面を開く。診断が 0 件なら `診断はありません` を出して終わる。
- `:Onsa fix --auto`: 検査して auto fix（§7.2.6）を走らせ、止まったところで fix 画面を開く（残りが 0 件なら開かない）[Q-06]。

#### 7.2.3 fix 画面

下に開く `onsa://fix` バッファ（`buftype=nofile`、読み取り専用、`filetype=onsafix`、高さは `g:onsa_fix_height` 既定 15）。

```
Onsa fix: demo   診断 3 件（候補 1 つ: 1 / 複数: 1 / なし: 1）
<CR> 当てる・移動   1-9 候補を当てる   a 自動修正   u 取り消し   r 再検査   K 説明   q 閉じる

[1/3] main.onsa:4:15  E0020  built-in types are written in UpperCamel (`I32`, `F32`, `Bool`)
      found: i32
      note: type names are UpperCamel, the built-in ones too (`I32`, `F32`, `Bool`, `Char`, `Str`, §2.3)
  (1) write the built-in type name
        main.onsa:4:15  `i32` を `I32` に置き換え
[2/3] main.onsa:6:11  E0020  …
  (1) read it as decimal
        main.onsa:6:11  `017` を `17` に置き換え
  (2) read it as octal
        main.onsa:6:11  `017` を `15` に置き換え
[3/3] main.onsa:12:3  E0405  …
      （修正候補なし）
```

- 編集の説明は CLI のテキストの出力と同じく、挿入・削除・置き換えの三つで書き、改行は `␊`、タブは `→` のように見える文字にする。
- 診断の行と候補の行は強調を分ける（コードは `Identifier`、候補の番号は `Number` など）。

| キー | 動作 |
|---|---|
| `<CR>` | 候補の行なら、その候補を当てる。診断の行なら、元のウィンドウでその位置へ移動する |
| `1`〜`9` | カーソルのある診断の、その番号の候補を当てる |
| `j` `k` などの移動 | カーソルのある診断の範囲を、元のウィンドウで強調して見せる（`g:onsa_fix_preview`、既定 1） |
| `p` | カーソルのある候補を当てた後の差分を、ポップアップで見せる（当てない） |
| `a` | auto fix を始める（§7.2.6） |
| `u` | 直前に当てた候補を取り消す（§7.2.5） |
| `r` | 検査し直す |
| `K` | カーソルのある診断のコードの説明（`onsa explain <コード>`）をポップアップで見せる |
| `q` | 閉じる |
| `<C-c>` | 動いている auto fix を止める |

#### 7.2.4 候補の当て方

1. **古さの確認**: 候補の編集が触れる全てのファイルについて、検査の時から変わっていないかを確かめる（読み込まれたバッファは `changedtick`、そうでないファイルは更新時刻）。変わっていれば当てずに検査し直し、`ファイルが変わったので検査し直しました` を出す。`found` があり、範囲の今の文字と違うときも同じにする。
2. **取り消し用の控え**: 触れる全てのファイルの今の内容を控える。
3. **適用**: ファイルごとにバッファを読み込み（表示はしない）、編集を開始位置の **後ろから順に** 当てる（重ならないことは onsa が約束する）。一つの編集は、開始行の範囲より前の部分 + `replace` + 終了行の範囲より後の部分を作り、`\n` で行に分けて、開始行から終了行までを置き換える。一つのバッファへの編集は一回の undo で戻せるようにまとめる。
4. **保存**: 触れたバッファを保存する（`onsa` がディスクを読むため）[Q-08]。保存のときの自動の fmt（§7.5）は、fix の間は止める。
5. **再検査**: `onsa check --json` を実行し、fix 画面を更新する。カーソルは、なるべく同じ番号の診断に置く。
6. 診断が 0 件になれば、`全ての診断が解消しました` を出して fix 画面を閉じ、run から呼ばれていれば実行を続ける（§7.4）[Q-09]。

#### 7.2.5 取り消し

`u` は、直前に当てた候補の控え（§7.2.4 の 2）でファイルを戻し、保存して検査し直す。控えは当てた順に積み、`u` を繰り返すと順に戻る。戻すファイルが当てた後にさらに変わっていれば、取り消さずに知らせる。

#### 7.2.6 auto fix

```
繰り返し（最大 g:onsa_fix_auto_max 回、既定 50）:
  診断 ← onsa check --json
  診断が 0 件               → 成功として終わる
  対象 ← 候補が一つだけの診断
  対象が無い                → 止まる（残りは fix 画面で選ぶ）
  d ← 対象の最初（JSON の順）
  (d.code, 位置, 候補の編集) を前に当てたことがある → 循環として止まる
  d の候補を当てて保存する（§7.2.4 の 1〜4）
```

- 一回の繰り返しで当てるのは一つだけにする（onsa の約束は「一つだけ当てて検査し直す」ときのもので、まとめて当てると約束の外になるため）[Q-07]。
- 進み具合を fix 画面の先頭に `自動修正 3: E0020 main.onsa:4:15 write the built-in type name` の形で一行ずつ出す。
- 止まった理由（成功・候補が一つの診断が無い・回数の上限・循環・利用者が止めた・ファイルが変わった）を最後に出す。
- 当てたものは §7.2.5 の取り消しの控えにも積む（`u` で一つずつ戻せる）。
- この流れは、`onsa 0.1.0` に対して手順を模擬して確かめた（`i32` → `I32`、`/* … */` → `// …` が順に直り、候補が二つある `017` で止まる）。

### 7.3 `:Onsa build`（作らない）

Q-01 の決定により、この版では作らない。`:Onsa build` を実行すると、未実装である旨と、代わりのコマンド（`:Onsa check`、`:Onsa run`）を示すメッセージだけを出す。検討した設計は付録 B に残す。

### 7.4 `:Onsa run`

#### 7.4.1 概要

| 項目 | 内容 |
|---|---|
| 書式 | `:Onsa run` |
| 方式 | インタプリタで `main` を実行する（Q-01 の決定）。`onsa` に `main` を実行するコマンドが無いので、`onsa test` の仕組みを使う: パッケージを一時ディレクトリに写し、`main` を呼ぶだけのテストを足して、そのテストだけを走らせる [Q-30] |
| 結果 | 正常に終わったか、どこで panic したか（または `Err` を返したか） |

元のパッケージには何も書き込まない（一時ディレクトリに写すのは、エージェントや他のコマンドが一時的なファイルを読まないようにするため）。

#### 7.4.2 流れ

1. **保存**: 未保存のバッファを保存する（§4.3.3）。
2. **検査**: `onsa check --json <経路>`。診断があれば `g:onsa_run_on_error` に従う（RD の「ビルドの前に fix に入る」流れを run に移したもの）。
   - `'fix'`（既定）: fix 画面（§7.2）を開く。診断が 0 件になったら、実行を続ける [Q-09]。
   - `'auto'`: auto fix を走らせ、残りがあれば fix 画面を開く。0 件になったら実行を続ける。
   - `'quickfix'`: quickfix に入れて止める。
3. **`main` を探す**: パッケージのルート直下の `.onsa`（単一ファイルのパッケージではそのファイル）から、行頭の `fn main(` か `pub fn main(` を探す。`main.onsa` にあればそれを使う [Q-14]。ほかで複数見つかれば一覧から選ばせる。見つからなければ `main 関数が見つかりません` を出して止める。`priv fn main` は他のモジュールから呼べないので、`priv を外してください` を出して止める。
4. **戻り値の形を決める**: `fn main(` から本体の `{` までに `-> Result[` があれば `Result` の形、なければそれ以外の形とする。
5. **写す**: `tempname()` のディレクトリを作り、`onsa.toml` とパッケージの `.onsa`（§4.3.8 の列挙）を、ルートからの経路を保って写す。単一ファイルのパッケージでは、そのファイルと、次の最小のマニフェストを置く。

   ```toml
   [package]
   name = "onsa_vim_run_pkg"
   edition = "2026"
   ```

6. **テストを足す**: 写した先のルートに、モジュール `onsa_vim_run`（同じ名前のモジュールがあれば `onsa_vim_run_2` のように番号を足す）を置く。`<モジュール>` は `main` のあるモジュールの名前。

   `Result` 以外の形:

   ```onsa
   use <モジュール>.main

   test "run" {
     let _ = main()
   }
   ```

   `Result` の形:

   ```onsa
   use <モジュール>.main

   test "run" {
     match main() {
       Ok(_) => {},
       Err(_) => panic("main returned Err"),
     }
   }
   ```

   （`Err` の中身は表示しない。この版の `panic` は補間の無い文字列のリテラルしか取らないため。）
7. **実行**: `onsa test --json --filter '<テストのモジュール> "run"' <一時ディレクトリ>` を、一時ディレクトリを作業ディレクトリにして実行する。
8. **結果を示す**: 出力の `file` はルートからの経路なので、元のパッケージのルートにつないで元のファイルを指す。
   - `status` が `ok`: `onsa run: main は正常に終了しました（0.12 秒）` を出す。
   - `status` が `failed`:
     - 失敗の位置が元のファイルの中: `onsa run: main が panic しました: <message>` を出し、`onsa://run` バッファに文面・`left`/`right`・呼び出し元（`calls` のうち足したテストのものを除く）を出し、quickfix（題名 `Onsa run`）に位置を入れる。
     - 失敗の位置が足したテストの中で、文面が `main returned Err`: `onsa run: main が Err を返しました` を出す。
   - 診断が返ったとき（検査の後なので、ふつうは足したテストに起因するもの）: 位置が足したテストの中なら `main を実行できません: <message>` を出す（例: `main` が `Alloc` 以外の効果を使っている）。元のファイルの中なら（総称の具体化の誤りなど、`check` では出ず `test` で出るもの）quickfix に入れる。
   - 終了コード 2 と 101: §4.3.4。
9. **後始末**: 一時ディレクトリを消す（`delete(dir, 'rf')`）。

#### 7.4.3 制約（この版の onsa による）

- `main` の効果行に書けるのは `Alloc` だけである（テストで与えられる効果と、この版の効果の制約による）。
- 出力の手段が無い（`Stdout` の操作は第 2 期）ので、結果は成否と panic の内容だけである。
- `main` に引数と標準入力は渡せない。
- インタプリタの呼び出しの深さの上限は 128（仕様 §12.5）。
- `onsa` に `main` を実行するコマンド（例えば `onsa run`）が入ったら、手順 5〜9 をそのコマンドの呼び出しに替える [Q-30]。

### 7.5 `:Onsa fmt`

| 項目 | 内容 |
|---|---|
| 書式 | `:Onsa fmt [--all]` |
| 対象 | 既定は今のバッファのファイル。`--all` はパッケージの `.onsa` 全て（§4.3.8）[Q-18] |

流れ:

1. 対象のバッファを保存する。
2. `onsa fmt <ファイル>…` を実行する。
3. 終了コード 0: 対象のバッファを `:edit!` で読み直す。読み直しの前後でウィンドウの表示位置とカーソルを保つ（`winsaveview()` / `winrestview()`）。読み直しは `'undoreload'` により undo で戻せる。読み直した内容を保存し直すことはしない（`onsa fmt` が書き換えたファイルを Vim が保存すると、「読み込んだ後にファイルが変わった」の確認が出るため）。中身が同じで時刻だけが変わったときは、`autoread` を一時的に有効にして `:checktime` で取り込む。
4. 終了コード 2 で構文の診断があるとき（fmt は構文の誤りのあるファイルを書き換えない）: 診断を `errorformat` で quickfix に入れ、`構文の誤りがあるため整形しませんでした` を出す。
5. それ以外は §4.3.4。

保存のときの自動整形: `g:onsa_fmt_on_save`（既定 0）が 1 なら、`BufWritePost` で今のファイルに fmt をかけて読み直す [Q-19]。

### 7.6 `:Onsa test`

| 項目 | 内容 |
|---|---|
| 書式 | `:Onsa test [--file] [{フィルタ}]` |
| 実行 | `onsa test --json [--filter <フィルタ>] <経路>`。`--file` を付けると、今のファイルのモジュールのテストだけ |
| 補完 | パッケージの `.onsa` から `test "…"` を拾い、テストの完全な名前（`demo "add"`）を候補にする |

結果:

- 出力バッファ `onsa://test` に、CLI のテキストの出力と同じ形で並べる（`test main "add" ok`、`test main "add" failed at main.onsa:14: assert add(1, 2) == 4`、`left` / `right`、最後に `<N> passed, <M> failed`）。`ok` と `failed` は色を分ける。
- 失敗したテストを quickfix（題名 `Onsa test`）に入れる。位置は `failure.span`、文面は `failed: <message>（left: …, right: …）`。
- テストを走らせる前の検査の診断（`tests` が空で `diagnostics` がある）は、§7.1 と同じく quickfix に入れ、`:Onsa fix` で直せることを示す。
- フィルタに当たるテストが無いとき（終了コード 2）は、標準エラーの文をそのまま出す。
- テストが 0 件のときは `テストがありません` を出す。

### 7.7 `:Onsa init`

| 項目 | 内容 |
|---|---|
| 書式 | `:Onsa init {名前}` |
| 作る場所 | `getcwd()` の下の `{名前}/` [Q-13] |

名前の検査（`[package]` の `name` の規則、仕様 §15.3・§2.3）:

- `^[a-z][a-z0-9_]*$` に合うこと（頭の `_`、大文字、`-`、`.`、ASCII 以外は不可）。
- `__` を含まないこと。`std` でないこと。
- 合わなければ、理由と直した名前の例を出して何もしない。

その他の検査:

- `{名前}/` が既にあれば止める（空のディレクトリでも止める）[Q-13]。
- 作る場所が既存のパッケージの中なら（上に `onsa.toml` がある）、入れ子のパッケージになることを示して確認をとる。

作るファイル（仮の雛形 [Q-13][Q-14]。下の内容は `onsa 0.1.0` で `check`・`test`・`fmt --check` を通ることを確かめた）:

```
{名前}/
├── onsa.toml
├── main.onsa
└── .gitignore
```

`onsa.toml`（build を作らないので、ターゲットは書かない）:

```toml
[package]
name = "{名前}"
edition = "2026"
```

`main.onsa`:

```onsa
//! {名前} のエントリ。

/// 二つの値を足す。
pub fn add(a: I32, b: I32) -> I32 {
  a + b
}

/// `:Onsa run` で実行する入口（仕様 §8.5）。
pub fn main() {
  let _ = add(1, 2)
}

test "add" {
  assert add(1, 2) == 3
}
```

`.gitignore`:

```
/target/
```

作った後:

1. `onsa check <ディレクトリ>` で雛形が通ることを確かめる（通らなければ診断を出す。雛形の不具合である）。
2. `main.onsa` を今のウィンドウで開く。
3. タブローカルの作業ディレクトリを新しいパッケージに移す（`:tcd`）[Q-13]。
4. `Onsa のプロジェクト {名前} を作りました` を出す。

`git init` はしない [Q-13]。

雛形の差し替え: `g:onsa_init_template_dir` が設定されていれば、上の雛形の代わりにそのディレクトリの中身を写す。ファイルの中と名前の `{{name}}` を名前に置き換える（デモ用の雛形を事前に用意するため）。

### 7.8 `:Onsa render`

#### 7.8.1 概要

| 項目 | 内容 |
|---|---|
| 書式 | `:Onsa render [--in {入力}] [--ab] [--tail {秒}] [--seconds {秒}] [{式}]`、`:Onsa render play [dry]`、`:Onsa render stop` |
| 目的 | flow の出力を WAV ファイルにして再生する。この版の Onsa は文字を出力できず `:Onsa run` は成否しか見せられないので、DSP の結果を音で見せる。エフェクトは、音声ファイルか組込みのテスト信号を通して、原音と聞き比べられるようにする（Q-32 の決定: 案 B） |
| 方式 | C バックエンドを使う。一時コピーに、`{式}` を本体にしたラッパーの flow を `@export` 付きで足し、`kind = "staticlib"` でビルドする。それをプラグインが持つ C のホストとリンクして実行し、WAV を書く。`examples/voice_host` と同じ仕組みで、`onsa 0.1.0` で動くことを確かめた（付録 A） |
| 出力 | `<ルート>/target/onsa-vim/render.wav`（処理後）と、入力があるときは `render_dry.wav`（原音）。16 ビット PCM、入力と同じチャンネル数（1 か 2）。`target/` はパッケージの集める対象の外 |

Onsa の中の `render`（flow ごとに生成される関数。§4 の要約版を参照）はインタプリタで信号を計算できるが、`Fs` に操作が無いのでファイルに書けず、C にも出力されない（`render` は `Buf` を使うため）。そのため C バックエンドを使う。
利用者のソースと `onsa.toml` は変えない（`@export`・`@param`・`[export]`・ターゲットは一時コピーにだけ足す）。`:Onsa build` は未実装のまま（§7.3）で、`onsa build` はこのコマンドの中でだけ使う。

#### 7.8.2 入力と式

**入力**（`--in`）:

| `--in` の値 | 入力の信号 | 長さ |
|---|---|---|
| 無し | 無し（シンセなど、入力を持たない式） | `--seconds`（既定 `g:onsa_render_seconds`、2.0） |
| ファイルの経路 | 音声ファイル。WAV・AIFF・MP3・M4A など、変換のコマンド（`g:onsa_render_converter`、既定は macOS の `afconvert`）が読めるもの。`<ルート>` から、無ければ作業ディレクトリから探す | ファイルの長さ（上限 `g:onsa_render_max_seconds`、既定 60。超えた分は切り捨てて知らせる） |
| `noise` | 白色雑音。振幅 ±0.5、種を固定した xorshift32（毎回同じ音） | `--seconds` |
| `impulse` | 最初の 1 サンプルだけ 1.0、後は 0（ディレイ・リバーブ・フィルタの応答を聞く） | `--seconds` |
| `chirp` | 20 Hz から 20 kHz への指数掃引の正弦波、振幅 0.5 | `--seconds` |
| `sine:<周波数>` | 正弦波、振幅 0.5（`sine:440`） | `--seconds` |

- ファイルの入力は、変換のコマンドで `g:onsa_render_rate`（既定 48000）の 32 ビット浮動小数の WAV に直してからホストに渡す（サンプルレートとサンプルの形をそろえるため）。3 チャンネル以上はホストが拒む。
- ステレオの入力は、左右に別々の状態（インスタンス）を持たせて同じ式で処理する（デュアルモノ）。左右をまたぐ処理（ピンポンディレイ、ステレオ幅）はできない。
- 余韻（`--tail`、既定 `g:onsa_render_tail`、0.5 秒）: 入力の後ろに無音を足し、ディレイやリバーブの余韻を残す。入力が無いときは足さない。

**式**: 値が `F32` の `sample` の信号になる式。式の中では次の二つの名前を使える。

| 名前 | 意味 |
|---|---|
| `input` | 入力の信号（`F32 at sample`）。`--in` を付けたときだけ使える（付けずに使うと、`--in` を求めるエラー） |
| `sweep` | レンダリングの間に 0 から 1 へ直線で変わる値（`F32 at block`。256 フレームごとに更新）。つまみを時間で動かす（`lp~(input, 0.5 + (0.49 * sweep))` でフィルタが閉じていく） |

- 式のそれ以外の名前は、今のバッファのモジュールの最上位で宣言されたもの（`flow`・`fn`・`const`）に限る。他のモジュールの名前と std の関数は書けない（ラッパーを作るのに要る名前を推測しないため）。`input`・`sweep` と同じ名前の項目がモジュールにあっても、式の中の `input`・`sweep` はラッパーの名前として読む。
- `--in` を付けて式を使わない（`input` を読まない）ときは、入力が無視されることを警告する。
- **式を省いたとき**: カーソルのある flow が、`--in` 無しなら入力を持たないとき `<名前>~()`、`--in` 有りなら `sample` の入力一つだけを持つとき `<名前>~(input)` を式にする。それ以外は `input()` で式を聞く（前回の式を既定値にする）。

#### 7.8.3 流れ

1. **式と入力を決める**（§7.8.2）。
2. **保存と検査**: `:Onsa run` と同じ（§7.4.2 の 1・2。診断があれば `g:onsa_run_on_error` に従い、直し終えたら続ける）。
3. **入力を変換する**: ファイルの入力なら、変換のコマンドで一時ディレクトリに `input.wav`（32 ビット浮動小数）を作る。失敗したら、コマンドの標準エラーを出して止める。
4. **写す**: `:Onsa run` と同じく一時ディレクトリに写す（§7.4.2 の 5）。
5. **マニフェストに足す**: 写した `onsa.toml` の末尾に次を足す。`[export]` が既にあれば、その `prefix` を使い、`[export]` は足さない。

   ```toml
   [export]
   prefix = "ov_"

   [targets.onsa_vim_render]
   kind = "staticlib"
   platform = "host"
   ```

6. **ラッパーを足す**: 写した先のルートにモジュール `onsa_vim_render` を置く。`input` の行は `--in` があるときだけ、`sweep` の 2 行は式が `sweep` を使うときだけ置く。`<名前>` は §7.8.2 の名前。

   ```onsa
   use <モジュール>.{<名前>, …}

   @export
   pub flow preview(
     input: F32 at sample,
     @param(min: 0.0, max: 1.0, default: 0.0)
     sweep: F32 at block,
   ) -> F32 at sample {
     <式>
   }
   ```

7. **ビルド**: `onsa build --target onsa_vim_render <一時ディレクトリ>`。診断はテキストの出力を `errorformat` で読み、位置がラッパーの中なら `式の誤り: <message>` を出し、元のファイルの中なら quickfix に入れる。この段の E0200（C バックエンドが扱えないもの。`Buf` など）も同じに扱う。
8. **ホストを作る**: ビルドの出力の `onsa_build.json` の `files` から、`onsa` で始まらない `.h` を一つ選ぶ。そのヘッダから、`init` の宣言（`int <名前>_init(`）で関数の頭の名前を、`#define <名前>_ALIGN` でマクロの頭の名前を読む。C の名前は利用者の名前から推測しない（`onsa_vim_out` という flow は `ov_onsa_vim_out_` になるなど、規則が単純でないため）。
   プラグインが持つひな形 `templates/render_host.c` の `@@HEADER@@`・`@@FN@@`・`@@MACRO@@` を置き換えて書き出す（§7.8.4）。
9. **コンパイル**: `cc <onsa_build.json の cflags> -DONSA_VIM_HAS_INPUT=<0/1> -DONSA_VIM_HAS_SWEEP=<0/1> host.c -I<出力> -L<出力> -l<archive から lib と .a を除いた名前> -lm -o host`（`g:onsa_cc`、既定 `['cc']`）。
10. **実行**: `host <処理後の WAV> <原音の WAV か -> <サンプルレート> <秒数> <余韻の秒数> <上限の秒数> <入力>`。`<入力>` は `file:<input.wav>`・`noise`・`impulse`・`chirp`・`sine:<周波数>`・`none`。
11. **結果を示す**: `onsa render: noise → target/onsa-vim/render.wav（2.5 秒、1 ch、ピーク -6.0 dBFS、クリップ 0）` の形で出す。クリップか NaN があれば警告にする。
12. **再生する**（§7.8.5）。
13. **後始末**: 一時ディレクトリを消す（WAV は残す）。

#### 7.8.4 C のホスト（`templates/render_host.c`）

- 状態と bulk 領域を、チャンネルの数（最大 2）だけ静的に置く（ヘッダの `SIZE`・`BULK_SIZE`・`ALIGN`）。チャンネルごとに `init` する。
- 入力:
  - `file:`: WAV のチャンクを順に読み（知らないチャンクは飛ばす）、`fmt ` が 32 ビット浮動小数（形式 3）で 1〜2 チャンネルであることを確かめ、`data` を読む。
  - `noise`・`impulse`・`chirp`・`sine:`: ホストが作る（1 チャンネル）。入力があるときは原音の WAV（`render_dry.wav`。余韻の無音も含めて同じ長さ）も書く。
- 256 フレームずつ、チャンネルごとに `process` を呼ぶ（`ONSA_VIM_HAS_INPUT` で入力のポインタの有無を切り替える）。`ONSA_VIM_HAS_SWEEP` のときは、呼ぶ前に `params.sweep` を「書き終えたフレーム数 / 全体のフレーム数」にする。
- 出力を `[-1, 1]` に切り詰めて 16 ビットにする。NaN は 0 にして数える。
- 終わりに `rate=… ch=… frames=… peak=… clipped=… nan=…` を標準出力に出す。`init` か `process` が 0 以外を返したら（panic）、そのフレームの位置とチャンネルを標準エラーに出して 1 で終わる。

#### 7.8.5 再生

- `g:onsa_render_play`（既定 1）なら、レンダリングの後に `g:onsa_render_player`（既定 `['afplay']`。WAV の経路を最後の引数に足す）で再生する。前の再生は止める。
- `--ab`（または `g:onsa_render_ab`）を付けると、原音 → 処理後の順に続けて鳴らす（前の再生が終わったら次を始める）。入力が無いときは処理後だけを鳴らし、そのことを知らせる。
- `:Onsa render play` は、最後に作った処理後の WAV をもう一度鳴らす（`play dry` は原音）。作り直さない。
- `:Onsa render stop` は、再生を止める（A/B の続きも止める）。

#### 7.8.6 制約

- C のツールチェーン（`cc`）が要る（ホストの `staticlib` を作るため）。ファイルの入力の変換は、既定では macOS の `afconvert` を使う（Linux では `g:onsa_render_converter` を `sox` や `ffmpeg` に替える）。
- 出力は、入力と同じチャンネル数のデュアルモノだけ。左右 2 入力・2 出力の flow（本当のステレオ）は扱わない（案 C。必要になったら、ステレオを出す flow の C の形を確かめてから足す）。
- パッケージのどこかに `Str` の値（文字列の補間を含む）か関数値があると、式と関係が無くても E0200 で失敗する（この二つはパッケージ全体で調べられる。`:Onsa run` と同じ性質）。一方、`Buf` は、テストやラッパーから届かない関数で使う分には失敗しない（`Buf` を使うテストと `Buf` を返す関数を置いて、ビルドが通ることを確かめた）。ラッパーから届く所で `Buf` を使うと E0200 になる。
- 式の引数はリテラル、今のモジュールの定数、`input`・`sweep` だけ。`@param` の既定値は Onsa のコードから読めないので、使わない。
- `sweep` は 256 フレームごとに段で変わる（48 kHz で約 5 ms ごと）。

---

## 8. AI チャット

### 8.1 方式

**端末埋め込み方式**（Q-10 の決定。実装が簡単な方）: Vim の端末ウィンドウでエージェントの CLI（既定は `claude`）を対話モードのまま動かし、その横に指示を書くためのスクラッチの入力欄を置く。入力欄で書いた指示を、端末へ貼り付けて送る。

この方式を簡単とした理由: プラグインがするのは、端末の起動（`term_start()`）、入力欄のバッファ、端末への貼り付け（`term_sendkeys()`）だけで、応答の解析と表示、会話の継続、権限の確認はエージェント自身の画面に任せられる。ヘッドレス方式（`claude -p --output-format stream-json`）は、これらを全てプラグインで作る必要がある。
あわせて、エージェントの画面をそのまま見せられる（デモで分かりやすい）、端末で動く CLI なら `claude` 以外のエージェントにも使える（RD「汎用的にできれば嬉しい」）という利点がある。

### 8.2 画面

`:Onsa chat`（`:Onsa chat open`）で、右に縦に分けた領域を開く（`g:onsa_chat_layout`、既定 `'right'`、幅 `g:onsa_chat_width` 既定 80）。

```
┌───────────────────────┬──────────────────────────┐
│ main.onsa             │ [エージェントの端末]       │
│                       │  claude の対話画面         │
│                       │                          │
│                       ├──────────────────────────┤
│                       │ [Onsa Chat] 入力欄         │
│                       │ voice の flow に…          │
└───────────────────────┴──────────────────────────┘
```

- **エージェントの端末**: `term_start(エージェントのコマンド, {cwd: パッケージのルート, term_kill: 'term'})`。パッケージが無ければ `getcwd()`。`:Onsa chat close` はエージェントを動かしたまま閉じるので、`term_kill` で Vim を終えるときに止める（無いと `:qa` が E947 で断られる）。起動の引数で Onsa の要約版を渡す（§9.3）。
  エージェントが `onsa` を自分で実行できるよう、`g:onsa_command` が経路で指定されていれば、そのディレクトリを端末の環境の `PATH` の先頭に足す（`term_start()` の `env`）。開発機では `onsa` が PATH に無いため（§2.1）。
- **入力欄**: バッファ名 `onsa-chat://prompt`、`buftype=nofile`、`bufhidden=hide`、`noswapfile`、`filetype=markdown`（`g:markdown_fenced_languages` に `onsa` を足し、コードブロックの中を Onsa として強調する）。閉じても内容は残る。高さは `g:onsa_chat_prompt_height`（既定 10）。
- 既に開いていれば、入力欄へ移動するだけにする。
- 入力欄の分割は、端末を起動する（または隠れた端末を表示し直す）**前**に作る。起動の直後に端末の大きさが変わると、エージェントが画面を描き直して表示が乱れ、端末の履歴に同じ内容が重なって残るため。
- エージェントの画面は罫線（`╭─╮` など）で組まれている。罫線は East Asian Ambiguous の文字なので、`'ambiwidth'` が `double` だと Vim の端末は 2 桁と数え、1 桁のつもりで描くエージェントの画面が崩れる。プラグインは `'ambiwidth'` を変えない（全体の設定のため）。説明書で `single` にするよう案内する。

### 8.3 操作

| 操作 | コマンド | 入力欄の既定のキー |
|---|---|---|
| 開く・入力欄へ移る | `:Onsa chat` / `:Onsa chat open` | — |
| 送る | `:Onsa chat send` | `<C-s>`、`<C-c><C-c>`（ノーマル・挿入。挿入モードで送ったら挿入モードのまま）[Q-21] |
| 選んだコードを入力欄に足す | `:'<,'>Onsa chat add`（ソースのバッファで） | — |
| ファイルを指す文字を入力欄に足す | `:Onsa chat add`（範囲なし） | — |
| 最後の検査の診断を入力欄に足す | `:Onsa chat diag` | — |
| 端末の履歴をさかのぼる | `:Onsa chat log`（端末のウィンドウに移り、Terminal-Normal モードに入る。`i` か `a` で戻る） | — |
| 閉じる | `:Onsa chat close` | `q`（ノーマル、入力欄が空のときだけ） |
| エージェントを起動し直す | `:Onsa chat restart` | — |

### 8.4 送信

1. 入力欄の全体（末尾の空行を除く）を送る文とする。空なら何もしない。
2. エージェントが動いていなければ起動し、`g:onsa_chat_start_delay`（既定 1500 ms）待ってから送る。
3. 送る文を、ブラケットペースト（`ESC[200~` … `ESC[201~`）で囲んで `term_sendkeys()` で端末へ送り、`g:onsa_chat_submit_delay`（既定 100 ms）後に `<CR>` を送る。ブラケットペーストを受け付けないエージェントは、設定（§8.6 の `paste`）で、改行を含まない一行に直して送る形に切り替える。
4. 送った文を履歴に積み、入力欄を空にする（`g:onsa_chat_clear_after_send`、既定 1）。カーソルは入力欄に残す。

### 8.5 文脈の差し込み

- **選んだコード**（`:'<,'>Onsa chat add`）: 次の形で入力欄の末尾に足す（経路はパッケージのルートから）。

  ````
  `main.onsa` の 3〜5 行目:
  ```onsa
  pub fn add(a: I32, b: I32) -> I32 {
    a + b
  }
  ```
  ````

- **ファイル**（範囲なし）: エージェントの `file_ref` の形で足す（`claude` は `@main.onsa`。既定は `` `main.onsa` ``）。
- **診断**（`:Onsa chat diag`）: 最後の検査の診断を、CLI のテキストの出力と同じ形（``main.onsa:8:21: error[E0302]: cannot find `Stdout` `` と候補の題名）で足す。検査の結果が無ければ、先に `onsa check --json` を実行する。

### 8.6 エージェントの設定

```vim
let g:onsa_chat_agent = 'claude'
let g:onsa_chat_agents = {
      \ 'claude': {
      \   'cmd': ['claude'],
      \   'primer_args': ['--append-system-prompt', '{primer}'],
      \   'paste': 'bracketed',
      \   'file_ref': '@{path}',
      \ },
      \ }
```

- `cmd`: 起動するコマンド（リスト）。権限のモードなどの引数もここで足す [Q-12]。
- `primer_args`: Onsa の要約版を渡す引数。`{primer}` を要約版の本文に置き換えて `cmd` の後ろに足す（§9.3）。無ければ渡さない。
- `paste`: `'bracketed'`（既定）か `'line'`。
- `file_ref`: ファイルを指す文字の形。`{path}` をルートからの経路に置き換える。
- `g:onsa_spec_dir` が設定されていれば、`claude` には `--add-dir <g:onsa_spec_dir>` も足す（要約版に無い細部を、エージェントが言語仕様の本文で引けるようにする）。
- 利用者は `g:onsa_chat_agents` に項目を足して、他のエージェントを使える。動作を確かめるのは `claude` だけとする。

### 8.7 ファイルの変更の反映

エージェントがファイルを書き換えたら、Vim のバッファに反映する。

- エージェントの端末が動いている間、`g:onsa_chat_checktime_interval`（既定 1000 ms）ごとに、パッケージの下で読み込まれているバッファの更新時刻を調べ、変わっていれば読み直す。
  - 未変更のバッファは確認なしで読み直す（そのバッファだけ `autoread` を有効にして `:checktime` する）。
  - 変更中のバッファは Vim の通常の確認（W12）に任せる。
- `g:onsa_chat_check_on_change`（既定 0）が 1 なら、読み直した後に `:Onsa check` を走らせる。

---

## 9. Onsa の要約版（primer）

### 9.1 目的

Onsa は新しい言語で、エージェント（LLM）は知らない。言語仕様 §18.2 の `onsa primer`（この版の言語の要約と std のインタフェースを LLM のコンテキスト向けに出すコマンド）は未実装なので、それまでの代わりに、仕様から作った要約版をプラグインに保持し、AI チャットでエージェントに渡す（Q-11 の決定）。

### 9.2 内容と品質

| 項目 | 内容 |
|---|---|
| 置き場所 | `primer/onsa-primer.md` |
| 元 | 言語仕様 Draft 0.3（`~/projects/onsalang/spec/`）、std のソース、`onsa 0.1.0` の実際の動作 |
| 構成 | 0. まず守ること / 1. 原則・字句・演算子 / 2. 型・値・関数・trait / 3. 制御・効果・エラー・rt・メモリ / 4. flow（信号処理） / 5. モジュール・パッケージ・マニフェスト / 6. テスト・診断・ツール / 7. 標準ライブラリとこの版の制約 |
| 書き方 | 日本語。正しいコードを書くための規則を箇条書きと表で示し、他の言語の癖で書くと誤りになる形を「書かない形 → 書く形」で示す。この版で E0200 になる機能を明記する。`onsa check` を通っても `onsa test` で E0200 になる書き方（`Str` の値、関数値、値になる複雑な `match` など）を特に示す [Q-33] |
| 分量 | 約 800 行（2026-12-03 の版は 812 行、約 77 KB）。システムプロンプトに載せるため、これを大きく超えない [Q-33] |
| 検証 | ```` ```onsa ```` のコードブロックは、全てそのまま一つのファイルとして `onsa check`・`onsa fmt --check`・`onsa test` を通る。複数のファイルにまたがる例は、各ブロックの直前に `<!-- check: <パッケージ>/<経路> -->` の印を置き（```` ```toml ```` の `onsa.toml` も同じ）、パッケージとしてまとめて検査する。誤りの例は ```` ```text ```` に置く。`test/check_primer.sh` がコードブロックを取り出して本物の `onsa` で検査する（`onsa` を更新したときに走らせ、要約版のずれを見つける） |
| 作り方 | 仕様の章を 7 つに分けて要約し、例と誤りの形を `onsa 0.1.0` で確かめてからまとめた。仕様の版が変わったら同じ手順で作り直す |

### 9.3 渡し方

- AI チャットでエージェントを起動するとき、要約版の本文を `primer_args` で渡す（`claude` は `--append-system-prompt <本文>`）。本文は起動のたびにファイルから読む。
- 要約版の元は `g:onsa_primer_file`（既定は `primer/onsa-primer.md`）で差し替えられる。

### 9.4 `onsa primer` への差し替え

`onsa primer` が実装されたら、`g:onsa_primer_command`（例: `['onsa', 'primer', '--std']`）を設定すると、起動のたびにそのコマンドの標準出力を要約版の本文として使う。動きを確かめたら、既定をこのコマンドに替え、`primer/onsa-primer.md` を消す。

---

## 10. 設定変数一覧

| 変数 | 既定 | 内容 |
|---|---|---|
| `g:onsa_command` | `'onsa'`（PATH） | `onsa` のコマンド。文字列かリスト |
| `g:onsa_autowrite` | `1` | `onsa` を呼ぶ前に、パッケージの変更済みバッファを保存する |
| `g:onsa_open_quickfix` | `1` | 診断があれば quickfix ウィンドウを開く |
| `g:onsa_signs` | `1` | サインと範囲の強調を付ける |
| `g:onsa_std_dir` | 未設定 | std のソースの場所（`gf` で `use std.…` を開く。例: `~/projects/onsalang/std`） |
| `g:onsa_spec_dir` | 未設定 | 言語仕様の場所（AI チャットで `--add-dir` に渡す。例: `~/projects/onsalang/spec`） |
| `g:onsa_highlight_types_by_case` | `1` | 字面で型と定数を強調する |
| `g:onsa_highlight_operators` | `1` | 演算子を強調する |
| `g:onsa_fold` | `0` | ブロックの折り畳み |
| `g:onsa_fix_preview` | `1` | fix 画面でカーソルの診断の範囲を元のウィンドウで強調する |
| `g:onsa_fix_height` | `15` | fix 画面の高さ |
| `g:onsa_fix_auto_max` | `50` | auto fix の繰り返しの上限 |
| `g:onsa_run_on_error` | `'fix'` | run の前の検査で診断があったとき: `'fix'` / `'auto'` / `'quickfix'` |
| `g:onsa_fmt_on_save` | `0` | 保存のときに fmt をかける |
| `g:onsa_render_seconds` | `2.0` | render の長さ（秒。入力が無いときとテスト信号のとき） |
| `g:onsa_render_tail` | `0.5` | 入力の後ろに足す無音（秒） |
| `g:onsa_render_max_seconds` | `60` | 入力のファイルの長さの上限（秒） |
| `g:onsa_render_ab` | `0` | 原音 → 処理後の順に鳴らす（`--ab` と同じ） |
| `g:onsa_render_converter` | `['afconvert', '-f', 'WAVE', '-d', 'LEF32@{rate}', '{in}', '{out}']` | 入力のファイルを 32 ビット浮動小数の WAV に直すコマンド |
| `g:onsa_render_rate` | `48000` | render のサンプルレート |
| `g:onsa_render_play` | `1` | render の後に再生する |
| `g:onsa_render_player` | `['afplay']` | 再生のコマンド（WAV の経路を最後の引数に足す） |
| `g:onsa_cc` | `['cc']` | render の C のホストをコンパイルするコマンド |
| `g:onsa_init_template_dir` | 未設定 | init の雛形のディレクトリ |
| `g:onsa_primer_file` | `primer/onsa-primer.md` | エージェントに渡す要約版 |
| `g:onsa_primer_command` | 未設定 | 要約版を出すコマンド（`onsa primer` の実装後に使う） |
| `g:onsa_chat_agent` | `'claude'` | 使うエージェント |
| `g:onsa_chat_agents` | §8.6 | エージェントの定義 |
| `g:onsa_chat_layout` | `'right'` | `'right'` / `'bottom'` / `'tab'` |
| `g:onsa_chat_width` | `80` | チャット領域の幅（`'right'` のとき） |
| `g:onsa_chat_prompt_height` | `10` | 入力欄の高さ |
| `g:onsa_chat_start_delay` | `1500` | 起動から最初の送信までの待ち（ms） |
| `g:onsa_chat_submit_delay` | `100` | 貼り付けから `<CR>` までの待ち（ms） |
| `g:onsa_chat_clear_after_send` | `1` | 送った後に入力欄を空にする |
| `g:onsa_chat_checktime_interval` | `1000` | ファイルの変更を調べる間隔（ms） |
| `g:onsa_chat_check_on_change` | `0` | 読み直した後に検査する |

---

## 11. 非機能要件

### 11.1 性能

- 1,000 行の `.onsa` ファイルで、スクロールと入力に体感できる遅れを出さない（`syntime` で確かめる）。
- `onsa` の実行は全て非同期で、待つ間も Vim を操作できる。fix の候補の適用は、編集の数が 100 以下なら 100 ms 以内に終える。
- Vim の起動時に読むのは `plugin/onsa.vim` と `ftdetect/onsa.vim` だけにする。

### 11.2 表示とエラー

- プラグインのメッセージは日本語、`onsa` の診断の文面は英語のまま出す [Q-22]。
- Vim script の例外を利用者に見せない（捕まえて、原因の分かるメッセージにする）。
- `onsa` の内部エラー（101）は、コンパイラの不具合として区別して出す。

### 11.3 テスト

- Vim の組込みの `assert_*` で書き、`vim -Nu NONE -es` で動かすスクリプト（`test/run.sh`）を用意する。
- `onsa` に依らない部分（位置の変換、編集の適用、パッケージの特定、各コマンドの純粋な部分、シンタックス、字下げ）は単体テストで確かめる。`onsa` を使う部分は、本物の `onsa` での結合テスト（`test/test_integration.vim`）で確かめ、環境変数 `ONSA` が設定されているときだけ走らせる（`onsa` の出力の形は §2.2 で固定されているので、偽のコマンドは作らない）。
- Vim9 script は関数を初めて呼ぶまでコンパイルしないので、全ての autoload のスクリプトに `defcompile` を足した写しを読み込むテスト（`test/test_compile.vim`）で、文法と型の誤りを先に見つける。
- `test/run.sh` は、Vim の終了コードでなく結果の記録で成否を決める（`-es` では捕まえた例外のメッセージでも 0 以外になるため）。`ONSA_TEST_FILTER` で名前に含む文字を指定すると、そのテストだけを走らせる。
- 主な対象:
  - 位置の変換（ASCII、全角、合成文字、行末、ファイル末尾）
  - 候補の適用（一つの行、複数の行、挿入、削除、一つの候補の複数の編集、複数のファイル、取り消し）
  - auto fix の止まり方（成功、候補が一つの診断が無い、上限、循環）
  - 終了コードごとの扱い
  - run（`main` の探し方、二つの形の足すテスト、成功・panic・`Err`・効果による実行不可、一時ディレクトリの後始末）
  - render（マニフェストへの追記と既存の `[export]`、ラッパーの `use` に入れる名前と `input`・`sweep` の有無、式を省いたときの決め方、ヘッダからの名前の読み取り、ホストのひな形の置き換え、入力の WAV の読み取り（知らないチャンク、形式とチャンネル数の誤り）、テスト信号、デュアルモノ、余韻、スイープの値、原音と処理後の WAV のヘッダと長さ、クリップと NaN の数え方、panic の報告、A/B 再生の順と停止）。本物の `onsa` と `cc` での結合テストは、環境変数 `ONSA` があるときだけ
  - シンタックス（見本のファイルの各位置の `synID` が §6.2 のグループになること。仕様の例 `spec/17-examples.md` の抜粋も使う）
  - パッケージの特定（入れ子、単一ファイル）
  - init の名前の検査と雛形（本物の `onsa check` を通ること）
  - 要約版のコードブロック（`test/check_primer.sh`、§9.2）

### 11.4 ドキュメント

`doc/onsa.txt` に、導入、設定、各コマンド、キー、強調グループ、既知の制約（§2.1、§7.4.3）を書く。`README.md` に導入と最小の設定を書く。

---

## 12. 実装の段階

| 段 | 内容 | 終わりの条件 |
|---|---|---|
| M1 | ftdetect、syntax、ftplugin、indent | 仕様の例を開いて強調が §6.2 のとおりになる |
| M2 | 共通処理（§4.3）、`check`、`fmt`、`test` | 本物の `onsa` で 3 つのコマンドが動く |
| M3 | `fix`（画面、適用、取り消し、auto fix） | §13 のシナリオの 3〜4 が通る |
| M4 | `init`、`run`、`render` | 作ったパッケージが `check`・`test` を通り、`:Onsa run` で成功と panic を示せる。`:Onsa render` で、入力の無い flow とテスト信号・音声ファイルを通したエフェクトを WAV にし、A/B で再生できる |
| M5 | AI チャット、要約版 | 要約版を渡した `claude` に指示を送り、編集がバッファに反映される |
| M6 | ヘルプ、README、テストの仕上げ | `test/run.sh` が通る |

**2026-12-03 の状態**: M1〜M6 を実装した。`ONSA=<onsa> test/run.sh` で 76 件のテスト（単体 62 件と、本物の `onsa` 0.1.0・`cc`・`afconvert` を使う結合 14 件）が通り、`test/check_primer.sh` も通る。
確かめていないこと: 実物の `claude` を要約版（約 77 KB）付きで対話モードで起動すること（結合テストでは `cat` をエージェントの代わりにした）、画面を目で見ての操作感（ウィンドウの配置、強調の色、ポップアップ）、`afplay` での実際の再生。

要約版（§9）と、その検査スクリプト（`test/check_primer.sh`）は M5 を待たずに作成済み（2026-12-03）。M5 では、約 77 KB の本文を `--append-system-prompt` で渡して `claude` が対話モードで起動することを確かめる。

---

## 13. 受け入れの確認（デモの台本）

| # | 操作 | 期待する結果 |
|---|---|---|
| 1 | `:Onsa init demo` | `demo/` に雛形ができ、`main.onsa` が開き、強調される |
| 2 | `add` の引数の `I32` を `i32` に書き換えて `:Onsa check` | quickfix に E0020 が出て、行にサインが付く |
| 3 | `:Onsa fix` で候補を選んで `<CR>` | `i32` が `I32` に直って保存され、一覧が更新される（0 件）。`u` で戻る |
| 4 | `add` に `i32`、`/* 足す */`、`a + b * 017` の三つの誤りを入れて `:Onsa fix --auto` | `i32` → `I32`、`/* 足す */` → `// 足す` が順に直り、候補が二つ（10 進の `17` と 8 進の `15`）ある `017` で止まって fix 画面で選ばせる（`onsa 0.1.0` で確かめた流れ） |
| 5 | `:Onsa test` | `test main "add" ok` と集計が出る。わざと失敗させると quickfix に入る |
| 6 | 字下げを崩して `:Onsa fmt` | 正規形に整い、カーソルの位置が保たれる |
| 7 | `:Onsa run` | `main は正常に終了しました` が出る。`main` に `assert add(1, 2) == 4` を足すと、panic の文面・`left`/`right`・位置が出て quickfix に入る |
| 8 | `:Onsa run` の前に誤りを入れておく | fix 画面が開き、直し終えると実行が続く |
| 8b | flow `tone` と `lp` を書いて `:Onsa render lp~(tone~(220.0, 0.5), 0.5)` | `target/onsa-vim/render.wav`（2 秒）ができ、ピークとクリップの数が出て、音が鳴る |
| 8c | `:Onsa render --in noise --ab lp~(input, 0.5 + (0.49 * sweep))` | 雑音の原音が鳴った後、フィルタが閉じていく処理後の音が鳴る |
| 8d | ステレオの音声ファイルで `:Onsa render --in voice.m4a --ab lp~(input, 0.95)` | 2 チャンネルの `render.wav` と `render_dry.wav` ができ、原音 → 処理後の順に鳴る |
| 9 | `:Onsa chat` で「flow で saw を書いて」と送る | 要約版を受け取った `claude` が Onsa のコードを書き、バッファが読み直される |

将来の候補（今回の範囲外）: `onsa interface` の表示、`onsa graph --svg` による flow の信号グラフの表示（プレゼン向き）、カーソルの下のテストだけを走らせる、`onsa lsp` ができたら LSP に切り替える、build（付録 B）。

---

## 14. 確認事項一覧

優先度: **高** = 実装の前に決めたい（設計が変わる）、**中** = 該当の段の前に決めたい、**低** = 仮の決定のままでもよい。
状態: **決定** = 回答を反映した、**未決** = 仮の決定で進める、**不要** = 他の決定で問う必要がなくなった。

| ID | 状態 | 優先度 | 区分 | 確認したいこと | 背景 | 決定・仮の決定 |
|---|---|---|---|---|---|---|
| Q-01 | 決定 | 高 | build / run | 実行ファイルを作れない間の build と run の扱い | `onsa 0.1.0` は `kind = "exe"` に対応しない | build は未実装のままにする。run はインタプリタでの実行に替える（§7.3、§7.4） |
| Q-02 | 不要 | — | build | `kind = "exe"` の実行ファイルの経路 | Q-01 により build を作らない | — |
| Q-03 | 不要 | — | build | ターゲットが複数あるときの選び方 | 同上 | — |
| Q-04 | 不要 | — | build | `onsa build --json` をコンパイラ側に頼むか | 同上。build を作るときに改めて問う（付録 B） | — |
| Q-05 | 決定 | 高 | fix | RD の「修正候補が一つだけの場合」の意味 | 解釈が二つあった | 一つの診断の候補が一つだけのとき（§7.2.1） |
| Q-06 | 未決 | 中 | fix | auto fix を既定で走らせるか、明示したときだけか | RD は「当て続けることができる」 | 明示（`:Onsa fix --auto`、fix 画面の `a`） |
| Q-07 | 未決 | 低 | fix | auto fix で、一回に一つずつ当てるか、重ならない候補をまとめて当てるか | onsa の約束は一つだけ当てるときのもの。まとめると速いが、約束の外になる | 一つずつ |
| Q-08 | 未決 | 中 | fix | 候補を当てたファイルを自動で保存してよいか | `onsa` はディスクを読むので、保存しないと検査し直せない | 自動で保存する |
| Q-09 | 未決 | 中 | run / fix | run から fix に入って診断が 0 件になったら、実行を自動で続けるか | RD では build の前に fix に入る流れだったので、それを run に移した | 続ける |
| Q-10 | 決定 | 高 | チャット | 方式 | — | 実装が簡単な端末埋め込み方式（§8.1） |
| Q-11 | 決定 | 高 | チャット | エージェントに Onsa の言語をどう教えるか | LLM は Onsa を知らない。`onsa primer` は未実装 | 仕様から要約版を作ってプラグインに保持し、`onsa primer` の実装後に差し替える（§9） |
| Q-12 | 未決 | 中 | チャット | Claude Code の権限モード（ファイル編集・コマンド実行の確認） | デモ中に確認が何度も出ると流れが切れる。一方で確認なしは危険 | 既定のまま（対話で確認）。`cmd` に引数を足せば変えられる |
| Q-13 | 未決 | 中 | init | 雛形の中身、作る場所、`git init` の要否、既存のディレクトリの扱い、作った後に作業ディレクトリを移すか | RD は「プロジェクト名 = パッケージ名として初期化」だけ | §7.7 のとおり（`[package]` だけの `onsa.toml`、`main.onsa`、`.gitignore`。`getcwd()` の下、`git init` しない、既存なら止める、`:tcd` で移る） |
| Q-14 | 未決 | 中 | init / run | `main` を置くファイル | 仕様 §15.3 は「パッケージのルートのモジュールで定義した最上位の関数 `main`」とするが、どのファイルかが書かれていない | `main.onsa`。run はルート直下の他のファイルの `main` も探す |
| Q-15 | 未決 | 中 | 環境 | `onsa` の場所。debug と release のどちらを使うか、PATH に入れる予定か | 開発機の PATH に `onsa` が無い | `g:onsa_command` で指定する（例: `~/projects/onsalang/target/release/onsa`） |
| Q-16 | 未決 | 中 | 環境 | Neovim に対応する必要があるか | 開発機に Neovim は無い。両対応なら legacy Vim script で書き、端末と非同期の API を分けて扱う必要がある | Vim 9.1 以上だけ（Vim9 script） |
| Q-17 | 未決 | 低 | 共通 | `onsa` を呼ぶ前に未保存のバッファを自動で保存してよいか | `onsa` はディスクを読む | 自動で保存する（`g:onsa_autowrite`） |
| Q-18 | 未決 | 低 | fmt | `:Onsa fmt` の対象は今のファイルか、パッケージ全体か | `onsa fmt` はファイルの指定が必須 | 今のファイル。`--all` で全体 |
| Q-19 | 未決 | 低 | fmt | 保存のときの自動整形の要否。`onsa fmt` が標準入力を読めるようにすることを頼むか | 今は保存してから整形し、読み直すしかない | 既定はオフ。標準入力の対応は頼む |
| Q-20 | 不要 | — | run | 実行ファイルが古いときもビルドし直すか | run はインタプリタで毎回ソースから実行するので、ビルドの要否が無い | — |
| Q-21 | 未決 | 低 | 操作 | 既定のキー割り当て（チャットの送信、fix 画面）と、グローバルな割り当ての要否 | 端末の Vim では `<C-CR>` などが届かない | グローバルは無し。送信は `<C-c><C-c>`、fix 画面は §7.2.3 |
| Q-22 | 未決 | 低 | 表示 | プラグインのメッセージとヘルプの言語 | 聞き手が日本語か英語か | 日本語 |
| Q-23 | 未決 | 低 | 範囲 | RD に無い字下げ（indent）と折り畳みを入れるか | デモでコードを打つときに要る | 簡易な字下げを入れる。折り畳みは設定で有効にする |
| Q-24 | 未決 | 低 | 範囲 | RD に無いコマンド（`onsa explain`、`onsa interface`、`onsa graph --svg`）を入れるか | プレゼンで Onsa の特徴（安定した診断コード、信号グラフ）を見せられる | `explain` は fix 画面の `K` だけ。他は将来 |
| Q-25 | 未決 | 低 | シンタックス | 必ず誤りになる形（ブロックコメント、`clock` `ser` `static`、不正なエスケープ）を `Error` で強調するか | 早く気付けるが、見た目が騒がしくなる | 強調する |
| Q-26 | 未決 | 中 | シンタックス / 要約版 | どの版の言語に合わせるか、仕様の変更にどう追うか | 仕様は策定中（Draft 0.3）で、キーワードなどが変わりうる | Draft 0.3 と `onsa 0.1.0`。キーワードの一覧は onsalang の `spec/02-lexical.md` §2.2 から写し、変わったら手で直す。要約版は `test/check_primer.sh` でずれを見つける |
| Q-27 | 不要 | — | build / run | 単一ファイル（`onsa.toml` の無い `.onsa`）での build / run | build を作らず、run は単一ファイルでも動く（§7.4.2 の 5） | — |
| Q-28 | 未決 | 低 | 表示 | 診断を quickfix のほかに、サインや行末の仮想テキストで出すか | デモでは位置が見えると分かりやすい | quickfix + サイン + 範囲の強調。仮想テキストは出さない |
| Q-29 | 未決 | 低 | 品質 | プラグインのテストと CI の要否 | — | Vim の組込みの assert と偽の `onsa` で書く。CI は作らない |
| Q-30 | 決定 | 中 | run | インタプリタでの実行を、当面は「一時的なテストを足して `onsa test` で走らせる」方式でよいか | `onsa` に実行のコマンドが無い。一時テスト方式は `onsa 0.1.0` で動くことを確かめた | 一時テスト方式。`main` を実行するコマンドがコンパイラに足されたら切り替える（§7.4） |
| Q-31 | 決定 | 中 | run / render | run で見せられるのが成否と panic の内容だけでよいか | この版の Onsa は文字を出力できない。`render` は Onsa の中ではファイルに書けないが、C バックエンド経由なら WAV を書けることを確かめた | run は成否と panic、音は `:Onsa render` で WAV にして鳴らす（§7.8） |
| Q-32 | 決定 | 中 | render | render の範囲（エフェクトの扱い） | 案 A（ファイルの入力だけ）・案 B（A ＋ テスト信号・A/B 再生・スイープ）・案 C（B ＋ 本当のステレオ）を比べた | 案 B。ステレオは左右別々の処理（デュアルモノ）。WAV の置き場所（`target/onsa-vim/`）と自動再生（`afplay`）は §7.8 の既定のまま |
| Q-33 | 未決 | 低 | 要約版 | 要約版の言語（日本語）と分量（812 行、約 77 KB）でよいか | システムプロンプトに載せるので、長いと文脈を圧迫する。英語にすると短くなる | 日本語で約 800 行以内 |

---

## 付録 A. 調査で得た出力の例

`onsa check --json`（終了コード 1。`fn add(a: i32, …)` のとき）:

```json
{
  "diagnostics": [
    {
      "code": "E0020",
      "message": "built-in types are written in UpperCamel (`I32`, `F32`, `Bool`)",
      "span": { "file": "demo.onsa", "line": 1, "col": 15, "end_line": 1, "end_col": 18 },
      "found": "i32",
      "fixes": [
        { "title": "write the built-in type name",
          "edits": [
            { "span": { "file": "demo.onsa", "line": 1, "col": 15, "end_line": 1, "end_col": 18 },
              "replace": "I32" } ] }
      ],
      "notes": [
        { "message": "type names are UpperCamel, the built-in ones too (`I32`, `F32`, `Bool`, `Char`, `Str`, §2.3)" }
      ]
    }
  ]
}
```

`onsa test --json`（終了コード 1。テストが失敗したとき）:

```json
{
  "diagnostics": [],
  "tests": [
    { "module": "demo", "name": "add", "status": "failed",
      "failure": {
        "kind": "assert", "message": "assert add(1, 2) == 4",
        "span": { "file": "demo.onsa", "line": 6, "col": 3, "end_line": 6, "end_col": 24 },
        "calls": [], "left": "3", "right": "4" } }
  ]
}
```

run の一時テスト方式で、`main` の中の `assert` が失敗したときの `onsa test` のテキストの出力（失敗の位置は元のファイルを指す）:

```
test onsa_vim_run "run" failed at main.onsa:7: assert x == 4
    left: 3
    right: 4
0 passed, 1 failed
```

同じく、`main` が `uses {Stdout}` を持つとき（実行できない）:

```
main.onsa:3:21: error[E0200]: this version does not support effects other than `Alloc` (`Stdout`)
onsa_vim_run.onsa:4:3: error[E0601]: this calls `main`: that needs `Stdout`, which is not in the effect row of `test "run"` (§8.1)
```

render の確認（§7.8）: `@export` も `@param` も無い利用者の flow `tone(freq: F32 at block, gain: F32 at block)` と `lp(x: F32 at sample, p: F32 at block)` に対し、一時コピーで `[export]`・ターゲット・ラッパー `preview() { lp~(tone~(220.0, 0.5), 0.5) }` を足してビルドした。生成されたヘッダ `ov_preview.h` の宣言:

```c
#define OV_PREVIEW_SIZE      44   /* bytes of the fast region (spec §12.4) */
#define OV_PREVIEW_BULK_SIZE 0   /* bytes of the bulk region */
#define OV_PREVIEW_ALIGN     4
typedef struct ov_preview_params { uint8_t onsa_empty; } ov_preview_params;
int  ov_preview_init(ov_preview* s, void* bulk, float sample_rate);
int  ov_preview_process(ov_preview* s, const ov_preview_params* p, float* out, uint32_t frames);
```

ヘッダから名前を読んで作ったホストの出力と、できた WAV（`afinfo`）:

```
frames=96000 peak=0.499586 clipped=0 nan=0
Data format:     1 ch,  48000 Hz, Int16
estimated duration: 2.000000 sec
```

エフェクトの確認（§7.8 の案 B の要の部分）:

- 入力つきのラッパー `preview(input: F32 at sample) -> F32 at sample { lp~(input, 0.95) }` の `process` は、入力のポインタを取る形になった:

  ```c
  int  ov_preview_process(ov_preview* s, const ov_preview_params* p, const float* input, float* out, uint32_t frames);
  ```

- 44.1 kHz・16 ビット・ステレオの WAV（左は雑音、右は 1 kHz の正弦）を `afconvert -f WAVE -d LEF32@48000` で 48 kHz の 32 ビット浮動小数に直し、左右に別々の状態を持たせたホストで処理した（余韻 0.5 秒）。ローパスで、雑音の実効値が 0.2728 → 0.0397、1 kHz の正弦が 0.3535 → 0.1054 に下がった:

  ```
  rate=48000 ch=2 frames=72000 peak=0.241129 clipped=0 nan=0
  ch0 rms in=0.2728 out=0.0397
  ch1 rms in=0.3535 out=0.1054
  ```

- `@param` 付きの `sweep: F32 at block` をラッパーに足すと、引数の struct が `typedef struct ov_preview_params { float sweep; } ov_preview_params;` になった。ホストが 256 フレームごとに 0 → 1 へ変え、`lp~(input, 0.5 + (0.49 * sweep))` に雑音を通すと、4 区間の実効値が 0.1579 → 0.1284 → 0.0973 → 0.0591 と下がった（フィルタが閉じていく）。

---

## 付録 B. 保留した build の設計

Q-01 で build を作らないと決めたので、0.1 で検討した設計を、将来作るときのために残す。

- **ターゲットの決め方**: 引数 → `g:onsa_build_target` → `onsa.toml` に `kind = "exe"` のターゲットが一つだけならそれ → ターゲットが一つだけならそれ → 一覧（名前と `kind`）から選ばせる。`onsa build` は `--target` が必須で、既定のターゲットを暗黙に選ばない（仕様 §12.1）。
- **流れ**: 保存 → `onsa check --json` → 診断があれば fix 画面（0 件になったらビルドを続ける）→ `onsa build --target <名前> <ルート>`。
- **build の診断**: `onsa build` に `--json` が無いので、build だけで出る診断（ターゲットの E0610・E0200・E0820、総称の具体化の誤りなど）はテキストの出力を `errorformat` で読み、修正候補の無い項目として quickfix に入れる。作るときは、コンパイラ側に `--json` を頼むかを改めて問う。
- **実行ファイル**: `kind = "exe"` の成果物の経路は仕様に書かれていない（仮に `target/<ターゲット名>/<パッケージ名>`）。
- **成功のとき**: `onsa build` の出力（`` built `<ターゲット>` for <platform> (<kind>) in <ディレクトリ> `` と成果物の一覧）を出力バッファに出す。
