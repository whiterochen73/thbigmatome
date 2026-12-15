# バイオリズムの暦の表

二十四節気・土用の期間を日程ごとに持つ表（`biorhythms`）の取り込み元（cmd_2020。設計書 `context/thbig-dugout-biorhythm-display-design.md` §5.1）。

- `biorhythm_calendars.csv` … 取り込み rake `import:biorhythm_calendars`（と `db/seeds.rb`）の入力。2016（旧のペナント日程表の日付）と 2026（新日程表の日付）の 38 行
- 手で行を書かない。`scripts/generate_biorhythm_calendars.rb` が出どころから作る

| 暦 | 出どころ | basis 列 |
|---|---|---|
| 2016（旧日程） | 試合ルールのマクロの応答「設定【M月D日】季節【節気：…】」。IRC ログから節気ごとの最初の日を取る | `macro_observed`（観測した）・`macro_filled`（観測できず埋めた。未確認） |
| 2026（新日程） | 配布の xls（2026 日程）の「バイオリズム」シートの開始日・最終日。名前は「春の土用・夏の土用・秋の土用」に揃える（xls の「冬土用」は秋の土用）。雨季の行は使わない | `xls` |

旧日程の埋め方: 節気の最終日は次の節気の初日の前日。土用の最終日は立夏・立秋・立冬の前日。マクロで観測できなかった行（春分の初日・寒露・霜降・立冬・秋の土用・夏の土用の最終日）は、新日程の xls と同じ日付で埋めた。

## 作り直し

```bash
# xls を CSV にする（Windows の LibreOffice。全シートが <入力名>-<シート名>.csv で出る）
soffice.exe --headless --convert-to 'csv:Text - txt - csv (StarCalc):44,34,76,1,,0,false,true,false,false,false,-1' --outdir <出力先> <xls>
cd thbigmatome
XLS_BIO_CSV=<出力先>/<入力名>-バイオリズム.csv XLS_SCHEDULE_CSV=<出力先>/<入力名>-日程表.csv IRC_LOG_DIR=<IRC ログのフォルダ> \
  ruby scripts/generate_biorhythm_calendars.rb          # CSV 3 本を書く
  ruby scripts/generate_biorhythm_calendars.rb --check  # 書かず、今の CSV と一致するかだけ見る
```

書かれる 3 本: この CSV と、spec が使う `spec/fixtures/files/biorhythm/xls_2026_schedule_sekki.csv`（xls の日程表の節気列）・`macro_observed_days.csv`（マクロが実際に出した月日と季節名）。

## 取り込み

```bash
bundle exec rake import:biorhythm_calendars            # 試運転
APPLY=1 bundle exec rake import:biorhythm_calendars    # 書く（冪等）
bundle exec rake biorhythm:purge_legacy                # 暦の表に無い年の行（2025 年の旧マスタ）を一覧。APPLY=1 で消す。DUMP_PATH=<file> で消す前の行を残す
```
