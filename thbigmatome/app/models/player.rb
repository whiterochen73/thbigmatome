class Player < ApplicationRecord
  HACHINAI61_SET_TYPE = "hachinai61".freeze
  NAME_SUFFIX_PATTERN = /[[:space:]　]*[（(][^()（）]+[）)]\z/.freeze

  CHARACTER_SUFFIX_PATTERN = /[（(]([^()（）]+)[）)]\z/.freeze
  DIGITS_ONLY_PATTERN = /\A[0-9０-９]+\z/.freeze

  # 同じキャラクターを束ねる鍵。空白を除いた名前から、末尾の丸括弧の添え字（エイプリル・投手・野手・WBC2 など）を除く。
  # 数字だけの添え字（Aal (2)・mori (3)）は別人のカードなので除かない（Operator 裁定 2026-11-14）。
  # 取り込みで基の選手に付け替えられる変種（八雲 紫 (エイプリル) など）は同じ Player になるので、この鍵が効くのは別の Player として残った同キャラ
  # （冴月 麟 (投手)／(野手)、西行寺 幽々子(楼閣)、八雲 藍 (WBC2)、川崎 稜 (1年)）。
  def self.character_key_for(name)
    squeezed = name.to_s.gsub(/[[:space:]　]+/, "")
    suffix = CHARACTER_SUFFIX_PATTERN.match(squeezed)
    return squeezed if suffix.nil? || DIGITS_ONLY_PATTERN.match?(suffix[1])

    squeezed[0...suffix.begin(0)]
  end

  before_validation :assign_character_key, if: -> { character_key.blank? || will_save_change_to_name? }

  validates :name, presence: true

  has_many :team_memberships, dependent: :destroy
  has_many :teams, through: :team_memberships

  has_many :cost_players, dependent: :destroy

  has_many :player_cards, dependent: :destroy
  has_many :at_bats_as_batter, class_name: "AtBat", foreign_key: :batter_id, dependent: :destroy, inverse_of: :batter
  has_many :at_bats_as_pitcher, class_name: "AtBat", foreign_key: :pitcher_id, dependent: :destroy, inverse_of: :pitcher
  has_many :pitcher_game_states, foreign_key: :pitcher_id, dependent: :destroy, inverse_of: :pitcher
  has_many :imported_stats, dependent: :destroy

  # 魔理沙/千亦/天子/飯綱丸: 東方選手で投手・野手両専念コスト対象
  SPECIAL_PITCHER_FIELDER_PLAYER_IDS = [ 3, 20, 29, 33 ].freeze

  # 選手のカードを 1 枚だけ見せる場所（一覧の利き手・ポジション）の既定のカード。現行セットのカードを先に、同じなら id の若い方
  # （両方のセットのカードを持つ選手は現行セットのほうを見せる。Operator 裁定 2026-11-14）。カードの無い選手は nil
  def default_card
    cards_current_first.first
  end

  # 現行セットのカードを先に、同じなら id 順に並べたカード
  def cards_current_first
    loaded = player_cards.loaded? ? player_cards.to_a : player_cards.includes(:card_set).to_a
    loaded.sort_by { |card| [ card.card_set&.is_current ? 0 : 1, card.id ] }
  end

  # 選手詳細・カード詳細のコスト表の行。新しい改定が上、各改定の中は「選手の既定」（player_card_id なし）が先でカードごとの行が続く
  # （カードの並びは cards_current_first）。カードの行にはそのカードのセット名・版の印が付く。
  # カードに結びつかない行（player_card_id が別の選手のカードなど）は card 項目を null にして残す（既定扱いにしない）
  def cost_rows
    cards = cards_current_first
    card_order = cards.each_with_index.to_h { |card, i| [ card.id, i ] }
    cards_by_id = cards.index_by(&:id)
    rows = cost_players.loaded? ? cost_players.to_a : cost_players.includes(:cost).to_a
    rows.sort_by { |cp| [ -cp.cost.start_date.jd, cp.player_card_id.nil? ? 0 : 1, card_order.fetch(cp.player_card_id, cards.size), cp.id ] }
        .map { |cp| cost_row_for(cp, cards_by_id[cp.player_card_id]) }
  end

  # 1 枚のカードに効くコストの行。改定ごとに、そのカードの行があればそれ、無ければ選手の既定の行
  def cost_rows_for_card(card)
    cost_rows
      .select { |row| row[:player_card_id].nil? || row[:player_card_id] == card.id }
      .group_by { |row| row[:cost_id] }
      .map { |_cost_id, rows| rows.find { |row| row[:player_card_id] == card.id } || rows.first }
  end

  # 選手詳細・カード詳細のコスト欄の「通常」の出し方（cmd_3109）。rows は cost_rows の行。開始日が 2027 の版の行は、その行の値を使う
  # カードに通常の値で保存できるものがある時だけ通常の値を出し、列名（kinds）をそのカードの呼び名にする。前の年の版の行は変えない。
  # 選手詳細（card が nil）は現行セットの公式戦で使えるカードだけを見る（専用の行があるカードはその行、無いカードは選手の行）。
  # カード詳細はそのカードを見る。現行外のカードは登録できないので、保存できるかを問わず主な位置で呼ぶ。ハチナイの二刀流の選手は変えない
  def normal_cost_display(rows, card: nil)
    unchanged = { rows: rows, kinds: [], column_hidden: false }
    return unchanged if hachinai_two_way?

    new_ids = Cost.where(id: rows.map { |row| row[:cost_id] }.uniq).select { |c| CostRulesYearStamp.started_from_default?(c) }.map(&:id)
    current = card ? [] : PlayerCard.registrable.where(player_id: id).includes(:player_card_defenses).to_a
    return unchanged if card.nil? && current.empty?

    own = cost_players.to_a.select { |cp| cp.player_card_id && CostPlayer::VALUE_COLUMNS.any? { |column| cp.public_send(column).present? } }
                      .to_set { |cp| [ cp.cost_id, cp.player_card_id ] }
    rule_set = RuleSet.latest
    kinds = []
    masked = false
    shown = rows.map do |row|
      next row unless new_ids.include?(row[:cost_id])
      # 選手詳細の、現行外のカード専用の行は、値を残して列名の材料にしない
      next row if !card && row[:player_card_id] && current.none? { |c| c.id == row[:player_card_id] }

      names = if card && !card.registrable?
        [ card.primary_position_pitcher? ? "pitcher" : "fielder" ]
      else
        users = if card then [ card ]
        elsif row[:player_card_id] then current.select { |c| c.id == row[:player_card_id] }
        else current.reject { |c| own.include?([ row[:cost_id], c.id ]) }
        end
        users.select { |c| contract_selectable_at?(rule_set, "normal_cost", c) }.map { |c| TeamMembership.normal_contract_kind(self, c).to_s }
      end
      next row.merge(normal_cost: nil).tap { masked ||= row[:normal_cost].present? } if names.empty?

      kinds |= names if row[:normal_cost].present?
      row
    end
    { rows: shown, kinds: kinds, column_hidden: masked && shown.none? { |row| row[:normal_cost].present? } }
  end

  # 一覧で 1 人ずつ引かないように、PM のカードの選手が使う同名のハチナイの選手（fallback_hachinai_player）をまとめて引いて持たせる（cmd_3109）
  def self.preload_hachinai_fallbacks(players)
    targets = players.filter_map { |player| (name = player.send(:fallback_lookup_name)) && [ player, name ] }
    return if targets.empty?

    candidates = hachinai_name_candidates(targets.map(&:last).uniq).to_a.group_by { |c| c.name.delete(" 　") }
    targets.each do |player, name|
      player.send(:remember_fallback_hachinai_player, candidates.fetch(name, []).find { |c| c.id != player.id && c.has_hachinai61_card? })
    end
  end

  def self.hachinai_name_candidates(names)
    includes(:cost_players, player_cards: :card_set).where("REPLACE(REPLACE(name, ' ', ''), '　', '') IN (?)", names).order(:id)
  end
  private_class_method :hachinai_name_candidates

  def available_cost_types
    types = []
    two_way = hachinai_two_way?
    # ハチナイ二刀流選手は「通常」コスト不可
    types << "normal_cost" unless two_way

    loaded_cards = player_cards.loaded? ? player_cards : player_cards.to_a
    pitcher_cards = loaded_cards.select(&:is_pitcher)
    pitcher_and_fielder = pitcher_fielder_pair?(loaded_cards)

    # リリーフ契約: 疲労Pに「R」がついていないリリーフ選手 またはスラッシュ投手(is_dual_wielder=true)
    if pitcher_cards.any? { |c| (!c.is_relief_only && c.relief_stamina.present?) || c.is_dual_wielder }
      types << "relief_only_cost"
    end

    # 二刀流: 投手カードと野手カード両方を持つ、またはハチナイ二刀流（片方カードのみでも可）、または自動で二刀流にする選手（cmd_3104）
    if pitcher_and_fielder || two_way || loaded_cards.any? { |c| auto_two_way_contract?(c) }
      types << "two_way_cost"
    end

    # 投手専念/野手専念: 二刀流条件 + 特定東方選手
    if pitcher_and_fielder || two_way || SPECIAL_PITCHER_FIELDER_PLAYER_IDS.include?(id)
      types << "pitcher_only_cost"
      types << "fielder_only_cost"
    end

    types
  end

  # 2027 の時点で自動で二刀流契約にする選手（ルール 6.02。天弓 千亦・涼宮 ハルヒ）。character_key（空白と末尾の括弧を除いた名前）で引く
  AUTO_TWO_WAY_CHARACTER_KEYS = %w[天弓千亦 涼宮ハルヒ].freeze

  # 通常契約を契約として選べない時点（RuleSet#normal_contract が false）の、選べる契約（契約の切り替えの設計 §6.2）。
  # card: 登録しているカード（無ければ nil＝選手の持つカード全体で見る）。時点に依らない選べる契約は available_cost_types のまま
  def available_cost_types_at(rule_set, card = nil)
    types = available_cost_types
    # 自動二刀流だけを理由に足した二刀流は、通常契約を選べる時点では出さない（cmd_3104）
    return auto_two_way_only? ? types - %w[two_way_cost] : types if rule_set.normal_contract
    return %w[two_way_cost] if auto_two_way_contract?(card)

    types -= %w[normal_cost] if two_way_contract_required?(card)
    types
  end

  # 通常契約を選べない時点に、保存された契約が選べるものか。選べないと言うのは次の 2 つだけ（それ以外は今までどおり検査しない）。
  #   - 自動で二刀流にする選手の、二刀流以外の契約
  #   - 東方などの投手・野手の 2 枚持ち（two_way_contract_required?）の通常契約
  def contract_selectable_at?(rule_set, cost_type, card = nil)
    return true if rule_set.normal_contract
    return cost_type == "two_way_cost" if auto_two_way_contract?(card)
    return cost_type != "normal_cost" if two_way_contract_required?(card)

    true
  end

  # ルール 6.02: 千亦・ハルヒは二刀流契約のみ。PM のカードで登録している時は対象にしない（千亦は PM2026/2027 に 1 枚で二刀流の別カードがあり、
  # Player だけで決めると PM のカードの登録まで二刀流に固定される。PM のカードは他のカードと組にしない裁定 2026-11-14）
  def auto_two_way_contract?(card = nil)
    AUTO_TWO_WAY_CHARACTER_KEYS.include?(character_key) && !original_series_card_or_nil?(card)
  end

  # 2027 の時点で、通常契約が使えず投手・野手・二刀流から選ぶ選手。PM 以外のカードの投手と野手の組を持つ選手（ハチナイの二刀流選手は
  # 元から通常契約が無く、保存済みの通常を検査もしないので含めない。PM のカードで登録している時も含めない）
  def two_way_contract_required?(card = nil)
    return false if hachinai_two_way? || original_series_card_or_nil?(card)

    loaded_cards = player_cards.loaded? ? player_cards : player_cards.to_a
    non_pm = loaded_cards.reject { |c| original_series_card?(c) }
    non_pm.any?(&:is_pitcher) && non_pm.any? { |c| !c.is_pitcher }
  end

  # バリエーションカード個別のコスト種別判定
  def available_cost_types_for_card(card)
    types = []
    two_way = hachinai_two_way?
    # ハチナイ二刀流選手は「通常」コスト不可
    types << "normal_cost" unless two_way

    loaded_cards = player_cards.loaded? ? player_cards : player_cards.to_a

    # リリーフ契約: このカード固有の投手特性で判定
    if card.is_pitcher && ((!card.is_relief_only && card.relief_stamina.present?) || card.is_dual_wielder)
      types << "relief_only_cost"
    end

    # 二刀流/投手専念/野手専念: 選手全体で投手・野手カード両方を持つ、またはハチナイ二刀流（片方カードのみでも可）
    has_pitcher_and_fielder = pitcher_fielder_pair_for_card?(card, loaded_cards)

    if has_pitcher_and_fielder || two_way
      types << "two_way_cost"
    end

    if has_pitcher_and_fielder || two_way || SPECIAL_PITCHER_FIELDER_PLAYER_IDS.include?(id)
      types << "pitcher_only_cost"
      types << "fielder_only_cost"
    end

    types
  end

  # 引く行を 1 つに決めて（cost_row_for_lookup）、その行の中で種類の順に探す。行はカード別と基本を混ぜない（cmd_2039・cmd_3103）
  def cost_value_for_types(cost_types, cost_list, exact_player_card_id: nil)
    cost_list_id = extract_cost_list_id(cost_list)
    return 0 unless cost_list_id

    row = cost_row_for_lookup(cost_list_id, exact_player_card_id)
    return 0 unless row

    Array(cost_types).each do |cost_type|
      value = row.public_send(cost_type)
      return value if value.present?
    end

    0
  end

  # 指定した 1 種類のコストの値。見つからなければ nil（cost_value_for_types は見つからない時に 0 を返すので区別できない）。
  # 引く行は cost_value_for_types と同じ
  def cost_value_or_nil(cost_type, cost_list, exact_player_card_id: nil)
    cost_list_id = extract_cost_list_id(cost_list)
    return nil unless cost_list_id

    cost_row_for_lookup(cost_list_id, exact_player_card_id)&.public_send(cost_type)
  end

  # フィールドコスト用の役割と値（Y27-INV13）。契約（selected_cost_type）を見ずに、カードとコスト表だけで決める。
  # fielder_only_cost が引ければ fielder でその値。引けずに主な位置が投手なら pitcher（値は nil）。
  # それ以外（カードが無い時を含む）は fielder で normal_cost（引けなければ nil）
  def field_role_and_cost(card, cost_list)
    fielder_cost = cost_value_or_nil("fielder_only_cost", cost_list, exact_player_card_id: card&.id)
    return [ "fielder", fielder_cost ] if fielder_cost
    return [ "pitcher", nil ] if card&.primary_position_pitcher?

    [ "fielder", cost_value_or_nil("normal_cost", cost_list, exact_player_card_id: card&.id) ]
  end

  # そのカード専用の値を持つ行があるか（値が全部空の行は、無いのと同じ）
  def card_cost_row?(cost_list, player_card_id)
    card_cost_row(extract_cost_list_id(cost_list), player_card_id).present?
  end

  def cost_value_for_card(card, cost_list)
    cost_types =
      if card.is_relief_only
        %w[relief_only_cost pitcher_only_cost two_way_cost fielder_only_cost normal_cost]
      elsif card.can_pitch?
        %w[pitcher_only_cost two_way_cost fielder_only_cost normal_cost]
      else
        %w[fielder_only_cost two_way_cost pitcher_only_cost normal_cost]
      end

    cost_value_for_types(cost_types, cost_list, exact_player_card_id: card.id)
  end

  def cost_lookup_players
    [ self, fallback_hachinai_player ].compact.uniq(&:id)
  end

  # ハチナイ二刀流選手判定: ハチナイ6.1カードセット保有 かつ 背番号39以下（片方カードのみでも二刀流扱い）
  # ハチナイ背番号40以上は投手+野手両方のカードを保有している場合のみ二刀流
  # このルールはハチナイ固有。他作品チーム（東方等）には適用しない。
  def hachinai_two_way?
    direct_hachinai_two_way? || fallback_hachinai_player&.direct_hachinai_two_way? || false
  end

  def direct_hachinai_two_way?
    return false unless has_hachinai61_card?

    if number.present? && number.to_i <= 39
      true
    else
      loaded = player_cards.loaded? ? player_cards : player_cards.to_a
      loaded.any?(&:is_pitcher) && loaded.any? { |c| !c.is_pitcher }
    end
  end

  def has_hachinai61_card?
    loaded_cards = player_cards.loaded? ? player_cards : player_cards.includes(:card_set).to_a
    loaded_cards.any? { |card| card.card_set&.set_type == HACHINAI61_SET_TYPE }
  end

  private

  def cost_row_for(cost_player, card)
    {
      cost_id: cost_player.cost_id,
      cost_name: cost_player.cost.name,
      is_current: cost_player.cost.end_date.nil?,
      player_card_id: cost_player.player_card_id,
      card_set_name: card&.card_set&.name,
      version_label: card&.version_label,
      normal_cost: cost_player.normal_cost,
      pitcher_only_cost: cost_player.pitcher_only_cost,
      fielder_only_cost: cost_player.fielder_only_cost,
      relief_only_cost: cost_player.relief_only_cost,
      two_way_cost: cost_player.two_way_cost
    }
  end

  def assign_character_key
    self.character_key = self.class.character_key_for(name)
  end

  # 二刀流の条件（Player 単位）。ハチナイ二刀流とは別に、次のどちらか。
  #   1. PM（オリジナル）以外のカードの中で、投手カードと野手カードの組が成り立つ（年度版・ハチナイ・球詠の従来の規則）
  #   2. PM のカード 1 枚が二刀流カード（PlayerCard#two_way_card?。野手カードに投球表がある）
  # PM のカードは他のどのカードとも組にしない（Operator 裁定 2026-11-14）。PM はチームごとの起用法で作られ、版を重ねるたびに全く別のカードに
  # 変わるうえ、エイプリル・完走カードも年度版とは別のカードのため。你 藍翠（PM2026 野手・PM2027 投手）・八雲 紫（年度版の投手と PM2027 エイプリルの野手）は二刀流ではない。
  def pitcher_fielder_pair?(cards)
    non_pm = cards.reject { |c| original_series_card?(c) }
    non_pm.any?(&:is_pitcher) && non_pm.any? { |c| !c.is_pitcher } ||
      cards.any? { |c| original_series_card?(c) && c.two_way_card? }
  end

  # 1 枚のカードが二刀流のコスト種別を取れるか（カード単位）。PM のカードは自分自身だけで決まり、PM 以外のカードは PM 以外のカードの組で決まる
  def pitcher_fielder_pair_for_card?(card, cards)
    return card.two_way_card? if original_series_card?(card)

    non_pm = cards.reject { |c| original_series_card?(c) }
    non_pm.any?(&:is_pitcher) && non_pm.any? { |c| !c.is_pitcher }
  end

  def original_series_card?(card)
    card.card_set&.effective_series == CardSet::ORIGINAL_SERIES
  end

  def original_series_card_or_nil?(card)
    card.present? && original_series_card?(card)
  end

  # 二刀流の条件（投手と野手の組・ハチナイ二刀流）を満たさず、自動二刀流の指定だけで二刀流を持つ選手
  def auto_two_way_only?
    loaded_cards = player_cards.loaded? ? player_cards : player_cards.to_a
    !hachinai_two_way? && !pitcher_fielder_pair?(loaded_cards) && loaded_cards.any? { |c| auto_two_way_contract?(c) }
  end

  # コストを引く行: 値を持つカード別の行があればそれ、無ければ選手の基本の行
  def cost_row_for_lookup(cost_list_id, player_card_id)
    card_cost_row(cost_list_id, player_card_id) ||
      lookup_cost_players.find { |cp| cp.cost_id == cost_list_id && cp.player_card_id.nil? }
  end

  def card_cost_row(cost_list_id, player_card_id)
    return nil if player_card_id.nil?

    row = lookup_cost_players.find { |cp| cp.cost_id == cost_list_id && cp.player_card_id == player_card_id }
    row if row && CostPlayer::VALUE_COLUMNS.any? { |column| row.public_send(column).present? }
  end

  def lookup_cost_players
    @lookup_cost_players ||= cost_lookup_players.flat_map do |candidate|
      candidate.cost_players.loaded? ? candidate.cost_players : candidate.cost_players.to_a
    end
  end

  def fallback_hachinai_player
    return @fallback_hachinai_player if defined?(@fallback_hachinai_player)

    name = fallback_lookup_name
    remember_fallback_hachinai_player(name && self.class.send(:hachinai_name_candidates, [ name ]).where.not(id: id).detect(&:has_hachinai61_card?))
  end

  # 同名のハチナイの選手を探す時の名前。探さない選手（ハチナイの本人・PM のカードの無い選手）は nil
  def fallback_lookup_name
    return nil if direct_hachinai_two_way? || !has_original_series_card?

    normalized_lookup_name.presence
  end

  def remember_fallback_hachinai_player(player)
    @fallback_hachinai_player = player
  end

  # PM（オリジナル）のカードセット（PM2026・PM2027・…）のカードを持つか。set_type の文字列でなく series（original）で見る
  def has_original_series_card?
    loaded_cards = player_cards.loaded? ? player_cards : player_cards.includes(:card_set).to_a
    loaded_cards.any? { |card| card.card_set&.effective_series == CardSet::ORIGINAL_SERIES }
  end

  def normalized_lookup_name
    @normalized_lookup_name ||= name.to_s.sub(NAME_SUFFIX_PATTERN, "").gsub(/[[:space:]　]+/, "")
  end

  def extract_cost_list_id(cost_list)
    return cost_list.id if cost_list.respond_to?(:id)
    return cost_list if cost_list.is_a?(Integer)

    nil
  end
end
