require "rails_helper"

# Test Basis: context/thbig-dugout-roster-correction-design.md §8.2（RC-S-2）。RC-API-03（記録の削除）・RC-API-04（一覧の card_set_name）・
# RC-INV-01（消した後の差分検査）・03（放出と対の降格）・04（後に記録が残る登録は消せない）・05（最後の 1 件）・06（登板の保存値）・08（登録の時だけの検査を当てない）・09・10。
# 境界は数値で固定する: 1軍の上限 29 人（29/30）、28 人の 1軍コスト上限 120（120/121）、チーム全体 200（200/201）。
RSpec.describe "DELETE /api/v1/teams/:team_id/team_membership_changes/:id", type: :request do
  let(:team) { create(:team) }
  let(:cost) { create(:cost, end_date: nil) }
  let(:season) { create(:season, team: team) }
  let(:start_day) { Date.new(2026, 4, 1) }

  around { |example| I18n.with_locale(:ja) { example.run } }

  # シーズン初日(4/1)・5/10・5/20 が試合日。5/5・5/12・5/18 は試合のない日
  before do
    [ "2026-04-01", "2026-05-10", "2026-05-20" ].each do |date|
      create(:season_schedule, season: season, date: date, date_type: "game_day")
    end
    pin_current_date(season, Date.new(2026, 5, 15))
  end

  # 4/1 に登録（join）した選手。first: true なら 4/1 に 1軍へ昇格済み
  def add_member(first: false, cost_value: 4, relief_cost: nil, joined_on: start_day, card: nil, **values)
    player = create(:player)
    membership = create(:team_membership, team: team, player: player, selected_cost_type: "normal_cost",
                                          first_since: first ? joined_on : nil)
    membership.update_columns(player_card_id: card.id) if card # 現行外のカードの行は検証を通らないので列だけ書く
    create(:cost_player, cost: cost, player: player, normal_cost: cost_value, relief_only_cost: relief_cost)
    add_change(membership, "join", joined_on, player_card_id: card&.id, **values)
    membership
  end

  def add_firsts(count)
    Array.new(count) { add_member(first: true) }
  end

  def add_change(membership, kind, on, phase: "pre_game", **values)
    create(:team_membership_change, { team_membership: membership, season: season, kind: kind, effective_on: on, phase: phase,
                                      selected_cost_type: "normal_cost" }.merge(values))
  end

  def roster(membership, squad, on, phase: "pre_game", **attrs)
    create(:season_roster, season: season, team_membership: membership, squad: squad, registered_on: on, phase: phase, **attrs)
  end

  # 1軍の選手を 5/12 に放出した状態（放出の記録・対の降格・写し）にする
  def release_first(membership, on)
    release = add_change(membership, "release", on)
    pair = roster(membership, "second", on, team_membership_change: release)
    membership.update_columns(on_team: false, squad: "second")
    [ release, pair ]
  end

  def delete_change(record, team_id: team.id)
    delete "/api/v1/teams/#{team_id}/team_membership_changes/#{record.id}"
  end

  def entry(membership, date, phase = "pre_game")
    RosterState.new(team.reload).entry(membership.id, date, phase)
  end

  def violations
    response.parsed_body["violations"]
  end

  # team_players の応答のどこかに出てくる player_id（入れ子を問わず）
  def player_ids_in(node)
    case node
    when Hash then node.flat_map { |k, v| k == "player_id" ? [ v ] : player_ids_in(v) }
    when Array then node.flat_map { |v| player_ids_in(v) }
    else []
    end
  end

  shared_examples "削除の拒否で何も消えない" do
    it "記録も対の降格も残る" do
      record = target
      expect { delete_change(record) }.not_to change { [ TeamMembershipChange.count, SeasonRoster.count ] }
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  context "一般ユーザー" do
    include_context "authenticated user"
    before { team.update!(user: user) }

    describe "RC-API-03 の応答" do
      it "消すと 200 で { message, warnings } を返す。警告は文字列の配列" do
        member = add_member
        contract = add_change(member, "contract", Date.new(2026, 5, 5), display_name: "仮")

        expect { delete_change(contract) }.to change(TeamMembershipChange, :count).by(-1)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["message"]).to be_present
        expect(response.parsed_body["warnings"]).to eq([])
      end

      it "他チームの記録は 404（消えない）" do
        other_team = create(:team, user: user)
        other_season = create(:season, team: other_team)
        other = create(:team_membership, team: other_team)
        foreign = create(:team_membership_change, team_membership: other, season: other_season, kind: "join", effective_on: start_day)

        expect { delete_change(foreign) }.not_to change(TeamMembershipChange, :count)
        expect(response).to have_http_status(:not_found)
      end

      it "存在しない記録は 404" do
        delete "/api/v1/teams/#{team.id}/team_membership_changes/0"
        expect(response).to have_http_status(:not_found)
      end

      it "二重削除は 2 回目が 404" do
        contract = add_change(add_member, "contract", Date.new(2026, 5, 5), display_name: "仮")
        delete_change(contract)
        expect(response).to have_http_status(:ok)

        delete_change(contract)
        expect(response).to have_http_status(:not_found)
      end

      # Test Basis: context/thbig-dugout-permission-redesign.md PERM-028
      it "他のユーザーのチームの記録も消せる" do
        stranger_team = create(:team, user: create(:user))
        stranger_season = create(:season, team: stranger_team)
        record = create(:team_membership_change, team_membership: create(:team_membership, team: stranger_team), season: stranger_season,
                                                 kind: "contract", effective_on: start_day)

        expect { delete_change(record, team_id: stranger_team.id) }.to change(TeamMembershipChange, :count).by(-1)
        expect(response).to have_http_status(:ok)
      end
    end

    describe "RC-INV-01 契約の変更を消した後の検査" do
      # 27 人 x コスト 4 = 108 と、5/5 に救援専任（コスト 3）へ替えた 1 人。28 人の 1軍上限は 120
      def setup_contract_change(normal_cost)
        add_firsts(27)
        member = add_member(first: true, cost_value: normal_cost, relief_cost: 3)
        add_change(member, "contract", Date.new(2026, 5, 5), selected_cost_type: "relief_only_cost")
        member.update_columns(selected_cost_type: "relief_only_cost")
        TeamMembershipChange.find_by!(team_membership: member, kind: "contract")
      end

      it "消すと 5/10 の 1軍コストが 121 になる削除は 422 で違反の日付を返し、記録は残る" do
        contract = setup_contract_change(13)

        expect { delete_change(contract) }.not_to change(TeamMembershipChange, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(violations.map { |v| v["date"] }).to include("2026-05-10")
        expect(violations.first).to include("kind" => "first_squad_cost")
        expect(contract.team_membership.reload.selected_cost_type).to eq("relief_only_cost")
      end

      it "120 ちょうどなら通る" do
        contract = setup_contract_change(12)

        expect { delete_change(contract) }.to change(TeamMembershipChange, :count).by(-1)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["warnings"]).to eq([])
      end

      it "消す前から 121 で、削除しても 121 のまま変わらないなら止めない" do
        add_firsts(27)
        member = add_member(first: true, cost_value: 13)
        contract = add_change(member, "contract", Date.new(2026, 5, 5), display_name: "仮") # コストは変わらない記録

        expect { delete_change(contract) }.to change(TeamMembershipChange, :count).by(-1)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["warnings"]).to eq([])
      end

      it "チーム全体のコスト: コスト除外の契約変更を消して 201 になるなら 422、200 ちょうどなら通る" do
        make = lambda do |last_cost|
          Array.new(19) { add_member(cost_value: 10) }
          member = add_member(cost_value: last_cost)
          add_change(member, "contract", Date.new(2026, 5, 5), excluded_from_team_total: true)
        end
        contract = make.call(11) # 19 x 10 + 11 = 201

        expect { delete_change(contract) }.not_to change(TeamMembershipChange, :count)
        expect(response).to have_http_status(:unprocessable_content)
        expect(violations.first).to include("kind" => "team_total_cost")
        expect(response.parsed_body["error"]).to include("201")
      end

      it "チーム全体 200 ちょうどは通る" do
        Array.new(19) { add_member(cost_value: 10) }
        member = add_member(cost_value: 10)
        contract = add_change(member, "contract", Date.new(2026, 5, 5), excluded_from_team_total: true)

        expect { delete_change(contract) }.to change(TeamMembershipChange, :count).by(-1)
        expect(response).to have_http_status(:ok)
      end
    end

    describe "RC-INV-03 放出の削除" do
      it "1軍で放出された選手の放出を消すと、対の降格も消え、放出の日以降も 1軍で在籍する。写しも戻る" do
        firsts = add_firsts(27)
        member = add_member(first: true)
        release, pair = release_first(member, Date.new(2026, 5, 12))

        expect { delete_change(release) }.to change(TeamMembershipChange, :count).by(-1).and change(SeasonRoster, :count).by(-1)

        expect(response).to have_http_status(:ok)
        expect(TeamMembershipChange.exists?(release.id)).to be(false)
        expect(SeasonRoster.exists?(pair.id)).to be(false)
        expect(entry(member, Date.new(2026, 5, 12))).to have_attributes(on_team: true, squad: "first")
        expect(entry(member, Date.new(2026, 5, 20))).to have_attributes(on_team: true, squad: "first")
        expect(member.reload).to have_attributes(on_team: true, squad: "first")
        expect(firsts.size).to eq(27)
      end

      it "2軍で放出された選手（対の降格なし）の放出も消せる" do
        member = add_member
        release = add_change(member, "release", Date.new(2026, 5, 12))
        member.update_columns(on_team: false)

        expect { delete_change(release) }.to change(TeamMembershipChange, :count).by(-1)

        expect(response).to have_http_status(:ok)
        expect(member.reload.on_team).to be(true)
      end

      it "後の試合日の 1軍が 29 人になるなら通る" do
        add_firsts(27)
        member = add_member(first: true)
        release_first(member, Date.new(2026, 5, 12))
        later = add_member
        roster(later, "first", Date.new(2026, 5, 18))
        release = TeamMembershipChange.find_by!(team_membership: member, kind: "release")

        delete_change(release) # 5/12: 28 人、5/18 以降: 29 人

        expect(response).to have_http_status(:ok)
      end

      context "後の試合日の 1軍が 30 人になる削除" do
        let(:target) do
          add_firsts(28)
          member = add_member(first: true)
          release, = release_first(member, Date.new(2026, 5, 12))
          later = add_member
          roster(later, "first", Date.new(2026, 5, 18)) # 放出を消すと 5/18 以降が 30 人
          release
        end

        it "一般ユーザーは 422 で、違反の日付は後の日付" do
          delete_change(target)
          expect(response).to have_http_status(:unprocessable_content)
          expect(violations.first).to include("kind" => "first_squad_max", "date" => "2026-05-18")
        end

        include_examples "削除の拒否で何も消えない"
      end

      context "消した時点そのもの（放出の日付・区分）の 1軍が 30 人になる削除" do
        let(:target) do
          add_firsts(29)
          member = add_member(first: true)
          release, = release_first(member, Date.new(2026, 5, 12))
          release
        end

        it "一般ユーザーは 422 で、違反の日付は消した時点" do
          delete_change(target)
          expect(response).to have_http_status(:unprocessable_content)
          expect(violations.first).to include("kind" => "first_squad_max", "date" => "2026-05-12", "phase" => "pre_game")
        end

        include_examples "削除の拒否で何も消えない"
      end

      it "放出の後に再登録がある選手の放出を消すと、放出の日から再登録の日まで在籍が続き、再登録の値が再登録の日から効く" do
        member = add_member
        release = add_change(member, "release", Date.new(2026, 5, 5))
        add_change(member, "join", Date.new(2026, 5, 12), display_name: "再")
        member.update_columns(display_name: "再")

        delete_change(release)

        expect(response).to have_http_status(:ok)
        expect(entry(member, Date.new(2026, 5, 6))).to have_attributes(on_team: true, display_name: nil)
        expect(entry(member, Date.new(2026, 5, 11))).to have_attributes(on_team: true, display_name: nil)
        expect(entry(member, Date.new(2026, 5, 12))).to have_attributes(on_team: true, display_name: "再")
      end

      it "現行外のカードを持つ選手の放出を消せる（登録時のカードの検査を当てない。RC-INV-08）" do
        old_card = create(:player_card, card_set: create(:card_set, is_current: false))
        member = add_member(card: old_card)
        release = add_change(member, "release", Date.new(2026, 5, 12), player_card_id: old_card.id)
        member.update_columns(on_team: false)

        delete_change(release)

        expect(response).to have_http_status(:ok)
        expect(member.reload.on_team).to be(true)
      end
    end

    describe "RC-INV-04 後に記録が残る登録は消せない" do
      context "後に契約の記録がある登録" do
        let(:target) do
          member = add_member
          add_change(member, "contract", Date.new(2026, 5, 5), display_name: "仮")
          TeamMembershipChange.find_by!(team_membership: member, kind: "join")
        end

        it "422 で violations は空、メッセージに契約 1 件" do
          delete_change(target)
          expect(response).to have_http_status(:unprocessable_content)
          expect(violations).to eq([])
          expect(response.parsed_body["error"]).to include("契約 1 件")
          expect(response.parsed_body["error"]).not_to include("放出")
        end

        include_examples "削除の拒否で何も消えない"
      end

      context "後に昇格の記録がある登録（登録と同じ日付・区分）" do
        let(:target) do
          member = add_member
          roster(member, "first", start_day)
          TeamMembershipChange.find_by!(team_membership: member, kind: "join")
        end

        it "422 でメッセージに昇降格 1 件" do
          delete_change(target)
          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body["error"]).to include("昇降格 1 件")
          expect(violations).to eq([])
        end

        include_examples "削除の拒否で何も消えない"
      end

      it "後に昇格の記録が（登録より後の日付で）あっても 422" do
        member = add_member
        roster(member, "first", Date.new(2026, 5, 5))
        join = TeamMembershipChange.find_by!(team_membership: member, kind: "join")

        expect { delete_change(join) }.not_to change(TeamMembershipChange, :count)
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["error"]).to include("昇降格 1 件")
      end

      it "1軍で放出された日に同じ時点で再登録した選手の再登録は消せる（放出と対の降格は登録より前の記録で、数えない）" do
        member = add_member(first: true)
        release, pair = release_first(member, Date.new(2026, 5, 12))
        rejoin = add_change(member, "join", Date.new(2026, 5, 12))

        expect { delete_change(rejoin) }.to change(TeamMembershipChange, :count).by(-1)

        expect(response).to have_http_status(:ok)
        expect(TeamMembershipChange.exists?(release.id)).to be(true)
        expect(SeasonRoster.exists?(pair.id)).to be(true)
        expect(entry(member, Date.new(2026, 5, 13)).on_team).to be(false)
      end

      it "契約・放出・昇降格が複数あれば件数を種類ごとに出す。0 件の種類は書かない" do
        member = add_member
        add_change(member, "contract", Date.new(2026, 5, 5), display_name: "a")
        add_change(member, "contract", Date.new(2026, 5, 6), display_name: "b")
        add_change(member, "release", Date.new(2026, 5, 7))
        join = TeamMembershipChange.find_by!(team_membership: member, kind: "join")

        delete_change(join)

        expect(response.parsed_body["error"]).to include("契約 2 件・放出 1 件")
        expect(response.parsed_body["error"]).not_to include("昇降格")
      end

      it "次の登録より後の記録は数えない（最初の登録は消せる）" do
        member = add_member
        first_join = TeamMembershipChange.find_by!(team_membership: member, kind: "join")
        add_change(member, "join", Date.new(2026, 5, 10), display_name: "再")
        add_change(member, "contract", Date.new(2026, 5, 12), display_name: "後")

        delete_change(first_join)

        expect(response).to have_http_status(:ok)
        expect(entry(member, Date.new(2026, 5, 1)).on_team).to be(false)
        expect(entry(member, Date.new(2026, 5, 10)).on_team).to be(true)
      end

      it "放出の後の再登録で、後に記録が無いものは消せる。消した後は放出のまま" do
        member = add_member
        add_change(member, "release", Date.new(2026, 5, 5))
        rejoin = add_change(member, "join", Date.new(2026, 5, 12))

        delete_change(rejoin)

        expect(response).to have_http_status(:ok)
        expect(entry(member, Date.new(2026, 5, 13)).on_team).to be(false)
        expect(member.reload.on_team).to be(false)
      end

      it "放出の後の再登録に後の記録があれば消せない" do
        member = add_member
        add_change(member, "release", Date.new(2026, 5, 5))
        rejoin = add_change(member, "join", Date.new(2026, 5, 12))
        add_change(member, "contract", Date.new(2026, 5, 14), display_name: "後")

        expect { delete_change(rejoin) }.not_to change(TeamMembershipChange, :count)
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    describe "RC-INV-05 最後の 1 件" do
      it "記録が join 1 件だけの選手の join を消すと、行は残り on_team = false・squad = second。一覧に出ない" do
        member = add_member
        join = TeamMembershipChange.find_by!(team_membership: member, kind: "join")

        expect { delete_change(join) }.to change(TeamMembershipChange, :count).by(-1)

        expect(response).to have_http_status(:ok)
        expect(member.reload).to have_attributes(on_team: false, squad: "second")
        [ {}, { target_date: "2026-05-15" } ].each do |params|
          get "/api/v1/teams/#{team.id}/team_players", params: params
          expect(response).to have_http_status(:ok)
          expect(player_ids_in(response.parsed_body)).not_to include(member.player_id)
        end
      end

      it "1軍だった選手でも、写しは 2軍になる" do
        member = add_member(first: true)
        join = TeamMembershipChange.find_by!(team_membership: member, kind: "join")
        SeasonRoster.where(team_membership: member).delete_all
        member.update_columns(squad: "first")

        delete_change(join)

        expect(member.reload).to have_attributes(on_team: false, squad: "second")
      end

      it "消した選手を同じ日に登録し直すと、join が 1 件でき在籍に戻る" do
        member = add_member
        join = TeamMembershipChange.find_by!(team_membership: member, kind: "join")
        delete_change(join)

        post "/api/v1/teams/#{team.id}/team_players",
             params: { players: [ { player_id: member.player_id, selected_cost_type: "normal_cost", excluded_from_team_total: false } ],
                       cost_list_id: cost.id, target_date: "2026-04-01" }, as: :json

        expect(response).to have_http_status(:ok)
        expect(TeamMembershipChange.where(team_membership: member).pluck(:kind)).to eq([ "join" ])
        expect(member.reload.on_team).to be(true)
        expect(entry(member, Date.new(2026, 4, 1)).on_team).to be(true)
      end
    end

    describe "RC-INV-06 登板の保存値の作り直し" do
      let(:card_a) { create(:player_card, card_set: create(:card_set, is_current: true)) }
      let(:card_b) { create(:player_card, card_set: create(:card_set, is_current: true)) }

      before { allow(PitcherHistoryRebuild).to receive(:guarded).and_call_original }

      it "カードを替えた contract を消すと、その日・その選手で作り直しを呼ぶ" do
        member = add_member(card: card_a)
        contract = add_change(member, "contract", Date.new(2026, 5, 5), player_card_id: card_b.id)
        member.update_columns(player_card_id: card_b.id)

        delete_change(contract)

        expect(response).to have_http_status(:ok)
        expect(PitcherHistoryRebuild).to have_received(:guarded)
          .with(hash_including(team_id: team.id, date: Date.new(2026, 5, 5), pitcher_ids: [ member.player_id ]))
        expect(member.reload.player_card_id).to eq(card_a.id)
      end

      it "契約の種類だけを替えた contract を消しても、作り直しは呼ばない" do
        member = add_member(card: card_a)
        contract = add_change(member, "contract", Date.new(2026, 5, 5), selected_cost_type: "relief_only_cost", player_card_id: card_a.id)

        delete_change(contract)

        expect(response).to have_http_status(:ok)
        expect(PitcherHistoryRebuild).not_to have_received(:guarded)
      end

      it "5/1 登録(A)・5/5 契約(B)・5/8 契約(B・表示名だけ変更)で 5/5 を消すと、5/1〜5/7 は A、5/8 から B。作り直しは 5/5 から" do
        member = add_member(card: card_a, joined_on: Date.new(2026, 5, 1))
        mistake = add_change(member, "contract", Date.new(2026, 5, 5), player_card_id: card_b.id)
        add_change(member, "contract", Date.new(2026, 5, 8), player_card_id: card_b.id, display_name: "表示")
        member.update_columns(player_card_id: card_b.id, display_name: "表示")

        delete_change(mistake)

        expect(response).to have_http_status(:ok)
        expect(entry(member, Date.new(2026, 5, 5)).player_card_id).to eq(card_a.id)
        expect(entry(member, Date.new(2026, 5, 7)).player_card_id).to eq(card_a.id)
        expect(entry(member, Date.new(2026, 5, 8)).player_card_id).to eq(card_b.id)
        expect(PitcherHistoryRebuild).to have_received(:guarded).with(hash_including(date: Date.new(2026, 5, 5)))
      end

      it "作り直しが失敗しても、削除は済み、警告の文字列が返る" do
        member = add_member(card: card_a)
        contract = add_change(member, "contract", Date.new(2026, 5, 5), player_card_id: card_b.id)
        allow(PitcherHistoryRebuild).to receive(:from).and_raise(RuntimeError, "boom")

        expect { delete_change(contract) }.to change(TeamMembershipChange, :count).by(-1)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["warnings"].grep(/作り直しに失敗/).size).to eq(1)
      end
    end

    describe "RC-INV-10 写しの作り直し" do
      it "契約の変更を消すと、行の契約・カード・コスト除外・表示名・squad が記録の最新に一致する" do
        member = add_member(first: true)
        contract = add_change(member, "contract", Date.new(2026, 5, 5), selected_cost_type: "relief_only_cost", excluded_from_team_total: true, display_name: "仮")
        member.update_columns(selected_cost_type: "relief_only_cost", excluded_from_team_total: true, display_name: "仮")

        delete_change(contract)

        expect(member.reload).to have_attributes(selected_cost_type: "normal_cost", excluded_from_team_total: false, display_name: nil,
                                                 on_team: true, squad: "first")
      end
    end
  end

  context "コミッショナー" do
    include_context "authenticated commissioner"

    it "121 になる削除は、日付つきの警告の文字列を返して消える" do
      add_firsts(27)
      member = add_member(first: true, cost_value: 13, relief_cost: 3)
      contract = add_change(member, "contract", Date.new(2026, 5, 5), selected_cost_type: "relief_only_cost")
      member.update_columns(selected_cost_type: "relief_only_cost")

      expect { delete_change(contract) }.to change(TeamMembershipChange, :count).by(-1)

      expect(response).to have_http_status(:ok)
      warnings = response.parsed_body["warnings"]
      expect(warnings).to all(be_a(String))
      expect(warnings.join).to include("2026-05-10")
    end

    it "後に契約の記録がある登録は、コミッショナーでも 422（記録は残る）" do
      member = add_member
      add_change(member, "contract", Date.new(2026, 5, 5), display_name: "仮")
      join = TeamMembershipChange.find_by!(team_membership: member, kind: "join")

      expect { delete_change(join) }.not_to change(TeamMembershipChange, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]).to include("契約 1 件")
    end
  end

  context "未ログイン" do
    it "401（消えない）" do
      contract = add_change(add_member, "contract", Date.new(2026, 5, 5), display_name: "仮")
      expect { delete_change(contract) }.not_to change(TeamMembershipChange, :count)
      expect(response).to have_http_status(:unauthorized)
    end
  end
end

# Test Basis: RC-API-04（一覧の各要素に card_set_name。カードの無い記録は null）
RSpec.describe "GET /api/v1/teams/:team_id/team_membership_changes の card_set_name", type: :request do
  include_context "authenticated user"

  let(:team) { create(:team, user: user) }
  let(:season) { create(:season, team: team) }

  it "カードの版名を返し、カードの無い記録は null。問い合わせは件数に比例しない" do
    set = create(:card_set, name: "PM2027")
    card = create(:player_card, card_set: set)
    with_card = create(:team_membership, team: team)
    without = create(:team_membership, team: team)
    create(:team_membership_change, team_membership: with_card, season: season, kind: "join", effective_on: Date.new(2026, 4, 1), player_card_id: card.id)
    create(:team_membership_change, team_membership: without, season: season, kind: "join", effective_on: Date.new(2026, 4, 2))

    get "/api/v1/teams/#{team.id}/team_membership_changes"

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.map { |c| c["card_set_name"] }).to eq([ "PM2027", nil ])
  end

  it "記録が増えても card_sets の問い合わせは 1 回" do
    card = create(:player_card, card_set: create(:card_set))
    Array.new(4) do |i|
      create(:team_membership_change, team_membership: create(:team_membership, team: team), season: season, kind: "join",
                                      effective_on: Date.new(2026, 4, 1) + i, player_card_id: card.id)
    end

    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].match?(/FROM "card_sets"/) }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get "/api/v1/teams/#{team.id}/team_membership_changes" }

    expect(response.parsed_body.size).to eq(4)
    expect(queries.size).to eq(1)
  end
end

# Test Basis: 変更記録の契約の列を TeamMembers の表と同じ出し分けにする（段 8）。契約の呼び名は記録の日付の日程の行のルール・記録の契約とカードで決める
RSpec.describe "GET /api/v1/teams/:team_id/team_membership_changes の契約の呼び名", type: :request do
  include_context "authenticated user"

  let(:team) { create(:team, user: user) }
  let(:season) { create(:season, team: team) }
  let(:set) { create(:card_set) }
  let(:pitcher) { create(:player, :pitcher) }
  # 通常の値の行の呼び名は主な位置で決まる（cmd_3109）
  let(:pitcher_card) do
    create(:player_card, player: pitcher, card_set: set, card_type: "pitcher", is_pitcher: true).tap do |card|
      card.player_card_defenses.create!(position: "P", range_value: 2, error_rank: "B")
    end
  end
  let(:fielder_card) { create(:player_card, player: pitcher, card_set: set, card_type: "batter") }
  let(:membership) { create(:team_membership, team: team, player: pitcher, player_card: pitcher_card) }

  before do
    create(:season_schedule, season: season, date: "2026-04-01", rules_year: nil)
    create(:season_schedule, season: season, date: "2027-04-01", rules_year: 2027)
    create(:season_schedule, season: season, date: "2027-04-02", rules_year: 2027)
  end

  def add(date, cost, card, kind: "contract", mem: membership)
    create(:team_membership_change, team_membership: mem, season: season, kind: kind, effective_on: Date.parse(date),
                                    selected_cost_type: cost, player_card: card)
  end

  def rows
    get "/api/v1/teams/#{team.id}/team_membership_changes"
    expect(response).to have_http_status(:ok)
    response.parsed_body
  end

  it "2027 のルールの日付の記録は 2027 の呼び名、旧ルールの日付の記録は旧名" do
    add("2026-04-01", "normal_cost", pitcher_card, kind: "join")
    add("2027-04-01", "relief_only_cost", pitcher_card)
    add("2027-04-02", "two_way_cost", pitcher_card)
    result = rows
    expect(result.map { |r| r["contract_named_2027"] }).to eq([ false, true, true ])
    expect(result.map { |r| r["contract_kind"] }).to eq(%w[normal relief two_way])
  end

  it "同じ選手で契約を切り替えた前後の記録は、それぞれの時点の名前" do
    add("2026-04-01", "normal_cost", pitcher_card, kind: "join")
    add("2027-04-01", "normal_cost", pitcher_card)
    add("2027-04-02", "pitcher_only_cost", pitcher_card)
    result = rows
    expect(result.map { |r| [ r["contract_named_2027"], r["contract_kind"] ] }).to eq([ [ false, "normal" ], [ true, "pitcher" ], [ true, "pitcher" ] ])
  end

  it "通常契約の呼び名は、記録のカードで投手契約か野手契約になる（今の行のカードではない）" do
    add("2027-04-01", "normal_cost", pitcher_card)
    add("2027-04-02", "normal_cost", fielder_card)
    expect(rows.map { |r| r["contract_kind"] }).to eq(%w[pitcher fielder])
  end

  it "日程の行が無い日付・ハチナイの二刀流選手は今の呼び名のまま" do
    add("2027-05-01", "normal_cost", pitcher_card)
    expect(rows.first).to include("contract_named_2027" => false, "contract_kind" => "normal")
  end

  it "記録が増えても日程の問い合わせは日付ごとに 1 回ではなく全体で 1 回" do
    4.times { |i| add("2027-04-0#{(i % 2) + 1}", "normal_cost", pitcher_card, mem: create(:team_membership, team: team, player: create(:player, :pitcher), player_card: nil)) }
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].match?(/FROM "season_schedules"/) }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get "/api/v1/teams/#{team.id}/team_membership_changes" }
    expect(response.parsed_body.size).to eq(4)
    expect(queries.size).to be <= 1
  end

  it "記録が増えても選手のカードの問い合わせは件数に比例しない" do
    4.times do |i|
      player = create(:player, :pitcher)
      card = create(:player_card, player: player, card_set: set, card_type: "pitcher", is_pitcher: true)
      add("2027-04-0#{(i % 2) + 1}", "normal_cost", card, mem: create(:team_membership, team: team, player: player, player_card: nil))
    end
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].match?(/FROM "player_cards"/) }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get "/api/v1/teams/#{team.id}/team_membership_changes" }
    expect(response.parsed_body.size).to eq(4)
    expect(queries.size).to be <= 2
  end

  it "ハチナイの二刀流選手は 2027 の日付でも今の呼び名のまま" do
    hachinai = create(:player, :pitcher, number: "10")
    card = create(:player_card, player: hachinai, card_set: create(:card_set, set_type: "hachinai61"), card_type: "pitcher", is_pitcher: true)
    add("2027-04-01", "normal_cost", card, mem: create(:team_membership, team: team, player: hachinai, player_card: card))
    expect(rows.first).to include("contract_named_2027" => false)
  end

  # Player#hachinai_two_way? は、オリジナル系列のカードを持つ選手ごとに同名の別の選手を 1 回探す（ロスターの応答と同じ）。
  # 増えるのは選手の数に対してだけで、記録の数には比例しない（選手 1 人の記録が増えても問い合わせは増えない）。
  describe "オリジナル系列のカードを持つ選手が 2027 の日付に並ぶ時" do
    it "同名の選手の探索は選手ごとに 1 回で、1 人の記録の数では増えない" do
      players = Array.new(3) { |i| create(:player, :pitcher, name: "オリジナル選手#{i}") }
      players.each_with_index do |player, i|
        card = create(:player_card, player: player, card_set: create(:card_set, set_type: "pm2027"), card_type: "pitcher", is_pitcher: true)
        mem = create(:team_membership, team: team, player: player, player_card: nil)
        add("2027-04-01", "normal_cost", card, mem: mem)
        add("2027-04-02", "relief_only_cost", card, mem: mem) if i.zero?
        add("2027-04-02", "normal_cost", card, mem: mem) if i == 1
      end
      queries = []
      callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?("REPLACE(REPLACE(name") }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get "/api/v1/teams/#{team.id}/team_membership_changes" }

      expect(response.parsed_body.size).to eq(5)
      expect(queries.size).to eq(3)
    end
  end
end
