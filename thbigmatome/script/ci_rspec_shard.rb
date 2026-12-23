# CI の RSpec を組に分けて走らせる (.github/workflows/test.yml)。
#
#   ruby script/ci_rspec_shard.rb INDEX TOTAL          INDEX 番目 (0 始まり) の組を走らせる
#   ruby script/ci_rspec_shard.rb --list INDEX TOTAL   その組のファイルを出すだけ
#
# ファイルの大きさを重みにする (大きさに比べて飛び抜けて遅いものだけ HEAVY で補う)。
# spec を足しても設定は直さなくてよい。
# どの組も、走らせる前に全部の組を作り直して抜け・重なりを確かめる。
require "json"
require "tmpdir"

module CiRspecShard
  # rspec が引数なしの時に拾う範囲と同じ (既定の pattern。ディレクトリの symlink を 1 段辿る)
  PATTERN = "spec/**{,/*/**}/*_spec.rb"

  # 大きさに比べて飛び抜けて遅いファイルの重み (大きさに換算した値)。組の偏りにだけ効き、
  # ここに無いファイルも、ここにあって消えたファイルがあっても、組分けは壊れない
  HEAVY = {
    # 実データの取込を繰り返す。2026-12-23 の手元の実測で全体の約 4 分の 1
    "spec/lib/tasks/import_card_reread_a_spec.rb" => 580_000
  }.freeze

  class Error < StandardError; end

  module_function

  def spec_files(root)
    # 上の pattern は展開した両方に同じファイルが当たるので uniq が要る
    Dir.glob(PATTERN, base: root).uniq.sort
  end

  # 重いファイルから順に、いちばん軽い組へ入れる。同じ重さはパス順・組の番号順で決まる
  def split(weights, total)
    shards = Array.new(total) { [] }
    loads = Array.new(total, 0)
    weights.sort_by { |path, weight| [ -weight, path ] }.each do |path, weight|
      index = loads.index(loads.min)
      shards[index] << path
      loads[index] += weight
    end
    shards.map(&:sort)
  end

  def verify!(files, shards)
    raise Error, "spec ファイルが 1 本もない (#{PATTERN})" if files.empty?
    raise Error, "ファイルが 0 本の組がある (ファイル #{files.size} 本、#{shards.size} 組)" if shards.any?(&:empty?)

    assigned = shards.flatten
    missing = files - assigned
    duplicated = assigned.tally.select { |_, count| count > 1 }.keys
    unknown = assigned - files
    return if missing.empty? && duplicated.empty? && unknown.empty?

    raise Error, "組分けが壊れている: 抜け #{missing} 重なり #{duplicated} 一覧に無い #{unknown}"
  end

  def shard_files(root, index, total)
    raise Error, "INDEX は 0 以上 TOTAL 未満: #{index}/#{total}" unless total.positive? && (0...total).cover?(index)

    files = spec_files(root)
    shards = split(files.to_h { |path| [ path, HEAVY.fetch(path) { File.size(File.join(root, path)) } ] }, total)
    verify!(files, shards)
    shards[index]
  end

  # files が空だと rspec は全件を走らせるので、必ず shard_files を通した一覧を渡す
  def run(root, files)
    Dir.mktmpdir do |dir|
      report = File.join(dir, "rspec.json")
      passed = system("bundle", "exec", "rspec", "--format", "progress", "--format", "json", "--out", report,
                      *files, chdir: root)
      raise Error, "rspec が失敗した" unless passed

      count = JSON.parse(File.read(report)).dig("summary", "example_count")
      raise Error, "example が 1 件も走っていない" unless count&.positive?

      puts "#{files.size} files, #{count} examples"
    end
  end

  def main(argv, root: File.expand_path("..", __dir__))
    args = argv.dup
    list = args.delete("--list")
    raise Error, "使い方: ci_rspec_shard.rb [--list] INDEX TOTAL" unless args.size == 2

    index, total = args.map { |arg| Integer(arg, 10) }
    files = shard_files(root, index, total)
    list ? puts(files) : run(root, files)
    0
  rescue Error, ArgumentError => e
    warn "ci_rspec_shard: #{e.message}"
    1
  end
end

exit CiRspecShard.main(ARGV) if $PROGRAM_NAME == __FILE__
