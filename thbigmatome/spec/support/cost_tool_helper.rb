require "csv"
require "tmpdir"

# コスト検索ツールの書き出し（context/thbig-team-builder-design.md §3・§4）の spec 用の小さなカード一式。
# 選手名・背番号は架空のカードの値。チーム・監督・アカウントには目印の文字列を入れ、出力に出ないことを確かめる。
module CostToolHelper
  MARK = "ZZMARK-3106".freeze

  # 書き出しの表の検査は、トランザクションが持つ表のロックを読む。試験の外側のトランザクションがあると準備の行の表までロックに残るので、
  # この組はトランザクションで包まず、後で表を空にする
  def self.included(base)
    base.use_transactional_tests = false
  end

  def cost_tool_setup
    @csv_rows = {}
    @seq = 1000
    @cost = create(:cost, name: "2026年12月コスト改定", start_date: Date.new(2026, 12, 19), rules_year: 2027)
    @sets = {
      annual: create(:card_set, name: "THBIG2026", year: 2026, set_type: "annual", series: "touhou", is_current: true),
      pm: create(:card_set, name: "PM2027", year: 2027, set_type: "pm2027", series: "original", is_current: true),
      old: create(:card_set, name: "PM2026", year: 2026, set_type: "pm2026", series: "original", is_current: false),
      hachinai: create(:card_set, name: "ハチナイ6.1", year: 2026, set_type: "hachinai61", series: "hachinai", is_current: true)
    }
  end

  # number はカードに印刷された背番号（CSV の値）。players.number とは別に持つ
  def cost_tool_card(player, set, seq: nil, pitcher: false, printed_number: "001", printed_name: nil, variant: nil,
                     defenses: nil, image: true, csv: true, **attrs)
    seq ||= (@seq += 1)
    card = create(:player_card, player: player, card_set: @sets.fetch(set), card_seq: seq, variant: variant,
                                card_type: pitcher ? "pitcher" : "batter", is_pitcher: pitcher,
                                **{ handedness: "right_throw/left_bat", original_kind: (set == :pm ? "pm" : nil) }.merge(attrs))
    (defenses || [ pitcher ? "P" : "SS" ]).each do |pos|
      card.player_card_defenses.create!(position: pos, range_value: 3, error_rank: "B")
    end
    attach_card_image(card) if image
    @csv_rows[seq] = { "card_seq" => seq.to_s, "number" => printed_number, "name" => printed_name || player.name } if csv
    card
  end

  def attach_card_image(card, color: card.card_seq % 250)
    png = Vips::Image.black(1000, 1350, bands: 3).add([ color, 10, 10 ]).cast(:uchar).pngsave_buffer
    card.card_image.attach(io: StringIO.new(png), filename: "#{card.card_seq}.png", content_type: "image/png")
  end

  def cost_row(player, card: nil, **values)
    create(:cost_player, cost: @cost, player: player, player_card: card, normal_cost: nil, **values)
  end

  def cost_tool_csv(dir)
    path = File.join(dir, "player_cards.csv")
    CSV.open(path, "w") do |csv|
      csv << %w[card_seq number name]
      @csv_rows.each_value { |r| csv << r.values_at("card_seq", "number", "name") }
    end
    path
  end

  # 利用者の入力が入る表（チーム・所属・試合・成績・アカウント）に目印を入れる
  def seed_user_data(player, card)
    user = create(:user, name: "#{MARK}-login", display_name: "#{MARK}-display")
    manager = create(:manager, name: "#{MARK}-manager", short_name: "#{MARK}-m")
    team = create(:team, name: "#{MARK}-team", short_name: "#{MARK}-t")
    create(:team_manager, team: team, manager: manager) if FactoryBot.factories.registered?(:team_manager)
    create(:team_membership, team: team, player: player, player_card: card, display_name: "#{MARK}-member")
    competition = create(:competition, name: "#{MARK}-competition")
    create(:game, competition: competition, home_team: team, raw_log: "#{MARK}-log")
    create(:imported_stat, player: player, competition: competition, team: team, stats: { "memo" => "#{MARK}-stats" })
    user
  end
end

RSpec.configure do |config|
  config.include CostToolHelper, :cost_tool
  config.before(:context, :cost_tool) { DatabaseCleaner.strategy = :truncation }
  config.after(:context, :cost_tool) { DatabaseCleaner.strategy = :transaction }
end
