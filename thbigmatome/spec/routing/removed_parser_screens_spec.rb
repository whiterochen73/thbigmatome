require "rails_helper"
require "rake"

# Test Basis: cmd_1795（Operator 決定 2026-11-01）。パーサー経由の画面（レビュー・試合記録・試合詳細・オーダー確認・
#   成績集計・旧ホーム）と、それだけが使う API・集計クラスを削除した。復活させる変更が入ったらここが落ちる。
#   DB の表（game_records・at_bat_records など）は残す。
# Test Basis: Operator 決定 2026-12-26（Clubhouse の廃止）。Clubhouse だけが読む GET /games・/games/:id・
#   /internal/* と、選手マスタの CSV 書き出しも削除した。試合日ページが使う /game/:id は別物で、残す。
#   使う所が無くなった shared_sync_logs の表・モデルと GameSerializer・AtBatSerializer も削除した。
RSpec.describe "削除したパーサー経由の画面と Clubhouse 連携の API とクラス" do
  def recognizes?(path, method)
    Rails.application.routes.recognize_path(path, method: method)
    true
  rescue ActionController::RoutingError
    false
  end

  describe "route" do
    [
      [ :get, "/api/v1/home/summary" ],
      [ :get, "/api/v1/stats/batting" ],
      [ :get, "/api/v1/stats/pitching" ],
      [ :get, "/api/v1/stats/team" ],
      [ :get, "/api/v1/game_records" ],
      [ :get, "/api/v1/game_records/1" ],
      [ :post, "/api/v1/game_records/1/confirm" ],
      [ :patch, "/api/v1/at_bat_records/1" ],
      [ :put, "/api/v1/at_bat_records/1" ],
      [ :post, "/api/v1/games" ],
      [ :post, "/api/v1/games/1/confirm" ],
      [ :get, "/api/v1/games/1/lineup" ],
      [ :post, "/api/v1/games/1/lineup" ],
      [ :patch, "/api/v1/games/1/lineup" ],
      [ :get, "/api/v1/games" ],
      [ :get, "/api/v1/games/1" ],
      [ :get, "/api/v1/internal/players" ],
      [ :get, "/api/v1/internal/teams" ],
      [ :get, "/api/v1/internal/stadiums" ],
      [ :get, "/api/v1/internal/card_sets" ],
      [ :get, "/api/v1/internal/player_cards" ],
      [ :get, "/api/v1/internal/seasons" ],
      [ :get, "/api/v1/internal/games" ],
      [ :get, "/api/v1/internal/games/1" ]
    ].each do |method, path|
      it "#{method.to_s.upcase} #{path} は存在しない" do
        expect(recognizes?(path, method)).to be(false)
      end
    end

    # 遷移先のコントローラが無くても recognize_path は失敗するので、route 表そのものも見る
    it "route 表に home・stats・game_records・at_bat_records・オーダー・games・internal のコントローラを向く行が無い" do
      controllers = Rails.application.routes.routes.filter_map { |r| r.defaults[:controller] }.uniq
      removed = %w[
        api/v1/home api/v1/stats api/v1/game_records api/v1/at_bat_records api/v1/game_lineup_entries
        api/v1/games api/v1/internal/exports
      ]
      expect(controllers & removed).to eq([])
    end

    # 全部が false になる壊れ方（prefix の取り違えなど）を見逃さないための対照
    [
      [ :get, "/api/v1/game/1" ],
      [ :patch, "/api/v1/game/1" ],
      [ :get, "/api/v1/players" ]
    ].each do |method, path|
      it "#{method.to_s.upcase} #{path} は残っている" do
        expect(recognizes?(path, method)).to be(true)
      end
    end
  end

  describe "クラス" do
    %w[
      Api::V1::HomeController
      Api::V1::StatsController
      Api::V1::GameRecordsController
      Api::V1::AtBatRecordsController
      Api::V1::GameLineupEntriesController
      BattingStatsCalculator
      PitchingStatsCalculator
      TeamStatsCalculator
      GameLineupEntrySerializer
      Api::V1::GamesController
      Api::V1::InternalBaseController
      Api::V1::Internal::ExportsController
      SharedPlayersExporter
      SharedSyncLog
      GameSerializer
      AtBatSerializer
    ].each do |name|
      it "#{name} は存在しない" do
        expect { name.constantize }.to raise_error(NameError)
      end
    end
  end

  describe "表" do
    it "shared_sync_logs は無く、残すと決めた games・at_bats・game_records・at_bat_records はある" do
      tables = ActiveRecord::Base.connection.tables
      expect(tables).not_to include("shared_sync_logs")
      expect(tables).to include("games", "at_bats", "game_records", "at_bat_records")
    end
  end

  describe "rake タスク" do
    before(:all) do
      Rails.application.load_tasks unless Rake::Task.task_defined?("db:migrate")
    end

    # 読み込みに失敗して全部が無い状態を見逃さないための対照
    it "アプリの rake タスクは読み込めている" do
      expect(Rake::Task.task_defined?("db:migrate")).to be(true)
    end

    %w[export_for_clubhouse export_for_clubhouse:players thbigmatome:export_players].each do |name|
      it "#{name} は存在しない" do
        expect(Rake::Task.task_defined?(name)).to be(false)
      end
    end
  end
end
