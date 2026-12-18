require "rails_helper"

# Test Basis: dh-registration-design DH-R03 / DH-R04 / DH-R05（context/thbig-dugout-dh-registration-design.md）
RSpec.describe "DH の選び方（game#show / #update）", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include_context "authenticated user"

  let(:season) { create(:season) }
  let(:jst) { ActiveSupport::TimeZone["Asia/Tokyo"] }
  let(:today) { jst.local(2026, 12, 10, 12, 0, 0) }

  def make(**attrs)
    create(:season_schedule, season: season, rules_year: nil, **attrs)
  end

  def show(ss)
    get "/api/v1/game/#{ss.id}", as: :json
    expect(response).to have_http_status(:ok)
    response.parsed_body
  end

  def put_game(ss, params)
    put "/api/v1/game/#{ss.id}", params: params, as: :json
  end

  # 既定の「今日」は 2026-12-20。時刻を指定するテストは at を使う（travel_to の入れ子は Rails が許さないので一度戻す）
  before { travel_to(today) }
  after { travel_back }

  def at(time)
    travel_back
    travel_to(time) { yield }
    travel_to(today)
  end

  describe "show（DH-R04）" do
    [ true, false, nil ].each do |stored|
      # Test Basis: dh-registration-design DH-R04
      it "選べる行（real_date 2026-12-19）は保存値 #{stored.inspect} をそのまま返し dh_selectable は true" do
        ss = make(real_date: Date.new(2026, 12, 19), designated_hitter_enabled: stored)
        json = show(ss)
        expect(json["designated_hitter_enabled"]).to eq(stored)
        expect(json["dh_selectable"]).to be(true)
      end
    end

    [ true, false, nil ].each do |stored|
      # Test Basis: dh-registration-design DH-R04
      it "選べない行（real_date 2026-12-20）は保存値 #{stored.inspect} でも true を返し dh_selectable は false" do
        ss = make(designated_hitter_enabled: stored)
        ss.update_columns(real_date: Date.new(2026, 12, 20))
        json = show(ss)
        expect(json["designated_hitter_enabled"]).to be(true)
        expect(json["dh_selectable"]).to be(false)
        expect(ss.reload.designated_hitter_enabled).to eq(stored)
      end
    end

    # Test Basis: dh-registration-design DH-R04
    it "real_date 無し・未登録の行は、今日が境目の前なら選べる" do
      expect(show(make)["dh_selectable"]).to be(true)
    end

    # Test Basis: dh-registration-design DH-R04
    it "real_date 無し・未登録の行は、今日が境目の後なら選べない（日本時間 2026-12-20 00:00 ちょうど）" do
      ss = make
      at(jst.local(2026, 12, 20, 0, 0, 0)) { expect(show(ss)["dh_selectable"]).to be(false) }
      at(jst.local(2026, 12, 19, 23, 59, 59)) { expect(show(ss)["dh_selectable"]).to be(true) }
    end

    # Test Basis: dh-registration-design DH-R04
    it "2026 に結果を保存済みの行を 2027 に開いても選べる" do
      ss = make(designated_hitter_enabled: false)
      ss.update!(score: 3, opponent_score: 1)
      at(jst.local(2027, 3, 1, 9, 0, 0)) do
        json = show(ss)
        expect(json["dh_selectable"]).to be(true)
        expect(json["designated_hitter_enabled"]).to be(false)
      end
    end

    # Test Basis: dh-registration-design DH-R04
    it "2027 の行（rules_year 2027）でも DH は real_date と登録日で決まる（rules_year では決まらない）" do
      ss = create(:season_schedule, season: season, rules_year: 2027, designated_hitter_enabled: false)
      json = show(ss)
      expect(json["dh_selectable"]).to be(true)
      expect(json["designated_hitter_enabled"]).to be(false)
    end

    # Test Basis: dh-registration-design DH-R04
    it "dh_selectable_without_real_date は real_date を無いものとした判定を返す（画面の当て直し用）" do
      ss = make(real_date: Date.new(2027, 2, 1))
      json = show(ss)
      expect(json["dh_selectable"]).to be(false)
      expect(json["dh_selectable_without_real_date"]).to be(true)
      expect(json["dh_fixed_from"]).to eq("2026-12-20")
      at(jst.local(2026, 12, 20, 0, 0, 0)) { expect(show(ss)["dh_selectable_without_real_date"]).to be(false) }
    end

    # Test Basis: dh-registration-design DH-R04
    it "show は保存値を書き換えない" do
      ss = make
      show(ss)
      expect(ss.reload.designated_hitter_enabled).to be_nil
    end
  end

  describe "update（DH-R05）" do
    # Test Basis: dh-registration-design DH-R05
    it "real_date 2026-12-19 の行で false は 200" do
      ss = make(real_date: Date.new(2026, 12, 19))
      put_game(ss, designated_hitter_enabled: false)
      expect(response).to have_http_status(:ok)
      expect(ss.reload.designated_hitter_enabled).to be(false)
    end

    # Test Basis: dh-registration-design DH-R05
    it "real_date 2026-12-20 を入れる保存で DH が false のままなら 422・保存値は変わらない" do
      ss = make(designated_hitter_enabled: false)
      put_game(ss, real_date: "2026-12-20")
      expect(response).to have_http_status(:unprocessable_content)
      expect(ss.reload.real_date).to be_nil
    end

    # Test Basis: dh-registration-design DH-R05
    it "real_date 2026-12-20 の行で false を送ると 422" do
      ss = make(real_date: Date.new(2026, 12, 20), designated_hitter_enabled: true)
      put_game(ss, designated_hitter_enabled: false)
      expect(response).to have_http_status(:unprocessable_content)
      expect(ss.reload.designated_hitter_enabled).to be(true)
    end

    # Test Basis: dh-registration-design DH-R05
    it "real_date 2026-12-20 の行で true は 200" do
      ss = make(real_date: Date.new(2026, 12, 20))
      put_game(ss, designated_hitter_enabled: true)
      expect(response).to have_http_status(:ok)
      expect(ss.reload.designated_hitter_enabled).to be(true)
    end

    # Test Basis: dh-registration-design DH-R05
    it "未登録・結果なしの行に 2026-12-20 00:00:00 JST で false を PUT すると 422" do
      ss = make
      at(jst.local(2026, 12, 20, 0, 0, 0)) { put_game(ss, designated_hitter_enabled: false) }
      expect(response).to have_http_status(:unprocessable_content)
    end

    # Test Basis: dh-registration-design DH-R05
    it "未登録・結果なしの行に 2026-12-19 23:59:59 JST で false を PUT すると 200" do
      ss = make
      at(jst.local(2026, 12, 19, 23, 59, 59)) { put_game(ss, designated_hitter_enabled: false) }
      expect(response).to have_http_status(:ok)
    end

    # Test Basis: dh-registration-design DH-R05
    it "real_date 無しの初回保存 2026-12-19 23:59:59 JST は false が通る" do
      ss = make
      at(jst.local(2026, 12, 19, 23, 59, 59)) do
        put_game(ss, designated_hitter_enabled: false, score: 2, opponent_score: 1)
      end
      expect(response).to have_http_status(:ok)
      expect(ss.reload.designated_hitter_enabled).to be(false)
    end

    # Test Basis: dh-registration-design DH-R05
    it "real_date 無しの初回保存 2026-12-20 00:00:00 JST は false が 422" do
      ss = make
      at(jst.local(2026, 12, 20, 0, 0, 0)) do
        put_game(ss, designated_hitter_enabled: false, score: 2, opponent_score: 1)
      end
      expect(response).to have_http_status(:unprocessable_content)
      expect(ss.reload.score).to be_nil
    end

    # Test Basis: dh-registration-design DH-R05
    it "real_date 無しの初回保存 2026-12-20 00:00:00 JST でも true なら 200" do
      ss = make
      at(jst.local(2026, 12, 20, 0, 0, 0)) do
        put_game(ss, designated_hitter_enabled: true, score: 2, opponent_score: 1)
      end
      expect(response).to have_http_status(:ok)
    end

    # Test Basis: dh-registration-design DH-R05
    it "2026 に結果を保存済みの行を 2027 に DH false で再保存しても通る（指示 4）" do
      ss = make
      put_game(ss, designated_hitter_enabled: false, score: 2, opponent_score: 1)
      expect(response).to have_http_status(:ok)
      at(jst.local(2027, 2, 1, 9, 0, 0)) do
        put_game(ss, designated_hitter_enabled: false, score: 3, opponent_score: 1)
      end
      expect(response).to have_http_status(:ok)
      expect(ss.reload.designated_hitter_enabled).to be(false)
    end

    # Test Basis: dh-registration-design DH-R05
    it "PUT の応答は DH の判定を返す。初回の結果の保存が 2026-12-20 00:00:00 JST なら選べない、2026-12-19 23:59:59 JST なら選べる" do
      a = make
      b = make
      at(jst.local(2026, 12, 20, 0, 0, 0)) { put_game(a, designated_hitter_enabled: true, score: 1, opponent_score: 0) }
      expect(response.parsed_body).to include("dh_selectable" => false, "dh_selectable_without_real_date" => false)
      at(jst.local(2026, 12, 19, 23, 59, 59)) { put_game(b, designated_hitter_enabled: true, score: 1, opponent_score: 0) }
      expect(response.parsed_body).to include("dh_selectable" => true, "dh_selectable_without_real_date" => true)
    end

    # Test Basis: dh-registration-design DH-R05（回帰: DH 以外だけの保存で DH の保存値は変わらない）
    it "選べる行で DH 以外の値だけを保存しても DH の保存値は変わらない" do
      ss = make(real_date: Date.new(2026, 12, 1), designated_hitter_enabled: false)
      put_game(ss, score: 3, opponent_score: 1)
      expect(response).to have_http_status(:ok)
      expect(ss.reload.designated_hitter_enabled).to be(false)
    end

    # Test Basis: dh-registration-design DH-R05
    it "2026 の real_date を後から入れた行は選べるに戻り false が通る" do
      ss = make(real_date: Date.new(2027, 1, 5), designated_hitter_enabled: true)
      put_game(ss, real_date: "2026-12-01", designated_hitter_enabled: false)
      expect(response).to have_http_status(:ok)
    end

    # Test Basis: dh-registration-design DH-R05
    it "選べる行で DH を null に戻す保存は 200" do
      ss = make(real_date: Date.new(2026, 12, 1))
      put_game(ss, designated_hitter_enabled: nil)
      expect(response).to have_http_status(:ok)
    end
  end
end
