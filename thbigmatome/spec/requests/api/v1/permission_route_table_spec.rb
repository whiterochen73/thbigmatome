require "rails_helper"

# Test Basis: context/thbig-dugout-permission-redesign.md §3（PERM-001〜133）・§3.1（PERM-INV-01・08）・§9.1。
# §3 の区分表をここに持ち、ルート表と突き合わせる。ルートを足したら下の表に区分を 1 行足すこと（足さないと落ちる）。
RSpec.describe "権限の区分表とルート表", type: :request do
  # PERM の番号・コントローラー#アクション（api/v1/ は省く）・区分。
  # PERM-010・011（managers#new・edit）は欠番。api_only なのでルートが生成されない（/managers/new は managers#show に当たる）
  PERMISSION_TABLE = <<~TABLE.lines.map(&:split).freeze
    001 rails/health#show 公開
    002 auth#login 公開
    003 auth#logout 公開
    004 auth#show_current_user ログイン
    005 managers#index ログイン
    006 managers#show ログイン
    007 managers#create 運営
    008 managers#update 運営
    009 managers#destroy 運営
    012 teams#index ログイン
    013 teams#show ログイン
    014 teams#create 本人
    015 teams#update 運営
    016 teams#destroy 運営
    017 team_seasons#show ログイン
    018 team_seasons#update_season_schedule ログイン
    019 team_rosters#show ログイン
    020 team_rosters#create ログイン
    021 roster_entries#destroy ログイン
    022 team_key_players#create 自チーム
    023 team_players#index ログイン
    024 team_players#create ログイン
    025 team_cost_lists#show ログイン
    026 team_memberships#index ログイン
    027 team_membership_changes#index ログイン
    028 team_membership_changes#destroy ログイン
    029 lineup_templates#index 自チーム
    030 lineup_templates#show 自チーム
    031 lineup_templates#create 自チーム
    032 lineup_templates#update 自チーム
    033 lineup_templates#destroy 自チーム
    034 game_lineups#show 自チーム
    035 game_lineups#update 自チーム
    036 squad_text_settings#show 自チーム
    037 squad_text_settings#update 自チーム
    038 roster_changes#index ログイン
    039 pitcher_game_states#index ログイン
    040 pitcher_game_states#fatigue_summary ログイン
    041 game#show ログイン
    042 game#update ログイン
    043 games#index ログイン
    044 games#show ログイン
    045 players#index ログイン
    046 players#show ログイン
    047 players#create 運営
    048 players#update 運営
    049 players#destroy 運営
    050 team_registration_players#index ログイン
    051 card_sets#index ログイン
    052 card_sets#show ログイン
    053 player_types#index ログイン
    054 player_types#create 封鎖
    055 player_types#update 封鎖
    056 player_types#destroy 封鎖
    057 pitching_styles#index ログイン
    058 pitching_styles#create 封鎖
    059 pitching_styles#update 封鎖
    060 pitching_styles#destroy 封鎖
    061 batting_styles#index ログイン
    062 batting_styles#create 封鎖
    063 batting_styles#update 封鎖
    064 batting_styles#destroy 封鎖
    065 biorhythms#index ログイン
    066 biorhythms#create 運営
    067 biorhythms#update 運営
    068 biorhythms#destroy 運営
    069 costs#index ログイン
    070 costs#show なし
    071 costs#create 運営
    072 costs#update 運営
    073 costs#destroy 運営
    074 costs#duplicate 運営
    075 seasons#create 自チーム
    076 seasons#update 運営
    077 seasons#destroy 運営
    078 player_absences#index ログイン
    079 player_absences#create ログイン
    080 player_absences#update ログイン
    081 player_absences#destroy ログイン
    082 schedules#index ログイン
    083 schedules#create 運営
    084 schedules#update 運営
    085 schedules#destroy 運営
    086 schedule_details#index ログイン
    087 schedule_details#upsert_all 運営
    088 competitions#index ログイン
    089 competitions#show ログイン
    090 competitions#create 運営
    091 competitions#update 運営
    092 competitions#destroy 運営
    093 competitions#teams ログイン
    094 competition_rosters#index 運営
    095 competition_rosters#add_player 運営
    096 competition_rosters#remove_player 運営
    097 competition_rosters#cost_check 運営
    098 player_cards#index ログイン
    099 player_cards#show ログイン
    100 player_cards#update 運営
    101 pitcher_appearances#index ログイン
    102 pitcher_appearances#create ログイン
    103 pitcher_appearances#bulk_save ログイン
    104 cost_assignments#index ログイン
    105 cost_assignments#create 運営
    106 stadiums#index ログイン
    107 stadiums#show ログイン
    108 stadiums#create 運営
    109 stadiums#update 運営
    110 users#my_teams ログイン
    111 users#change_password ログイン
    112 commissioner/dashboard#absences 運営
    113 commissioner/dashboard#costs 運営
    114 commissioner/dashboard#cooldowns 運営
    115 commissioner/dashboard#game_progress 運営
    116 commissioner/dashboard#roster_status 運営
    117 commissioner/team_managers#index 運営
    118 commissioner/team_managers#show 運営
    119 commissioner/team_managers#create 運営
    120 commissioner/team_managers#update 運営
    121 commissioner/team_managers#destroy 運営
    122 users#index 運営
    123 users#create 運営
    124 users#reset_password 運営
    125 users#update_role 運営
    126 internal/exports#players 鍵
    127 internal/exports#teams 鍵
    128 internal/exports#stadiums 鍵
    129 internal/exports#card_sets 鍵
    130 internal/exports#player_cards 鍵
    131 internal/exports#seasons 鍵
    132 internal/exports#games 鍵
    133 internal/exports#game_show 鍵
  TABLE

  # Rails 本体・gem が足すルート（この API の権限の対象外）
  FRAMEWORK_CONTROLLERS = %r{\A(active_storage/|action_mailbox/|rails/conductor/|rails/info|rails/mailers|rails/welcome)}

  def self.app_routes
    Rails.application.routes.routes.to_a.reject do |route|
      controller = route.defaults[:controller]
      controller ? controller.match?(FRAMEWORK_CONTROLLERS) : route.path.spec.to_s == "/cable"
    end
  end

  # api/v1 の外に足されたルートは先頭に "/" を付け、表の同じ名前に紛れないようにする
  def self.action_key(route)
    controller = route.defaults[:controller]
    return "(コントローラーなし) #{route.path.spec}" unless controller
    return "#{controller}##{route.defaults[:action]}" if controller == "rails/health"

    name = controller.start_with?("api/v1/") ? controller.delete_prefix("api/v1/") : "/#{controller}"
    "#{name}##{route.defaults[:action]}"
  end

  let(:table_keys) { PERMISSION_TABLE.map { |_, key, _| key } }
  let(:route_keys) { self.class.app_routes.map { |r| self.class.action_key(r) }.uniq }

  it "PERM-INV-08: ルート表の全アクションが区分表に載っている" do
    expect(route_keys - table_keys).to eq([])
  end

  it "PERM-INV-08: 区分表に余分が無く、各アクションは 1 回だけ" do
    expect(table_keys - route_keys).to eq([])
    expect(table_keys.tally.select { |_, n| n > 1 }).to eq({})
    expect(PERMISSION_TABLE.map(&:first)).to eq(((1..133).to_a - [ 10, 11 ]).map { |n| format("%03d", n) })
  end

  # 1 つのアクションの全ルート（PUT と PATCH、roster_status の .csv）を叩く
  def each_request_of(category)
    keys = PERMISSION_TABLE.select { |_, _, c| c == category }.map { |_, key, _| key }
    self.class.app_routes.each do |route|
      key = self.class.action_key(route)
      next unless keys.include?(key)

      path = route.path.spec.to_s.sub("(.:format)", "").gsub(/:\w+/, "1")
      reset!
      public_send(route.verb.downcase, path)
      yield key, "#{route.verb} #{path}"
    end
  end

  def statuses_of(category)
    [].tap { |list| each_request_of(category) { |_, label| list << [ label, response.status ] } }
  end

  it "PERM-INV-01: ログイン・自チーム・本人・運営・封鎖の全ルートは、未ログインで 401" do
    results = %w[ログイン 自チーム 本人 運営 封鎖].flat_map { |c| statuses_of(c) }

    expect(results.size).to be >= 109
    expect(results.reject { |_, status| status == 401 }).to eq([])
  end

  it "公開の 3 本は、未ログインでもログインを求めない" do
    results = statuses_of("公開")

    expect(results.map(&:last)).to eq([ 200, 401, 200 ]) # up・資格情報の無い login・logout
    post "/api/v1/auth/login", params: {}, as: :json
    expect(response.parsed_body["error"]).to eq("ログインIDまたはパスワードが間違っています")
  end

  it "鍵の 8 本は、鍵が未設定なら 503、鍵が違えば 401" do
    original = ENV.delete("INTERNAL_API_KEY")
    expect(statuses_of("鍵").map(&:last)).to eq([ 503 ] * 8)
    ENV["INTERNAL_API_KEY"] = "spec-key"
    expect(statuses_of("鍵").map(&:last)).to eq([ 401 ] * 8)
  ensure
    original ? ENV["INTERNAL_API_KEY"] = original : ENV.delete("INTERNAL_API_KEY")
  end

  it "なしの 1 本は 404（ルートだけあってアクションが無い）" do
    expect(statuses_of("なし").map(&:last)).to eq([ 404 ])
  end

  it "封鎖の 9 本は、運営でも 403" do
    user = create(:user, :commissioner)
    statuses = []
    keys = PERMISSION_TABLE.select { |_, _, c| c == "封鎖" }.map { |_, key, _| key }
    self.class.app_routes.each do |route|
      next unless keys.include?(self.class.action_key(route))

      post "/api/v1/auth/login", params: { name: user.name, password: "password123" }, as: :json
      public_send(route.verb.downcase, route.path.spec.to_s.sub("(.:format)", "").gsub(/:\w+/, "1"))
      statuses << response.status
    end

    expect(statuses.uniq).to eq([ 403 ])
  end

  # 運営の区分は、一般ユーザーが自分のチームを持っていても 403
  it "運営の全ルートは、一般ユーザーでは 403" do
    user = create(:user)
    create(:team, id: 1, user: user)
    # 検査より先にレコードを探すコントローラーがあるので、id 1 を作っておく（403 を 404 で代用させない）
    create(:manager, id: 1)
    # 大会ロスターは team_id の出場登録を探してから検査する
    create(:competition_entry, competition: create(:competition, id: 1), team: Team.find(1))
    keys = PERMISSION_TABLE.select { |_, _, c| c == "運営" }.map { |_, key, _| key }
    results = self.class.app_routes.filter_map do |route|
      key = self.class.action_key(route)
      next unless keys.include?(key)

      post "/api/v1/auth/login", params: { name: user.name, password: "password123" }, as: :json
      path = route.path.spec.to_s.sub("(.:format)", "").gsub(/:\w+/, "1")
      path += "?team_id=1" if key.start_with?("competition_rosters#")
      public_send(route.verb.downcase, path)
      [ "#{route.verb} #{path}", response.status ]
    end

    expect(results.reject { |_, status| status == 403 }).to eq([])
  end
end
