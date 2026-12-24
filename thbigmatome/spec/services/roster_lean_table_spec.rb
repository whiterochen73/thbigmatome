require "rails_helper"

# Test Basis: Lean に書いた 1軍編成のルールの答えの表（spec/fixtures/files/roster_lean_table.txt。書き出し元は RosterExport.lean）と、
# Dugout の本物のメソッドの答えを総当たりで比べる（cmd_3046 / subtask_3046b）。表のルールの出典は thbig-rules/rulebook/02 §2.1・§2.3 と
# IRC Rules 2027。行の意味: L 人数 上限（- は登録できない）/ W チーム シリーズ 外か / C 契約 投 野 / B 投だけ 野だけ 両方 適法か /
# K a b 可否（0 日に上げ、a 日に落とし、b 日に上げ直す）。
# 表と食い違う箇所は、表に合わせず「今の挙動」の example に分けて食い違いの範囲を固定する。
RSpec.describe "1軍編成のルール: Lean の表と Dugout の突き合わせ" do
  table = File.readlines(File.expand_path("../fixtures/files/roster_lean_table.txt", __dir__), chomp: true).map(&:split).group_by(&:first)
  table = table.transform_values { |rows| rows.map { |r| r.drop(1) } }

  let(:base) { Date.new(2026, 5, 2) } # K の 0 日 = D
  let(:team) { create(:team, team_type: "normal") }
  let!(:season) { create(:season, team: team, current_date: base) }
  let(:cost) { create(:cost, end_date: nil) }
  let(:card_sets) { {} }

  def card_set_for(set_type)
    card_sets[set_type] ||= create(:card_set, set_type: set_type)
  end

  # 主な位置が position のカードを持つ所属
  def member(contract, card_type: "batter", position: "SS", set_type: "annual", cost_value: nil, series: nil)
    player = create(:player, series: series)
    card = add_card(player, card_set_for(set_type), card_type, [ position ]) if position
    create(:cost_player, cost: cost, player: player, normal_cost: cost_value) if cost_value
    create(:team_membership, team: team, player: player, player_card: card, selected_cost_type: contract)
  end

  def record(membership, squad, date, phase = "pre_game")
    create(:season_roster, season: season, team_membership: membership, squad: squad, registered_on: date, phase: phase)
  end

  it "表の行数が欠けていない（L36・W8・C4・B84・K260）" do
    expect(table.transform_values(&:size)).to eq("L" => 36, "W" => 8, "C" => 4, "B" => 84, "K" => 260)
  end

  describe "L: 人数とコスト上限" do
    it "0〜35 人の全点で Team.first_squad_cost_limit_for_count が表と一致する（- は nil）" do
      mismatches = table.fetch("L").filter_map do |n, limit|
        actual = Team.first_squad_cost_limit_for_count(n.to_i)
        [ n.to_i, limit, actual ] unless actual == (limit == "-" ? nil : limit.to_i)
      end
      expect(mismatches).to eq([])
    end

    it "最低人数は表の - が終わる人数と同じ。最大人数は 29" do
      expect(Team.first_squad_minimum_players).to eq(table.fetch("L").find { |_, limit| limit != "-" }.first.to_i)
      expect(RosterConstraintChecker::FIRST_SQUAD_MAX).to eq(29) # 表の外。RosterExport.lean の Legal（length ≤ 29）
    end

    # count 人・合計コスト total の 1軍を作り、(date, phase) の違反の種類を返す
    def violation_kinds(count, total, date:, phase: "pre_game")
      per, rest = total.divmod(count)
      memberships = Array.new(count) do |i|
        member("normal_cost", cost_value: per + (i < rest ? 1 : 0)).tap { |m| record(m, "first", base - 10) }
      end
      state = RosterState.new(team, memberships: memberships)
      RosterConstraintChecker.new(team: team, season: season).point_violations(state, date, phase).map(&:kind)
    end

    table.fetch("L").reject { |_, limit| limit == "-" }.each do |n, limit|
      count = n.to_i
      max = limit.to_i

      it "#{count} 人: 保存の検査は合計 #{max} を通し #{max + 1} を止める#{'。人数の超過も出る' if count > 29}" do
        over = count > 29 ? [ "first_squad_max" ] : []
        expect(violation_kinds(count, max, date: base)).to eq(over)
        SeasonRoster.delete_all # 1 つ目の 1軍を 2軍に戻す（記録の無い選手は 2軍）
        expect(violation_kinds(count, max + 1, date: base)).to eq(over + [ "first_squad_cost" ])
      end
    end

    describe "24 人以下（表は登録できない。今の Dugout は試合日の試合前だけ人数で止め、コストは見ない）" do
      before do
        create(:season_schedule, season: season, date: base - 10, date_type: "game_day") # シーズン初日
        create(:season_schedule, season: season, date: base, date_type: "game_day")
      end

      it "試合日の試合前は first_squad_min" do
        expect(violation_kinds(24, 240, date: base)).to eq([ "first_squad_min" ])
      end

      it "試合日の試合後・試合の無い日・シーズン初日は、24 人で合計 240 でも違反が出ない" do
        expect(violation_kinds(24, 240, date: base, phase: "post_game")).to eq([])
        state = RosterState.new(team)
        checker = RosterConstraintChecker.new(team: team, season: season)
        expect(checker.point_violations(state, base + 1, "pre_game")).to eq([])
        expect(checker.point_violations(state, base - 10, "pre_game")).to eq([]) # シーズン初日
      end
    end
  end

  describe "W: 外の世界かどうか" do
    set_types = { "touhou" => "annual", "hachinai" => "hachinai61", "tamayomi" => "tamayomi2", "original" => "pm2026" }

    it "カードがある時はカードのシリーズで決まり、全点が表と一致する（選手のシリーズが違っていても）" do
      mismatches = table.fetch("W").flat_map do |team_type, series, outside|
        (set_types.keys + [ nil ]).filter_map do |player_series|
          card = PlayerCard.new(card_set: CardSet.new(set_type: set_types.fetch(series), series: series))
          membership = TeamMembership.new(player: Player.new(series: player_series), player_card: card)
          actual = Team.new(team_type: team_type).outside_world_membership?(membership)
          [ team_type, series, player_series, actual ] unless actual.to_s == outside
        end
      end
      expect(mismatches).to eq([])
    end

    it "カードが無い時は選手のシリーズで決まり、全点が表と一致する" do
      mismatches = table.fetch("W").filter_map do |team_type, series, outside|
        actual = Team.new(team_type: team_type).outside_world_membership?(TeamMembership.new(player: Player.new(series: series)))
        [ team_type, series, actual ] unless actual.to_s == outside
      end
      expect(mismatches).to eq([])
    end
  end

  describe "C: 契約と投手・野手の数え方" do
    contract_types = { "fielder" => "fielder_only_cost", "pitcher" => "pitcher_only_cost", "relief" => "relief_only_cost", "twoWay" => "two_way_cost" }

    it "専任・二刀流の 4 契約は、カードに関係なく全点が表と一致する" do
      cards = [ nil, %w[pitcher P], %w[batter SS], %w[pitcher 3B], %w[batter P] ]
      mismatches = table.fetch("C").flat_map do |contract, pitcher, fielder|
        cards.filter_map do |card_type, position|
          tm = member(contract_types.fetch(contract), card_type: card_type, position: position)
          actual = [ tm.pitcher_role?, tm.fielder_role? ].map(&:to_s)
          [ contract, card_type, position, actual ] unless actual == [ pitcher, fielder ]
        end
      end
      expect(mismatches).to eq([])
    end

    let(:contract_rows) { table.fetch("C") }

    # 2027 で通常契約（normal_cost）を投手契約・野手契約として扱う場合。契約の呼び名（contract_kind）の行と、数え方を比べる
    def normal_cost_result(card_type, position)
      tm = member("normal_cost", card_type: card_type, position: position)
      name = tm.contract_kind(RuleSet.for_year(2027)).to_s
      expected = contract_rows.find { |contract, _, _| contract == name }&.drop(1)
      [ name, expected, [ tm.pitcher_role?, tm.fielder_role? ].map(&:to_s) ]
    end

    it "normal_cost: 主な位置と card_type がそろうカードは、呼び名の行と一致する" do
      expect(normal_cost_result("pitcher", "P")).to eq([ "pitcher", %w[true false], %w[true false] ])
      expect(normal_cost_result("batter", "SS")).to eq([ "fielder", %w[false true], %w[false true] ])
    end

    it "現状（表と食い違う）: normal_cost は呼び名が card_type、数え方が主な位置なので、そろわないカードでは逆になる" do
      expect(normal_cost_result("pitcher", "3B")).to eq([ "pitcher", %w[true false], %w[false true] ])
      expect(normal_cost_result("batter", "P")).to eq([ "fielder", %w[false true], %w[true false] ])
    end

    it "現状（表に無い）: normal_cost でカードが無い所属は、投手にも野手にも数えない" do
      expect(normal_cost_result(nil, nil)).to eq([ "normal", nil, %w[false false] ])
    end
  end

  describe "B: 外の世界枠の人数と内訳" do
    it "0〜6 人の全 84 点で、保存の検査（RosterConstraintChecker）と Team の検査が表と一致する" do
      pools = %w[pitcher_only_cost fielder_only_cost two_way_cost].map do |contract|
        Array.new(6) { member(contract, set_type: "tamayomi2").tap { |m| record(m, "first", base) } }
      end
      checker = RosterConstraintChecker.new(team: team, season: season)

      mismatches = table.fetch("B").filter_map do |*numbers, legal|
        chosen = pools.zip(numbers.map(&:to_i)).flat_map { |pool, n| pool.first(n) }
        kinds = checker.point_violations(RosterState.new(team, memberships: chosen), base, "pre_game").map(&:kind)
        by_checker = !kinds.intersect?(%w[outside_world_limit outside_world_balance])
        by_team = [ team.validate_outside_world_limit(chosen), team.validate_outside_world_balance(chosen) ].all?
        [ numbers, legal, by_checker, by_team ] unless [ by_checker.to_s, by_team.to_s ] == [ legal, legal ]
      end
      expect(mismatches).to eq([])
    end
  end

  describe "K: 降格から 10 日" do
    let(:writer) { RosterWriter.new(team: team, user: create(:user), commissioner: false) }
    # 同じ日に上げて落とした時の免除。ルールではなく、取り消しが無かった頃の名残（Operator 2026-12-24、裁定台帳 AMB-65）。cmd_3051 で外す時に、この example も直す
    exempted = (0..9).map { |b| [ 0, b ] }

    # RosterWriter の昇格の拒否（private の reject_if_not_promotable!）と、RosterState#cooldown_violations の答えを全点で返す
    def answers(points)
      rows = points.map do |a, b|
        m = member("normal_cost", position: nil)
        record(m, "first", base)
        record(m, "second", base + a)
        [ m, a, b ]
      end
      state = RosterState.new(team)
      by_writer = rows.to_h do |m, a, b|
        allowed = begin
          writer.send(:reject_if_not_promotable!, m, state.entry(m.id, base + b), base + b)
          true
        rescue RosterWriter::Rejected
          false
        end
        [ [ a, b ], allowed ]
      end
      rows.each { |m, _, b| record(m, "first", base + b) }
      violated = RosterState.new(team).cooldown_violations.keys.map(&:first).to_set
      by_state = rows.to_h { |m, a, b| [ [ a, b ], !violated.include?(m.id) ] }
      [ by_writer, by_state ]
    end

    def rows_for(table)
      table.fetch("K").map { |a, b, ok| [ [ a.to_i, b.to_i ], ok == "true" ] }.to_h
    end

    let(:results) { answers(rows_for(table).keys) }

    it "同じ日の昇降格（a=0, b≦9）を除く 250 点は、昇格の拒否も RosterState の違反も表と一致する" do
      expected = rows_for(table).except(*exempted)
      expect(expected.size).to eq(250)
      results.each { |actual| expect(actual.except(*exempted)).to eq(expected) }
    end

    it "現状（表と食い違う）: a=0 の b≦9 の 10 点は、表は不可だが Dugout は通す" do
      expected = rows_for(table)
      results.each do |actual|
        expect(actual.keys.reject { |k| actual[k] == expected[k] }).to eq(exempted)
        expect(actual.values_at(*exempted)).to all(be(true))
      end
    end

    describe "RosterWriter を通した保存（コミッショナーでない人）" do
      let!(:target) { member("normal_cost", card_type: "pitcher", position: "P", cost_value: 4) }

      before do
        create(:season_schedule, season: season, date: base - 1, date_type: "game_day") # シーズン初日
        (0..14).each { |i| create(:season_schedule, season: season, date: base + i, date_type: "game_day") }
        25.times { record(member("normal_cost", cost_value: 4), "first", base - 1) }
      end

      def move(squad, day, phase = "pre_game")
        writer.update!([ { team_membership_id: target.id, squad: squad } ], date: base + day, phase: phase)
      end

      def squad_at(day, phase = "pre_game")
        RosterState.new(team).at(base + day, phase).fetch(target.id).squad
      end

      def pitch_on(day)
        create(:pitcher_game_state, pitcher: target.player, team: team, role: "starter",
                                    season_schedule: season.season_schedules.find_by!(date: base + day))
      end

      # 0 日の試合前に昇格、a 日の試合後に降格、b 日に再昇格（b == a なら試合後、それ以外は試合前）
      def play(a, b)
        move("first", 0)
        move("second", a, "post_game")
        move("first", b, b == a ? "post_game" : "pre_game")
      end

      [ [ 1, 11 ], [ 3, 13 ] ].each do |a, b|
        it "K #{a} #{b}: 通る" do
          play(a, b)
          expect(squad_at(b, "post_game")).to eq("first")
        end
      end

      [ [ 1, 1 ], [ 1, 10 ], [ 3, 3 ], [ 3, 12 ] ].each do |a, b|
        it "K #{a} #{b}: クールダウンで拒否する" do
          expect { play(a, b) }.to raise_error(RosterWriter::Rejected, /cooldown/)
        end
      end

      it "K 0 10: 通る" do
        play(0, 10)
        expect(squad_at(10)).to eq("first")
      end

      [ 0, 1, 9 ].each do |b|
        it "現状（表は不可。取り消しが無かった頃の名残・AMB-65）K 0 #{b}: 試合前に昇格→試合後に降格→再昇格が通る" do
          play(0, b)
          expect(squad_at(b, "post_game")).to eq("first")
        end
      end

      %w[pre_game in_game post_game].each do |phase|
        it "現状（取り消しが無かった頃の名残・AMB-65）: 登板記録があっても、同じ日の #{phase} に落として翌日の試合前に上げ直せる" do
          move("first", 0)
          pitch_on(0)
          move("second", 0, phase)
          move("first", 1)
          expect(squad_at(1)).to eq("first")
          expect(PitcherGameState.where(pitcher_id: target.player_id).count).to eq(1)
        end
      end

      it "現状（取り消しが無かった頃の名残・AMB-65）: 毎日「試合前に昇格・登板・試合後に降格」を繰り返せる" do
        4.times do |day|
          move("first", day)
          pitch_on(day)
          move("second", day, "post_game")
        end
        expect((0..3).map { |d| [ squad_at(d, "in_game"), squad_at(d, "post_game") ] }).to all(eq(%w[first second]))
      end

      it "免除は日付が同じ時だけ: 前日の試合後に昇格して当日の試合前に降格すると、上げ直せない" do
        move("first", 0, "post_game")
        move("second", 1)
        expect { move("first", 2) }.to raise_error(RosterWriter::Rejected, /cooldown/)
      end

      it "免除は昇格した日の降格だけ: 前から 1軍の選手を落とすと、同じ日の試合後にも上げ直せない" do
        record(target, "first", base - 1)
        move("second", 0)
        expect { move("first", 0, "post_game") }.to raise_error(RosterWriter::Rejected, /cooldown/)
      end
    end
  end
end
