#!/bin/sh
# プラグインのテストを実行する（SPEC.md §11.3）。
#
# 使い方: test/run.sh [テストファイル…]
#   引数を省くと test/test_*.vim を全て実行する。
#   環境変数 ONSA に本物の onsa の経路を入れると、onsa を使う結合テストも実行する
#   （test_integration*.vim。無ければその中のテストは飛ばす）。
# 終了コード: 0 = 全て通った、1 = 失敗がある

cd "$(dirname "$0")/.." || exit 2

LOG=$(mktemp "${TMPDIR:-/tmp}/onsa_vim_test.XXXXXX") || exit 2
trap 'rm -f "$LOG"' EXIT INT TERM

if [ $# -eq 0 ]; then
  set -- test/test_*.vim
fi

status=0
for t in "$@"; do
  # Vim の終了コードは使わない（-es では、捕まえた例外のメッセージでも 0 以外になる）。
  # 成否は結果の記録（NG の行と集計の行）で決める。
  ONSA_TEST_LOG="$LOG" vim -Nu NONE -i NONE -es \
    -c "source test/runner.vim" \
    -c "call RunTestFile('$t')" </dev/null
  # Vim が途中で終わって集計を書かなかったとき
  if ! grep -q "^$(basename "$t"):" "$LOG"; then
    echo "NG  $t: 結果がありません（Vim が途中で終わった可能性。最後に「実行中」と出たテスト）" >>"$LOG"
  fi
done

if grep -q '^NG' "$LOG"; then
  status=1
fi
# 実行中の印は、終わったテストのものは見せない
grep -v '^\.\.  ' "$LOG"
grep '^\.\.  ' "$LOG" | tail -1 | grep -q . && [ $status -ne 0 ] && grep '^\.\.  ' "$LOG" | tail -1
exit $status
