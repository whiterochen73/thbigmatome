require "rails_helper"

# Test Basis: cmd_2006 subtask_2006b。設計 context/thbig-dugout-stadium-selection-design.md §3.1（列と検証）。
# 球場は stadium_code（GameStadium のコード）と local_stadium_name（地方球場の時だけ）で持つ。自由記述の stadium は別の列で、ここでは触らない
RSpec.describe SeasonSchedule, "球場の選択（stadium_code / local_stadium_name）" do
  let(:season) { create(:season) }

  def build_schedule(**attrs)
    build(:season_schedule, season: season, **attrs)
  end

  it "既定は両方 nil" do
    expect(create(:season_schedule, season: season)).to have_attributes(stadium_code: nil, local_stadium_name: nil)
  end

  it "17 件のコードはすべて保存できる" do
    GameStadium.codes.each do |code|
      expect(build_schedule(stadium_code: code)).to be_valid, code
    end
    expect(GameStadium.codes.size).to eq(17)
  end

  it "一覧に無いコードは保存できない（日本語の表示名・大文字・空白つきも不可）" do
    [ "nowhere", "甲子園球場", "KOSHIEN", " koshien", "koshien ", "stadium" ].each do |bad|
      schedule = build_schedule(stadium_code: bad)
      expect(schedule).not_to be_valid, bad.inspect
      expect(schedule.errors[:stadium_code]).to be_present
    end
  end

  it "空文字・空白だけは nil にする（空欄で保存できる）" do
    expect(build_schedule(stadium_code: "")).to be_valid
    expect(build_schedule(stadium_code: "").stadium_code).to be_nil
    expect(build_schedule(stadium_code: nil)).to be_valid
  end

  describe "local_stadium_name" do
    it "地方球場なら名前を保存できる。名前なしでも保存できる" do
      expect(create(:season_schedule, season: season, stadium_code: "local", local_stadium_name: "牛久")).to have_attributes(local_stadium_name: "牛久")
      expect(build_schedule(stadium_code: "local", local_stadium_name: nil)).to be_valid
    end

    it "前後の空白（全角も）を落とし、空なら nil" do
      expect(build_schedule(stadium_code: "local", local_stadium_name: "　牛久 ").local_stadium_name).to eq("牛久")
      expect(build_schedule(stadium_code: "local", local_stadium_name: "  　").local_stadium_name).to be_nil
      expect(build_schedule(stadium_code: "local", local_stadium_name: "").local_stadium_name).to be_nil
    end

    it "50 文字までは保存でき、51 文字は保存できない" do
      expect(build_schedule(stadium_code: "local", local_stadium_name: "あ" * 50)).to be_valid
      schedule = build_schedule(stadium_code: "local", local_stadium_name: "あ" * 51)
      expect(schedule).not_to be_valid
      expect(schedule.errors[:local_stadium_name]).to be_present
    end

    it "地方球場以外のコードと一緒には保存できない（コード空でも）" do
      %w[koshien gensokyo tokyo_dome].each do |code|
        schedule = build_schedule(stadium_code: code, local_stadium_name: "牛久")
        expect(schedule).not_to be_valid, code
        expect(schedule.errors[:local_stadium_name]).to be_present
      end
      expect(build_schedule(stadium_code: nil, local_stadium_name: "牛久")).not_to be_valid
    end

    it "地方球場から別の球場へ替えた時、名前を一緒に直していなければ名前は消える" do
      schedule = create(:season_schedule, season: season, stadium_code: "local", local_stadium_name: "牛久")
      schedule.update!(stadium_code: "koshien")
      expect(schedule.reload).to have_attributes(stadium_code: "koshien", local_stadium_name: nil)
    end

    it "地方球場から空へ替えた時も名前は消える" do
      schedule = create(:season_schedule, season: season, stadium_code: "local", local_stadium_name: "牛久")
      schedule.update!(stadium_code: nil)
      expect(schedule.reload).to have_attributes(stadium_code: nil, local_stadium_name: nil)
    end

    it "地方球場のまま名前だけ替えられる。名前を消すこともできる" do
      schedule = create(:season_schedule, season: season, stadium_code: "local", local_stadium_name: "牛久")
      schedule.update!(local_stadium_name: "小牧")
      expect(schedule.reload.local_stadium_name).to eq("小牧")
      schedule.update!(local_stadium_name: nil)
      expect(schedule.reload.local_stadium_name).to be_nil
    end

    it "別の球場へ替えると同時に別の名前を送ると、検証エラー（名前を黙って捨てない）。同じ名前の送り直しは残った名前として消える" do
      schedule = create(:season_schedule, season: season, stadium_code: "local", local_stadium_name: "牛久")
      expect(schedule.update(stadium_code: "koshien", local_stadium_name: "小牧")).to be(false)
      schedule.reload
      expect(schedule.update(stadium_code: "koshien", local_stadium_name: "牛久")).to be(true)
      expect(schedule.reload).to have_attributes(stadium_code: "koshien", local_stadium_name: nil)
    end
  end

  it "自由記述の stadium とは独立している（コードを替えても stadium は変わらない）" do
    schedule = create(:season_schedule, season: season, stadium: "甲子園（元の記録）")
    schedule.update!(stadium_code: "koshien")
    expect(schedule.reload).to have_attributes(stadium: "甲子園（元の記録）", stadium_code: "koshien")
  end
end
