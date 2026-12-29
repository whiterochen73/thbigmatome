# 配る側（cost-tool のコンテナ・合言葉・公開）

コスト検索・チーム編成ツールを `https://thbig.fun/cost/` で配る部分。画面は `cost-tool/app/`、カードとコストは Dugout の `rake cost_tool:export` が作る。

| 場所 | 中身 |
|---|---|
| `compose.yml`・`nginx/`・`gate/` | サーバーの `~/cost-tool/` に入る。nginx が合言葉を確かめてファイルを返す |
| `bin/set-word.sh` | 合言葉を変える（手元で打つ） |
| `bin/publish.sh` | 公開（サーバーで打つ） |
| `test/` | `bash cost-tool/server/test/run.sh`。合言葉の画面のブラウザの試験は、画面側のファイルと `cost-tool` の `yarn install` の後に `python3 cost-tool/server/test/run_browser.py` |

Dugout 側の変更は `thbigmatome-front/nginx.prod.conf`・`Dockerfile.prod`・`docker-compose.prod.yml`。置く場所の名前は `Dockerfile.prod` の `ARG COST_TOOL_PATH` だけに書く。

## 公開（Operator が打つ）

前提は、Dugout の次の版が反映されて、ネットワーク `cost_tool_edge` があること。

```bash
run() { ssh dugout-vps bash -s -- "$@" < cost-tool/server/bin/publish.sh; }

run setup cost-tool-v1.0.0        # 初回と、compose.yml・nginx/・gate/ を変えた時
run publish-app cost-tool-v1.0.0  # 画面を差し替える
run check                         # 書き出しを試して差を見る（公開中のものは変えない）
run publish                       # 書き出し → 点検 → 差し替え
run rollback data                 # データを 1 つ前に戻す
run rollback app                  # 画面を 1 つ前に戻す
```

`check` と `publish` はコスト無しの人数を前回と並べて出す。コスト無しになった選手がいる時は、最後に `!!! 注意:` の行でもう一度出す（止めはしない）。

`setup` が定義を戻せずに止まった時は、前の `compose.yml`・`nginx/`・`gate/` がメッセージに出る `~/cost-tool/setup-backup.*` に残る。

`publish` を打つのは、コストの改定、カードの追加、カードの能力や契約の裁定、コストに関わる Dugout の反映の時。

データの形の番号（`format`）を上げる時は、画面を先に差し替える。`publish` までの間、画面はデータを読めない。

```bash
ssh dugout-vps ALLOW_MISMATCH=1 bash -s -- publish-app cost-tool-v2.0.0 < cost-tool/server/bin/publish.sh
run publish
```

## 合言葉

```bash
bash cost-tool/server/bin/set-word.sh
```

画面に出ない形で 2 回入力する。サーバーへ送るのは SHA-256 だけ。全員が入れ直しになる。入れるまでは誰も入れない。関係の無い単語を 2 つ以上つなげる。

合言葉の画面の色・ボタン・フォーカスの枠は `cost-tool/app/app.css` と同じ値を `gate/gate.css` に持つ。画面側の色を変える時は両方を直す。

## やめる時

サーバーで `cd ~/cost-tool && docker compose stop`。Dugout はそのまま動く。

## nginx の設定で外してはいけない点

- `/enter` で `if` と `return` を使わない（回数の制限より先に実行される）
- `/enter` の `add_header Set-Cookie` に `always` を付けない（制限中の応答にも Cookie が載る）
- 全体の制限の鍵は固定の文字列にする
- Dugout の nginx で `X-Real-IP` を必ず渡す
- `location` に `add_header` を書く時は `headers.conf` を読み込む
