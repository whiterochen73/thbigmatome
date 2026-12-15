require "rails_helper"

# Test Basis: context/thbig-dugout-biorhythm-display-design.md §7 冒頭「画面を見た後の見直し（2026-12-15 Operator）」（cmd_2023）
#   範囲は「カードの全員」（チームの所属・1 軍 2 軍を問わない。版で重なる選手は 1 人にまとめる）/ 効果は結果の記載があるカードだけ（既定の 1 の球・5 の球は出さない）
#   INV-B03 判定の日付は見ているチームの season_schedules.date / INV-B04 カードの節気名と日の名前の一致 / INV-B05 表の範囲外は「節気なし」（欄を出さない）/
#   §5.4 土用と重なる日は節気と土用を並べる / 裁定 AMB-39（リリーホワイトとリリーブラックは別の選手のまま）/ §5.3 隠岐奈の効果は「ホームラン」の文言のまま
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

  # カードを持つ選手を作る（チームへの所属は付けない。所属は表示に関係しない）
  def card_player(name, period, type: "batter", effect: nil, player: nil, card_set: nil)
    player ||= create(:player, name: name)
    attrs = { player: player, card_type: type, biorhythm_period: period, biorhythm_effect: effect }
    attrs[:card_set] = card_set if card_set
    create(:player_card, **attrs)
  end

  let(:team) { create(:team, user: user) }
  let(:season) { create(:season, team: team, current_date: Date.new(2016, 4, 4)) }

  before { season }

  def schedule_on(date, season: self.season) = create(:season_schedule, season: season, date: date)

  describe "GET /api/v1/teams/:team_id/season" do
    def season_json
      get "/api/v1/teams/#{team.id}/season"
      expect(response).to have_http_status(:ok)
      response.parsed_body
    end

    def players = season_json["biorhythm_players"]
    def names = players.map { |p| p["player_name"] }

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

    it "日ごとの該当（biorhythm_hits）はもう返さない" do
      schedule_on("2016-04-04")
      card_player("リリーホワイト", "春分・清明")

      expect(season_json).not_to have_key("biorhythm_hits")
    end

    it "どのチームにも所属していない選手・別のチームの選手・自チームの 2 軍の選手も、同じ形で一覧に入る（所属も軍も見ない）" do
      schedule_on("2016-04-04")
      card_player("所属なし", "春分・清明")
      other = create(:team)
      p2 = create(:player, name: "相手の選手")
      c2 = card_player("x", "春分・清明", player: p2)
      create(:team_membership, team: other, player: p2, player_card: c2)
      p3 = create(:player, name: "二軍の人")
      c3 = card_player("x", "春分・清明", player: p3)
      create(:team_membership, team: team, player: p3, player_card: c3)

      expect(names).to contain_exactly("所属なし", "相手の選手", "二軍の人")
      expect(players.first.keys).to contain_exactly("player_id", "player_name", "terms", "effect")
    end

    it "節気名の並び（terms）は「・」区切りの記載を展開した名前で、「春夏秋の土用」は 3 つの土用になる" do
      card_player("リリーホワイト", "春分・清明")
      card_player("摩多羅 隠岐奈", "春夏秋の土用", type: "pitcher", effect: "ホームラン")

      by_name = players.to_h { |p| [ p["player_name"], p ] }

      expect(by_name["リリーホワイト"]["terms"]).to eq(%w[春分 清明])
      expect(by_name["摩多羅 隠岐奈"]["terms"]).to eq(%w[春の土用 夏の土用 秋の土用])
    end

    it "効果は結果の記載があるカードだけ出し、記載の無いカード（野手の 1 の球・投手の 5 の球）は null" do
      card_player("野手", "清明")
      card_player("投手", "清明", type: "pitcher")
      card_player("摩多羅 隠岐奈", "春夏秋の土用", type: "pitcher", effect: "ホームラン")
      card_player("空文字", "清明", effect: "")

      effects = players.to_h { |p| [ p["player_name"], p["effect"] ] }

      expect(effects).to eq("野手" => nil, "投手" => nil, "摩多羅 隠岐奈" => "ホームラン", "空文字" => nil)
      expect(players.map { |p| p["effect"] }.compact).not_to include("1の球", "5の球")
    end

    it "同じ選手が複数の版のカードを持ち、節気と効果が同じなら 1 人にまとめる" do
      chirno = create(:player, name: "チルノ")
      %w[A B C D].each { |s| card_player("x", "春分・清明", player: chirno, card_set: create(:card_set, name: "版#{s}"), effect: "ホームラン") }

      expect(players.size).to eq(1)
      expect(players.first).to include("player_name" => "チルノ", "terms" => %w[春分 清明], "effect" => "ホームラン")
    end

    it "版で節気か効果が食い違う選手は、版ごとに別の行で出す（黙ってどれかを選ばない）" do
      chirno = create(:player, name: "チルノ")
      card_player("x", "春分・清明", player: chirno, card_set: create(:card_set), effect: "ホームラン")
      card_player("x", "春分・清明", player: chirno, card_set: create(:card_set), effect: "2H9a")
      card_player("x", "穀雨", player: chirno, card_set: create(:card_set), effect: "ホームラン")

      expect(players.map { |p| [ p["terms"], p["effect"] ] }).to contain_exactly(
        [ %w[春分 清明], "ホームラン" ], [ %w[春分 清明], "2H9a" ], [ %w[穀雨], "ホームラン" ]
      )
      expect(players.map { |p| p["player_id"] }.uniq).to eq([ chirno.id ])
    end

    it "リリーホワイトとリリーブラックは別々の行で出る（AMB-39。まとめない）" do
      card_player("リリーホワイト", "春分・清明")
      card_player("リリーブラック", "春分・清明")

      expect(names).to contain_exactly("リリーホワイト", "リリーブラック")
    end

    it "記載なし・読めない記載のカードは一覧に入れない（落ちない。ほかの選手は出る）" do
      card_player("記載なし", nil)
      card_player("空白", "  ")
      card_player("読めない", "春分・謎の節気")
      card_player("リリーホワイト", "春分・清明")

      expect(names).to eq([ "リリーホワイト" ])
    end

    it "並びは card_seq の小さい順（card_seq の無いカードは後ろ・同じなら id 順）。版をまとめた行は最初のカードの位置" do
      late = create(:player, name: "後")
      card_player("x", "清明", player: late, card_set: create(:card_set)).update!(card_seq: 900)
      early = create(:player, name: "先")
      card_player("x", "清明", player: early).update!(card_seq: 5)
      card_player("x", "清明", player: late, card_set: create(:card_set)).update!(card_seq: 3)
      card_player("番号なし", "清明")

      expect(names).to eq(%w[後 先 番号なし])
    end

    it "日程が無くても一覧は返る（日ごとの引きは画面が暦の行と突き合わせる）" do
      card_player("リリーホワイト", "春分・清明")

      expect(season_json["biorhythm_calendar"]).to eq([])
      expect(names).to eq([ "リリーホワイト" ])
    end
  end

  describe "GET /api/v1/game/:id" do
    def game_json(schedule)
      get "/api/v1/game/#{schedule.id}", as: :json
      expect(response).to have_http_status(:ok)
      response.parsed_body
    end

    def hit_names(date) = game_json(schedule_on(date))["biorhythm"]["hits"].map { |h| h["player_name"] }

    it "節気だけの日: 名前と期間を返し、土用は nil。該当が 0 人なら hits は空" do
      json = game_json(schedule_on("2016-04-10"))["biorhythm"]

      expect(json["sekki"]).to eq("name" => "清明", "start_date" => "2016-04-04", "end_date" => "2016-04-20")
      expect(json["doyo"]).to be_nil
      expect(json["names"]).to eq([ "清明" ])
      expect(json["hits"]).to eq([])
    end

    it "土用と重なる日: 節気と土用を並べ、両方の該当選手を全員返す（所属なし・別のチーム・2 軍も）。形は player_id・player_name・terms・effect" do
      card_player("リリーホワイト", "春分・清明")
      card_player("摩多羅 隠岐奈", "春夏秋の土用", type: "pitcher", effect: "ホームラン")
      other = create(:team)
      p2 = create(:player, name: "相手の選手")
      c2 = card_player("x", "春分・清明", player: p2)
      create(:team_membership, team: other, player: p2, player_card: c2)
      p3 = create(:player, name: "二軍の人")
      c3 = card_player("x", "春分・清明", player: p3)
      create(:team_membership, team: team, player: p3, player_card: c3)
      card_player("穀雨の人", "穀雨")

      json = game_json(schedule_on("2016-04-18"))["biorhythm"]

      expect(json["names"]).to eq([ "清明", "春の土用" ])
      expect(json["doyo"]).to eq("name" => "春の土用", "start_date" => "2016-04-17", "end_date" => "2016-05-04")
      expect(json["hits"]).to contain_exactly(
        a_hash_including("player_name" => "リリーホワイト", "effect" => nil),
        a_hash_including("player_name" => "摩多羅 隠岐奈", "effect" => "ホームラン"),
        a_hash_including("player_name" => "相手の選手"),
        a_hash_including("player_name" => "二軍の人")
      )
      expect(json["hits"].first.keys).to contain_exactly("player_id", "player_name", "terms", "effect")
    end

    it "記載の無いカードは effect が null（1 の球・5 の球を出さない）" do
      card_player("野手", "清明")
      card_player("投手", "清明", type: "pitcher")

      hits = game_json(schedule_on("2016-04-10"))["biorhythm"]["hits"]

      expect(hits.map { |h| h["effect"] }).to eq([ nil, nil ])
    end

    it "版が複数ある選手は 1 人。版で効果が食い違う選手は版ごとに出る" do
      a = create(:player, name: "チルノ")
      2.times { card_player("x", "春分・清明", player: a, card_set: create(:card_set), effect: "ホームラン") }
      b = create(:player, name: "ラルバ")
      card_player("x", "春分・清明", player: b, card_set: create(:card_set), effect: "ホームラン")
      card_player("x", "春分・清明", player: b, card_set: create(:card_set), effect: "2H9a")

      hits = game_json(schedule_on("2016-04-10"))["biorhythm"]["hits"]

      expect(hits.map { |h| [ h["player_name"], h["effect"] ] }).to contain_exactly(
        [ "チルノ", "ホームラン" ], [ "ラルバ", "ホームラン" ], [ "ラルバ", "2H9a" ]
      )
    end

    it "リリーホワイトとリリーブラックは別々に出る（AMB-39）" do
      card_player("リリーホワイト", "春分・清明")
      card_player("リリーブラック", "春分・清明")

      expect(hit_names("2016-04-10")).to contain_exactly("リリーホワイト", "リリーブラック")
    end

    it "読めない記載のカードは出さない（落ちない）" do
      card_player("読めない", "春分・謎の節気")
      card_player("リリーホワイト", "春分・清明")

      expect(hit_names("2016-04-10")).to eq([ "リリーホワイト" ])
    end

    it "節気の初日の前日は表の範囲外で biorhythm が nil、初日は出る。終わりの日までは出て、次の日は別の節気" do
      card_player("リリーホワイト", "春分・清明")

      expect(game_json(schedule_on("2016-04-03"))["biorhythm"]).to be_nil
      expect(game_json(schedule_on("2016-04-04"))["biorhythm"]["hits"].map { |h| h["player_name"] }).to eq([ "リリーホワイト" ])
      expect(hit_names("2016-04-20")).to eq([ "リリーホワイト" ])
      expect(hit_names("2016-04-21")).to eq([])
    end

    it "表の範囲外の日（表に無い 9 月）は nil" do
      card_player("リリーホワイト", "春分・清明")

      expect(game_json(schedule_on("2016-09-01"))["biorhythm"]).to be_nil
    end

    it "新日程のチームの 4/20 は穀雨（旧日程では清明）。清明のリリーは当たらず、穀雨の選手が当たる" do
      card_player("リリーホワイト", "春分・清明")
      card_player("穀雨の人", "穀雨")

      json = game_json(schedule_on("2026-04-20"))["biorhythm"]

      expect(json["names"]).to eq([ "穀雨", "春の土用" ])
      expect(json["hits"].map { |h| h["player_name"] }).to eq([ "穀雨の人" ])
    end

    it "日付は試合日ページの日程（見ているチーム）の日付で引く" do
      card_player("リリーホワイト", "春分・清明")
      other_team = create(:team)
      other_season = create(:season, team: other_team, current_date: Date.new(2026, 4, 20))
      create(:season_schedule, season: other_season, date: "2026-04-20")

      expect(hit_names("2016-04-20")).to eq([ "リリーホワイト" ])
    end
  end
end
