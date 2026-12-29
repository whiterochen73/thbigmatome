#!/bin/bash
# コスト検索・チーム編成ツールの公開。サーバーで実行する。Operator が手元から打つ形は次のとおり
#   ssh dugout-vps bash -s -- check < cost-tool/server/bin/publish.sh
#
#   setup {タグ}        置き場を作り、コンテナの定義（compose.yml・nginx/・gate/）をタグから入れて起こす
#   publish-app {タグ}  画面（cost-tool/app）をタグから取り出して差し替える
#   check（既定）       書き出しを試して、公開中との差を出す。公開中のものは変えない
#   publish             書き出し → 点検 → 差し替え
#   rollback data|app   1 つ前に公開したものに戻す
#
# 設定（環境変数。括弧は既定）
#   COST_TOOL_DIR ($HOME/cost-tool)  PROJ_DIR ($HOME/projects)  REPO_DIR ($PROJ_DIR/thbigmatome)
#   DC_CMD（Dugout の compose）  COST_DC_CMD（docker compose）  MIN_FREE_MB (400)
#   DUGOUT_VERSION（checkout の git describe）
#   ALLOW_MISMATCH=1  publish-app で、公開中のデータと形が合わなくても差し替える（format を上げる時だけ）
set -uo pipefail
trap '' HUP PIPE

die() { echo "!!! 停止: $*"; exit 1; }

DIR="${COST_TOOL_DIR:-$HOME/cost-tool}"
P="${PROJ_DIR:-$HOME/projects}"
R="${REPO_DIR:-$P/thbigmatome}"
DC="${DC_CMD:-docker compose -f docker-compose.prod.yml --env-file .env.production}"
CDC="${COST_DC_CMD:-docker compose}"
MIN_FREE_MB="${MIN_FREE_MB:-400}"
NGINX_CONF=/etc/nginx/cost/nginx.conf
TMP=""

# 標準入力はこのスクリプトの本文なので、呼ぶ側が渡さない限り使わせない（main を < /dev/null で呼ぶ）
dc() { (cd "$P" && $DC "$@"); }
cdc() { (cd "$DIR" && $CDC "$@"); }
redact() { sed -E 's/[0-9a-f]{64}/<伏せた値>/g'; }

cleanup() { [ -z "$TMP" ] || rm -rf -- "$TMP"; }

open_work() {
  exec 9> "$DIR/lock" || die "lock が開けない。何も変えていない"
  flock -n 9 || die "公開か合言葉の別の作業が動いている。何も変えていない"
  mkdir -p "$DIR/tmp" || die "作業の場所が作れない"
  TMP=$(mktemp -d "$DIR/tmp/work.XXXXXX") || die "作業の場所が作れない"
  trap cleanup EXIT
}

need_setup() { [ -d "$DIR/data/releases" ] && [ -d "$DIR/app/releases" ] || die "$DIR が無い。先に setup を打つ"; }

need_rails() {
  [ -n "$(dc ps -q --status running rails)" ] || die "rails が動いていない"
}

current_name() { local l; l=$(readlink "$1/current" 2> /dev/null) || return 0; basename "$l"; }

# $1 = app か data の置き場。公開した順の記録のうち、今の版の行までを出す
history_upto_current() {
  local cur
  cur=$(current_name "$1")
  [ -f "$1/history" ] || return 0
  awk -v cur="$cur" '{ line[NR] = $0 } $0 == cur { n = NR } END { if (!n) n = NR; for (i = 1; i <= n; i++) print line[i] }' "$1/history"
}
previous_name() { history_upto_current "$1" | awk '{ prev = last; last = $0 } END { print prev }'; }
record_history() {
  { history_upto_current "$1" | grep -vxF -- "$2"; echo "$2"; } > "$1/history.new" && mv -f "$1/history.new" "$1/history"
}

# current のリンクを一度に付け替える
switch_to() {
  rm -f "$1/current.new"
  ln -s "releases/$2" "$1/current.new" && mv -T "$1/current.new" "$1/current"
}

# rails のコンテナの Ruby で点検する（サーバーに Python や jq があるかは分からない）
write_verify() {
  cat > "$1" <<'RUBY'
require "json"
require "digest"

root, mode = ARGV
errors = []
read = ->(path) { JSON.parse(File.read(File.join(root, path), encoding: "utf-8")) }
have = File.exist?(File.join(root, "have")) ? File.readlines(File.join(root, "have"), chomp: true) : []

begin
  version = read.("app/version.json")
  comp = read.("app/competitions/pennant.json")
  errors << "画面の version.json に dataFormat が無い" unless version["dataFormat"].is_a?(Integer)

  if File.exist?(File.join(root, "new/meta.json"))
    meta = read.("new/meta.json")
    cards = read.("new/cards.json")
    costs = read.("new/costs/pennant.json")
    formats = [ meta["format"], cards["format"], costs["format"] ]
    unless formats.all? { |f| f == version["dataFormat"] }
      errors << "format が画面と合わない（データ #{formats.uniq.join('/')}・画面 #{version['dataFormat']}）"
    end
    %w[cards.json costs/pennant.json].each do |f|
      errors << "SHA-256 が meta.json と違う: #{f}" unless Digest::SHA256.file(File.join(root, "new", f)).hexdigest == meta["sha256"][f]
    end

    entries = cards["entries"]
    images = entries.flat_map { |e| e["cards"].map { |c| c["image"] } }
    ids = entries.map { |e| e["id"] }
    no_cost = costs["entries"].values.count { |v| v["contracts"].empty? }
    errors << "カードとコストで選手がそろわない" unless ids.sort == costs["entries"].keys.sort
    errors << "選手が 0 人" if entries.empty?
    count = { "entries" => entries.size, "cards" => entries.sum { |e| e["cards"].size },
              "images" => images.uniq.size, "noCost" => no_cost }
    count.each { |k, v| errors << "件数が meta.json と違う: #{k}（meta #{meta['counts'][k]}・実際 #{v}）" unless meta["counts"][k] == v }

    bad = images.reject { |n| n.to_s.match?(/\A\d+-[0-9a-f]{12}\.webp\z/) }
    errors << "画像の名前の形が違う: #{bad.first(3).join(' ')}" unless bad.empty?
    missing = images.uniq - have
    errors << "画像が無い #{missing.size} 枚: #{missing.first(3).join(' ')}" if mode != "check" && !missing.empty?

    caps = ->(list) { list.to_a.sort }
    limits = meta["limits"]
    {
      "totalCap" => [ limits["totalCap"], comp["totalCap"] ],
      "firstCaps" => [ caps.(limits["firstCaps"]), caps.(comp.dig("firstSquad", "caps")) ],
      "firstMin" => [ limits["firstMin"], comp.dig("firstSquad", "min") ],
      "firstMax" => [ limits["firstMax"], comp.dig("firstSquad", "max") ],
      "outsideMax" => [ limits["outsideMax"], comp.dig("outside", "max") ],
      "fieldCap" => [ limits["fieldCap"], comp["fieldCapReference"] ]
    }.each do |key, (dugout, app)|
      errors << "上限が大会の設定と違う: #{key}（Dugout #{dugout.inspect}・画面の設定 #{app.inspect}）" unless dugout == app
    end

    if mode == "check" || mode == "publish"
      before_count = nil
      newly = []
      if File.exist?(File.join(root, "old/cards.json"))
        old_cards = read.("old/cards.json")
        old_costs = read.("old/costs/pennant.json")
        before_count = old_costs["entries"].values.count { |v| v["contracts"].empty? }
        newly = costs["entries"].keys.select do |id|
          costs["entries"][id]["contracts"].empty? && old_costs.dig("entries", id, "contracts") != {}
        end
        by_seq = ->(list) { list.flat_map { |e| e["cards"].map { |c| [ c["seq"], [ e["name"], c ] ] } }.to_h }
        before = by_seq.(old_cards["entries"])
        after = by_seq.(entries)
        added = after.keys - before.keys
        removed = before.keys - after.keys
        changed = (after.keys & before.keys).reject { |s| after[s][1] == before[s][1] }
        puts "増えたカード #{added.size}"
        added.each { |s| puts "  + #{s} #{after[s][0]}" }
        puts "減ったカード #{removed.size}"
        removed.each { |s| puts "  - #{s} #{before[s][0]}" }
        puts "中身が変わったカード #{changed.size}"
        names = entries.to_h { |e| [ e["id"], e["name"] ] }
        show = ->(v) { (v["contracts"].map { |k, n| "#{k} #{n}" } + [ "野手コスト #{v['fieldCost'] || '-'}" ]).join(" / ") }
        diff = (costs["entries"].keys & old_costs["entries"].keys).reject { |id| costs["entries"][id] == old_costs["entries"][id] }
        puts "コストが変わった選手 #{diff.size}"
        diff.each do |id|
          a = old_costs["entries"][id]
          b = costs["entries"][id]
          parts = (a["contracts"].keys | b["contracts"].keys).reject { |k| a["contracts"][k] == b["contracts"][k] }
                    .map { |k| "#{k} #{a['contracts'][k] || '-'} → #{b['contracts'][k] || '-'}" }
          parts << "野手コスト #{a['fieldCost'] || '-'} → #{b['fieldCost'] || '-'}" unless a["fieldCost"] == b["fieldCost"]
          parts << "#{show.(a)} → #{show.(b)}" if parts.empty?
          puts "  #{id} #{names[id]}: #{parts.join('、')}"
        end
      else
        puts "公開中のデータは無い（全部が新しい）"
      end
      before = before_count ? "（前回 #{before_count} 人）" : ""
      puts "選手 #{entries.size} 人・カード #{count['cards']} 枚・コスト無し #{no_cost} 人#{before}"
      unless newly.empty?
        names = entries.to_h { |e| [ e["id"], e["name"] ] }
        list = newly.first(10).map { |id| "#{id} #{names[id]}" }.join("、")
        puts "!!! 注意: コスト無しになった選手 #{newly.size} 人: #{list}#{newly.size > 10 ? ' ほか' : ''}"
      end
      puts "新しく変換が要る画像 #{missing.size} 枚" if mode == "check"
    end
  end
rescue StandardError => e
  errors << "読めないファイルがある（#{e.class}: #{e.message[0, 120]}）"
end

errors.each { |m| puts "点検 NG: #{m}" }
exit(errors.empty? ? 0 : 1)
RUBY
}

# $1 = 点検の種類 (check|publish|switch), $2 = データのフォルダー（無ければ空）, $3 = 画面のフォルダー, $4 = 追加の画像のフォルダー
verify() {
  local stage="$TMP/stage"
  rm -rf -- "$stage"
  mkdir -p "$stage/new/costs" "$stage/old/costs" "$stage/app/competitions" || return 1
  if [ -n "$2" ]; then
    cp "$2/cards.json" "$2/meta.json" "$stage/new/" && cp "$2/costs/pennant.json" "$stage/new/costs/" || return 1
  fi
  if [ -f "$DIR/data/current/cards.json" ]; then
    cp "$DIR/data/current/cards.json" "$stage/old/" && cp "$DIR/data/current/costs/pennant.json" "$stage/old/costs/" || return 1
  fi
  cp "$3/version.json" "$stage/app/" && cp "$3"/competitions/*.json "$stage/app/competitions/" || return 1
  {
    find "$DIR/data/img" -maxdepth 1 -type f -size +0 -printf '%f\n'
    [ -z "${4:-}" ] || [ ! -d "$4" ] || find "$4" -maxdepth 1 -type f -size +0 -printf '%f\n'
  } > "$stage/have" || return 1
  write_verify "$stage/verify.rb"
  tar -C "$stage" -cf - . | dc exec -T rails sh -c \
    'd=$(mktemp -d) || exit 1; trap '\''rm -rf "$d"'\'' EXIT; tar -xf - -C "$d" && ruby "$d/verify.rb" "$d" "$0"' "$1"
}

# verify の出力をそのまま見せて、控える（注意の行は作業の終わりにもう一度出す）
verify_shown() { verify "$@" | tee "$TMP/verify.out"; }
repeat_notices() { grep '^!!! 注意' "$TMP/verify.out" || true; }

# $1 = 画像の扱い (new|none), $2 = 受け取るフォルダー
export_data() {
  local free version
  free=$(awk '/^MemAvailable:/ { print int($2 / 1024) }' /proc/meminfo)
  [ "${free:-0}" -ge "$MIN_FREE_MB" ] || die "使えるメモリ ${free:-?}MB が ${MIN_FREE_MB}MB 未満。何も変えていない"
  # 同じ repo にツールのタグ（cost-tool-v*）があるので、Dugout の版のタグだけを見る
  version="${DUGOUT_VERSION:-$(git -C "$R" describe --tags --match 'v[0-9]*' --always 2> /dev/null)}"
  [ -n "$version" ] || die "Dugout の版が分からない（DUGOUT_VERSION を指定する）"
  need_rails
  find "$DIR/data/img" -maxdepth 1 -type f -size +0 -printf '%f\n' > "$TMP/published-images" || die "公開中の画像の一覧が作れない"
  echo "== 書き出し（Dugout $version・画像 $1）"
  dc exec -T -e "DUGOUT_VERSION=$version" -e "COST_TOOL_IMAGES=$1" rails sh -c '
    d=$(mktemp -d) || exit 1
    trap "rm -rf \"$d\"" EXIT
    cat > "$d/have" && mkdir "$d/out" || exit 1
    rc=0
    COST_TOOL_OUT="$d/out" COST_TOOL_HAVE="$d/have" bundle exec rake cost_tool:export > "$d/log" || rc=$?
    # rails は画像を 1 枚読むたびに記録を出すので省く。失敗の理由など、ほかの行はすべて出す
    grep -v "Downloaded file from key" "$d/log" >&2
    n=$(grep -c "Downloaded file from key" "$d/log")
    [ "$n" = 0 ] || echo "（画像の読み出しの記録 $n 行は省いた）" >&2
    [ $rc = 0 ] || exit 1
    tail -n 1 "$d/log" | grep -q "^EXPORT OK " || { echo "EXPORT NG: 最後の行が EXPORT OK でない" >&2; exit 1; }
    [ -f "$d/out/meta.json" ] || { echo "EXPORT NG: meta.json が無い" >&2; exit 1; }
    tar -C "$d/out" -cf - .
  ' < "$TMP/published-images" > "$TMP/export.tar" || die "書き出しに失敗。公開中のものは変えていない"
  mkdir -p "$2" && tar -xf "$TMP/export.tar" -C "$2" --no-same-owner || die "書き出しを受け取れない。公開中のものは変えていない"
  [ -z "$(find "$2" ! -type f ! -type d)" ] || die "書き出しに普通でないファイルがある。公開中のものは変えていない"
}

do_check() {
  need_setup
  [ -f "$DIR/app/current/version.json" ] || die "画面がまだ無い。先に publish-app を打つ"
  export_data none "$TMP/out"
  echo "== 点検と、公開中との差"
  verify_shown check "$TMP/out" "$DIR/app/current" || die "点検に通らない。公開中のものは変えていない"
  echo "check: 公開中のものは変えていない"
  repeat_notices
}

do_publish() {
  local name f n=0
  need_setup
  [ -f "$DIR/app/current/version.json" ] || die "画面がまだ無い。先に publish-app を打つ"
  export_data new "$TMP/out"
  echo "== 点検と、公開中との差"
  verify_shown publish "$TMP/out" "$DIR/app/current" "$TMP/out/img" || die "点検に通らない。公開中のものは変えていない"

  name=$(date +%Y%m%d-%H%M%S)
  while [ -e "$DIR/data/releases/$name" ]; do n=$((n + 1)); name="$(date +%Y%m%d-%H%M%S)-$n"; done
  mkdir -p "$TMP/release/costs" \
    && cp "$TMP/out/cards.json" "$TMP/out/meta.json" "$TMP/release/" \
    && cp "$TMP/out/costs/pennant.json" "$TMP/release/costs/" \
    && chmod 755 "$TMP/release" \
    && mv -T "$TMP/release" "$DIR/data/releases/$name" || die "新しいデータを置けない。公開中のものは変えていない"
  # 画像は名前が中身で決まるので、足すだけ。1 枚ずつ書き終えてから名前を付ける
  for f in "$TMP"/out/img/*.webp; do
    [ -f "$f" ] || continue
    [ -s "$DIR/data/img/${f##*/}" ] && continue
    cp "$f" "$DIR/data/img/.new" && mv -f "$DIR/data/img/.new" "$DIR/data/img/${f##*/}" \
      || die "画像を置けない。公開中のデータは変えていない"
  done
  record_history "$DIR/data" "$name" && switch_to "$DIR/data" "$name" || die "差し替えに失敗。公開中のものは変えていない"
  echo "publish: データを $name に差し替えた"
  repeat_notices
}

check_tag_name() {
  [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "タグの名前として使えない: $1"
}

# $1 = タグ、残り = 取り出すパス。$TMP/src に展開する
extract_tag() {
  local tag="$1" sha remote
  shift
  check_tag_name "$tag"
  git -C "$R" fetch --tags --force origin > /dev/null 2>&1 || die "fetch に失敗。何も変えていない"
  sha=$(git -C "$R" rev-parse -q --verify "refs/tags/$tag^{commit}") || die "タグ $tag が無い。何も変えていない"
  remote=$(git -C "$R" ls-remote origin "refs/tags/$tag" "refs/tags/$tag^{}" | awk 'END { print $1 }') \
    || die "GitHub のタグが読めない。何も変えていない"
  [ -n "$remote" ] && [ "$(git -C "$R" rev-parse -q --verify "$remote^{commit}")" = "$sha" ] \
    || die "手元の $tag が GitHub のタグと違う。何も変えていない"
  mkdir -p "$TMP/src" && git -C "$R" archive "$sha" -- "$@" | tar -x -C "$TMP/src" || die "$tag に $* が無い。何も変えていない"
  [ -z "$(find "$TMP/src" ! -type f ! -type d)" ] || die "$tag にリンクなどの普通でないファイルがある。何も変えていない"
}

do_publish_app() {
  local tag="$1" src data=""
  need_setup
  extract_tag "$tag" ":/cost-tool/app"
  src="$TMP/src/cost-tool/app"
  [ "$(current_name "$DIR/app")" != "$tag" ] || die "$tag は公開中。何も変えていない"
  [ -f "$src/index.html" ] && [ -f "$src/version.json" ] && [ -f "$src/competitions/pennant.json" ] \
    || die "index.html・version.json・competitions/pennant.json がそろっていない。何も変えていない"
  [ -f "$DIR/data/current/meta.json" ] && data="$DIR/data/current"
  need_rails
  if ! verify switch "$data" "$src"; then
    [ "${ALLOW_MISMATCH:-}" = 1 ] || die "公開中のデータと合わない。何も変えていない"
    echo "ALLOW_MISMATCH=1 なので差し替える。続けて publish を打つ"
  fi
  rm -rf -- "${DIR:?}/app/releases/$tag"
  mv -T "$src" "$DIR/app/releases/$tag" && record_history "$DIR/app" "$tag" && switch_to "$DIR/app" "$tag" \
    || die "差し替えに失敗。画面は前のまま"
  cdc up -d --wait cost-tool || die "画面は差し替えたが、cost-tool が起きない"
  echo "publish-app: 画面を $tag に差し替えた"
}

do_rollback() {
  local what="$1" prev data="" app
  need_setup
  prev=$(previous_name "$DIR/$what")
  [ -n "$prev" ] && [ -d "$DIR/$what/releases/$prev" ] || die "戻り先が無い。何も変えていない"
  need_rails
  if [ "$what" = data ]; then
    data="$DIR/data/releases/$prev"
    app="$DIR/app/current"
  else
    [ -f "$DIR/data/current/meta.json" ] && data="$DIR/data/current"
    app="$DIR/app/releases/$prev"
  fi
  verify switch "$data" "$app" || die "戻り先が今の組み合わせと合わない。何も変えていない"
  switch_to "$DIR/$what" "$prev" || die "差し替えに失敗"
  echo "rollback: $what を $prev に戻した"
}

nginx_test() {
  docker run --rm --network none -v "$1:/etc/nginx/cost:ro" -v "$DIR/secret:/etc/nginx/secret:ro" \
    --entrypoint nginx nginx:alpine -t -c "$NGINX_CONF" 2>&1 | redact
}

# setup で退避した定義を戻す。$1 = 退避先。戻せなければ退避先を残して止まる
restore_definitions() {
  local n
  for n in compose.yml nginx gate; do
    [ -e "$1/$n" ] || continue
    rm -rf -- "${DIR:?}/$n" && mv "$1/$n" "$DIR/$n" || die "前の定義に戻せない。退避した定義は $1 に残っている"
  done
  rmdir "$1"
}

# setup の途中の失敗を片づけて、起きたことを伝える。$1 = 退避先, $2 = 前の定義があったか (1|0), $3 = 理由
undo_setup() {
  local n
  if [ "$2" = 1 ]; then
    restore_definitions "$1"
    die "$3。前の定義に戻した"
  fi
  # 初回。置きかけた物だけがあるので消す
  for n in compose.yml nginx gate; do rm -rf -- "${DIR:?}/$n" || die "$3。置きかけた $DIR/$n が消せない"; done
  rmdir "$1"
  die "$3。初回なので戻す定義は無い。置きかけた定義は消した"
}

do_setup() {
  local tag="$1" src old n had=0
  extract_tag "$tag" ":/cost-tool/server/compose.yml" ":/cost-tool/server/nginx" ":/cost-tool/server/gate"
  src="$TMP/src/cost-tool/server"
  mkdir -p "$DIR/app/releases" "$DIR/data/releases" "$DIR/data/img" || die "置き場が作れない"
  mkdir -p "$DIR/secret" && chmod 700 "$DIR/secret" || die "secret/ が作れない"
  nginx_test "$src/nginx" || die "nginx の設定の点検に落ちた。何も変えていない"

  # 退避先は作業の場所（終わると消える）の外に作る。戻せなかった時に残すため
  old=$(mktemp -d "$DIR/setup-backup.XXXXXX") || die "退避先が作れない。何も変えていない"
  for n in compose.yml nginx gate; do [ ! -e "$DIR/$n" ] || had=1; done
  for n in compose.yml nginx gate; do
    [ ! -e "$DIR/$n" ] || mv "$DIR/$n" "$old/$n" || undo_setup "$old" "$had" "$n を退避できない"
    mv "$src/$n" "$DIR/$n" || undo_setup "$old" "$had" "$n を置けない"
  done
  if ! cdc up -d --force-recreate --wait cost-tool; then
    [ $had = 1 ] || { rmdir "$old"; die "cost-tool が起きない"; }
    restore_definitions "$old"
    cdc up -d --force-recreate --wait cost-tool || die "前の定義に戻したが起きない"
    die "cost-tool が起きない。前の定義に戻した"
  fi
  rm -rf -- "$old"
  echo "setup: $tag の定義で cost-tool を起こした"
}

main() {
  local mode="${1:-check}" arg="${2:-}"
  umask 022
  case "$mode" in
    check | publish) ;;
    setup | publish-app) [ -n "$arg" ] || die "$mode にはタグを付ける" ;;
    rollback) [ "$arg" = data ] || [ "$arg" = app ] || die "rollback data か rollback app" ;;
    *) die "setup / publish-app / check / publish / rollback のどれか" ;;
  esac
  if [ "$mode" = setup ]; then mkdir -p "$DIR" || die "$DIR が作れない"; else need_setup; fi
  open_work
  case "$mode" in
    check) do_check ;;
    publish) do_publish ;;
    publish-app) do_publish_app "$arg" ;;
    rollback) do_rollback "$arg" ;;
    setup) do_setup "$arg" ;;
  esac
}

# 1 行で書く（bash がこの行を読み終えた後は、本文の続きを読みに行かない）
main "$@" < /dev/null; exit
