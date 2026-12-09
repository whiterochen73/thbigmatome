require "rails_helper"

# Test Basis: context/thbig-dugout-2027-prep-design.md Y27-INV07〜INV12（RosterState の加算・selected_cost_value・RosterConstraintChecker）と Y27-INV21（2026 の不変）
RSpec.describe RosterState, "オープナーの +1（Y27-S4）" do
  let(:team) { create(:team) }
  let!(:season) { create(:season, team: team, current_date: Date.new(2026, 5, 1)) }
  let(:cost) { create(:cost, end_date: nil) }
  let(:pitcher) { create(:player, :pitcher) }
  let(:d) { Date.new(2026, 6, 3) }
  let!(:membership) do
    create(:cost_player, cost: cost, player: pitcher, normal_cost: 8, relief_only_cost: 5)
    create(:team_membership, team: team, player: pitcher, squad: "first", selected_cost_type: "relief_only_cost", first_since: Date.new(2026, 4, 1))
  end


  def schedule(date, rules_year: 2027)
    create(:season_schedule, season: season, date: date, rules_year: rules_year)
  end

  def opener!(date: d, rules_year: 2027, role: "opener", who: pitcher)
    create(:pitcher_game_state, pitcher: who, team: team, role: role, is_opener: role == "opener", season_schedule: schedule(date, rules_year: rules_year))
  end

  def entry_at(date, phase)
    described_class.new(team).at(date, phase).fetch(membership.id)
  end

  def cost_at(date, phase)
    state = described_class.new(team)
    state.view(membership, state.at(date, phase).fetch(membership.id)).selected_cost_value(cost)
  end

  context "中継ぎ契約・2027 の opener（Y27-INV09・INV10）" do
    before { opener! }

    it "(D, pre_game) は 0、(D, in_game)・(D, post_game)・(D+1, pre_game) は 1" do
      expect(entry_at(d, "pre_game").opener_surcharge).to eq(0)
      expect(entry_at(d, "in_game").opener_surcharge).to eq(1)
      expect(entry_at(d, "post_game").opener_surcharge).to eq(1)
      expect(entry_at(d + 1, "pre_game").opener_surcharge).to eq(1)
      expect(entry_at(d - 1, "post_game").opener_surcharge).to eq(0)
    end

    it "コストは 試合前 5、試合中以降 6（コスト表の値 + 1）" do
      expect(cost_at(d, "pre_game")).to eq(5)
      expect(cost_at(d, "in_game")).to eq(6)
      expect(cost_at(d + 30, "pre_game")).to eq(6)
    end

    it "2 回オープナーで出ても +1 のまま" do
      opener!(date: d + 5)
      expect(cost_at(d + 6, "pre_game")).to eq(6)
    end

    it "登板の行を消せば 0 に戻る（保存しない・読むたびに導く）" do
      PitcherGameState.destroy_all
      expect(cost_at(d + 1, "pre_game")).to eq(5)
    end

    it "first_views の行にも +1 が乗る" do
      expect(described_class.new(team).first_views(d, "in_game").map { |tm| tm.selected_cost_value(cost) }).to eq([ 6 ])
      expect(described_class.new(team).first_views(d, "pre_game").map { |tm| tm.selected_cost_value(cost) }).to eq([ 5 ])
    end
  end

  context "足さない側" do
    it "通常契約（先発契約）の投手には付かない（Y27-P1）" do
      membership.update!(selected_cost_type: "normal_cost")
      opener!
      expect(entry_at(d + 1, "pre_game").opener_surcharge).to eq(0)
      expect(cost_at(d + 1, "pre_game")).to eq(8)
    end

    it "投手契約・二刀流契約・野手契約にも付かない" do
      opener!
      %w[pitcher_only_cost two_way_cost fielder_only_cost].each do |type|
        membership.update_columns(selected_cost_type: type)
        expect(entry_at(d + 1, "pre_game").opener_surcharge).to eq(0), type
      end
    end

    it "opener の印が無い登板（reliever・starter）では付かない" do
      opener!(role: "reliever")
      opener!(role: "starter", date: d + 2)
      expect(entry_at(d + 5, "pre_game").opener_surcharge).to eq(0)
    end

    it "2026（rules_year が null）の試合日の opener 登板では付かない" do
      opener!(rules_year: nil)
      expect(entry_at(d + 1, "pre_game").opener_surcharge).to eq(0)
    end

    it "別の投手の opener では付かない" do
      other = create(:player, :pitcher)
      opener!(who: other)
      expect(entry_at(d + 1, "pre_game").opener_surcharge).to eq(0)
    end

    it "シーズンの無いチームは加算なし" do
      lone = create(:team)
      tm = create(:team_membership, team: lone, selected_cost_type: "relief_only_cost")
      entry = described_class.new(lone).at(Date.new(2027, 1, 1), "in_game").fetch(tm.id)
      expect(entry.opener_surcharge).to eq(0)
    end

    it "放出された後は在籍しないので加算しない。契約を通常契約へ変えた時点から 0" do
      opener!
      create(:team_membership_change, team_membership: membership, season: season, kind: "join", effective_on: Date.new(2026, 4, 1),
                                      phase: "pre_game", selected_cost_type: "relief_only_cost")
      create(:team_membership_change, team_membership: membership, season: season, kind: "contract", effective_on: d + 10,
                                      phase: "pre_game", selected_cost_type: "normal_cost")
      create(:team_membership_change, team_membership: membership, season: season, kind: "release", effective_on: d + 20,
                                      phase: "pre_game", selected_cost_type: "normal_cost")
      expect(entry_at(d + 9, "post_game").opener_surcharge).to eq(1)
      expect(entry_at(d + 10, "pre_game").opener_surcharge).to eq(0)
      expect(entry_at(d + 20, "pre_game")).to have_attributes(on_team: false, opener_surcharge: 0)
    end

    it "中継ぎ契約のまま放出された後（on_team が false）は、登板済みでも加算しない（Y27-INV10・在籍の条件）" do
      opener!
      create(:team_membership_change, team_membership: membership, season: season, kind: "join", effective_on: Date.new(2026, 4, 1),
                                      phase: "pre_game", selected_cost_type: "relief_only_cost")
      create(:team_membership_change, team_membership: membership, season: season, kind: "release", effective_on: d + 20,
                                      phase: "pre_game", selected_cost_type: "relief_only_cost")
      expect(entry_at(d + 19, "post_game")).to have_attributes(on_team: true, selected_cost_type: "relief_only_cost", opener_surcharge: 1)
      expect(entry_at(d + 20, "pre_game")).to have_attributes(on_team: false, selected_cost_type: "relief_only_cost", opener_surcharge: 0)
    end

    it "中継ぎ契約へ後から変えた場合は、登板済みならその時点から +1" do
      opener!
      create(:team_membership_change, team_membership: membership, season: season, kind: "join", effective_on: Date.new(2026, 4, 1),
                                      phase: "pre_game", selected_cost_type: "normal_cost")
      create(:team_membership_change, team_membership: membership, season: season, kind: "contract", effective_on: d + 3,
                                      phase: "pre_game", selected_cost_type: "relief_only_cost")
      expect(entry_at(d + 2, "post_game").opener_surcharge).to eq(0)
      expect(entry_at(d + 3, "pre_game").opener_surcharge).to eq(1)
    end
  end

  describe "TeamMembership#selected_cost_value（Y27-INV11）" do
    it "cost_surcharge が nil・0 なら今と同じ値、1 ならコスト表の値 + 1" do
      expect(membership.selected_cost_value(cost)).to eq(5)
      membership.cost_surcharge = 0
      expect(membership.selected_cost_value(cost)).to eq(5)
      membership.cost_surcharge = 1
      expect(membership.selected_cost_value(cost)).to eq(6)
    end

    it "コスト表が無い時は 0 のまま（+1 しない）" do
      membership.cost_surcharge = 1
      expect(membership.selected_cost_value(nil)).to eq(0)
    end

    it "コスト表に値が無い時も 0 のまま" do
      lone = create(:team_membership, team: team, player: create(:player, :pitcher), selected_cost_type: "relief_only_cost")
      expect(lone.selected_cost_value(cost)).to eq(0)
      lone.cost_surcharge = 1
      expect(lone.selected_cost_value(cost)).to eq(0)
    end
  end

  describe "RosterConstraintChecker（Y27-INV11）" do
    # 1 軍の合計をちょうど 120 に（人数別の上限に合わせる）
    let(:checker) { RosterConstraintChecker.new(team: team, season: season, cost_list: cost) }
    let(:limit) { Team.first_squad_cost_limit_for_count(count) }
    let(:count) { 28 } # 28 人以上は上限 120 で一定（29 人目を足しても上限が上がらない）
    let!(:fillers) do
      Array.new(count - 1) do
        p = create(:player)
        create(:cost_player, cost: cost, player: p, normal_cost: 1)
        create(:team_membership, team: team, player: p, squad: "first", selected_cost_type: "normal_cost", first_since: Date.new(2026, 4, 1))
      end
    end

    before do
      # 投手 5 + 24 人 = 上限ちょうどになるよう、1 人のコストで調整する
      fillers.first.player.cost_players.first.update!(normal_cost: limit - 5 - (count - 2))
      schedule(Date.new(2026, 4, 1))
    end

    def kinds_at(date, phase)
      checker.point_violations(described_class.new(team), date, phase).select { |v| v.kind == "first_squad_cost" }
    end

    it "加算前は上限ちょうどで違反なし" do
      opener!
      expect(kinds_at(d, "pre_game")).to be_empty
    end

    it "(D, in_game) で first_squad_cost の違反（超過 1）、(D, pre_game) には出ない" do
      opener!
      violations = kinds_at(d, "in_game")
      expect(violations.size).to eq(1)
      expect(violations.first.severity).to eq(1)
    end

    it "violations_from の時点に (D, in_game) が入る" do
      opener!
      found = checker.violations_from(described_class.new(team), [ Date.new(2026, 4, 1), "pre_game" ])
      expect(found.select { |v| v.kind == "first_squad_cost" }.map { |v| [ v.date, v.phase ] }).to include([ d, "in_game" ])
    end

    it "登板を足しただけの状態で new_violations は空（+1 だけでは保存が止まらない）" do
      before_state = described_class.new(team)
      opener!
      after_state = described_class.new(team)
      expect(checker.new_violations(before_state, after_state, [ d, "pre_game" ])).to be_empty
    end

    it "+1 の入った後に (D, pre_game) へ 1 軍を 1 人足す昇格は、(D, in_game) の超過が増えるので止まる" do
      opener!
      state_before = described_class.new(team)
      extra_player = create(:player)
      create(:cost_player, cost: cost, player: extra_player, normal_cost: 1)
      extra = create(:team_membership, team: team, player: extra_player, squad: "second", selected_cost_type: "normal_cost")
      create(:season_roster, team_membership: extra, season: season, squad: "first", registered_on: d, phase: "pre_game")
      state_after = described_class.new(Team.find(team.id)) # team の在籍の読み込みキャッシュを避ける
      found = checker.new_violations(state_before, state_after, [ d, "pre_game" ])
      expect(found.map { |v| [ v.kind, v.date, v.phase ] }).to include([ "first_squad_cost", d, "in_game" ])
    end

    it "同じ契約・カードで加算 0 と 1 の時点が混ざってもキャッシュで値が混ざらない" do
      opener!
      state = described_class.new(team)
      pre = checker.point_violations(state, d, "pre_game")
      post = checker.point_violations(state, d, "in_game")
      pre_again = checker.point_violations(state, d, "pre_game")
      expect(pre.select { |v| v.kind == "first_squad_cost" }).to be_empty
      expect(post.select { |v| v.kind == "first_squad_cost" }.size).to eq(1)
      expect(pre_again.select { |v| v.kind == "first_squad_cost" }).to be_empty
    end
  end

  describe "2026 の不変（Y27-INV21）" do
    it "legacy の行と legacy の opener 登板だけのチームでは、どの時点の 1 軍・全体コストも登板前と同じ" do
      points = [ [ d - 1, "pre_game" ], [ d, "pre_game" ], [ d, "in_game" ], [ d, "post_game" ], [ d + 30, "pre_game" ] ]
      snapshot = lambda do
        state = described_class.new(team)
        points.map { |date, phase| [ state.first_views(date, phase).sum { |tm| tm.selected_cost_value(cost) }, state.on_team_memberships(date, phase).size ] }
      end
      before_values = snapshot.call
      opener!(rules_year: nil)
      opener!(rules_year: nil, date: d + 3)
      expect(snapshot.call).to eq(before_values)
      expect(before_values.map(&:first)).to all(eq(5))
    end
  end
end
