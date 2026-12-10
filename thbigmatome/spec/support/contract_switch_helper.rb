# 2027 の契約の切り替えの spec 共通（cmd_2010）。legacy の日程の行と 2027 の印の行が並ぶシーズンと、投手・野手の 2 枚持ちの選手を作る。
module ContractSwitchHelper
  BOUNDARY = Date.new(2026, 12, 20) # この日以降の行に 2027 の印を付ける（各チームの現在日に当たる）

  # 前日までが legacy、BOUNDARY 以降が 2027 の日程を持つシーズン。current_date は BOUNDARY（legacy の行に結果を入れてあるので、現在日の導出も BOUNDARY になる）
  def build_season_with_boundary(team, days_before: 2, days_after: 3)
    season = create(:season, team: team, current_date: BOUNDARY)
    days_before.times { |i| create(:season_schedule, season: season, date: BOUNDARY - (days_before - i), rules_year: nil, score: 1, opponent_score: 0) }
    days_after.times { |i| create(:season_schedule, season: season, date: BOUNDARY + i, rules_year: 2027) }
    season
  end

  def annual_set
    @annual_set ||= create(:card_set, set_type: "annual", is_current: true)
  end

  def pm_set
    @pm_set ||= create(:card_set, name: "PM2027", set_type: "pm2027", is_current: true)
  end

  def hachinai_set
    @hachinai_set ||= create(:card_set, name: "ハチナイ6.1", set_type: "hachinai61", is_current: true)
  end

  def pitcher_card(player, set: annual_set, **attrs)
    create(:player_card, player: player, card_set: set, card_type: "pitcher", is_pitcher: true, **attrs)
  end

  def fielder_card(player, set: annual_set, **attrs)
    create(:player_card, player: player, card_set: set, card_type: "batter", is_pitcher: false, **attrs)
  end

  # 投手カードと野手カードの両方を持つ選手（THBIG2026 の 2 枚持ち）。[player, 投手カード, 野手カード]
  def two_card_player(name: nil)
    player = create(:player, **{ name: name }.compact)
    [ player, pitcher_card(player), fielder_card(player) ]
  end
end

RSpec.configure { |config| config.include ContractSwitchHelper }
