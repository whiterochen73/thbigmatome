module Api
  module V1
    class TeamsController < Api::V1::BaseController
      include DirectorSiblingCheck

      before_action :set_team, only: [ :show, :update, :destroy ]
      before_action :authorize_commissioner!, only: [ :update, :destroy ]

      # GET /api/v1/teams
      def index
        @teams = Team.preload(:director, :coaches)
                     .select(
                       "teams.*",
                       "(SELECT MAX(g.real_date) FROM games g " \
                       " WHERE g.home_team_id = teams.id OR g.visitor_team_id = teams.id) AS last_game_real_date",
                       "(SELECT MAX(gr.game_date) FROM game_records gr " \
                       " WHERE gr.team_id = teams.id) AS last_game_date")
                     .order(is_active: :desc, updated_at: :desc)
                     .to_a
        # 現在日は日程の結果から導く（SeasonCurrentRange）。一覧は全シーズン分をまとめて求める（日程 1 回。空のプレーオフの日があれば登板記録 1 回を足す）
        render json: @teams, each_serializer: TeamSerializer, season_current_dates: season_current_dates(@teams)
      end

      # GET /api/v1/teams/:id
      def show
        render json: @team, serializer: TeamSerializer
      end

      # POST /api/v1/teams
      # 一般ユーザーは自分を監督とする追加だけ。運営は監督・コーチを指定できる
      def create
        return create_own_team unless current_user.commissioner?

        @team = Team.new(team_params.except(:director_id, :coach_ids))
        saved = Team.transaction do
          next false unless @team.save

          update_managers(@team)
          true
        end

        if saved
          render json: @team.reload, status: :created, serializer: TeamSerializer
        else
          render_team_errors(@team.errors.full_messages)
        end
      rescue ActiveRecord::RecordInvalid => e
        render_team_errors(e.record.errors.full_messages)
      rescue DirectorSiblingCheck::OverlapError => e
        render_team_errors([ e.message ])
      end

      # PATCH/PUT /api/v1/teams/:id
      def update
        if params.dig(:team, :team_type).present? && params.dig(:team, :team_type) != @team.team_type
          render json: { error: "team_type cannot be changed after creation" }, status: :unprocessable_entity
          return
        end

        saved = Team.transaction do
          next false unless @team.update(team_params.except(:director_id, :coach_ids))

          update_managers(@team)
          true
        end

        if saved
          render json: @team.reload, serializer: TeamSerializer
        else
          render_team_errors(@team.errors.full_messages)
        end
      rescue ActiveRecord::RecordInvalid => e
        render_team_errors(e.record.errors.full_messages)
      rescue DirectorSiblingCheck::OverlapError => e
        render json: { error: e.message }, status: :unprocessable_entity
      end

      # DELETE /api/v1/teams/:id
      def destroy
        if @team.destroy
          head :no_content
        else
          render json: { errors: @team.errors.full_messages }, status: :unprocessable_entity
        end
      end

      private

      # { team_id => 現在日 }。日程が無いシーズンは列の値（Season#current_date の倒し先と同じ）
      def season_current_dates(teams)
        seasons = Season.where(team_id: teams.map(&:id)).to_a
        ranges = SeasonCurrentRange.for_seasons(seasons.map(&:id))
        seasons.to_h { |season| [ season.team_id, ranges[season.id]&.current_date || season[:current_date] ] }
      end

      def set_team
        @team = Team.includes(:director, :coaches).find(params[:id])
      rescue ActiveRecord::RecordNotFound
        render json: { error: "Team not found" }, status: :not_found
      end

      def team_params
        params.require(:team).permit(:name, :short_name, :is_active, :team_type, :director_id, coach_ids: [])
      end

      # director_id と coach_ids は、キーが送られた時だけ変える。明示の null と空の配列は外す指示
      def update_managers(team)
        assign_director(team, team_params[:director_id]) if params[:team].key?(:director_id)
        replace_coaches(team, team_params[:coach_ids]) if params[:team].key?(:coach_ids)
      end

      # 監督を替えない時は何もしない。中間の行は create! で作り、検証の失敗を例外にする
      def assign_director(team, director_id)
        current = team.director_team_manager
        return if director_id.to_s == current&.manager_id.to_s

        check_director_sibling_overlap!(team, director_id) if director_id.present?
        manager = Manager.find_by(id: director_id)
        current&.destroy!
        team.team_managers.create!(manager: manager, role: :director) if manager
      end

      def replace_coaches(team, coach_ids)
        team.coach_team_managers.destroy_all
        Array(coach_ids).uniq.each { |id| team.coach_team_managers.create!(manager_id: id) }
      end

      # 一般ユーザーの追加。送られた director_id などは見ない
      def create_own_team
        manager = current_user.linked_manager
        return render_team_errors([ "監督へのひも付けがありません" ]) unless manager

        team = nil
        manager.with_lock do # 同時の 2 回の追加で上限を超えない
          next if current_user.at_team_limit?

          team = Team.create!(params.require(:team).permit(:name, :short_name, :team_type))
          team.team_managers.create!(manager: manager, role: :director)
        end
        return render_team_errors([ "稼働中のチームは2つまでです" ]) unless team

        render json: team.reload, status: :created, serializer: TeamSerializer
      rescue ActiveRecord::RecordInvalid => e
        render_team_errors(e.record.errors.full_messages)
      end

      def render_team_errors(messages)
        render json: { errors: messages }, status: :unprocessable_content
      end
    end
  end
end
