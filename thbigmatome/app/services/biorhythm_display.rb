# 画面に出すバイオリズムのデータ（cmd_2021。設計書 context/thbig-dugout-biorhythm-display-design.md §5.4 末尾「データの渡し方」）。
#
# 判定に使う日付は自チームの season_schedules.date（INV-B03）。相手の分は出さない（§5.5）。
# 該当はカードの節気名と日の名前の一致（INV-B04）。その日の所属・1 軍かどうか・使っているカードは RosterState（その日の試合前）で見る。
# リリーホワイトとリリーブラックは別のカードのまま別々の行で出す（AMB-39）。
#
# 該当の 1 件: { team_membership_id:, player_id:, player_name:, card_id:, effect:, first: }
#   effect は PlayerCard#biorhythm_result（結果の記載があればその文言、無ければ野手「1の球」・投手「5の球」。AMB-38）
class BiorhythmDisplay
  # 暦の行 1 つの JSON
  def self.row_json(row)
    { name: row.name, kind: row.kind, start_date: row.start_date.to_s, end_date: row.end_date.to_s }
  end

  def initialize(team, memberships: nil)
    @team = team
    @memberships = memberships
  end

  # 日程の範囲に当たる暦の行（画面が日の名前・期間・初日の印を引く）
  def calendar_rows(from, to)
    return [] if from.nil? || to.nil?

    Biorhythm.where("start_date <= ? AND end_date >= ?", to, from).order(:start_date, :id).map { |row| self.class.row_json(row) }
  end

  # { "YYYY-MM-DD" => [該当 ...] }。該当が 0 人の日・表の範囲外の日はキー自体を作らない。1 軍が先、同じ区分の中は所属の順
  def hits_by_date(dates)
    days = Biorhythm.days(dates).reject { |_, day| day.empty? }
    return {} if days.empty?

    candidates = candidate_memberships
    return {} if candidates.empty?

    state = RosterState.new(@team, memberships: candidates)
    cards = PlayerCard.where(id: candidate_card_ids(candidates)).index_by(&:id)
    days.keys.sort.each_with_object({}) do |date, out|
      list = hits_on(state, candidates, cards, days[date])
      out[date.to_s] = list if list.any?
    end
  end

  # その日の 1 軍の該当だけ（試合日ページ。first は常に true）
  def first_hits_on(date)
    day = Biorhythm.on(date)
    return [] if day.empty?

    candidates = candidate_memberships
    return [] if candidates.empty?

    state = RosterState.new(@team, memberships: candidates)
    cards = PlayerCard.where(id: candidate_card_ids(candidates)).index_by(&:id)
    hits_on(state, candidates, cards, day).select { |h| h[:first] }
  end

  # 試合日ページの応答の 1 日分。表の範囲外の日は nil（欄を出さない。INV-B05）
  def day_json(date)
    day = Biorhythm.on(date)
    return nil if day.empty?

    {
      sekki: day.sekki && self.class.row_json(day.sekki).except(:kind),
      doyo: day.doyo && self.class.row_json(day.doyo).except(:kind),
      names: day.names,
      hits: first_hits_on(day.date)
    }
  end

  private

  # バイオリズムの記載があるカードを、今か過去に持っていた所属だけ（RosterState の計算量を日程の日数 × 全員にしない）
  def candidate_memberships
    @candidate_memberships ||= begin
      all = (@memberships || @team.all_team_memberships.includes(:player, :player_card)).to_a
      bio_card_ids = PlayerCard.where.not(biorhythm_period: [ nil, "" ]).pluck(:id).to_set
      changed = TeamMembershipChange.where(team_membership_id: all.map(&:id), player_card_id: bio_card_ids.to_a).distinct.pluck(:team_membership_id).to_set
      all.select { |tm| bio_card_ids.include?(tm.player_card_id) || changed.include?(tm.id) }
    end
  end

  def candidate_card_ids(candidates)
    ids = candidates.filter_map(&:player_card_id)
    ids += TeamMembershipChange.where(team_membership_id: candidates.map(&:id)).distinct.pluck(:player_card_id).compact
    ids.uniq
  end

  def hits_on(state, candidates, cards, day)
    hits = candidates.filter_map do |tm|
      entry = state.entry(tm.id, day.date)
      next unless entry&.on_team

      card = cards[entry.player_card_id]
      next unless card&.biorhythm_status_on(day) == :hit

      { team_membership_id: tm.id, player_id: tm.player_id, player_name: tm.player.name, card_id: card.id,
        effect: card.biorhythm_result, first: entry.first? }
    end
    # 1 軍が先。同じ区分の中は所属 id の順（安定）
    hits.sort_by { |h| [ h[:first] ? 0 : 1, h[:team_membership_id] ] }
  end
end
