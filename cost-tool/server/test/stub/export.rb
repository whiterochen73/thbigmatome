# 設計書 §4.1 の形の代役。/stubctl/src を書き出し先へ写し、meta.json を最後に作る。
# /stubctl/mode の語で、壊れた書き出しを作る
require "json"
require "digest"
require "fileutils"

def ng(reason)
  puts "EXPORT NG: #{reason}"
  exit 1
end

out = ENV["COST_TOOL_OUT"] or ng("COST_TOOL_OUT が無い")
version = ENV["DUGOUT_VERSION"] or ng("DUGOUT_VERSION が無い")
images = ENV.fetch("COST_TOOL_IMAGES", "new")
ng("書き出し先が空でない") unless Dir.empty?(out)
mode = File.exist?("/stubctl/mode") ? File.read("/stubctl/mode").strip : "ok"
log_download = ->(n) { puts "  Disk Storage (0.1ms) Downloaded file from key: #{n}" }
if mode == "fail"
  log_download.("before-failure")
  ng("区分の欠け（代役）")
end

cards = JSON.parse(File.read("/stubctl/src/cards.json"))
costs = JSON.parse(File.read("/stubctl/src/costs/pennant.json"))
cards["format"] = costs["format"] = 2 if mode == "format"
have = ENV["COST_TOOL_HAVE"] ? File.readlines(ENV["COST_TOOL_HAVE"], chomp: true) : []
names = cards["entries"].flat_map { |e| e["cards"].map { |c| c["image"] } }

FileUtils.mkdir_p(["#{out}/costs", "#{out}/img"])
File.write("#{out}/cards.json", JSON.generate(cards))
File.write("#{out}/costs/pennant.json", JSON.generate(costs))
made = images == "new" ? names - have : []
made = made.drop(1) if mode == "noimage"
made.each do |n|
  log_download.(n)
  File.write("#{out}/img/#{n}", "dummy #{n}")
end

sha = %w[cards.json costs/pennant.json].to_h { |f| [f, Digest::SHA256.file("#{out}/#{f}").hexdigest] }
sha["cards.json"] = "0" * 64 if mode == "sha"
limits = { totalCap: 200, firstCaps: [[28, 120], [27, 119], [26, 117], [25, 114]],
           firstMin: 25, firstMax: 29, outsideMax: 4, fieldCap: 70 }
limits[:totalCap] = 210 if mode == "limit"
meta = {
  format: cards["format"], exportedAt: "2026-12-29T15:00:00+09:00", dugoutVersion: version,
  counts: { entries: cards["entries"].size, cards: names.size, images: names.uniq.size,
            noCost: costs["entries"].values.count { |v| v["contracts"].empty? } },
  limits: limits, sha256: sha
}
File.write("#{out}/meta.json", JSON.generate(meta))
puts "EXPORT OK entries=#{cards['entries'].size} cards=#{names.size} new_images=#{made.size} no_cost=#{meta[:counts][:noCost]}"
