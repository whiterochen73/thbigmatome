class RosterPlayerSerializer < ActiveModel::Serializer
  attributes :team_membership_id, :player_id, :number, :player_name, :squad, :cooldown_until, :cost, :selected_cost_type, :handedness, :position

  def number
    object.player.number
  end

  def handedness
    object.player.default_card&.handedness
  end

  def position
    object.roster_position
  end

  def player_name
    object.player.name
  end

  def cost
    @current_cost ||= Cost.current_cost
    object.selected_cost_value(@current_cost)
  end

  def selected_cost_type
    object.selected_cost_type
  end

  def cooldown_until
    cooldown_data[:cooldown_until]
  end

  private

  def cooldown_data
    @cooldown_data ||= compute_cooldown_data
  end

  def compute_cooldown_data
    last_demotion = object.season_rosters
                      .where(squad: "second")
                      .order(registered_on: :desc, created_at: :desc)
                      .first

    return { cooldown_until: nil } unless last_demotion

    previous_promotion = object.season_rosters
                           .where(squad: "first")
                           .where(
                             "registered_on < :date OR (registered_on = :date AND created_at < :cat)",
                             date: last_demotion.registered_on, cat: last_demotion.created_at
                           )
                           .order(registered_on: :desc, created_at: :desc)
                           .first

    return { cooldown_until: nil } unless previous_promotion

    cooldown_end = (last_demotion.registered_on + 10.days).to_s
    { cooldown_until: cooldown_end }
  end
end
