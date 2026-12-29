require "rails_helper"

# Test Basis: context/thbig-team-builder-design.md §3（データの形）・§4.1〜§4.5（書き出し）・§8.1 受け入れ基準 3〜5。
RSpec.describe CostTool::Exporter, :cost_tool do
  around do |example|
    Dir.mktmpdir do |dir|
      @dir = dir
      example.run
    end
  end

  before { cost_tool_setup }

  let(:out_dir) { File.join(@dir, "out").tap { |d| Dir.mkdir(d) } }

  def export(**opts)
    log = StringIO.new
    ok = described_class.new(out_dir: opts.delete(:out_dir) || out_dir, version: "v-test", csv_path: cost_tool_csv(@dir), out: log, **opts).run
    [ ok, log.string ]
  end

  def json(name, dir: out_dir) = JSON.parse(File.read(File.join(dir, name)))
  def entries = json("cards.json")["entries"]
  def entry(card) = entries.find { |e| e["id"] == card.card_seq.to_s }
  def costs(card) = json("costs/pennant.json")["entries"].fetch(card.card_seq.to_s)
  def images = Dir.children(File.join(out_dir, "img")).sort

  def expect_ng(log_pattern, **opts)
    ok, log = export(**opts)
    expect(ok).to be(false), log
    expect(log).to match(/^EXPORT NG: .*#{log_pattern}/)
    expect(log).not_to include("EXPORT OK")
    expect(File).not_to exist(File.join(out_dir, "meta.json"))
    log
  end

  # 東方の投手と野手の 2 枚組・PM の 1 枚・コストの無い野手
  def basic_cards
    @two = create(:player, name: "試験 花子", number: "09")
    @pit = cost_tool_card(@two, :annual, pitcher: true, printed_number: "9", relief_stamina: 2, starter_stamina: 6)
    @fld = cost_tool_card(@two, :annual, printed_number: "9")
    cost_row(@two, two_way_cost: 12, pitcher_only_cost: 7, fielder_only_cost: 6, relief_only_cost: 4, normal_cost: 8)
    @pm_player = create(:player, name: "見本 太郎 (エイプリル)", number: "1")
    @pm = cost_tool_card(@pm_player, :pm, variant: "エイプリル", printed_name: "見本\u200E 太郎（エイプリル）", original_kind: "ap")
    cost_row(@pm_player, normal_cost: 5)
    @free = create(:player, name: "無料 次郎")
    @free_card = cost_tool_card(@free, :annual)
  end

  describe "出力の中身" do
    before { basic_cards }

    it "終了の行・件数・SHA-256・上限を出し、meta.json を書く" do
      ok, log = export
      expect(ok).to be(true), log
      expect(log.lines.last.chomp).to eq("EXPORT OK entries=3 cards=4 new_images=4 no_cost=1")
      meta = json("meta.json")
      expect(meta.keys).to eq(%w[format exportedAt dugoutVersion counts limits sha256])
      expect(meta["exportedAt"]).to end_with("+09:00")
      expect(meta["dugoutVersion"]).to eq("v-test")
      expect(meta["counts"]).to eq("entries" => 3, "cards" => 4, "images" => 4, "noCost" => 1)
      expect(meta["limits"]).to eq("totalCap" => 200, "firstCaps" => [ [ 28, 120 ], [ 27, 119 ], [ 26, 117 ], [ 25, 114 ] ],
                                   "firstMin" => 25, "firstMax" => 29, "outsideMax" => 4, "fieldCap" => 70)
      %w[cards.json costs/pennant.json].each do |f|
        expect(meta["sha256"][f]).to eq(Digest::SHA256.file(File.join(out_dir, f)).hexdigest)
      end
    end

    it "出力のキーが §3 の一覧と完全に一致する" do
      @fld.update!(injury_traits: [ { "type" => "x", "days" => nil, "exemptions" => 1, "repeating" => false, "memo" => "余分" } ])
      @fld.player_card_traits.create!(trait_definition: TraitDefinition.create!(name: "対右"), sort_order: 1)
      export
      cards = json("cards.json")
      expect(cards.keys).to eq(%w[format sets entries])
      expect(cards["sets"].map(&:keys).uniq).to eq([ %w[key name series] ])
      expect(cards["entries"].map(&:keys).uniq).to eq([ %w[id name variant set pool character cards] ])
      all = cards["entries"].flat_map { |e| e["cards"] }
      expect(all.map(&:keys).uniq).to eq([ %w[seq kind number throws bats speed bunt steal injury starterStamina reliefStamina reliefOnly
                                             defenses traits abilities uniqueTraits injuryTraits image] ])
      expect(all.flat_map { |c| c["defenses"] }.map(&:keys).uniq).to eq([ %w[position range error throwing condition] ])
      expect(all.flat_map { |c| c["traits"] + c["abilities"] }.map(&:keys).uniq).to eq([ %w[name condition role] ])
      expect(all.flat_map { |c| c["injuryTraits"] }.map(&:keys).uniq).to eq([ %w[type days exemptions repeating] ])
      cost = json("costs/pennant.json")
      expect(cost.keys).to eq(%w[format competition costName rulesYear entries])
      expect(cost.values_at("competition", "costName", "rulesYear")).to eq([ "pennant", "2026年12月コスト改定", 2027 ])
      expect(cost["entries"].values.map(&:keys).uniq).to eq([ %w[contracts fieldCost] ])
    end

    it "2 枚組は投手・野手の順にまとめ、id は先頭のカード番号、背番号は CSV の値にする" do
      export
      e = entry(@pit)
      expect(e.values_at("name", "variant", "set", "pool", "character")).to eq([ "試験 花子", nil, "THBIG2026", "touhou", "試験花子" ])
      expect(e["cards"].map { |c| c.values_at("seq", "kind", "number", "throws", "bats") })
        .to eq([ [ @pit.card_seq, "pitcher", "9", "right", "left" ], [ @fld.card_seq, "fielder", "9", "right", "left" ] ])
      expect(entries.map { |x| x["id"].to_i }).to eq(entries.map { |x| x["id"].to_i }.sort)
      expect(json("cards.json")["sets"]).to eq([ { "key" => "THBIG2026", "name" => "THBIG2026", "series" => "touhou" },
                                                 { "key" => "PM2027", "name" => "PM2027", "series" => "original" } ])
    end

    it "名前から見えない文字と版の名前と同じ末尾の括弧を除き、PM のカードの pool は区分の列にする" do
      export
      expect(entry(@pm).values_at("name", "variant", "pool", "character")).to eq([ "見本 太郎", "エイプリル", "ap", "見本太郎" ])
    end

    it "契約は two・pit・fld・rel の順、野手コストは野手専任、コストの無い人は空の値で出す" do
      export
      expect(costs(@pit)["contracts"].to_a).to eq([ [ "two", 12 ], [ "pit", 7 ], [ "fld", 6 ], [ "rel", 4 ] ])
      expect(costs(@pit)["fieldCost"]).to eq(6)
      expect(costs(@pm)).to eq("contracts" => { "fld" => 5 }, "fieldCost" => 5)
      expect(costs(@free_card)).to eq("contracts" => {}, "fieldCost" => nil)
    end

    it "「オープナー可」の投手だけに opn を付け、野手専任の値が無い投手の野手コストは 1" do
      ace = create(:player, name: "先発 三郎")
      card = cost_tool_card(ace, :annual, pitcher: true, starter_stamina: 6, relief_stamina: 1)
      card.player_card_abilities.create!(ability_definition: AbilityDefinition.create!(name: "オープナー可"), sort_order: 1)
      cost_row(ace, normal_cost: 9)
      export
      expect(costs(card)).to eq("contracts" => { "pit" => 9, "opn" => 9 }, "fieldCost" => 1)
      expect(costs(@pit)["contracts"]).not_to have_key("opn")
    end

    it "守備は位置の順・同じ位置は条件無しが先、特徴は sort_order の順、固有の特徴の改行は \\n" do
      night = TraitCondition.create!(name: "夜")
      @fld.player_card_defenses.create!(position: "2B", range_value: 4, error_rank: "A", condition: night)
      @fld.player_card_defenses.create!(position: "2B", range_value: 2, error_rank: "C")
      %w[後 先].each_with_index { |n, i| @fld.player_card_traits.create!(trait_definition: TraitDefinition.create!(name: n), sort_order: 2 - i) }
      @fld.update!(unique_traits: "一行目\r\n二行目")
      export
      c = entry(@pit)["cards"].last
      expect(c["defenses"].map { |d| d.values_at("position", "condition") }).to eq([ [ "2B", nil ], [ "2B", "夜" ], [ "SS", nil ] ])
      expect(c["traits"].map { |t| t["name"] }).to eq(%w[先 後])
      expect(c["uniqueTraits"]).to eq("一行目\n二行目")
    end

    it "現行でないカードセットと公式戦で使えないカードは出さない" do
      old = cost_tool_card(create(:player, name: "旧版 四郎"), :old)
      banned = cost_tool_card(create(:player, name: "使用不可 五郎"), :annual, official_use_prohibited: true)
      export
      expect(entries.map { |e| e["id"] }).not_to include(old.card_seq.to_s, banned.card_seq.to_s)
    end

    it "同じデータからは同じファイルになる" do
      export
      second = File.join(@dir, "out2").tap { |d| Dir.mkdir(d) }
      export(out_dir: second)
      %w[cards.json costs/pennant.json].each { |f| expect(File.read(File.join(second, f))).to eq(File.read(File.join(out_dir, f))) }
    end

    it "チーム・所属・試合・成績・アカウントの目印は出力のどこにも出ない" do
      seed_user_data(@two, @pit)
      ok, log = export
      expect(ok).to be(true), log
      text = log + Dir.glob(File.join(out_dir, "**/*.json")).map { |f| File.read(f) }.join
      expect(text).not_to include(CostToolHelper::MARK)
    end
  end

  # 本番の選手名には見えない文字（U+200E）が入った人がいて、コストは選手の行に付いている
  describe "名前に見えない文字が入った選手" do
    it "name と character から消え、コストが引ける" do
      player = create(:player, name: "\u200E試験 \u200E里子")
      card = cost_tool_card(player, :annual)
      cost_row(player, normal_cost: 6)
      ok, log = export
      expect(ok).to be(true), log
      expect(entry(card).values_at("name", "character")).to eq([ "試験 里子", "試験里子" ])
      expect(costs(card)).to eq("contracts" => { "fld" => 6 }, "fieldCost" => 6)
    end
  end

  describe "meta.json の書き方" do
    before { basic_cards }

    it "書いている途中で失敗したら、meta.json も書きかけのファイルも残らない" do
      allow(File).to receive(:write).and_call_original
      allow(File).to receive(:write).with(/meta\.json/, anything) do |path, body|
        IO.write(path, body[0, 10])
        raise Errno::ENOSPC
      end
      ok, log = export
      expect(ok).to be(false), log
      expect(log).to match(/^EXPORT NG: .*ENOSPC/)
      expect(Dir.children(out_dir).grep(/meta/)).to eq([])
    end
  end

  describe "画像" do
    before { basic_cards }

    def expected_name(card)
      "#{card.card_seq}-#{Digest::SHA256.hexdigest("#{card.card_image.blob.checksum}|webp-w800-q50")[0, 12]}.webp"
    end

    it "new は無い画像だけを長辺 800 の WebP にする" do
      have = File.join(@dir, "have.txt")
      File.write(have, "#{expected_name(@pit)}\n")
      ok, log = export(have_path: have)
      expect(ok).to be(true), log
      expect(log).to include("new_images=3")
      expect(images).to eq([ @fld, @pm, @free_card ].map { |c| expected_name(c) }.sort)
      image = Vips::Image.new_from_file(File.join(out_dir, "img", expected_name(@fld)))
      expect([ image.width, image.height ].max).to eq(800)
      expect(entry(@pit)["cards"].first["image"]).to eq(expected_name(@pit))
    end

    it "none と、HAVE に全部の名前がある時は 1 枚も変換しない" do
      expect(Vips::Image).not_to receive(:thumbnail)
      ok, log = export(images: "none")
      expect([ ok, log.lines.last.chomp ]).to eq([ true, "EXPORT OK entries=3 cards=4 new_images=0 no_cost=1" ])
      have = File.join(@dir, "have.txt")
      File.write(have, [ @pit, @fld, @pm, @free_card ].map { |c| "#{expected_name(c)}\n" }.join)
      second = File.join(@dir, "out2").tap { |d| Dir.mkdir(d) }
      ok, log = export(have_path: have, out_dir: second)
      expect([ ok, log.lines.last.chomp ]).to eq([ true, "EXPORT OK entries=3 cards=4 new_images=0 no_cost=1" ])
      expect(Dir.glob(File.join(second, "img/*"))).to be_empty
    end

    it "画像の実体が読めなければ失敗にする" do
      FileUtils.rm(ActiveStorage::Blob.service.path_for(@fld.card_image.blob.key))
      expect_ng("画像.*#{@fld.card_seq}")
    end
  end

  describe "失敗（終了コード 1・EXPORT NG・meta.json なし）" do
    before { basic_cards }

    it "区分の欠け" do
      @pm.update!(original_kind: nil)
      expect_ng("区分.*#{@pm.card_seq}")
    end

    it "画像の欠け（変換しない指定でも）" do
      @fld.card_image.purge
      expect_ng("画像.*#{@fld.card_seq}", images: "none")
    end

    it "CSV に行が無い" do
      @csv_rows.delete(@fld.card_seq)
      expect_ng("CSV.*#{@fld.card_seq}")
    end

    it "2 枚組の契約の食い違い" do
      cost_row(@two, card: @pit, normal_cost: 3)
      expect_ng("契約が違う.*試験")
    end

    it "書き出し先が空でない" do
      File.write(File.join(out_dir, "old"), "x")
      expect_ng("空でない")
    end

    it "複数の理由を全部出す" do
      @pm.update!(original_kind: nil)
      @fld.card_image.purge
      log = expect_ng("区分")
      expect(log).to match(/^EXPORT NG: .*画像/)
    end

    it "版の指定が無い・COST_TOOL_IMAGES の値が違う・HAVE のファイルが無い" do
      expect_ng("DUGOUT_VERSION", version: "")
      expect_ng("COST_TOOL_IMAGES", images: "all")
      expect_ng("COST_TOOL_HAVE", have_path: File.join(@dir, "nothing"))
    end
  end

  # 空のデータを公開しない
  describe "書き出すカードが 0 件" do
    it "失敗にして、書き出し先には何も残さない" do
      cost_tool_card(create(:player), :old)
      expect_ng("カードが 0 件")
      expect(Dir.children(out_dir)).to be_empty
    end
  end

  # コスト表の版は Dugout と同じ引き方（CostVersionResolver#for_rules_year(2027)）で選ぶ。ただし開始日が 2026-12-19 より前の版は使わない（cmd_3107）
  describe "コスト表の版の選び方" do
    before { basic_cards }

    def version(name, start_date, rules_year: nil, end_date: Date.new(2030, 1, 1), normal: nil, player: @free)
      cost = create(:cost, name: name, start_date: start_date && Date.parse(start_date), end_date: end_date, rules_year: rules_year)
      create(:cost_player, cost: cost, player: player, normal_cost: normal) if normal
      cost
    end

    # 本番の形: 3 件とも印が無い。前の 2 件は終了日あり、最新の版だけ終了日なし
    def production_like
      @cost.update!(rules_year: nil)
      version("2024年12月コスト改定", "2024-12-14", end_date: Date.new(2025, 12, 27), normal: 2)
      version("2025年12月コスト改定", "2025-12-28", end_date: Date.new(2026, 12, 18), normal: 3)
      create(:cost_player, cost: @cost, player: @free, normal_cost: 11)
    end

    def expect_version(name, free_cost)
      ok, log = export
      expect(ok).to be(true), log
      file = json("costs/pennant.json")
      expect(file.values_at("costName", "rulesYear")).to eq([ name, 2027 ])
      # 契約のコスト（保存しない所属で引く）と野手コストが同じ版から来る
      expect(costs(@free_card)).to eq("contracts" => { "fld" => free_cost }, "fieldCost" => free_cost)
    end

    it "印がある版を使う。開始日が後の印の無い版があっても同じ" do
      create(:cost_player, cost: @cost, player: @free, normal_cost: 11)
      version("印の無い後の版", "2027-03-01", normal: 4)
      expect_version("2026年12月コスト改定", 11)
    end

    it "印が 1 つも無ければ（本番と同じ 3 件）、開始日が最新の版を使う" do
      production_like
      expect_version("2026年12月コスト改定", 11)
      expect(costs(@pit)["contracts"]).to eq("two" => 12, "pit" => 7, "fld" => 6, "rel" => 4)
    end

    it "選んだ版に終了日が入っていても使う" do
      production_like
      @cost.update!(end_date: Date.new(2027, 12, 18))
      expect_version("2026年12月コスト改定", 11)
    end

    it "開始日が 12/19 以後の版が複数ある時は、Dugout と同じく開始日が最新の版を使う" do
      production_like
      version("途中の改定", "2027-03-01", normal: 4)
      expect(CostVersionResolver.new.for_rules_year(2027).name).to eq("途中の改定")
      expect_version("途中の改定", 4)
    end

    # 全員コスト無しのデータを公開しない
    it "選んだ版にコストの行が 1 つも無ければ失敗にする" do
      CostPlayer.delete_all
      expect_ng("コストが 1 人分も無い")
      expect(Dir.children(out_dir)).to be_empty
    end

    it "行があっても値が全部空なら失敗にする" do
      CostPlayer.update_all(normal_cost: nil, relief_only_cost: nil, pitcher_only_cost: nil, fielder_only_cost: nil, two_way_cost: nil)
      expect_ng("コストが 1 人分も無い")
      expect(Dir.children(out_dir)).to be_empty
    end

    {
      "前の版しか無い" => -> { @cost.destroy!; version("2025年12月コスト改定", "2025-12-28") },
      "選ばれる版の開始日が 1 日前" => -> { @cost.update!(rules_year: nil, start_date: Date.new(2026, 12, 18)) },
      "印があっても開始日が前" => -> { @cost.update!(start_date: Date.new(2026, 12, 18)) },
      "開始日が空" => -> { @cost.update_columns(rules_year: nil, start_date: nil) },
      "版が 1 件も無い" => -> { CostPlayer.delete_all; Cost.delete_all }
    }.each do |label, change|
      it "#{label}なら失敗にする（前の版で代用しない）" do
        instance_exec(&change)
        expect_ng("2027.*コスト表")
        expect(Dir.children(out_dir)).to be_empty
      end
    end
  end

  describe "利用者の入力が混ざらない仕組み" do
    before { basic_cards }

    # 書き出しの途中（コスト表のルールの年を引く所）に、別の処理を足す
    def during_export
      allow(RuleSet).to receive(:for_year).and_wrap_original do |original, year|
        yield
        original.call(year)
      end
    end

    def sql(text, name = nil) = ActiveRecord::Base.connection.select_all(text, name).to_a

    {
      "teams" => -> { Team.count }, "team_memberships" => -> { TeamMembership.first }, "users" => -> { User.count },
      "games" => -> { Game.count }, "imported_stats" => -> { ImportedStat.count },
      "カンマの結合" => -> { sql("SELECT 1 FROM players, users LIMIT 1") },
      "大文字の混在" => -> { sql("SELECT DISPLAY_NAME FROM players, USERS") },
      "U& の識別子" => -> { sql('SELECT 1 FROM U&"\\0075sers"') },
      "schema 付き" => -> { sql("SELECT 1 FROM PUBLIC.Users") },
      "名前が SCHEMA の問い合わせ" => -> { sql("SELECT * FROM users", "SCHEMA") },
      "名前が TRANSACTION の問い合わせ" => -> { sql("SELECT * FROM users", "TRANSACTION") },
      "シーケンス" => -> { sql("SELECT last_value FROM users_id_seq") },
      "blob の単独の読み取り" => -> { ActiveStorage::Blob.pluck(:filename) },
      "カードの画像でない添付" => -> { ActiveStorage::Attachment.where(record_type: "User").to_a },
      "カードの画像の添付を自分で読む" => -> { ActiveStorage::Attachment.where(record_type: "PlayerCard", name: "card_image").to_a }
    }.each do |label, rogue|
      it "許した表の外（#{label}）を読んだら失敗にする" do
        during_export { instance_exec(&rogue) }
        expect_ng("読んではいけない表")
        expect(Dir.children(out_dir)).to be_empty
      end
    end

    it "savepoint の巻き戻しで読んだ跡を消したら失敗にする" do
      during_export do
        ActiveRecord::Base.transaction(requires_new: true) do
          User.count
          raise ActiveRecord::Rollback
        end
      end
      expect_ng("巻き戻し")
    end

    it "別の接続で読んだら失敗にする" do
      pool = ActiveRecord::Base.connection_pool
      other = pool.checkout
      begin
        during_export { other.select_value("SELECT count(*) FROM users") }
        expect_ng("別の接続")
      ensure
        pool.checkin(other)
      end
    end

    it "画像の変換の間に SQL を実行したら失敗にする" do
      allow(Vips::Image).to receive(:thumbnail).and_wrap_original do |original, *args|
        ActiveStorage::Blob.pluck(:filename)
        original.call(*args)
      end
      expect_ng("画像の変換の間")
      expect(Dir.children(out_dir)).to be_empty
    end

    it "書き込もうとしたら失敗にする。終わった後は書き込める" do
      during_export { Team.create!(name: "書けない", short_name: "x") }
      expect_ng("read-only")
      expect(Team.where(name: "書けない")).to be_empty
      expect { create(:team) }.to change(Team, :count).by(1)
    end

    it "成功した後も書き込める" do
      export
      expect { create(:team) }.to change(Team, :count).by(1)
    end
  end
end
