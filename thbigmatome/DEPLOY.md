# THBIG Dugout デプロイ手順書

本書は THBIG Dugout を本番環境にデプロイする手順をまとめたものです。

**推奨構成:**
- OS: Ubuntu 24.04 LTS
- インフラ: Docker Compose（db / rails / frontend）
- SSL: Let's Encrypt + certbot
- ドメイン: dugout.thbig.fun

詳細なVPS初期設定手順は `docs/deploy-guide.md` を参照してください。

---

## 前提条件

- Docker / Docker Compose がインストール済み
- SSL証明書が取得済み（`/etc/letsencrypt/live/dugout.thbig.fun/`）
- リポジトリがクローン済み

```
~/projects/
├── thbigmatome/           # Rails API
├── thbigmatome-front/     # Vue 3 フロントエンド
└── docker-compose.prod.yml
```

---

## 1. 環境変数の設定

```bash
cp thbigmatome/.env.production.example .env.production
nano .env.production
```

| 変数名 | 説明 |
|--------|------|
| `DB_PASSWORD` | PostgreSQL パスワード（`openssl rand -hex 32` で生成） |
| `RAILS_MASTER_KEY` | `thbigmatome/config/master.key` の内容 |
| `INITIAL_PASSWORD` | 初回ログインパスワード |
| `INTERNAL_API_KEY` | 現在は本番 compose から渡していない（cmd_2025）。未設定の内部 API は全経路が 503 で閉じる。使う先ができた時だけ、下の交換手順に従って compose に 1 行戻す |
| `APP_HOST` | `dugout.thbig.fun` |
| `CORS_ALLOWED_ORIGIN` | `https://dugout.thbig.fun` |
| `VITE_API_BASE_URL` | `https://dugout.thbig.fun/api/v1` |

**注意**: `.env.production` は絶対に git にコミットしないこと。

内部APIキー交換手順（内部 API を再び開く時のみ。先に `docker-compose.prod.yml` の rails の environment へ `INTERNAL_API_KEY: ${INTERNAL_API_KEY}` を戻す）:

1. `openssl rand -hex 32` で新しい `INTERNAL_API_KEY` を生成する。
2. Dugout本番の `.env.production` に同じ値を設定する。
3. Clubhouse等の同期元サービスにも同じ値を設定する。
4. `docker compose -f docker-compose.prod.yml --env-file .env.production up -d --build rails` でRailsを再作成する。
5. 同期元から `/api/v1/internal/players?page=1&per_page=1` を呼び、200応答と `meta.total_count` を確認する。

---

## 2. 初回セットアップ

### 2-1. ビルド・起動

```bash
cd ~/projects
docker compose -f docker-compose.prod.yml --env-file .env.production build
docker compose -f docker-compose.prod.yml --env-file .env.production up -d
```

### 2-2. DB作成・マイグレーション・seed

```bash
# DB作成
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec rails bundle exec rails db:create RAILS_ENV=production

# マイグレーション
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec rails bundle exec rails db:migrate RAILS_ENV=production

# 初期データ投入
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec rails bundle exec rails db:seed RAILS_ENV=production
```

### 2-3. カード画像インポート

選手カード画像をActive Storageにインポートします。

```bash
# 画像をVPSに転送（ローカルから実行）。CSV は転送しない（既定の db/import/player_cards.csv＝取り込みと同じ CSV を rails の image から読む）
scp -r /path/to/card_images/ deploy@<VPS_IP>:/home/deploy/card_images/

# まず当て先の点検（画像ファイルは使わない。全行がカードに当たるか・取り違えの疑いを数える）
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T rails bundle exec rake import:card_image_targets < /dev/null

# 画像を rails コンテナの中へ入れる（docker-compose.prod.yml は VPS のディレクトリを mount しないので、rake の CARD_IMAGE_DIR は VPS のパスでは読めない）
docker cp /home/deploy/card_images/. "$(docker compose -f docker-compose.prod.yml --env-file .env.production ps -q rails)":/tmp/card_images

# インポート実行（VPSで実行。CARD_IMAGE_DIR はコンテナの中のパス）
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -e CARD_IMAGE_DIR=/tmp/card_images \
  rails bundle exec rake import:card_images
```

全セットを付けたあとは、セットごとの画像つきカード数が CSV の行数と一致すること（2025THBIG 162・ハチナイ6.1 117・PM2026 135・PM2027 163・THBIG2026 171・球詠2 18。PM2026 の残り 4 枚は CSV に行が無い旧カードで、画像を付けない）、画像の URL を実際に GET して 200 の image/png が返ることを確かめる（cmd_1901）。
画像の URL（`/rails/active_storage/.../p3_c2.png`）は `.png` で終わるため、`thbigmatome-front/nginx.prod.conf` の `location ^~ /rails/active_storage/` が無いと静的ファイル用の regex に当たって Rails に届かず 404 になる。

`CARD_CSV_PATH` の既定は `db/import/player_cards.csv`（`import:card_data`・`db/seeds/import_cards.rb` と同じ CSV）。別の CSV を使う時だけ `-e CARD_CSV_PATH=...` を付ける。
画像ファイルは card_source ごとに card_seq が連番である前提で CSV の card_seq と結ぶので、CSV は取り込みに使ったものと同じ版にする。
カードへの当て方は取り込みと同じ（添え字つきの名前の行は、カードが付いた基の Player に variant で当てる）。取り込みが作らなかったカードの行（card_seq 405 など）は SKIP と数えるだけで、別のカードには付けない。

rakeタスクはべき等です。再実行しても既存画像はスキップされます。

VPS上の画像配置:
```
/home/deploy/card_images/
├── 2025THBIG/trimmed/*.png
├── hachinai6.1/trimmed/*.png
├── PM2026/trimmed/*.png
├── PM2027/trimmed/*.png
├── THBIG2026/trimmed/*.png
└── tamayomi2/trimmed/*.png
```

新しいカードセット・新しい版の画像を作る手順は次の 2-3b。

### 2-3b. 年度更新でのカード画像（作るのは取り込みの前・本番で付けるのは取り込みの後で付け替えの前）

新しいカードセット・新しい版（例: THBIG2026、PM2027 の 12/10 版）を入れる年度更新では、画像を作る段（1〜5）を**本番の反映より前に**済ませ、本番で付ける段（6）を**カードの取り込み（`import:card_data`）の後、在籍の付け替え（2-4・2-5）の前に**行う。`import:card_images` は DB にカードセットとカードが無いと `WARN: CardSet ... not in DB, skipping` で飛ばすので、取り込みより前には付けられない。付け忘れると、付け替えた直後に監督の画面でカード画像が出なくなる（2026-12-20 に THBIG2026 の 171 枚が画像 0 だった）。

1. PDF から画像を切る（道具と使い方: `scripts/card_images/README.md`）。出典のディレクトリ名は CSV の `card_source` と同じにする（`THBIG2026/trimmed/p{ページ}_c{位置}.png`）
2. PDF の並びが CSV の card_seq の並びと合うかを `match_cards.py` で調べる。合わなければ付け直す。**2026-12 の PM2027 12/10 版は、追加の 19 枚が PDF では途中に挟まり CSV では末尾だったため、位置の式のままでは 9 枚目から取り違えた**
3. 名前欄を CSV の名前と目で照合する（`make_sheet.py`。先頭・末尾・各ページ 1 枚と、同名・2 枚持ちは全部）
4. `lib/tasks/import_card_images.rake` の `card_set_defs` に出典を足す
5. 開発 DB（または写し）で `import:card_images` を流し、**セットごとの画像つきカード数がカード数と一致**すること、2 回目の `Attached` が 0 であることを確かめる
6. 本番では、カードの取り込み（`import:card_data`）の後・付け替えの前に、2-3 の手順で付ける（画像を VPS の `card_images/` へ送る → コンテナへ写す → rake）。セットごとの画像つきカード数がカード数と一致してから付け替えへ進む。既存のカードの画像は付け直さない（付いているものは飛ばす）。版が変わって中身が変わったカードの画像だけは、該当の添付を外してから付ける

### 2-3c. ハチナイ 6.3 版の修正の取り込み（cmd_2044）

カードセットは変えない（`card_set` の名前「ハチナイ6.1」・set_type・card_seq 163〜279 はそのまま。`card_source` も `hachinai6.1` のまま。PM2027 の 12/10 版と同じ型）。直したのは `db/import/` の CSV 2 本（`player_cards.csv`・`player_card_abilities.csv`）と、取り込みの `lib/card_importer.rb`（能力の行が CSV から 1 つも無くなったカードの能力を消す）。中身が変わったのは投手カード 23 枚（バント・走力・打撃表）と、「代打可」を外した 4 枚（水原 碧澄 232・西宮 アリス 250・夏葉 舞 264・真白 玲 279）。画像は 117 枚すべて作り直した（印字が 2025 → 2026）。差の全部はハーネス側の `context/thbig-hachinai63-diff.md`（このリポジトリの外）。

順番は ① 直前ダンプ → ② コードを入れる（`import:card_data` を直したので、先にコードが要る）→ ③ `DRY_RUN=1` の `import:card_data` → ④ 本取り込み → ⑤ 画像の付け直し。

```bash
# ③ dry-run。期待値: created=0 matched_changed=23 matched_changed_identity=0 conflict=0 ambiguous=0 child_added=0 child_removed=4
#   （child_removed の 4 件は kind=child_removed・tier=ability の 232・250・264・279。ほかのカードの子の行が消えるなら止めて調べる）
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e DRY_RUN=1 -e REPORT_PATH=/tmp/import_hachinai63_dry.csv rails bundle exec rake import:card_data < /dev/null

# ④ 本取り込み（同じ数が出る。もう一度 DRY_RUN=1 で流すと matched_changed=0・child_removed=0 になる）
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e REPORT_PATH=/tmp/import_hachinai63.csv rails bundle exec rake import:card_data < /dev/null

# ⑤ 画像: ハチナイ6.1 の 117 枚の添付を外してから、6.3 の画像を同じ名前の置き場（card_images/hachinai6.1/trimmed/）へ送って付ける
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T rails bundle exec rails runner \
  'cs = CardSet.find_by!(name: "ハチナイ6.1"); n = 0; cs.player_cards.find_each { |pc| (pc.card_image.purge; n += 1) if pc.card_image.attached? }; puts "purged #{n}"' < /dev/null
#   送り方・コンテナへの写し方・import:card_images は 2-3 と同じ。送る先は /home/deploy/card_images/hachinai6.1/trimmed/（手元の作り先は tmp/card_images/hachinai6.3/trimmed/ の 117 枚。上書きする）
```

確かめること: ハチナイ6.1 の画像つきカードが 117 枚になる・2 回目の `import:card_images` の `Attached` が 0・画像の URL が 200 の image/png。涼宮 ハルヒ（card_seq 240）の打撃表は、6.1 の取り込みから変えていない。CSV は 5 列め（1〜8 行は PDF の「5|P」の左側、9〜19 行は K、20 行は UP）まで持つが、PDF は 9 行め以降の 5 列めに投球表の値しか印字していない（PDF に印字の無い K を CSV が補っている形。6.1 から同じ）。

### 2-3d. 特徴「代打」の読みの直し（cmd_3048）

「対右」「対左」「1C5」と「(代打)」が 2 行で書かれた野手カード 13 枚は、条件「代打」つきの 1 行（代打の時だけ対右）から、条件なしの 2 行（ふだんは対右・代打の時は特徴「代打」）へ直した。特徴が「代打」だけの 4 枚（card_seq 213・268・325・527）は行を足した。直すのは `db/seeds/master_traits.rb`（特徴の定義「代打」）と `db/import/player_card_traits.csv` で、DB の移行は無い。

順番は ① 直前ダンプ → ② コードを入れる → ③ `master_traits.rb` → ④ `DRY_RUN=1` の `import:card_data` → ⑤ 本取り込み。**③ を飛ばすと定義「代打」が引けず、特徴の段の終わりに `Unresolved traits (17): 代打` とだけ出る**（定義の引けない行には `WARN` の行が出ないので、出力を `WARN` で探すと見落とす）。取り込みは語彙の引けない行があるカードの子の行を消さないので、古い行が残ったまま 13 枚に条件なしの特徴が足され、child_added 13・child_removed 0 になる。

```bash
# ③ 特徴の定義を足す（何度流しても同じ）
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T rails bundle exec rails runner 'load Rails.root.join("db/seeds/master_traits.rb")' < /dev/null

# ④ dry-run。特徴（tier=trait）の期待値は child_added 30 件・child_removed 13 件
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e DRY_RUN=1 -e REPORT_PATH=/tmp/import_pinch_dry.csv rails bundle exec rake import:card_data < /dev/null

# 明細はコンテナの中にだけできる（標準出力は件数だけ）。取り出す
docker compose -f docker-compose.prod.yml --env-file .env.production \
  cp rails:/tmp/import_pinch_dry.csv ./import_pinch_dry.csv

# ⑤ 本取り込み（もう一度 DRY_RUN=1 で流すと child_added=0・child_removed=0 になる）
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e REPORT_PATH=/tmp/import_pinch.csv rails bundle exec rake import:card_data < /dev/null
```

取り込みはカードの項目と子の行を CSV にそろえる。④ の明細に上の 43 件（13 枚の削除と 17 枚ぶんの追加 30 件）のほかの差が出たら、本番の画面で直した内容が戻る恐れがあるので、止めて中身を見る（`matched` と `orphan_card` の行は差ではない）。子の行の `sort_order` だけの違い（守備などほかの列だけの違いも同じ）は明細に出ないまま上書きされる。

### 2-4. PM の在籍カードの付け替え（PM2026 → PM2027）

在籍中の所属のカードを、現行外の PM2026 から PM2027 の同じ Player・同じ種別・同じ variant のカードへ替える。カード・コスト seed の取り込みの後に流す。

```bash
# dry-run（既定。DB は変わらない）。OUT に明細 CSV
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e OUT=/tmp/swap_plan.csv rails bundle exec rake cards:swap_to_current < /dev/null

# 実行（戻し用 CSV が必須）。絞る時は TEAM_IDS=1,2 / MEMBERSHIP_IDS=10,11
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e APPLY=1 -e OUT=/tmp/swap_plan.csv -e REVERT_OUT=/tmp/swap_revert.csv rails bundle exec rake cards:swap_to_current < /dev/null

# PM2027 の 12/10 版（cmd_2007）: 智夜の旧版（440）の在籍を新版（577）へ替える。同じセットの中の差し替えなので card_seq の対で指定する
# （558:  のように新を空にした対は替えず、在籍の一覧だけを出す）。dry-run が既定、実行は APPLY=1 OUT=… REVERT_OUT=… を足す
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e REPLACE=440:577,558: -e OUT=/tmp/swap_replace_plan.csv rails bundle exec rake cards:swap_to_current < /dev/null

# 戻す（dry-run が既定、APPLY=1 で実行）
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e REVERT_CSV=/tmp/swap_revert.csv -e APPLY=1 rails bundle exec rake cards:revert_card_swap < /dev/null
```

付け替えは画面の保存と同じ経路（TeamMembershipWriter）で、各チームのシーズンの現在日に contract の変更記録を足す。検査で止まった所属は理由つきで一覧に出して飛ばす。`/tmp/swap_*.csv` はコンテナの中なので、実行後に `docker compose cp` で取り出す。

### 2-5. THBIG2026 の取り込みと在籍の付け替え（2025THBIG → THBIG2026。cmd_2009）

コスト会議（2026-12-19）の裏で入れる。順番は PM2027 と同じ（**反映の前に 2-3b の 1〜5 でカード画像を作っておく**）: ① 直前ダンプ → ② コードを入れて `db:migrate` → ③ `master_traits.rb` → ④ カード取り込み（`import:card_data`。`config/card_set_definitions.yml` により THBIG2026 が現行・2025THBIG が現行外になる）→ ④' 2-3b の 6 で画像を付け、件数がカード数と一致することを確かめる → ⑤ 付け替え。**⑤ は 2-6 の 4（二刀流選手の契約の切り替え）の後に流す**（先に流すと 2 枚持ちの通常契約を 2027 の時点へ書くことになり、保存の検査で止まる）。
THBIG2026 のカードはコストの行を持たない（選手ごとの既定の行を引く。コスト行の無いカードは 0 扱いで登録できる）。会議後のコスト更新はこれまでどおり。

```bash
# ⑤ 在籍の付け替え。dry-run が既定。BY_CONTRACT=1 で 2 枚持ちの 9 人の当て先を契約で決める（野手専念 → 野手カード、それ以外 → 投手カード）
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e FROM_SETS=2025THBIG -e TO_SETS=THBIG2026 -e BY_CONTRACT=1 -e OUT=/tmp/swap_t26_plan.csv rails bundle exec rake cards:swap_to_current < /dev/null
# 実行は -e APPLY=1 -e REVERT_OUT=/tmp/swap_t26_revert.csv を足す。戻すのは cards:revert_card_swap（上と同じ）
```

契約（コスト区分）は変えない。契約の切り替えは各チームの次の試合で行う（cmd_2010）。明細 CSV の `selected_cost_type`・`target_card_type`・`target_rule` で当て先の理由が分かる。
dry-run の `rejected` は理由を見てから実行する。`THBIG2026` の取り込み後は、登録画面で選べるのは THBIG2026 のカードだけになる（2025THBIG は現行外）。

### 2-5b. バイオリズムの暦の表とカードの結果の記載（cmd_2020）

日程ごとの暦の表（旧日程 2016・新日程 2026 の 38 行）と、カードのバイオリズムの結果の記載（`player_cards.biorhythm_effect`）を入れる。画面への配線は別の段（この段では API・画面は変わらない）。
順番: ① 直前ダンプ → ② コードを入れて `db:migrate`（`biorhythms` に kind・calendar_year、`player_cards` に biorhythm_effect。既存の 16 行は kind・calendar_year を埋めるだけで消さない）→ ③ 暦の表の取り込み → ④ カード取り込み（隠岐奈の「ホームラン」の特徴の行が消え、14 枚に結果の記載が入る）→ ⑤ 旧マスタの行の整理。

```bash
# ③ 暦の表。dry-run が既定。APPLY=1 で書く。何度流しても同じ（2 回目は unchanged=38）
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T rails bundle exec rake import:biorhythm_calendars < /dev/null
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e APPLY=1 rails bundle exec rake import:biorhythm_calendars < /dev/null

# ④ カード取り込みは 2-5 の ④ と同じ（import:card_data）。matched_changed=14・child_removed=4 になるのが期待値

# ⑤ 暦の表に無い年の行（開発では 2025 年の旧マスタ 16 行）。本番の中身は開発と同じかを確かめていないので、先に dry-run の出力を残す。
#    DUMP_PATH にも消す前の行が書かれる。出力を取って確かめてから APPLY=1
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e DUMP_PATH=/tmp/biorhythms_legacy.csv rails bundle exec rake biorhythm:purge_legacy < /dev/null
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e DUMP_PATH=/tmp/biorhythms_legacy.csv -e APPLY=1 rails bundle exec rake biorhythm:purge_legacy < /dev/null
```

`/tmp/biorhythms_legacy.csv` はコンテナの中なので、`docker compose cp` で取り出して残す。`db:seed` を流しても、新規の環境では暦の表（2016・2026）が入るだけで 2025 年の行は作られない。
暦の表の出どころと作り直し方は `thbigmatome/db/import/biorhythm/README.md`。

### 2-6. 2027 の契約の切り替え（コスト会議の裏）

通常契約を契約として選べない時点（日程の行の rules_year が 2027）を今のチームの次の試合から始め、二刀流選手の契約を二刀流契約へ切り替える。設計は `context/thbig-dugout-2027-contract-switch-design.md` §6。次の順に流す。順を替えない。

| 順 | 中身 | 理由 |
|---|---|---|
| 1 | THBIG2026 の取り込み | 9 人が投手と野手の両方のカードを持つ選手になる |
| 2 | 新しいコスト表（seed） | 二刀流コストが入らないと、4 が書けない（空の行は書かず一覧に出す）。全員の通常コストの列は残す（2026 までの時点と、有効でないチームの通常契約が読む） |
| 3 | `contract:stamp_rules_year`（日程の行の印） | 以後の検査と呼び名の境。各チームの現在日以降の行（null のものだけ）へ 2027 の印を付ける。DH 常時あり・オープナー +1 も同じ日から当たる |
| 4 | `contract:switch_two_way`（二刀流選手の契約） | 5 の前に済ませる |
| 5 | カードの付け替え 2025THBIG → THBIG2026（2-5 の ⑤、`BY_CONTRACT=1`） | 付け替えは契約を今の値のまま書く。4 より先に流すと、2 枚持ちの通常契約を 2027 の時点へ書くことになり、保存の検査で止まる |

どれも dry-run が既定（同じ経路を流して巻き戻す。DB は変わらない）。`APPLY=1` には戻し用 CSV（`REVERT_OUT`）が必須。

```bash
# 3. 日程の行の印。dry-run → 実行（戻し用 CSV 必須）。絞る時は TEAM_IDS=1,2 / DATE=YYYY-MM-DD
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e OUT=/tmp/stamp_plan.csv rails bundle exec rake contract:stamp_rules_year < /dev/null
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e APPLY=1 -e REVERT_OUT=/tmp/stamp_revert.csv rails bundle exec rake contract:stamp_rules_year < /dev/null
# 戻す（REVERT_CSV。dry-run が既定、APPLY=1 で実行）
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e REVERT_CSV=/tmp/stamp_revert.csv -e APPLY=1 rails bundle exec rake contract:revert_rules_year_stamp < /dev/null

# 4. 二刀流選手の契約。dry-run → 実行（戻し用 CSV 必須）。絞る時は TEAM_IDS=1,2 / MEMBERSHIP_IDS=10,11 / DATE=YYYY-MM-DD
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e OUT=/tmp/two_way_plan.csv rails bundle exec rake contract:switch_two_way < /dev/null
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e APPLY=1 -e OUT=/tmp/two_way_plan.csv -e REVERT_OUT=/tmp/two_way_revert.csv rails bundle exec rake contract:switch_two_way < /dev/null
# 戻す
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec -T -e REVERT_CSV=/tmp/two_way_revert.csv -e APPLY=1 rails bundle exec rake contract:revert_two_way < /dev/null
```

- 3 は各チームの現在日（次の試合日）以降の行だけに印を付ける。現在日より前の行・印以外の列（`designated_hitter_enabled` など）には触れない。会議の最中に結果を入れたチームは現在日が 1 試合先へ進むので、`DATE` でチームごとに指定できる
- 4 の対象は、天弓 千亦・涼宮 ハルヒ（PM 以外のカードで登録している行）の二刀流以外の契約と、投手・野手の 2 枚持ちの通常契約（THBIG2026 で新たに二刀流になった 古明地 さとり・聖 白蓮・宮出口 瑞霊・玉造 魅須丸・庭渡 久侘歌 に加え、2025 から両方を持っていた 霧雨 魔理沙・比那名居 天子・飯綱丸 龍も。Operator 2026-12-11）。専念契約（投手専念・野手専念）と救援契約は今のまま残し、監督が最初の試合で選ぶ。二刀流コストが空の行は `two_way_cost_missing` で一覧に出して書かない。カードは今のまま（付け替えは 5）
- 画面に出る呼び名は、2027 の時点で 投手契約・野手契約・中継ぎ契約・二刀流契約。カードが 1 種類の選手の通常契約は値を変えず、呼び名だけ投手契約・野手契約になる。ハチナイの二刀流選手の呼び名・選べる契約は今のまま
- `/tmp/*.csv` はコンテナの中なので、実行後に `docker compose cp` で取り出す

---

## 3. アップデート手順

既にデプロイ済みの環境を更新する場合:

```bash
cd ~/projects

# コード取得
git -C thbigmatome pull origin main
git -C thbigmatome-front pull origin main

# リビルド・再起動
docker compose -f docker-compose.prod.yml --env-file .env.production build
docker compose -f docker-compose.prod.yml --env-file .env.production up -d

# マイグレーション（必要な場合）
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec rails bundle exec rails db:migrate RAILS_ENV=production
```

---

### 3-1. cmd_2025 の反映（マスタの権限・ログインの回数制限・HTTPS の強制）

変わるもの:

- マスタ 7 つ（選手・コスト・コスト割り当て・日程・日程詳細・バイオリズム・選手カード）の書き込みがコミッショナー限定になる。読み取りは全ユーザー
- ログインは同じ IP から 3 分に 10 回まで。超えると 429（回数は Rails.cache = 本番は solid_cache の DB に持つ）
- パスワードは作成・変更・リセットの時だけ 8 文字以上が必要。既存ユーザーのログインは止まらない
- nginx: `/rails/active_storage/` は GET・HEAD 以外を拒否。`/up` と `/rails/active_storage/` に `X-Forwarded-Proto` を渡す。443 に `Strict-Transport-Security`
- compose: `RAILS_FORCE_SSL`・`RAILS_ASSUME_SSL` を `true`。`INTERNAL_API_KEY` は渡さない（内部 API は 503）

手順（反映は Operator の指示を受けてから）:

```bash
cd ~/projects
git -C thbigmatome pull origin main
git -C thbigmatome-front pull origin main
git pull origin main            # docker-compose.prod.yml を含むリポジトリ
# 本番の .env.production の INITIAL_PASSWORD が 8 文字未満なら、先に 8 文字以上へ直す（新規ユーザーの作成が検証で落ちる）
docker compose -f docker-compose.prod.yml --env-file .env.production build
docker compose -f docker-compose.prod.yml --env-file .env.production up -d
```

反映後に本番で見ること:

1. 初期パスワードのままのアカウントが無いこと。一致した id だけ出す（値は出さない）。出た id はパスワードを変えさせる
   ```bash
   docker compose -f docker-compose.prod.yml --env-file .env.production \
     exec rails bundle exec rails runner \
     "User.find_each { |u| puts u.id if u.authenticate(ENV['INITIAL_PASSWORD']) }"
   ```
2. ログイン応答の `Set-Cookie` に `Secure` が付くこと（`curl -si -X POST -H 'Content-Type: application/json' -d '{}' https://<公開ドメイン>/api/v1/auth/login | grep -i set-cookie`。ユーザー名・パスワードは入れない）
3. カード画像とヘルスチェックがリダイレクトを繰り返さないこと（`curl -sI https://<公開ドメイン>/up` が 200。画像は画面で 1 枚開く、または `curl -sIL` で `Location` が 2 回以上続かないことを見る）
4. `POST https://<公開ドメイン>/rails/active_storage/direct_uploads` が 403 で拒否されること（本文は送らない。通ってしまうと blob が作られるので、送る前にこの設定が反映済みかを `nginx -T` などで確かめる）
5. 応答に `Strict-Transport-Security` があること（`curl -sI https://<公開ドメイン>/` の出力）
6. ログインの回数制限が数える IP がクライアントの IP であること。反映後に別の端末か回線（携帯回線など）から 1 回ログインを試み、rails の本番ログの該当リクエストの IP を見る
   ```bash
   docker compose -f docker-compose.prod.yml --env-file .env.production logs --tail=50 rails | grep "auth/login"
   ```
   `Started POST "/api/v1/auth/login" for <IP> at ...` の `<IP>` が docker 内部の IP（172.x・10.x・192.168.x など）ではなく、試した端末の IP になっていること。内部 IP のままだと、全員で 10 回を共有して 3 分に 11 回目から誰もログインできなくなる恐れがある。その場合はすぐ次の「戻す時」の rate_limit の行を戻す

回数制限だけ戻す時: `thbigmatome/app/controllers/api/v1/auth_controller.rb` の `rate_limit to: 10, ...`（`with:` を含む 2 行）を削除して rails を build し直し、`up -d` する（`docker compose -f docker-compose.prod.yml --env-file .env.production up -d --build rails`）。

戻す時（HTTPS の強制）: `docker-compose.prod.yml` の `RAILS_FORCE_SSL`・`RAILS_ASSUME_SSL` を `"false"` に戻して `up -d`。nginx の設定は frontend のイメージに入っているので、直したら frontend を build し直す。

---

## 4. Active Storage ボリューム

Active Storageのファイルは `rails_storage` ボリュームに永続化されます。
**コンテナ再ビルド時もデータは保持されます。**

ボリュームの確認:
```bash
docker volume ls | grep rails_storage
```

---

## 5. Nginx SSL設定

フロントエンドコンテナ内のNginxがSSL終端を行います。

- 証明書パス: `/etc/letsencrypt/live/dugout.thbig.fun/`
- docker-compose.prod.ymlで `/etc/letsencrypt` を読み取り専用マウント
- 証明書自動更新: certbot cron（`docs/deploy-guide.md` セクション3-3参照）

---

## 6. 動作確認

```bash
# コンテナ状態確認
docker compose -f docker-compose.prod.yml --env-file .env.production ps

# ヘルスチェック
curl http://localhost/up

# カード画像確認
docker compose -f docker-compose.prod.yml --env-file .env.production \
  exec rails bundle exec rails runner \
  "puts \"Attachments: #{ActiveStorage::Attachment.count}\""
```

ブラウザで `https://dugout.thbig.fun` にアクセスし、ログイン画面が表示されることを確認。

---

## 7. 運用

### 定期再起動（OOM対策）

```cron
# 毎週日曜 4:00 に Rails コンテナを再起動
0 4 * * 0 cd /home/deploy/projects && docker compose -f docker-compose.prod.yml --env-file .env.production restart rails
```

### ログ確認

```bash
docker compose -f docker-compose.prod.yml --env-file .env.production logs -f rails
```

### トラブルシューティング

詳細は `docs/deploy-guide.md` セクション7を参照。
