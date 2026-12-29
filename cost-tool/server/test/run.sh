#!/bin/bash
# 配る側の試験を全部走らせる（手元と CI で同じ）。要るもの: docker compose・buildx・python3・node・openssl・git
# 静的点検（ShellCheck）が手元に無い時は docker の image で走らせる。手元では COST_TEST_SUFFIX で名前を分けられる
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
server=$(dirname "$here")

echo "== bash -n / sh -n"
for f in "$server"/bin/*.sh "$here"/run.sh; do bash -n "$f"; echo "  OK ${f#"$server"/}"; done
sh -n "$here/stub/bundle"

echo "== shellcheck"
files=(bin/set-word.sh bin/publish.sh test/run.sh test/stub/bundle)
if command -v shellcheck > /dev/null; then
  (cd "$server" && shellcheck -S warning "${files[@]}")
else
  docker run --rm -v "$server:/mnt:ro" -w /mnt koalaman/shellcheck:stable -S warning "${files[@]}"
fi
echo "  OK ${#files[@]} files"

echo "== node --test"
out=$(node --test --test-reporter=tap "$here"/unit/*.test.js) || { echo "$out"; exit 1; }
echo "$out" | tail -9
grep -qE '^# skipped 0$' <<< "$out" || { echo "skip がある"; exit 1; }
grep -qE '^# tests [1-9]' <<< "$out" || { echo "試験が 0 件"; exit 1; }

echo "== python (コンテナ)"
python3 "$here/run_tests.py"
