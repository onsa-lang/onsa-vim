# onsa-vim

DSP 開発のための言語 Onsa（`~/projects/onsalang`）を、Vim の上で書いて試すためのプラグイン。
IDE の実装に先立ち、Onsa の使い方を見せるための開発環境として作っている。

- 仕様: [`SPEC.md`](SPEC.md)（要件定義は [`RD.md`](RD.md)）
- ヘルプ: `:help onsa`（[`doc/onsa.txt`](doc/onsa.txt)）

## できること

| コマンド | 内容 |
|---|---|
| `:Onsa init {名前}` | プロジェクトを作る |
| `:Onsa check` | 検査して、診断を quickfix とサインに出す |
| `:Onsa fix [--auto]` | 修正候補を選んで当てる。`--auto` は候補が一つの診断を収束するまで当てる |
| `:Onsa run` | `main` をインタプリタで実行する |
| `:Onsa render [--in 入力] [--ab] 式` | flow の出力を WAV にして鳴らす（エフェクトは雑音・インパルス・音声ファイルを通して原音と聞き比べる） |
| `:Onsa fmt` / `:Onsa test` | 整形 / テスト |
| `:Onsa chat` | AI のエージェント（claude）に指示を送る。Onsa の要約版（[`primer/onsa-primer.md`](primer/onsa-primer.md)）を渡す |

`*.onsa` のシンタックスハイライト、字下げ、コメントの書式も入っている。

## 導入

Vim 9.1 以上が要る。runtimepath にこのリポジトリを足し、`onsa` が PATH に無ければ経路を設定する。

```vim
set runtimepath+=~/projects/onsa-vim
let g:onsa_command = expand('~/projects/onsalang/target/release/onsa')
```

`:Onsa render` には C のコンパイラ（`cc`）が、AI チャットには `claude` が要る。

## テスト

```sh
test/run.sh                                   # 全て（onsa を使うものは飛ばす）
ONSA=~/projects/onsalang/target/debug/onsa test/run.sh   # 本物の onsa でも確かめる
ONSA=~/projects/onsalang/target/debug/onsa test/check_primer.sh  # 要約版のコード例
```
