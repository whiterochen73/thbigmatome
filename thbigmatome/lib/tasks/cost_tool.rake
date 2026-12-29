namespace :cost_tool do
  desc <<~DESC
    コスト検索・チーム編成ツールへ渡すカードとコストを書き出す（context/thbig-team-builder-design.md §4）。DB は読むだけ。
      COST_TOOL_OUT=<空のフォルダー> DUGOUT_VERSION=<版> bundle exec rake cost_tool:export
    任意: COST_TOOL_IMAGES=new|none（既定 new は無い画像だけ変換）・COST_TOOL_HAVE=<公開済みの画像のファイル名を 1 行に 1 つ書いたファイル>
  DESC
  task export: :environment do
    ok = CostTool::Exporter.new(out_dir: ENV["COST_TOOL_OUT"], version: ENV["DUGOUT_VERSION"],
                                images: ENV["COST_TOOL_IMAGES"], have_path: ENV["COST_TOOL_HAVE"]).run
    exit 1 unless ok
  end
end
