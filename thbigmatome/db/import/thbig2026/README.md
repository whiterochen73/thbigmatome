# THBIG2026 の構造化データ

東方BIG野球の年度版カード「THBIG2026」（171 枚・19 ページ × 9）を、2025THBIG と並べて取り込むための入力（cmd_2009 / subtask_2009b）。
`THBIG2026.pdf`（WPS Spreadsheets 書き出し・文字層あり）の語の座標から作った。PDF 自体は repo に置いていない。

CSV 行は `scripts/generate_thbig2026_cards.rb` がこのディレクトリと現行の 2025THBIG の CSV 行から作り、`db/import/*.csv` の末尾に足す（card_seq 596〜766、出典 `THBIG2026`）。手で行を書かない。

```
cd thbigmatome
ruby scripts/generate_thbig2026_cards.rb            # 596 以降を作り直して 5 本の CSV の末尾に書く（何度流しても同じ）
ruby scripts/generate_thbig2026_cards.rb --report   # 書かずに、PDF から取り直して旧と変わった項目・訂正・語彙に無い記述を一覧する
```

## ファイル

| ファイル | 中身 |
|---|---|
| `thbig2026_cards.json` | 171 枚の構造化データ（PDF 上の位置の順。`card_seq` = 596 + 位置）。ページ・位置・背番号・名前（CSV の表記）・位置名・打撃表（投手カードは 20×4 と投球表 20、野手カードは 20×5）・走力・バント・盗塁・守備・けが・疲労 P・特徴行・`old_seq`（2025THBIG の対応する行）・`mode`・`rebuild` |

## 作り方の要点

- `mode: copy`（158 枚）: 2025THBIG の同じ選手の行と子表（守備・特徴・能力・専属捕手）を写し、card_seq と出典だけ変える。PDF から取り直して上書きするのは打撃表・投球表・走力・バント・盗塁・けが・疲労 P・バイオリズムの日付・利き手。読み直しで直した特徴・条件・けがの文を失わないため（2025THBIG の PDF との差は `context/thbig-2026thbig-diff.md`）
- `rebuild`: 特徴・能力が変わった枚数だけ PDF の行から作り直す。`traits` = 少名 針妙丸（「野:対右」「投:対左」は role つきの trait 行、「【打ち出の小槌】先発出場時のみ試合出場可能」は語彙に無いので生テキスト）。`abilities` = 野手カードができた 5 人（さとり・白蓮・瑞霊・魅須丸・久侘歌）の投手カード（「代打可」が消え、魅須丸は「牽制○」が付く。2025 の PDF との差の調査では漏れていた）
- `mode: build`（13 枚）: 2 枚持ち 9 人のうち、旧に無かった野手カード 9 枚と、旧で 1 枚に両方を持っていた 4 人（魔理沙・千亦・天子・飯綱丸）の投手カード。`Pm2027::Builder` で PDF の行から作る
- 2 枚持ち 9 人: 同じ背番号・名前で card_type が pitcher と batter の 2 行（variant 空・IRC マクロは背番号のまま）。ハチナイの二刀流と同じ形。二刀流の印（`[二刀流選手]`）は列に持たない。同じ選手が投手カードと野手カードを持つことで `Player#pitcher_fielder_pair?` が拾う。`is_dual_wielder` は使わない（リリーフ契約の判定に使われる）
- 野手カードの position は PDF の印字のまま（8 枚は「投手」）。取り込みは position を使わない
- 誤植の訂正（Operator 2026-12-11）: 古明地 さとりのけがは投手・野手とも 4（PDF は投手 4・野手 5）。聖 白蓮は PDF が投手・野手とも 5 でそのまま。生成器の `CORRECTIONS` に出典つきで書いてある
- 誤植の訂正（Operator 2026-12-15）: メルラン・プリズムリバー（12・651）の疲労 P は先発 5（取り込みに使った 12/11 版 PDF は 6。12/12 版 PDF `THBIG2026 (4).pdf` は 5・2025THBIG も 5）。生成器の `CORRECTIONS` に出典つきで書いてある
- PDF にけがの数字が無い 渡里 ニナ（「けが100日」のみ）は旧の 0 のまま
- 新カードのコストは入れていない。コストは選手単位（`cost_players` の `player_card_id` が空の行）で、新カードは選手の既定の行を引く
- 586・590（PM2027 12/10 版）の「野:対左 / 投:対右」と「(代打)」も同じ規約に直した（二刀流の 2 特徴は role）。「(代打)」は条件ではなく特徴「代打」の行で持ち、組の特徴は条件なし（AMB-61。cmd_3048）。`scripts/generate_pm2027_1210_cards.rb` が書く（577〜595 だけを作り直し、596 以降は触らない）
- 画像は未対応（`import:card_images` の対応表に THBIG2026 が無い）
- 在籍の付け替え: `FROM_SETS=2025THBIG TO_SETS=THBIG2026 BY_CONTRACT=1 bin/rails cards:swap_to_current`（dry-run 既定）。DEPLOY.md §2-5
