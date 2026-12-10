require "rails_helper"

# Test Basis: cmd_2006 subtask_2006b。設計 context/thbig-dugout-stadium-selection-design.md §4（既存行のバックフィル）と、
# 本体の追加（了承済み）: game_log にマクロの「球場【…】」の出力があれば、それを対応表より先に使う。
# 判定の順: log → table（名前・略称・球団名）→ inferred（都市名など）→ skipped（どの一覧にも無い値は埋めない）
RSpec.describe GameStadiumBackfill do
  let(:season) { create(:season) }

  def schedule(stadium: nil, log: nil, **attrs)
    create(:season_schedule, season: season, stadium: stadium, game_log: log, **attrs)
  end

  def macro(name, tail: "1112：ＨＲ９ 1314：ＨＲ８")
    "22:00 (sian) (someone) 球場【#{name} #{tail}】"
  end

  def run = described_class.new.call
  def row_of(record) = run.rows.find { |r| r.id == record.id }

  describe "対応表（table / inferred / skipped）" do
    it "名前・略称・球団名は table、都市名は inferred" do
      a = schedule(stadium: "甲子園")
      b = schedule(stadium: "東京")
      expect(row_of(a)).to have_attributes(source: "table", stadium_code: "koshien", local_stadium_name: nil)
      expect(row_of(b)).to have_attributes(source: "inferred", stadium_code: "tokyo_dome")
    end

    it "広島はマツダ・市民は広島市民球場・神戸はほっともっと神戸（推定）" do
      expect(row_of(schedule(stadium: "広島"))).to have_attributes(source: "inferred", stadium_code: "mazda")
      expect(row_of(schedule(stadium: "市民"))).to have_attributes(source: "inferred", stadium_code: "hiroshima_shimin")
      expect(row_of(schedule(stadium: "神戸"))).to have_attributes(source: "inferred", stadium_code: "kobe")
    end

    it "北海道・埼玉は埋めない（skipped / unknown）" do
      %w[北海道 埼玉].each do |text|
        expect(row_of(schedule(stadium: text))).to have_attributes(source: "skipped", stadium_code: nil, note: "unknown")
      end
    end

    it "どの一覧にも無い値は地方球場にしない（skipped）" do
      expect(row_of(schedule(stadium: "水戸市民球場"))).to have_attributes(source: "skipped", stadium_code: nil, local_stadium_name: nil)
    end

    it "地方球場: 「地方球場（長崎）」は名前つき、「地方」は名前なし、名前だけの既知の地方球場も local" do
      expect(row_of(schedule(stadium: "地方球場（長崎）"))).to have_attributes(source: "table", stadium_code: "local", local_stadium_name: "長崎")
      expect(row_of(schedule(stadium: "地方"))).to have_attributes(stadium_code: "local", local_stadium_name: nil)
      expect(row_of(schedule(stadium: "牛久"))).to have_attributes(stadium_code: "local", local_stadium_name: "牛久")
    end

    it "末尾の日付の付記と前後の空白（全角も）を落として判定する" do
      expect(row_of(schedule(stadium: "　横浜 （2026/10/17 @1）"))).to have_attributes(stadium_code: "yokohama")
    end

    it "空文字は skipped（blank）。stadium が nil でログも無い行は対象に入らない" do
      blank = schedule(stadium: "")
      none = schedule(stadium: nil)
      expect(row_of(blank)).to have_attributes(source: "skipped", note: "blank")
      expect(run.rows.map(&:id)).not_to include(none.id)
    end
  end

  describe "ログ（log）" do
    it "ログの球場が対応表に勝つ（元の文字列と食い違うと conflict）" do
      r = schedule(stadium: "神宮", log: macro("京セラドーム大阪"))
      expect(row_of(r)).to have_attributes(source: "log", stadium_code: "osaka_dome", log_code: "osaka_dome", table_code: "jingu", conflict: true)
    end

    it "ログと対応表が一致すれば conflict ではない（source は log のまま）" do
      r = schedule(stadium: "甲子園", log: macro("阪神甲子園球場(天然芝)", tail: "1112：左打:Ｆ９ａ(R2、R3が1進塁) 右打:ＨＲ７ 1314：Ｆ８ａ(R2、R3が1進塁)"))
      expect(row_of(r)).to have_attributes(source: "log", stadium_code: "koshien", conflict: false)
    end

    it "元の文字列が未知・空でも、ログから決まる" do
      expect(row_of(schedule(stadium: "どこか", log: macro("幻想郷スタジアム(天然芝)")))).to have_attributes(source: "log", stadium_code: "gensokyo", conflict: false)
      expect(row_of(schedule(stadium: nil, log: macro("横浜スタジアム(人工芝)")))).to have_attributes(source: "log", stadium_code: "yokohama")
      expect(row_of(schedule(stadium: "", log: macro("京セラドーム大阪")))).to have_attributes(source: "log", stadium_code: "osaka_dome")
    end

    it "全角括弧の旧名つき・半角スペースつきのマクロの名前も引ける（17 件すべて）" do
      GameStadium.all.reject(&:local?).each do |s|
        expect(row_of(schedule(log: macro("#{s.name}(天然芝)")))).to have_attributes(source: "log", stadium_code: s.code), s.name
      end
    end

    it "地方球場: 次の「球場【名前】」が地方球場名（ログの表記のまま）" do
      log = [ macro("地方球場(天然芝)", tail: "1112：ＨＲ９ 1314：ＨＲ８ ※「地方球場ルーレット」で球場が選べます 屋外球場となります"),
              "22:01 (sian) (someone) 球場【平和リース球場（鹿児島県立鴨池野球場）】" ].join("\n")
      expect(row_of(schedule(stadium: "鹿児島", log: log))).to have_attributes(
        source: "log", stadium_code: "local", local_stadium_name: "平和リース球場（鹿児島県立鴨池野球場）", conflict: false
      )
    end

    it "地方球場名の「※」の注記は名前に含めない。ルーレットが NPB の球場を引いても地方球場名として読む" do
      log = [ macro("地方球場(天然芝)"), "球場【那覇市営奥武山野球場(沖縄セルラースタジアム那覇) ※選ばれた場合は19時開始とする】" ].join("\n")
      expect(row_of(schedule(log: log))).to have_attributes(stadium_code: "local", local_stadium_name: "那覇市営奥武山野球場(沖縄セルラースタジアム那覇)")
      log = [ macro("地方球場(天然芝)"), "球場【東京ドーム】" ].join("\n")
      expect(row_of(schedule(log: log))).to have_attributes(stadium_code: "local", local_stadium_name: "東京ドーム")
    end

    it "地方球場のマクロだけで名前が出ていなければ、対応表の名前を使う。それも無ければ名前なし" do
      log = macro("地方球場(天然芝)")
      expect(row_of(schedule(stadium: "地方球場（牛久）", log: log))).to have_attributes(stadium_code: "local", local_stadium_name: "牛久", source: "log")
      expect(row_of(schedule(stadium: "どこか", log: log))).to have_attributes(stadium_code: "local", local_stadium_name: nil, source: "log")
    end

    it "ログの球場が地方球場でない時、対応表の地方球場名は入れない" do
      expect(row_of(schedule(stadium: "牛久", log: macro("横浜スタジアム(人工芝)")))).to have_attributes(
        stadium_code: "yokohama", local_stadium_name: nil, conflict: true
      )
    end

    it "同じログに別の球場が並ぶ時、対応表が引いた球場がその中にあれば採る。無ければログでは決めず対応表へ" do
      log = [ macro("みずほPayPayドーム福岡（福岡ドーム）"), macro("千葉マリンスタジアム（ZOZOマリンスタジアム）(人工芝)"), macro("明治神宮野球場(人工芝)") ].join("\n")
      expect(row_of(schedule(stadium: "千葉", log: log))).to have_attributes(source: "log", stadium_code: "chiba_marine", conflict: false)
      other = row_of(schedule(stadium: "札幌", log: log))
      expect(other).to have_attributes(source: "inferred", stadium_code: "sapporo_dome", note: "log_ambiguous")
      expect(row_of(schedule(stadium: nil, log: log))).to have_attributes(source: "skipped", stadium_code: nil, note: "log_ambiguous")
    end

    it "ログに球場の出力が無い行・解釈できない出力は対応表へ（地方球場の直後でない未知の名前は無視）" do
      expect(row_of(schedule(stadium: "甲子園", log: "ただのログ"))).to have_attributes(source: "table", log_code: nil)
      expect(row_of(schedule(stadium: "甲子園", log: "球場【未知の球場】"))).to have_attributes(source: "table", stadium_code: "koshien")
    end
  end

  describe "stadiums_in_log" do
    it "球場の出力を順に [コード, 地方球場名] で返す" do
      log = [ macro("京セラドーム大阪"), macro("地方球場(天然芝)"), "球場【牛久運動公園野球場】" ].join("\n")
      expect(described_class.stadiums_in_log(log)).to eq([ [ "osaka_dome", nil ], [ "local", "牛久運動公園野球場" ] ])
      expect(described_class.stadiums_in_log(nil)).to eq([])
    end
  end

  describe "apply!" do
    it "stadium_code が空の行にだけ書き、skipped は書かない。stadium（元の文字列）と updated_at は変わらない" do
      fill = schedule(stadium: "甲子園")
      loc = schedule(stadium: "地方球場（長崎）")
      skip = schedule(stadium: "北海道")
      fill.update_columns(updated_at: Time.zone.parse("2026-05-01 10:00"))
      loc.update_columns(updated_at: Time.zone.parse("2026-05-02 10:00"))
      before = [ fill, loc, skip ].map { |r| r.reload.updated_at }

      backfill = run
      expect(backfill.apply!).to eq(2)

      expect(fill.reload).to have_attributes(stadium_code: "koshien", local_stadium_name: nil, stadium: "甲子園")
      expect(loc.reload).to have_attributes(stadium_code: "local", local_stadium_name: "長崎", stadium: "地方球場（長崎）")
      expect(skip.reload).to have_attributes(stadium_code: nil, stadium: "北海道")
      expect([ fill, loc, skip ].map(&:updated_at)).to eq(before)
    end

    it "何度流しても同じ結果。2 回目は書く行が 0" do
      schedule(stadium: "甲子園")
      schedule(stadium: "北海道")
      schedule(stadium: "地方", log: macro("地方球場(天然芝)"))
      run.apply!
      snapshot = SeasonSchedule.order(:id).pluck(:id, :stadium_code, :local_stadium_name)

      again = run
      expect(again.fills).to be_empty
      expect(again.apply!).to eq(0)
      expect(SeasonSchedule.order(:id).pluck(:id, :stadium_code, :local_stadium_name)).to eq(snapshot)
    end

    it "stadium_code が入っている行には触らない（手で選んだ値を上書きしない）" do
      chosen = schedule(stadium: "神宮", log: macro("京セラドーム大阪"))
      chosen.update_columns(stadium_code: "gensokyo")
      expect(run.rows.map(&:id)).not_to include(chosen.id)
      run.apply!
      expect(chosen.reload.stadium_code).to eq("gensokyo")
    end

    it "DRY-RUN（call だけ）は DB を書かない" do
      r = schedule(stadium: "甲子園")
      run
      expect(r.reload.stadium_code).to be_nil
    end

    it "検証を通さずに書く（コールバックの副作用なし）。他の列は変わらない" do
      r = schedule(stadium: "甲子園", score: 3, opponent_score: 1)
      expect { run.apply! }.not_to(change { r.reload.attributes.except("stadium_code", "local_stadium_name") })
    end
  end

  describe "summary" do
    it "区分ごとの件数と conflict の件数" do
      schedule(stadium: "甲子園")
      schedule(stadium: "東京")
      schedule(stadium: "神宮", log: macro("京セラドーム大阪"))
      schedule(stadium: "北海道")
      expect(run.summary).to eq(log: 1, table: 1, inferred: 1, skipped: 1, conflict: 1)
    end

    it "TEAM_ID で絞れる" do
      other = create(:season)
      mine = schedule(stadium: "甲子園")
      create(:season_schedule, season: other, stadium: "神宮")
      expect(described_class.new(team_id: season.team_id).call.rows.map(&:id)).to eq([ mine.id ])
    end
  end
end
