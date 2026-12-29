#!/bin/bash
# コスト検索・チーム編成ツールの合言葉を変える。Operator が手元で打つ。
#   bash cost-tool/server/bin/set-word.sh
# 画面に出ない形で 2 回入力し、サーバーへは SHA-256 だけを送る。全員の Cookie はその場で無効になる。
#   COST_TOOL_SSH  送り先（既定 dugout-vps。local なら手元で実行する）
#   COST_TOOL_DIR  サーバー側の置き場（既定 $HOME/cost-tool。local の時だけ手元の値が渡る）
set -uo pipefail
set +x

die() { echo "!!! 停止: $*" >&2; exit 1; }

# 表記の統一は gate/gate.js の normalizeWord と同じ（NFKC → 空白を全部除く → 小文字）。
# 空白の一覧は JavaScript の \s に合わせる。合言葉は標準入力で渡し、引数に出さない
hash_word() {
  printf '%s' "$1" | python3 -I -c '
import hashlib, re, sys, unicodedata
s = unicodedata.normalize("NFKC", sys.stdin.buffer.read().decode("utf-8"))
s = re.sub("[\t\n\v\f\r \xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]", "", s).lower()
if not s:
    sys.exit(3)
if len(s) < 8:
    print("注意: 短い合言葉は総当たりで当たる。関係の無い単語を 2 つ以上つなげるのがよい", file=sys.stderr)
print(hashlib.sha256(s.encode()).hexdigest())
'
}

# サーバーで実行する部分。先頭に WORD_SHA256=... の行を付けて、bash の標準入力で渡す
remote_script() {
  cat <<'REMOTE'
main() {
  set -uo pipefail
  die() { echo "!!! 停止: $*" >&2; exit 1; }
  local dir="${COST_TOOL_DIR:-$HOME/cost-tool}" dc="${COST_DC_CMD:-docker compose}"
  local conf=/etc/nginx/cost/nginx.conf token out
  cdc() { $dc "$@" < /dev/null; }
  redact() { sed -E 's/[0-9a-f]{64}/<伏せた値>/g'; }
  [[ "$WORD_SHA256" =~ ^[0-9a-f]{64}$ ]] || die "ハッシュの形が違う。何も変えていない"
  cd "$dir" || die "$dir が無い。先に publish.sh setup を打つ"
  exec 9> lock || die "lock が開けない"
  flock -n 9 || die "公開か合言葉の別の作業が動いている。何も変えていない"
  [ -n "$(cdc ps -q --status running cost-tool)" ] || die "cost-tool が動いていない。何も変えていない"
  token=$(od -An -tx1 -N32 /dev/urandom | tr -d ' \n')
  [[ "$token" =~ ^[0-9a-f]{64}$ ]] || die "乱数が作れない。何も変えていない"

  umask 077
  trap 'rm -f secret/word.conf.new secret/word.conf.prev' EXIT
  printf '%s\n' \
    "map \$http_x_word \$word_ok { default 0; \"$WORD_SHA256\" 1; }" \
    "map \$cookie_cost_tool_pass \$pass { default 0; \"$token\" 1; }" \
    "map \$word_ok \$set_cookie { 0 \"\"; 1 \"cost_tool_pass=$token; Path=/; Max-Age=7776000; Secure; HttpOnly; SameSite=Lax\"; }" \
    > secret/word.conf.new || die "設定が書けない。前の設定のまま"

  # 差し替える前に、新しいファイルを読み込む形の設定を作って点検する
  out=$(cdc exec -T cost-tool sh -c 'sed "s#/etc/nginx/secret/word\.con\[f\]#/etc/nginx/secret/word.conf.new#" '"$conf"' > /tmp/check.conf \
    && grep -q "secret/word\.conf\.new;" /tmp/check.conf && nginx -t -c /tmp/check.conf' 2>&1) \
    || { echo "$out" | redact >&2; die "点検に落ちた。前の設定のまま"; }

  if [ -f secret/word.conf ]; then cp -p secret/word.conf secret/word.conf.prev || die "前の設定の控えが取れない。前の設定のまま"; fi
  mv -f secret/word.conf.new secret/word.conf || die "差し替えられない。前の設定のまま"
  if ! out=$(cdc exec -T cost-tool nginx -c "$conf" -s reload 2>&1); then
    echo "$out" | redact >&2
    if [ -f secret/word.conf.prev ]; then mv -f secret/word.conf.prev secret/word.conf; else rm -f secret/word.conf; fi
    die "nginx を読み直せない。前の設定に戻した"
  fi
  echo "合言葉を変えた。前の合言葉で入った人は全員、入れ直しになる"
}
main < /dev/null; exit
REMOTE
}

first="" second=""
IFS= read -rsp '新しい合言葉: ' first || die "入力が無い。何も変えていない"
echo >&2
IFS= read -rsp 'もう一度: ' second || die "入力が無い。何も変えていない"
echo >&2
hash=$(hash_word "$first") || die "合言葉が空か、読めない文字がある。何も変えていない"
again=$(hash_word "$second" 2> /dev/null) || die "2 回目が空か、読めない文字がある。何も変えていない"
unset first second
[ "$hash" = "$again" ] || die "2 回の入力が違う。何も変えていない"

target="${COST_TOOL_SSH:-dugout-vps}"
send() {
  if [ "$target" = local ]; then bash -s; else ssh "$target" bash -s; fi
}
{ printf 'WORD_SHA256=%s\n' "$hash"; remote_script; } | send
