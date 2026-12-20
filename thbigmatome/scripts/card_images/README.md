# カード画像の切り出しと照合

PDF（`THBIG2026.pdf`・`PM2027.pdf` のようなカード表）から 1 枚ずつの PNG を作り、`import:card_images` で付けるまでの道具。年度更新で新しいカードセット・新しい版を入れる時に使う（手順の位置づけは `DEPLOY.md` の「年度更新でのカード画像」）。

必要なもの: `pdftoppm` `pdfinfo` `pdftotext`（poppler-utils）、Python 3 と Pillow・numpy。座標は 600dpi の画素。1 ページ 3×3 の 9 枚。

## 手順

1. 枠を測る（新しい版だけ。既にある版は `--preset thbig2026` / `--preset pm2027` でよい）
   `python3 cut_cards.py --probe 入力.pdf` → 縦の線の x（等間隔の 4 本）と各カード行の上端の y が出る。`grid.py` の `PRESETS` へ足すか、`--x0 --card-w --tops --card-h` で直接渡す。
2. 切る: `python3 cut_cards.py 入力.pdf 出力先 --preset pm2027` → `出力先/trimmed/p{ページ}_c{位置}.png`
3. 並びの照合: `python3 match_cards.py 入力.pdf db/import/player_cards.csv PM2027 --preset pm2027 --cut-dir 出力先`
   PDF の各カードの背番号・名前・付記を CSV の行に突き合わせ、「PDF の並び = card_seq の並び」かを出す。
   - 「はい」なら `出力先` をそのまま使う（`rake` は `先頭 card_seq + (ページ-1)*9 + (位置-1)` で結ぶ）。
   - 「いいえ」なら（2026-12 の PM2027 12/10 版は追加分が PDF の途中にあり、CSV では末尾だった）`--slot-dir 付け直し先` を付けて再実行する。画像が card_seq の位置のファイル名で `付け直し先/trimmed/` に写る。`manifest.csv` に PDF の位置と名前。
   - 出力の「2 回目で当てた」行・「CSV に当たらない PDF のカード」・「PDF に無い CSV の行」は、人が見て決める（重複して載っているカードは片方を使う。旧版にしか無い行は旧版の画像を手で足す）。
4. 目で照合: `python3 make_sheet.py 画像のあるディレクトリ player_cards.csv PM2027 接頭辞` → 名前欄の帯に CSV の名前を書いた画像ができる。先頭・末尾・各ページ 1 枚は必ず見る。2 枚持ち・同名のカード（`(2)` `(3)` の付く行）は全部見る。食い違いがあれば止める。
5. `lib/tasks/import_card_images.rake` の `card_set_defs` に出典（`card_source`）を足し、`import:card_images` で付けて、カードセットごとの画像つきカード数が CSV の行数と一致し、2 回目の `Attached` が 0 であることを確かめる。

出力先・PDF・付け直し先は **git の外**（`tmp/` など）に置く。画像と PDF はリポジトリに入れない。
