vim9script
# Onsa のファイルタイプの判定（SPEC.md §5.1）。
#
# `setfiletype` ではなく `set filetype` を使う。`*` に `setfiletype txt` などを
# 割り当てる設定が先に読まれていても、`.onsa` は Onsa にする（拡張子は Onsa 専用）。

autocmd BufNewFile,BufRead *.onsa set filetype=onsa
