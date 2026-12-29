class Api::V1::TeamPlayersController < Api::V1::BaseController
  before_action :set_team

  # GET /teams/:team_id/team_players?target_date=YYYY-MM-DD&phase=pre_game|in_game|post_game
  # 各行に、その行を数えたコスト表の版（cost_list_id）と、その版での current_cost を付ける。版はサーバーが時点で決める
  # （シーズンありは日付 = target_date か現在日の日程の行、シーズンなしは行の作成日。cmd_3000 C-10・C-12）。cost_list_id の引数は見ない。
  # target_date を省くと「今の」チーム編成（在籍中の写し）。付けるとその時点（日付 + 区分）の在籍・契約・カード・コスト除外・表示名を
  # チーム編成の変更記録から導いて返す（cmd_1784 段2）。応答の形は同じ。
  def index
    cost_versions = CostVersionResolver.new
    if params[:target_date].present?
      phase = RosterState.parse_phase(params[:phase])
      date = Date.parse(params[:target_date])
      state = RosterState.new(@team, memberships: @team.all_team_memberships.preload(:team_membership_changes, :player, player_card: [ :card_set, :player_card_defenses ]).to_a)
      entries = state.at(date, phase)
      views = state.memberships.select { |tm| entries.fetch(tm.id).on_team }.index_by(&:player_id).transform_values { |tm| state.view(tm, entries.fetch(tm.id)) }
      players = Player.where(id: views.keys).includes(:cost_players, player_cards: [ :player_card_defenses, :card_set ])
      Player.preload_hachinai_fallbacks(players.to_a)
      render json: players, each_serializer: TeamPlayerSerializer, team: @team, membership_views: views,
             cost_lists: cost_lists_for(players, cost_versions, date: date), rule_set: rule_set_on(date)
    else
      players = @team.players.includes(:cost_players, player_cards: [ :player_card_defenses, :card_set ], team_memberships: { player_card: [ :card_set, :player_card_defenses ] })
      Player.preload_hachinai_fallbacks(players.to_a)
      render json: players, each_serializer: TeamPlayerSerializer, team: @team,
             cost_lists: cost_lists_for(players, cost_versions, date: nil), rule_set: rule_set_on(@team.season&.current_date)
    end
  rescue Date::Error
    render json: { error: "Invalid date format" }, status: :bad_request
  rescue ArgumentError => e
    raise unless e.message.start_with?("invalid phase")

    render json: { error: "Invalid phase" }, status: :bad_request
  end

  # POST /teams/:team_id/team_players
  # params: players（全員分。無い選手は放出）, cost_list_id（付けるとチーム全体のコスト（200）も検査する。値は使わず、版はサーバーが時点で決める）, target_date（省略時は現在日カーソル）, phase（省略時は pre_game）
  # シーズンのあるチームは、送られた値と target_date 時点の状態の差を変更記録（登録・契約・放出）として足す（TeamMembershipWriter）。
  # シーズンの無いチームは日付が無いので、これまでどおり行を直接書く。
  def create
    player_params = params.require(:players)
    check_team_total = params[:cost_list_id].present?
    commissioner = current_user.commissioner?

    if @team.season
      create_with_changes(player_params, check_team_total, commissioner)
    else
      create_without_season(player_params, check_team_total, commissioner)
    end
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record&.errors&.full_messages&.join(", ") || e.message }, status: :unprocessable_content
  rescue TeamMembershipWriter::Rejected => e
    render json: { error: e.message, violations: e.violations.map(&:to_h) }, status: :unprocessable_content
  rescue Date::Error
    render json: { error: "Invalid date format" }, status: :bad_request
  rescue ArgumentError => e
    raise unless e.message.start_with?("invalid phase")

    render json: { error: "Invalid phase" }, status: :bad_request
  end

  private

  def create_with_changes(player_params, check_team_total, commissioner)
    date = params[:target_date].present? ? Date.parse(params[:target_date]) : @team.season.current_date
    phase = RosterState.parse_phase(params[:phase])

    writer = TeamMembershipWriter.new(team: @team, user: current_user, commissioner: commissioner, check_team_total: check_team_total)
    result = writer.update!(player_params, date: date, phase: phase)

    render json: { message: "Team members updated successfully", warnings: result.warnings }, status: :ok
  end

  # シーズンの無いチーム: 日付も昇降格の記録も離脱も無いので、行を直接書き換える（放出は行の削除）
  def create_without_season(player_params, check_team_total, commissioner)
    incoming_player_ids = player_params.map { |p| p[:player_id] }
    commissioner_warnings = []

    ActiveRecord::Base.transaction do
      # Delete memberships for players who are no longer in the team
      @team.all_team_memberships.where.not(player_id: incoming_player_ids).destroy_all

      # Upsert memberships for incoming players
      player_params.each do |p|
        membership = @team.all_team_memberships.find_or_initialize_by(player_id: p[:player_id])
        membership.skip_commissioner_validation = true if commissioner
        membership.update!(
          selected_cost_type: p[:selected_cost_type],
          excluded_from_team_total: p[:excluded_from_team_total] || false,
          display_name: p[:display_name].presence,
          player_card_id: p[:player_card_id].presence,
          on_team: true
        )
      end

      # Validate team total cost limit (200 fixed) after all memberships are updated
      @team.team_memberships.reload
      if check_team_total
        unless @team.validate_team_total_cost
          if commissioner
            commissioner_warnings << @team.errors.full_messages.first
          else
            raise ActiveRecord::RecordInvalid.new(@team)
          end
        end
      end
    end

    render json: { message: "Team members updated successfully", warnings: commissioner_warnings }, status: :ok
  end

  # 行ごとのコスト表の版 { player_id => Cost }。シーズンあり: 日付（無ければ現在日）の日程の行の版を全員に。シーズンなし: 行の作成日の版
  def cost_lists_for(players, cost_versions, date:)
    if @team.season
      cost = cost_versions.for_membership(team: @team, created_at: nil, date: date)
      return players.to_a.to_h { |player| [ player.id, cost ] }
    end

    created_at = @team.team_memberships.pluck(:player_id, :created_at).to_h
    players.to_a.to_h { |player| [ player.id, cost_versions.for_created_at(created_at[player.id]) ] }
  end

  # date の日程の行のルール。シーズンの無いチーム・日付の無い時は legacy（契約の切り替えの設計 §6.1）
  def rule_set_on(date)
    season = @team.season
    season && date ? season.rule_set_on(date) : RuleSet.for_year(nil)
  end

  def set_team
    @team = Team.find(params[:team_id])
  end
end
