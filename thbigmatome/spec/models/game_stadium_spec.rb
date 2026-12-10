require "rails_helper"

# Test Basis: cmd_2006 subtask_2006b。設計 context/thbig-dugout-stadium-selection-design.md §3.1・付録。
# 球場の一覧は config/game_stadiums.yml の 17 件（本拠地 12・準本拠地 3・幻想郷スタジアム・地方球場）
RSpec.describe GameStadium do
  describe "一覧" do
    it "17 件で、記事の順に並ぶ" do
      expect(described_class.codes).to eq(
        %w[tokyo_dome koshien nagoya_dome mazda hiroshima_shimin yokohama jingu fukuoka_dome osaka_dome kobe chiba_marine rakuten
           seibu_dome escon sapporo_dome gensokyo local]
      )
    end

    it "種別は本拠地 12・準本拠地 3・幻想郷スタジアム 1・地方球場 1" do
      expect(described_class.all.map(&:kind).tally).to eq("home" => 12, "sub_home" => 3, "gensokyo" => 1, "local" => 1)
    end

    # 表示名は試合ログのマクロの出力「球場【名前(芝) 1112：…】」の名前そのまま（全角半角・括弧・旧名と現名の並びまで。芝の括弧は含めない。Operator 2026-12-11）
    it "表示名はログのマクロの表記（17 件すべて）" do
      names = described_class.all.to_h { |s| [ s.code, s.name ] }
      expect(names).to eq(
        "tokyo_dome" => "東京ドーム", "koshien" => "阪神甲子園球場", "nagoya_dome" => "バンテリンドームナゴヤ（名古屋ドーム）",
        "mazda" => "MAZDA Zoom-Zoom スタジアム広島", "hiroshima_shimin" => "旧広島市民球場", "yokohama" => "横浜スタジアム",
        "jingu" => "明治神宮野球場", "fukuoka_dome" => "みずほPayPayドーム福岡（福岡ドーム）", "osaka_dome" => "京セラドーム大阪",
        "kobe" => "ほっともっとフィールド神戸", "chiba_marine" => "千葉マリンスタジアム（ZOZOマリンスタジアム）",
        "rakuten" => "楽天モバイル 最強パーク宮城", "seibu_dome" => "西武ドーム（ベルーナドーム）", "escon" => "エスコンフィールドHOKKAIDO",
        "sapporo_dome" => "札幌ドーム（大和ハウス プレミストドーム）", "gensokyo" => "幻想郷スタジアム", "local" => "地方球場"
      )
      expect(names.values.grep(/芝/)).to be_empty
    end

    it "表示名（マクロの名前）は、そのまま lookup で自分の球場に引ける" do
      described_class.all.each { |s| expect(described_class.lookup(s.name)&.stadium).to eq(s), s.name }
    end

    it "記事の名前（東京ドーム・名古屋ドーム・大阪ドーム …）も別名として同じ球場に引ける" do
      { "名古屋ドーム" => "nagoya_dome", "大阪ドーム" => "osaka_dome", "甲子園球場" => "koshien", "福岡ドーム" => "fukuoka_dome",
        "千葉マリンスタジアム" => "chiba_marine", "西武ドーム" => "seibu_dome", "楽天モバイル" => "rakuten", "明治神宮球場" => "jingu",
        "広島市民球場" => "hiroshima_shimin", "ほっともっと神戸" => "kobe", "札幌ドーム" => "sapporo_dome", "エスコンフィールド" => "escon",
        "マツダスタジアム" => "mazda" }.each { |text, code| expect(described_class.lookup(text)&.stadium&.code).to eq(code), text }
    end

    it "choices は { code, name, kind } を yml の順で返す" do
      expect(described_class.choices.first).to eq(code: "tokyo_dome", name: "東京ドーム", kind: "home")
      expect(described_class.choices.last).to eq(code: "local", name: "地方球場", kind: "local")
      expect(described_class.choices.size).to eq(17)
    end

    it "find は不明なコード・nil で nil、local? は local だけ true" do
      expect(described_class.find("koshien").name).to eq("阪神甲子園球場")
      expect(described_class.find("nowhere")).to be_nil
      expect(described_class.find(nil)).to be_nil
      expect(described_class.all.select(&:local?).map(&:code)).to eq([ "local" ])
    end

    it "同じ文字列を 2 つの球場の別名に付けると索引の構築で落ちる（どちらに引くか決められない）" do
      path = Rails.root.join("tmp/dup_stadiums_spec.yml")
      File.write(path, { "a" => { "name" => "あ", "kind" => "home", "aliases" => [ "ダブり" ] },
                         "b" => { "name" => "い", "kind" => "home", "aliases" => [ "ダブり" ] } }.to_yaml)
      stub_const("GameStadium::CONFIG_PATH", path)
      saved = %i[@table @index].to_h { |iv| [ iv, described_class.instance_variable_get(iv) ] }
      %i[@table @index].each { |iv| described_class.instance_variable_set(iv, nil) }
      expect { described_class.lookup("ダブり") }.to raise_error(ArgumentError, /duplicate stadium alias/)
    ensure
      saved&.each { |iv, value| described_class.instance_variable_set(iv, value) }
      FileUtils.rm_f(path)
    end

    it "不明な種別は作れない" do
      expect { described_class.new(code: "a", name: "あ", kind: "bogus") }.to raise_error(ArgumentError, /unknown kind/)
    end
  end

  describe ".lookup（既存の自由記述・マクロの名前を球場に引く）" do
    def code_of(text) = described_class.lookup(text)&.stadium&.code

    it "名前・略称・球団名・マクロの名前から引ける" do
      {
        "甲子園" => "koshien", "阪神甲子園球場" => "koshien", "バンテリン" => "nagoya_dome", "MAZDA Zoom-Zoom スタジアム広島" => "mazda",
        "ベルーナドーム" => "seibu_dome", "ZOZOマリン" => "chiba_marine", "楽天モバイル 最強パーク宮城" => "rakuten",
        "みずほPayPayドーム福岡" => "fukuoka_dome", "京セラドーム大阪" => "osaka_dome", "幻想郷" => "gensokyo", "エスコン" => "escon"
      }.each { |text, code| expect(code_of(text)).to eq(code), "#{text} → #{code}" }
    end

    it "全角半角・大文字小文字・空白の違いは同じに引く" do
      expect(code_of("ＰａｙＰａｙ")).to eq("fukuoka_dome")
      expect(code_of("みずほpaypayドーム")).to eq("fukuoka_dome")
      expect(code_of("  甲子園　")).to eq("koshien")
    end

    it "末尾の括弧（日付の付記・補足・芝の種別・旧名）は落として引く" do
      expect(code_of("横浜 (2026/10/17 @1)")).to eq("yokohama")
      expect(code_of("横浜（2026/10/17 @1）")).to eq("yokohama")
      expect(code_of("甲子園(10回裏途中降雨コールド)")).to eq("koshien")
      expect(code_of("バンテリンドームナゴヤ（名古屋ドーム）")).to eq("nagoya_dome")
      expect(code_of("千葉マリンスタジアム（ZOZOマリンスタジアム）(人工芝)")).to eq("chiba_marine")
    end

    it "都市名は推定として引く（inferred）。広島はマツダ・市民は広島市民球場・神戸はほっともっと神戸" do
      %w[東京 名古屋 福岡 大阪 千葉 仙台 札幌 宮城 横浜].each { |text| expect(described_class.lookup(text).inferred).to be(true), text }
      expect(code_of("広島")).to eq("mazda")
      expect(code_of("市民")).to eq("hiroshima_shimin")
      expect(code_of("神戸")).to eq("kobe")
      expect(described_class.lookup("広島").inferred).to be(true)
      expect(described_class.lookup("甲子園").inferred).to be(false)
    end

    it "北海道・埼玉・一覧に無い値は引かない（未知の値を地方球場にしない）" do
      %w[北海道 埼玉 どこか 水戸市民球場].each { |text| expect(described_class.lookup(text)).to be_nil, text }
      expect(described_class.lookup("")).to be_nil
      expect(described_class.lookup("  ")).to be_nil
      expect(described_class.lookup(nil)).to be_nil
    end

    it "地方球場: 「地方球場（X）」「地方（X）」は X を名前にする。名前だけの地方球場の一覧も引く" do
      hit = described_class.lookup("地方球場（長崎）")
      expect([ hit.stadium.code, hit.local_name ]).to eq([ "local", "長崎" ])
      hit = described_class.lookup("地方（Tモバ）")
      expect([ hit.stadium.code, hit.local_name ]).to eq([ "local", "Tモバ" ])
      hit = described_class.lookup("牛久")
      expect([ hit.stadium.code, hit.local_name ]).to eq([ "local", "牛久" ])
      hit = described_class.lookup("スタルヒン球場")
      expect([ hit.stadium.code, hit.local_name ]).to eq([ "local", "スタルヒン球場" ])
    end

    it "地方・地方球場だけなら名前は nil。マクロの「地方球場(天然芝)」の芝は名前にしない" do
      %w[地方 地方球場].each { |text| expect(described_class.lookup(text).local_name).to be_nil }
      hit = described_class.lookup("地方球場(天然芝)")
      expect([ hit.stadium.code, hit.local_name ]).to eq([ "local", nil ])
    end

    it "地方球場の名前の一覧（local_names）はどの球場の別名とも重ならない" do
      local_names = described_class.find("local").local_names
      expect(local_names).not_to be_empty
      local_names.each { |name| expect(described_class.lookup(name).stadium.code).to eq("local"), name }
    end
  end
end
