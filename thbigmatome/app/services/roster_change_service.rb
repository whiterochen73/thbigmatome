class RosterChangeService
  # 同じ日の中の並び: 試合前 < 試合中 < 試合後（SeasonRoster::PHASES の順）。同じ区分は作成順（id）
  PHASE_ORDER_SQL = "CASE season_rosters.phase #{SeasonRoster::PHASES.each_with_index.map { |ph, i| "WHEN '#{ph}' THEN #{i}" }.join(' ')} END".freeze

  def initialize(team, season_id, since_date)
    @team = team
    @season_id = season_id
    @since_date = since_date.is_a?(Date) ? since_date : Date.parse(since_date.to_s)
  end

  def call
    rosters = SeasonRoster
      .joins(team_membership: :player)
      .where(season_id: @season_id, team_memberships: { team_id: @team.id })
      .where("season_rosters.registered_on > ?", @since_date)
      .order(Arel.sql("season_rosters.registered_on ASC, #{PHASE_ORDER_SQL} ASC, season_rosters.id ASC"))
      .select("season_rosters.id, season_rosters.team_membership_id, season_rosters.phase, season_rosters.team_membership_change_id, " \
              "season_rosters.squad, season_rosters.registered_on, players.name AS player_name, players.number, players.id AS player_id")

    changes = rosters.map do |r|
      {
        id: r.id,
        team_membership_id: r.team_membership_id,
        phase: r.phase,
        release_change_id: r.team_membership_change_id,
        type: r.squad == "first" ? "promote" : "demote",
        player_id: r.player_id,
        player_name: r.player_name,
        number: r.number,
        date: r.registered_on.to_s
      }
    end

    promotes = changes.select { |c| c[:type] == "promote" }
    demotes  = changes.select { |c| c[:type] == "demote" }

    text_lines = []
    promotes.each { |c| text_lines << "登録：#{c[:number]} #{c[:player_name]}" }
    demotes.each  { |c| text_lines << "抹消：#{c[:number]} #{c[:player_name]}" }

    { changes: changes, text: text_lines.join("\n") }
  end
end
