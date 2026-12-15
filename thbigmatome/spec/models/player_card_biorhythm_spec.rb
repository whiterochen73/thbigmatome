require "rails_helper"

# Test Basis: context/thbig-dugout-biorhythm-display-design.md（承認済み 2026-12-15）
#   INV-B03 判定の日付は自チームの season_schedules.date / INV-B04 カードの該当は biorhythm_period の節気名と日の名前の一致で決め、biorhythm_date_ranges は使わない /
#   INV-B06 「春夏秋の土用」は 3 つの土用 / INV-B07 知らない書式は読めないと分かる形で扱う / §1.4 カードの記載 35 枚 /
#   §1.5 隠岐奈の 3 つの土用 / §5.3 効果の記載（biorhythm_effect） / 裁定 AMB-38（結果の記載が無ければ野手 1 の球・投手 5 の球）・AMB-39（リリーの 2 枚は別カードのまま判定する）
RSpec.describe PlayerCard, "バイオリズム" do
  def card(period, ranges: nil, type: "batter", effect: nil, **o)
    build(:player_card, card_type: type, biorhythm_period: period, biorhythm_date_ranges: ranges, biorhythm_effect: effect, **o)
  end

  describe "#biorhythm_term_names" do
    # §1.4 の表: 実カードの 8 通り
    {
      "春分・清明" => %w[春分 清明],
      "穀雨・立夏" => %w[穀雨 立夏],
      "小満・芒種・夏至" => %w[小満 芒種 夏至],
      "芒種・夏至・小暑" => %w[芒種 夏至 小暑],
      "夏の土用" => %w[夏の土用],
      "大暑・立秋・処暑" => %w[大暑 立秋 処暑],
      "白露・秋分" => %w[白露 秋分],
      "春夏秋の土用" => %w[春の土用 夏の土用 秋の土用]
    }.each do |period, names|
      it "「#{period}」は #{names.join('・')}" do
        expect(card(period).biorhythm_term_names).to eq(names)
      end
    end

    it "記載が無い（nil・空・空白だけ）カードは空配列で、例外にならない" do
      [ nil, "", "  " ].each { |p| expect(card(p).biorhythm_term_names).to eq([]) }
    end

    it "区切りの前後の空白は無視し、xls の名前「冬土用」は秋の土用として読む（INV-B08）" do
      expect(card("春分・ 清明").biorhythm_term_names).to eq(%w[春分 清明])
      expect(card("冬土用").biorhythm_term_names).to eq(%w[秋の土用])
    end

    it "「春夏秋の土用」は同じ文字列に別の名前と並べても展開する" do
      expect(card("春夏秋の土用・清明").biorhythm_term_names).to eq(%w[春の土用 夏の土用 秋の土用 清明])
    end

    it "知らない書式は黙って空にせず UnreadablePeriod を上げる（INV-B07）" do
      [ "春分、清明", "春分/清明", "大暑・", "・清明", "春夏秋冬の土用", "冬の土用", "4/22~9/24", "清明・存在しない節気", "春分 清明" ].each do |p|
        expect { card(p).biorhythm_term_names }.to raise_error(Biorhythm::UnreadablePeriod, /#{Regexp.escape(p.strip)}/)
      end
    end

    it "二十四節気の名前は表に行が無くても読める（大寒など。表に無い日は当たらないだけ）" do
      expect(card("大寒").biorhythm_term_names).to eq(%w[大寒])
    end
  end

  describe "#biorhythm_status_on（:none / :hit / :miss / :unreadable）" do
    before { load_biorhythm_calendars }

    it "記載が無いカードは :none。読めないカードは :unreadable（表示側が「読めない」と分かる）" do
      expect(card(nil).biorhythm_status_on(d2016(4, 10))).to eq(:none)
      expect(card("春分、清明").biorhythm_status_on(d2016(4, 10))).to eq(:unreadable)
    end

    it "日の名前（節気か土用）のどれかと一致すれば :hit。表の範囲外の日は :miss" do
      c = card("春分・清明")
      expect(c.biorhythm_status_on(d2016(4, 3))).to eq(:hit)   # 春分
      expect(c.biorhythm_status_on(d2016(4, 4))).to eq(:hit)   # 清明の初日（旧）
      expect(c.biorhythm_status_on(d2016(4, 20))).to eq(:hit)  # 清明の最終日（旧。カードの日付は 4/19 まで）
      expect(c.biorhythm_status_on(d2016(4, 21))).to eq(:miss) # 穀雨
      expect(c.biorhythm_status_on(d2016(3, 19))).to eq(:miss) # 表の外
      expect(c.biorhythm_status_on(nil)).to eq(:miss)
    end

    it "Biorhythm::Day も日付も渡せる。同じ結果" do
      c = card("夏の土用")
      expect(c.biorhythm_status_on(Biorhythm.on(d2016(7, 19)))).to eq(:hit)
      expect(c.biorhythm_status_on(d2016(7, 19))).to eq(:hit)
      expect(c.biorhythm_hit_on?(d2016(7, 19))).to be(true)
      expect(c.biorhythm_hit_on?(d2016(7, 18))).to be(false)
    end

    describe "摩多羅 隠岐奈（春夏秋の土用）の 3 つの範囲。初日・最終日とその外（旧・新の暦）" do
      let(:okina) { card("春夏秋の土用", ranges: [ "4/17~5/4", "7/19~8/6", "10/20~11/6" ], type: "pitcher", effect: "ホームラン") }

      it "春: 4/16 外・4/17 当・5/4 当・5/5 外（旧新とも）" do
        [ [ 4, 16, :miss ], [ 4, 17, :hit ], [ 5, 4, :hit ], [ 5, 5, :miss ] ].each do |m, d, exp|
          expect(okina.biorhythm_status_on(d2016(m, d))).to eq(exp), "2016-#{m}-#{d}"
          expect(okina.biorhythm_status_on(d2026(m, d))).to eq(exp), "2026-#{m}-#{d}"
        end
      end

      it "夏: 旧は 7/19 から、新は 7/20 から。最終日 8/6、翌日は外" do
        expect(okina.biorhythm_status_on(d2016(7, 18))).to eq(:miss)
        expect(okina.biorhythm_status_on(d2016(7, 19))).to eq(:hit)
        expect(okina.biorhythm_status_on(d2026(7, 19))).to eq(:miss)
        expect(okina.biorhythm_status_on(d2026(7, 20))).to eq(:hit)
        [ d2016(8, 6), d2026(8, 6) ].each { |d| expect(okina.biorhythm_status_on(d)).to eq(:hit) }
        [ d2016(8, 7), d2026(8, 7) ].each { |d| expect(okina.biorhythm_status_on(d)).to eq(:miss) }
      end

      it "秋（プレーオフの期間）: 10/19 外・10/20 当・11/6 当・11/7 外" do
        [ [ 10, 19, :miss ], [ 10, 20, :hit ], [ 11, 6, :hit ], [ 11, 7, :miss ] ].each do |m, d, exp|
          expect(okina.biorhythm_status_on(d2016(m, d))).to eq(exp)
          expect(okina.biorhythm_status_on(d2026(m, d))).to eq(exp)
        end
      end
    end

    it "チルノは夏の土用の日だけ。春・秋の土用の日は当たらない" do
      chirno = card("夏の土用")
      expect(chirno.biorhythm_status_on(d2016(4, 20))).to eq(:miss)
      expect(chirno.biorhythm_status_on(d2016(10, 25))).to eq(:miss)
      expect(chirno.biorhythm_status_on(d2016(7, 25))).to eq(:hit)
    end

    describe "INV-B04 カードに刷られた日付（biorhythm_date_ranges）は判定に使わない" do
      it "THBIG2026 の妹紅（刷られた日付 6/6〜）は旧日程の 6/5 に当たる（旧の芒種は 6/5 から）" do
        mokou = card("芒種・夏至・小暑", ranges: [ "6/6~7/22" ])
        expect(mokou.biorhythm_status_on(d2016(6, 5))).to eq(:hit)
      end

      it "PM2027 の妹紅（刷られた日付 6/5〜）は新日程の 6/5 には当たらない（新の小満）。6/6 から当たる" do
        mokou = card("芒種・夏至・小暑", ranges: [ "6/5~7/22" ])
        expect(mokou.biorhythm_status_on(d2026(6, 5))).to eq(:miss)
        expect(mokou.biorhythm_status_on(d2026(6, 6))).to eq(:hit)
      end

      it "幽々子（刷られた日付 4/20〜）は旧日程の 4/20 に当たらず（清明）、新日程の 4/20 は当たる。リリー（〜4/19）は旧 4/20 に当たる" do
        yuyuko = card("穀雨・立夏", ranges: [ "4/20~5/20" ])
        lily = card("春分・清明", ranges: [ "3/20~4/19" ], type: "pitcher")
        expect(yuyuko.biorhythm_status_on(d2016(4, 20))).to eq(:miss)
        expect(yuyuko.biorhythm_status_on(d2026(4, 20))).to eq(:hit)
        expect(lily.biorhythm_status_on(d2016(4, 20))).to eq(:hit)
      end

      it "範囲が空・壊れていても判定は変わらない" do
        expect(card("白露・秋分", ranges: nil).biorhythm_status_on(d2026(9, 7))).to eq(:hit)
        expect(card("白露・秋分", ranges: "壊れた").biorhythm_status_on(d2026(9, 7))).to eq(:hit)
      end
    end

    it "AMB-39: リリーホワイトとリリーブラックは別のカードのまま、それぞれ判定する（2 人を 1 人にまとめない）" do
      white = card("春分・清明", type: "pitcher")
      black = card("春分・清明", type: "pitcher")
      expect([ white, black ].map { |c| c.biorhythm_hit_on?(d2016(4, 10)) }).to eq([ true, true ])
    end
  end

  describe "#biorhythm_result（効果。AMB-38）" do
    it "結果の記載があればその文言（隠岐奈・チルノ・ラルバ・椛・リグル）" do
      expect(card("春夏秋の土用", type: "pitcher", effect: "ホームラン").biorhythm_result).to eq("ホームラン")
      expect(card("夏の土用", effect: "ホームラン(HR9)").biorhythm_result).to eq("ホームラン(HR9)")
      expect(card("白露・秋分", effect: "2H9a").biorhythm_result).to eq("2H9a")
      expect(card("大暑・立秋・処暑", effect: "IH1").biorhythm_result).to eq("IH1")
    end

    it "記載が無い野手は「1の球」、投手は「5の球」" do
      expect(card("芒種・夏至・小暑").biorhythm_result).to eq("1の球")
      expect(card("春分・清明", type: "pitcher").biorhythm_result).to eq("5の球")
      expect(card("白露・秋分", type: "pitcher").biorhythm_result).to eq("5の球") # 秋 静葉・穣子（通常の特徴はホームラン）
    end

    it "空文字は記載なし扱い。バイオリズムの無いカードは nil" do
      expect(card("穀雨・立夏", effect: "").biorhythm_result).to eq("1の球")
      expect(card(nil).biorhythm_result).to be_nil
    end
  end

  describe "Biorhythm.hit_memberships（自チームで当たる選手。INV-B03: 渡された日付で判定）" do
    before { load_biorhythm_calendars }

    it "チームの所属のうち、その日に当たるカードの所属だけを返す。カード無し・記載なしは含まない" do
      team = create(:team)
      okina = create(:player_card, card_type: "pitcher", biorhythm_period: "春夏秋の土用", biorhythm_effect: "ホームラン")
      mokou = create(:player_card, biorhythm_period: "芒種・夏至・小暑")
      plain = create(:player_card)
      m_okina = create(:team_membership, team: team, player: okina.player, player_card: okina)
      m_mokou = create(:team_membership, team: team, player: mokou.player, player_card: mokou)
      create(:team_membership, team: team, player: plain.player, player_card: plain)
      create(:team_membership, team: team, player: create(:player), player_card: nil)

      memberships = team.team_memberships.includes(:player_card)
      expect(Biorhythm.hit_memberships(memberships, d2016(4, 17))).to eq([ m_okina ])
      expect(Biorhythm.hit_memberships(memberships, d2016(6, 20))).to eq([ m_mokou ])
      expect(Biorhythm.hit_memberships(memberships, d2016(6, 5))).to eq([ m_mokou ])
      expect(Biorhythm.hit_memberships(memberships, d2016(5, 10))).to eq([])
      expect(Biorhythm.hit_memberships(memberships, d2016(12, 1))).to eq([])
    end

    it "読めない記載のカードがあっても全体を落とさず、当たりには含めない" do
      team = create(:team)
      bad = create(:player_card, biorhythm_period: "春分、清明")
      create(:team_membership, team: team, player: bad.player, player_card: bad)
      expect(Biorhythm.hit_memberships(team.team_memberships.includes(:player_card), d2016(4, 10))).to eq([])
    end
  end
end
