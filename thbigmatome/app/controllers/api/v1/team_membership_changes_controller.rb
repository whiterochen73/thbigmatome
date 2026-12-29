module Api
  module V1
    # チーム編成の変更記録（登録・契約の変更・放出）の一覧（cmd_1784 段2）。試合日ページの「その日の登録・契約変更」などの表示用。
    # 書き込みは POST /teams/:team_id/team_players（TeamMembershipWriter）。
    class TeamMembershipChangesController < BaseController
      include TeamLoadable

      before_action :load_team!

      # GET /teams/:team_id/team_membership_changes?date=YYYY-MM-DD  または  ?from=YYYY-MM-DD&to=YYYY-MM-DD
      # date はその日の記録だけ。from / to は effective_on の範囲（どちらかだけでもよい）。省略すると全件。
      # 並びは時点順（effective_on, 試合前→試合中→試合後, 作成順）。
      def index
        team = Team.find(params[:team_id])
        scope = TeamMembershipChange.joins(:team_membership).where(team_memberships: { team_id: team.id })
                                    .includes(team_membership: { player: { player_cards: :card_set } }, player_card: [ :card_set, :player_card_defenses ])
        if params[:date].present?
          scope = scope.where(effective_on: Date.parse(params[:date]))
        else
          scope = scope.where(effective_on: Date.parse(params[:from])..) if params[:from].present?
          scope = scope.where(effective_on: ..Date.parse(params[:to])) if params[:to].present?
        end

        changes = scope.to_a.sort_by do |c|
          [ c.effective_on, SeasonRoster.phase_rank(c.phase), c.created_at, c.id ]
        end

        rule_sets = rule_sets_by_date(team, changes.map(&:effective_on).uniq)
        render json: changes.map { |c| serialize(c, rule_sets[c.effective_on] || RuleSet.for_year(nil)) }
      rescue Date::Error
        render json: { error: "Invalid date format" }, status: :bad_request
      end

      # DELETE /teams/:team_id/team_membership_changes/:id
      # 消したあと、その時点以降の人数・コスト・外の世界枠・クールダウン・チーム合計を検査し直す（TeamMembershipWriter#destroy!）。
      # コミッショナー以外は、違反が生じる削除を止めて違反した日付を返す。コミッショナーは警告（文字列）つきで消す。
      # 後に記録が残る登録の削除は、誰に対しても止める（violations は空）。
      def destroy
        team = Team.find(params[:team_id])
        change = TeamMembershipChange.joins(:team_membership).where(team_memberships: { team_id: team.id }).find(params[:id])

        writer = TeamMembershipWriter.new(team: team, user: current_user, commissioner: current_user.commissioner?)
        result = writer.destroy!(change)

        render json: { message: "Team membership change deleted successfully", warnings: result.warnings }, status: :ok
      rescue ActiveRecord::RecordNotFound => e
        render json: { error: e.message }, status: :not_found
      rescue TeamMembershipWriter::Rejected => e
        render json: { error: e.message, violations: e.violations.map(&:to_h) }, status: :unprocessable_content
      end

      private

      # 記録の日付ごとのルール（その日の日程の行の rules_year）。日程は 1 回の問い合わせで引く。行が無い日は legacy
      def rule_sets_by_date(team, dates)
        return {} unless team.season

        team.season.season_schedules.where(date: dates).pluck(:date, :rules_year).to_h { |date, year| [ date, RuleSet.for_year(year) ] }
      end

      # 契約の呼び名は記録の時点のルール・契約・カードで決める（今の行の値ではない）。画面は TeamMembers の表と同じ出し分けをする
      def serialize(change, rule_set)
        player = change.team_membership.player
        probe = TeamMembership.new(player: player, player_card: change.player_card, selected_cost_type: change.selected_cost_type)
        {
          id: change.id,
          team_membership_id: change.team_membership_id,
          player_id: player.id,
          player_name: player.name,
          number: player.number,
          kind: change.kind,
          effective_on: change.effective_on,
          phase: change.phase,
          selected_cost_type: change.selected_cost_type,
          player_card_id: change.player_card_id,
          card_set_name: change.player_card&.card_set&.name,
          contract_named_2027: probe.contract_named_2027?(rule_set),
          contract_kind: probe.contract_kind(rule_set).to_s,
          excluded_from_team_total: change.excluded_from_team_total,
          display_name: change.display_name,
          recorded_by_user_id: change.recorded_by_user_id,
          created_at: change.created_at
        }
      end
    end
  end
end
