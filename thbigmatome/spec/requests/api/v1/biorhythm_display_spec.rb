require "rails_helper"

# Test Basis: context/thbig-dugout-biorhythm-display-design.md（承認 2026-12-15）§5.4 末尾「データの渡し方」・§6 段 2
#   INV-B03 判定の日付は自チームの season_schedules.date / INV-B04 カードの節気名と日の名前の一致 / INV-B05 表の範囲外は「節気なし」（欄を出さない）/
#   §5.4 該当選手がいない日は選手の欄を出さない・土用と重なる日は節気と土用を並べる / 裁定 AMB-38（結果の記載が無ければ野手 1 の球・投手 5 の球）/
#   裁定 AMB-39（リリーホワイトとリリーブラックは別カードのまま）/ §5.3 隠岐奈の効果は「ホームラン」の文言のまま
RSpec.describe "バイオリズムの表示用データ", type: :request do
  include_context "authenticated user"

  def bio(name, kind, year, from, to)
    Biorhythm.create!(name: name, kind: kind, calendar_year: year, start_date: Date.parse(from), end_date: Date.parse(to))
  end

  # 旧日程（2016 年の日付。マクロの表）と新日程（2026 年の日付。xls の表）。4/20 は旧が清明・新が穀雨
  before do
    bio("清明", "sekki", 2016, "2016-04-04", "2016-04-20")
    bio("穀雨", "sekki", 2016, "2016-04-21", "2016-05-04")
    bio("春の土用", "doyo", 2016, "2016-04-17", "2016-05-04")
    bio("清明", "sekki", 2026, "2026-04-05", "2026-04-19")
    bio("穀雨", "sekki", 2026, "2026-04-20", "2026-05-04")
    bio("春の土用", "doyo", 2026, "2026-04-17", "2026-05-04")
  end

  def card_member(team, name, period, type: "batter", effect: nil, first_since: nil)
    player = create(:player, name: name)
    card = create(:player_card, player: player, card_type: type, biorhythm_period: period, biorhythm_effect: effect)
    create(:team_membership, team: team, player: player, player_card: card, first_since: first_since)
  end

  # 契約変更・放出・途中加入（team_membership_changes）を持つ所属。changes は [[種別, 日付, カード], ...]。
  # 所属の「今のカード」は current_card。履歴の読み（その日のカード・その日の在籍）を確かめるための道具
  def history_member(team, name, current_card:, changes:, first: true)
    player = create(:player, name: name)
    tm = create(:team_membership, team: team, player: player, player_card: current_card)
    changes.each do |kind, date, card|
      create(:team_membership_change, team_membership: tm, season: season, kind: kind, effective_on: Date.parse(date), player_card: card)
    end
    create(:season_roster, season: season, team_membership: tm, squad: "first", registered_on: Date.parse("2016-04-01"), phase: "pre_game") if first
    tm
  end

  def bio_card(period, name: "カード") = create(:player_card, player: create(:player, name: name), biorhythm_period: period)

  let(:team) { create(:team, user: user) }
  let(:season) { create(:season, team: team, current_date: Date.new(2016, 4, 4)) }

  before { season } # first_since がチームのシーズンを要る

  def schedule_on(date, season: self.season) = create(:season_schedule, season: season, date: date)

  describe "GET /api/v1/teams/:team_id/season" do
    def season_json
      get "/api/v1/teams/#{team.id}/season"
      expect(response).to have_http_status(:ok)
      response.parsed_body
    end

    it "日程の範囲に当たる暦の行（名前・種別・期間）を返す。別の暦の行・範囲外の行は入れない" do
      schedule_on("2016-04-04")
      schedule_on("2016-04-18")

      rows = season_json["biorhythm_calendar"]

      expect(rows.map { |r| r["name"] }).to contain_exactly("清明", "春の土用")
      expect(rows).to include(a_hash_including("name" => "清明", "kind" => "sekki", "start_date" => "2016-04-04", "end_date" => "2016-04-20"))
      expect(rows).to include(a_hash_including("name" => "春の土用", "kind" => "doyo", "start_date" => "2016-04-17", "end_date" => "2016-05-04"))
    end

    it "新日程（2026 年の日付）のチームには、2026 年の暦の行だけが返る" do
      schedule_on("2026-04-20")

      rows = season_json["biorhythm_calendar"]

      expect(rows).to contain_exactly(
        a_hash_including("name" => "穀雨", "start_date" => "2026-04-20", "end_date" => "2026-05-04"),
        a_hash_including("name" => "春の土用", "start_date" => "2026-04-17")
      )
    end

    it "表の範囲外の日だけの日程は、暦の行も該当も空（近い行で埋めない）" do
      schedule_on("2016-09-01")
      card_member(team, "リリーホワイト", "春分・清明")

      json = season_json

      expect(json["biorhythm_calendar"]).to eq([])
      expect(json["biorhythm_hits"]).to eq({})
    end

    it "節気の初日と、その前日: 前日は表の範囲外で該当が出ず、初日から出る。終わりの日までは出て、次の日は出ない" do
      %w[2016-04-03 2016-04-04 2016-04-20 2016-04-21].each { |d| schedule_on(d) }
      card_member(team, "リリーホワイト", "春分・清明")

      hits = season_json["biorhythm_hits"]

      expect(hits.keys).to contain_exactly("2016-04-04", "2016-04-20")
      expect(hits["2016-04-04"].map { |h| h["player_name"] }).to eq([ "リリーホワイト" ])
    end

    it "土用と重なる日は、節気の選手と土用の選手の両方が出る" do
      schedule_on("2016-04-18")
      card_member(team, "リリーホワイト", "春分・清明")
      card_member(team, "摩多羅 隠岐奈", "春夏秋の土用", type: "pitcher", effect: "ホームラン")
      card_member(team, "幽々子", "穀雨・立夏")

      names = season_json["biorhythm_hits"]["2016-04-18"].map { |h| h["player_name"] }

      expect(names).to contain_exactly("リリーホワイト", "摩多羅 隠岐奈")
    end

    it "該当選手が 0 人の日は、暦の行はあっても該当のキー自体が無い（欄を出さない）" do
      schedule_on("2016-04-04")
      card_member(team, "幽々子", "穀雨・立夏")
      card_member(team, "記載なし", nil)

      json = season_json

      expect(json["biorhythm_calendar"]).not_to be_empty
      expect(json["biorhythm_hits"]).to eq({})
    end

    it "1 軍と 2 軍が混ざる日は、1 軍の選手が先に並び、first で区別する。昇格の前の日は 2 軍として出る" do
      schedule_on("2016-04-04")
      schedule_on("2016-04-10")
      card_member(team, "二軍の人", "春分・清明")
      card_member(team, "一軍の人", "春分・清明", first_since: Date.new(2016, 4, 10))

      hits = season_json["biorhythm_hits"]

      expect(hits["2016-04-04"].map { |h| [ h["player_name"], h["first"] ] }).to contain_exactly([ "二軍の人", false ], [ "一軍の人", false ])
      expect(hits["2016-04-10"].map { |h| [ h["player_name"], h["first"] ] }).to eq([ [ "一軍の人", true ], [ "二軍の人", false ] ])
    end

    it "効果: 結果の記載があればその文言、無ければ野手は「1の球」・投手は「5の球」。隠岐奈は「ホームラン」のまま" do
      schedule_on("2016-04-18")
      card_member(team, "野手", "清明")
      card_member(team, "投手", "清明", type: "pitcher")
      card_member(team, "摩多羅 隠岐奈", "春夏秋の土用", type: "pitcher", effect: "ホームラン")

      effects = season_json["biorhythm_hits"]["2016-04-18"].to_h { |h| [ h["player_name"], h["effect"] ] }

      expect(effects).to eq("野手" => "1の球", "投手" => "5の球", "摩多羅 隠岐奈" => "ホームラン")
    end

    it "リリーホワイトとリリーブラックは別々の行で出る（AMB-39。まとめない）" do
      schedule_on("2016-04-04")
      card_member(team, "リリーホワイト", "春分・清明")
      card_member(team, "リリーブラック", "春分・清明")

      names = season_json["biorhythm_hits"]["2016-04-04"].map { |h| h["player_name"] }

      expect(names).to contain_exactly("リリーホワイト", "リリーブラック")
    end

    it "判定は自チームの日程の日付で行う: 新日程のチームでは 4/20 は穀雨の日で、清明の選手は当たらない" do
      schedule_on("2026-04-19")
      schedule_on("2026-04-20")
      card_member(team, "リリーホワイト", "春分・清明")

      hits = season_json["biorhythm_hits"]

      expect(hits.keys).to eq([ "2026-04-19" ])
    end

    it "読めない記載のカードがあっても落ちず、その選手は出さない（ほかの選手は出る）" do
      schedule_on("2016-04-04")
      card_member(team, "読めない", "春分・謎の節気")
      card_member(team, "リリーホワイト", "春分・清明")

      names = season_json["biorhythm_hits"]["2016-04-04"].map { |h| h["player_name"] }

      expect(names).to eq([ "リリーホワイト" ])
    end

    it "相手チームの選手は出さない" do
      schedule_on("2016-04-04")
      other = create(:team)
      card_member(other, "相手の選手", "春分・清明")

      expect(season_json["biorhythm_hits"]).to eq({})
    end

    # 所属の履歴（契約変更・放出・途中加入）を日ごとに読む。境界日は前日と当日の両方を確かめる
    describe "所属の履歴" do
      before { %w[2016-04-07 2016-04-08 2016-04-09 2016-04-10 2016-04-11 2016-04-12].each { |d| schedule_on(d) } }

      def hit_dates = season_json["biorhythm_hits"].select { |_, v| v.any? { |h| h["player_name"] == "履歴の人" } }.keys

      it "4/10 の契約変更で記載ありのカード → 記載なしのカード: 4/9 まで該当、4/10 から該当なし（その日のカードで判定する）" do
        a = bio_card("春分・清明", name: "旧カード")
        b = bio_card(nil, name: "新カード")
        history_member(team, "履歴の人", current_card: b, changes: [ [ "join", "2016-04-01", a ], [ "contract", "2016-04-10", b ] ])

        expect(hit_dates).to eq(%w[2016-04-07 2016-04-08 2016-04-09])
      end

      it "逆向き（記載なし → 記載あり）: 4/9 まで該当なし、4/10 から該当。今のカードが記載ありでも過去の日には出ない" do
        a = bio_card(nil, name: "旧カード")
        b = bio_card("春分・清明", name: "新カード")
        history_member(team, "履歴の人", current_card: b, changes: [ [ "join", "2016-04-01", a ], [ "contract", "2016-04-10", b ] ])

        expect(hit_dates).to eq(%w[2016-04-10 2016-04-11 2016-04-12])
      end

      it "4/12 の放出: 4/11 まで該当、4/12 から該当なし（在籍していない日は出さない）" do
        a = bio_card("春分・清明")
        history_member(team, "履歴の人", current_card: a, changes: [ [ "join", "2016-04-01", a ], [ "release", "2016-04-12", a ] ])

        expect(hit_dates).to eq(%w[2016-04-07 2016-04-08 2016-04-09 2016-04-10 2016-04-11])
      end

      it "4/8 の途中加入: 4/7 は該当なし、4/8 から該当" do
        a = bio_card("春分・清明")
        history_member(team, "履歴の人", current_card: a, changes: [ [ "join", "2016-04-08", a ] ])

        expect(hit_dates).to eq(%w[2016-04-08 2016-04-09 2016-04-10 2016-04-11 2016-04-12])
      end
    end
  end

  describe "GET /api/v1/game/:id" do
    def game_json(schedule)
      get "/api/v1/game/#{schedule.id}", as: :json
      expect(response).to have_http_status(:ok)
      response.parsed_body
    end

    it "節気だけの日: 名前と期間を返し、土用は nil" do
      json = game_json(schedule_on("2016-04-10"))["biorhythm"]

      expect(json["sekki"]).to eq("name" => "清明", "start_date" => "2016-04-04", "end_date" => "2016-04-20")
      expect(json["doyo"]).to be_nil
      expect(json["names"]).to eq([ "清明" ])
      expect(json["hits"]).to eq([])
    end

    it "土用と重なる日: 節気と土用を並べ、両方の該当選手を 1 軍だけ返す（2 軍は含めない）" do
      card_member(team, "リリーホワイト", "春分・清明", first_since: Date.new(2016, 4, 1))
      card_member(team, "摩多羅 隠岐奈", "春夏秋の土用", type: "pitcher", effect: "ホームラン", first_since: Date.new(2016, 4, 1))
      card_member(team, "二軍の人", "春分・清明")

      json = game_json(schedule_on("2016-04-18"))["biorhythm"]

      expect(json["names"]).to eq([ "清明", "春の土用" ])
      expect(json["doyo"]).to eq("name" => "春の土用", "start_date" => "2016-04-17", "end_date" => "2016-05-04")
      expect(json["hits"]).to contain_exactly(
        a_hash_including("player_name" => "リリーホワイト", "effect" => "1の球", "first" => true),
        a_hash_including("player_name" => "摩多羅 隠岐奈", "effect" => "ホームラン", "first" => true)
      )
      expect(json["hits"].first.keys).to include("team_membership_id", "player_id", "card_id")
    end

    it "節気の初日の前日は表の範囲外で biorhythm が nil、初日は出る" do
      expect(game_json(schedule_on("2016-04-03"))["biorhythm"]).to be_nil
      expect(game_json(schedule_on("2016-04-04"))["biorhythm"]["names"]).to eq([ "清明" ])
    end

    it "新日程のチームの 4/20 は穀雨（旧日程では清明）。リリーは当たらない" do
      card_member(team, "リリーホワイト", "春分・清明", first_since: Date.new(2026, 4, 1))
      schedule = schedule_on("2026-04-20")

      json = game_json(schedule)["biorhythm"]

      expect(json["names"]).to eq([ "穀雨", "春の土用" ])
      expect(json["hits"]).to eq([])
    end

    it "昇格の前の日は 2 軍なので、試合日ページの該当に出ない" do
      card_member(team, "リリーホワイト", "春分・清明", first_since: Date.new(2016, 4, 10))

      expect(game_json(schedule_on("2016-04-09"))["biorhythm"]["hits"]).to eq([])
      expect(game_json(schedule_on("2016-04-10"))["biorhythm"]["hits"].map { |h| h["player_name"] }).to eq([ "リリーホワイト" ])
    end

    describe "所属の履歴" do
      def names_on(date) = game_json(schedule_on(date))["biorhythm"]["hits"].map { |h| h["player_name"] }

      it "4/10 の契約変更（記載ありのカード → 記載なし）: 4/9 は出て、4/10 は出ない" do
        a = bio_card("春分・清明", name: "旧カード")
        b = bio_card(nil, name: "新カード")
        history_member(team, "履歴の人", current_card: b, changes: [ [ "join", "2016-04-01", a ], [ "contract", "2016-04-10", b ] ])

        expect(names_on("2016-04-09")).to eq([ "履歴の人" ])
        expect(names_on("2016-04-10")).to eq([])
      end

      it "逆向き（記載なし → 記載あり）: 4/9 は出ず、4/10 は出る" do
        a = bio_card(nil, name: "旧カード")
        b = bio_card("春分・清明", name: "新カード")
        history_member(team, "履歴の人", current_card: b, changes: [ [ "join", "2016-04-01", a ], [ "contract", "2016-04-10", b ] ])

        expect(names_on("2016-04-09")).to eq([])
        expect(names_on("2016-04-10")).to eq([ "履歴の人" ])
      end

      it "4/12 の放出: 4/11 は出て、4/12 は出ない" do
        a = bio_card("春分・清明")
        history_member(team, "履歴の人", current_card: a, changes: [ [ "join", "2016-04-01", a ], [ "release", "2016-04-12", a ] ])

        expect(names_on("2016-04-11")).to eq([ "履歴の人" ])
        expect(names_on("2016-04-12")).to eq([])
      end

      it "4/8 の途中加入: 4/7 は出ず、4/8 は出る" do
        a = bio_card("春分・清明")
        history_member(team, "履歴の人", current_card: a, changes: [ [ "join", "2016-04-08", a ] ])

        expect(names_on("2016-04-07")).to eq([])
        expect(names_on("2016-04-08")).to eq([ "履歴の人" ])
      end
    end
  end
end
