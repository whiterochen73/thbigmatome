require "rails_helper"

# cmd_2010 subtask_2010d: YJIT を有効にすると、全チームの付け替え（cards:swap_to_current APPLY）が
# 「hash representation was changed during iteration」（RosterState#view の TeamMembership.new）か Segmentation fault
# （RosterConstraintChecker#info_for）で途中で落ちる。Ruby 3.4.4 と 3.4.13 のどちらでも出た。YJIT を切ると全件通る。
# 原因は YJIT 側（アプリのコードに Hash の反復中の書き換えは無い）で、小さな再現の spec は書けないため、設定が戻らない見張りだけを置く。
# YJIT を戻す時は、全件の付け替えの APPLY（全チーム・数分）を通して確かめること。
RSpec.describe "YJIT の設定" do
  it "Rails が YJIT を有効にしない" do
    expect(Rails.application.config.yjit).to eq(false)
  end
end
