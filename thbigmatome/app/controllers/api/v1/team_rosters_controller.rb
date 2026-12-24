module Api
  module V1
    class TeamRostersController < Api::V1::BaseController
      include TeamLoadable
      before_action :load_team!

      # GET /teams/:team_id/roster?target_date=YYYY-MM-DD&phase=pre_game|in_game|post_game
      # 省略時は現在日カーソル・pre_game。1軍/2軍は昇降格の変更記録から導く（RosterState。記録が無い選手は 2軍）
      def show
        team = Team.find(params[:team_id])
        season = team.season
        if season.nil?
          render json: { error: "Season not initialized for this team" }, status: :not_found
          return
        end

        # Get the date from params, default to season's current_date if not provided
        target_date = params[:target_date].present? ? Date.parse(params[:target_date]) : season.current_date
        phase = RosterState.parse_phase(params[:phase])

        # Fetch all team memberships for the team（放出済みも含める。その時点で在籍していた選手がいる）
        team_memberships = team.all_team_memberships.preload(:season_rosters, :team_membership_changes, :player_absences, player: [ :cost_players, { player_cards: :card_set } ], player_card: [ :card_set, :player_card_defenses ])
        start_date = season.season_schedules.minimum(:date)

        state = RosterState.new(team, memberships: team_memberships.to_a)
        entries = state.at(target_date, phase)
        # 契約の呼び名はその時点の日程の行のルールで決める（契約の切り替えの設計 §6.4）
        rule_set = season.rule_set_on(target_date)
        # コスト表はその日付の日程の行のルールの年の版（cmd_3000 C-01。実際の今日ではなく試合日の時点で決める）
        cost_list = CostVersionResolver.new.for_rules_year(rule_set.year)

        # 1軍の外の世界枠の選手（内訳 outside_world_breakdown の元。画面が 1軍を入れ替えた時に数え直せるよう、各行にも区分を付ける）
        first_squad_outside_world = []
        # 在籍・契約・カードは、その時点のチーム編成の変更記録から導く（放出済み・まだ登録されていない選手は出さない）
        roster_data = state.memberships.select { |tm| entries.fetch(tm.id).on_team }.map do |row|
          entry = entries.fetch(row.id)
          tm = state.view(row, entry)

          # 登録カード（player_card）を優先し、未設定の場合はplayer.seriesにフォールバック
          pc = tm.player_card
          outside_world = team.outside_world_membership?(tm)
          first_squad_outside_world << tm if outside_world && entry.squad == "first"
          field_role, field_cost = field_role_and_cost(tm, pc, cost_list)

          {
            team_membership_id: tm.id,
            player_id: tm.player.id,
            player_card_id: pc&.id,
            number: tm.player.number,
            player_name: tm.player.short_name.presence || tm.player.name,
            handedness: pc&.handedness,
            position: tm.roster_position,
            squad: entry.squad,
            player_types: [],
            selected_cost_type: tm.selected_cost_type,
            contract_kind: tm.contract_kind(rule_set).to_s,
            contract_named_2027: tm.contract_named_2027?(rule_set),
            cost: membership_cost(tm, cost_list),
            field_role: field_role,
            field_cost: field_cost,
            opener_surcharge: entry.opener_surcharge,
            cooldown_until: entry.cooldown_until,
            is_outside_world: outside_world,
            is_pitcher: tm.pitching_role?,
            pitcher_fielder_kind: tm.pitcher_fielder_kind,
            is_starter_pitcher: tm.starter_pitcher_role?,
            is_relief_only: tm.relief_only_role?,
            **absence_info_for(row, target_date)
          }
        end

        previous_game_date = season.season_schedules
          .where("date < ?", target_date)
          .order(date: :desc)
          .limit(1)
          .pick(:date)

        render json: {
          season_id: season.id,
          current_date: target_date,
          season_start_date: start_date, # Assuming season has schedule association
          # キープレイヤーを設定できるか（まだ結果が 1 件も入っていない間。TeamKeyPlayersController と同じ条件）
          key_player_selectable: !start_date.nil? && season.current_range&.start_date == start_date,
          key_player_id: season.key_player_id,
          previous_game_date: previous_game_date,
          outside_world_breakdown: Team.outside_world_breakdown(first_squad_outside_world),
          # 通常契約を選べない時点に、選べない契約が残っている選手（要確認の印。保存は止めない。§6.4.1）
          contract_warnings: contract_warnings(team, season, state, target_date, phase),
          roster: roster_data
        }, status: :ok
      rescue ActiveRecord::RecordNotFound
        render json: { error: "Team or Season not found" }, status: :not_found
      rescue Date::Error
        render json: { error: "Invalid date format" }, status: :bad_request
      rescue ArgumentError => e
        render json: { error: e.message.start_with?("invalid phase") ? "Invalid phase" : "Invalid date format" }, status: :bad_request
      end

      # POST /teams/:team_id/roster
      # params: roster_updates: [{ team_membership_id:, squad: "first"|"second" }], target_date（省略時は現在日カーソル）, phase（省略時は pre_game）,
      #         cooldown_confirmed_ids: [team_membership_id]（コミッショナーが 10 日の途中の昇格を確認した選手）
      # 昇降格の変更記録を足し、その時点以降の各時点を検査し直す（RosterWriter）。写し（team_memberships.squad）は毎回作り直す。
      def create
        team = Team.find(params[:team_id])
        season = team.season
        if season.nil?
          render json: { error: "Season not initialized for this team" }, status: :bad_request
          return
        end

        target_date = params[:target_date].present? ? Date.parse(params[:target_date]) : season.current_date
        phase = RosterState.parse_phase(params[:phase])

        writer = RosterWriter.new(team: team, user: current_user, commissioner: current_user.commissioner?)
        result = writer.update!(params[:roster_updates], date: target_date, phase: phase,
                                                         cooldown_confirmed_ids: params[:cooldown_confirmed_ids])

        # Collect warnings for absent players being promoted
        warnings = collect_absence_warnings(team, target_date, Array(params[:roster_updates]))
        warnings.concat(result.warnings)

        render json: { message: "Roster updated successfully", warnings: warnings }, status: :ok
      rescue ActiveRecord::RecordNotFound => e
        render json: { error: e.message }, status: :not_found
      rescue RosterWriter::Rejected => e
        render json: { error: e.message, violations: e.violations.map(&:to_h) }, status: :unprocessable_content
      rescue => e
        render json: { error: e.message }, status: :unprocessable_content
      end

      private

      # contract_warnings の元（RosterConstraintChecker の contract_not_selectable）。legacy の時点は空
      def contract_warnings(team, season, state, date, phase)
        checker = RosterConstraintChecker.new(team: team, season: season)
        checker.current_contract_violations(state, date, phase).map { |v| { player_id: v.player_id, message: v.message } }
      end

      # Check if a team_membership has an active absence at the given date
      def absence_info_for(team_membership, target_date)
        active_absence = team_membership.player_absences.find { |pa| pa.active_on?(target_date) }

        if active_absence
          {
            is_absent: true,
            absence_info: {
              absence_type: active_absence.absence_type,
              reason: active_absence.reason,
              phase: active_absence.phase,
              effective_start_date: active_absence.effective_start_date.to_s,
              effective_end_date: active_absence.effective_end_date&.to_s,
              remaining_days: active_absence.remaining_days_on(target_date),
              duration_unit: active_absence.duration_unit
            }
          }
        else
          { is_absent: false, absence_info: nil }
        end
      end

      # Collect warnings for absent players being promoted to first squad
      def collect_absence_warnings(team, target_date, roster_updates)
        warnings = []
        roster_updates.each do |update|
          next unless update[:squad] == "first"
          tm = team.team_memberships.preload(:player_absences).find_by(id: update[:team_membership_id])
          next unless tm
          info = absence_info_for(tm, target_date)
          next unless info[:is_absent]
          warnings << {
            type: "player_absent",
            player_id: tm.player_id,
            player_name: tm.player.name,
            message: "#{tm.player.name}は現在離脱中です（#{I18n.t("enums.player_absence.absence_type.#{info[:absence_info][:absence_type]}", default: info[:absence_info][:absence_type])}）"
          }
        end
        warnings
      end

      # 2027 のフィールドコスト用。契約（selected_cost_type）を見ずに、その時点のカードとコスト表だけで決める（Y27-INV13）。
      # fielder_only_cost が引ければ fielder でその値。引けずに主な位置が投手なら pitcher（値は null）。
      # それ以外（カードが無い時を含む）は fielder で normal_cost（引けなければ null）
      def field_role_and_cost(team_membership, card, cost_list)
        player = team_membership.player
        card_id = card&.id
        fielder_cost = player.cost_value_or_nil("fielder_only_cost", cost_list, exact_player_card_id: card_id)
        return [ "fielder", fielder_cost ] if fielder_cost
        return [ "pitcher", nil ] if card&.primary_position_pitcher?

        [ "fielder", player.cost_value_or_nil("normal_cost", cost_list, exact_player_card_id: card_id) ]
      end

      def membership_cost(team_membership, cost_list)
        team_membership.selected_cost_value(cost_list)
      end
    end
  end
end
