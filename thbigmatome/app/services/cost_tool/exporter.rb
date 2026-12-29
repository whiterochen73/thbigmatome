require "csv"

module CostTool
  # コスト検索・チーム編成ツールへ渡すカードとコストの書き出し（context/thbig-team-builder-design.md §3・§4）。
  # 項目は 1 つずつ名前を書いて取り出し、読み取り専用のトランザクションの中で、許した表だけを読む。
  # 途中で 1 つでも失敗があれば何も書かない。meta.json は最後に書く（これが無いフォルダーは失敗したもの）。
  class Exporter
    FORMAT = 1
    RULES_YEAR = 2027
    COMPETITION = "pennant".freeze
    SERIES_ORDER = %w[touhou hachinai original tamayomi].freeze
    CONTRACT_KEYS = { two_way: "two", pitcher: "pit", fielder: "fld", relief: "rel" }.freeze
    CONTRACT_ORDER = %w[two pit fld rel opn].freeze
    POSITION_ORDER = %w[P C 1B 2B 3B SS OF LF CF RF LR CR LC].freeze
    HANDS = { "right_throw" => "right", "left_throw" => "left", "right_bat" => "right", "left_bat" => "left", "switch_hitter" => "switch" }.freeze
    # 長辺を 800px に収める（設計の見本を作った変換と同じ）。IMAGE_SPEC は画像の名前に混ぜる変換の設定
    IMAGE_SIZE = 800
    IMAGE_QUALITY = 50
    IMAGE_SPEC = "webp-w800-q50".freeze
    IMAGE_MODES = %w[new none].freeze
    DEFAULT_CSV = "db/import/player_cards.csv".freeze

    def initialize(out_dir:, version:, images: nil, have_path: nil, csv_path: nil, out: $stdout)
      @out_dir = out_dir.to_s
      @version = version.to_s
      @images = images.presence || "new"
      @have_path = have_path.presence
      @csv_path = csv_path || Rails.root.join(DEFAULT_CSV)
      @out = out
      @errors = []
    end

    # 成功なら true。失敗なら理由を全部 "EXPORT NG: " の行で出して false
    def run
      check_arguments
      return report_failure if @errors.any?

      Dir.mktmpdir("cost-tool-export") do |work|
        data = collect(work)
        next report_failure if @errors.any?

        write(data, work)
        @out.puts "EXPORT OK entries=#{data[:entries].size} cards=#{data[:card_count]} new_images=#{data[:new_images].size} no_cost=#{no_cost_count(data)}"
        true
      end
    rescue StandardError => e
      @errors << "#{e.class}: #{e.message.lines.first.to_s.strip}"
      report_failure
    end

    private

    def report_failure
      @errors.uniq.each { |m| @out.puts "EXPORT NG: #{m}" }
      false
    end

    def check_arguments
      if @out_dir.empty?
        @errors << "COST_TOOL_OUT（書き出し先）が無い"
      elsif File.exist?(@out_dir) && !(File.directory?(@out_dir) && Dir.empty?(@out_dir))
        @errors << "書き出し先が空でない: #{@out_dir}"
      end
      @errors << "DUGOUT_VERSION が無い" if @version.empty?
      @errors << "COST_TOOL_IMAGES は new か none: #{@images}" unless IMAGE_MODES.include?(@images)
      @errors << "COST_TOOL_HAVE のファイルが無い: #{@have_path}" if @have_path && !File.file?(@have_path)
    end

    # DB と画像を読む段。読み取り専用のトランザクションで動かし、最後は必ず巻き戻す
    def collect(work)
      data = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        connection = ActiveRecord::Base.connection
        connection.execute("SET TRANSACTION READ ONLY")
        guard = TableGuard.new(connection)
        begin
          guard.watch do
            data = build
            # 画像の添付を読むのは attach_images だけ。それより前に添付の表を読んでいたら違反
            guard.check_locks(TableGuard::CARD_TABLES)
            attach_images(data)
            guard.check_locks(TableGuard::CARD_TABLES + TableGuard::IMAGE_TABLES)
            data[:new_images] = @errors.empty? && guard.violations.empty? ? guard.forbid_sql { convert_images(data[:images], work) } : []
          end
        rescue ActiveRecord::StatementInvalid => e
          @errors << "DB の読み取りに失敗した: #{e.message.lines.first.to_s.strip}"
        end
        @errors.concat(guard.violations)
        raise ActiveRecord::Rollback
      end
      data
    end

    # ---- 組み立て ----

    def build
      @rule_set = RuleSet.for_year(RULES_YEAR)
      @cost = select_cost
      @printed = CSV.read(@csv_path, headers: true, encoding: "bom|utf-8").to_h { |r| [ r["card_seq"].to_s, [ r["number"], r["name"] ] ] }

      cards = @cards = load_cards
      # 空のデータを公開しない（人はカードから作るので、カードが 0 件なら人も 0 件）
      @errors << "書き出すカードが 0 件" if cards.empty?
      cards.each { |card| check_card(card) }
      entries = []
      costs = {}
      group(cards).each do |members|
        entry = build_entry(members)
        entries << entry
        costs[entry[:id]] = build_cost(members) if @cost
      end
      entries.sort_by! { |e| e[:id].to_i }
      # 全員コスト無しのデータを公開しない（版に行が無い・値が空）
      @errors << "コスト表 #{@cost.name} から引けるコストが 1 人分も無い" if @cost && costs.any? && costs.values.all? { |c| c[:contracts].empty? }

      { entries: entries, costs: entries.to_h { |e| [ e[:id], costs[e[:id]] ] }, sets: build_sets(cards), card_count: cards.size }
    end

    # コスト表の版は Dugout と同じ引き方で選ぶ（印が 1 つも無ければ開始日が最新の版。cmd_3107）。前の年の版で代用はしない。
    # 使えなければ理由を足して nil
    def select_cost
      cost = CostVersionResolver.new.for_rules_year(RULES_YEAR)
      return cost if CostRulesYearStamp.started_from_default?(cost)

      chosen = cost ? "（選んだ版 #{CostRulesYearStamp.describe_version(cost)}）" : ""
      @errors << "#{RULES_YEAR} のコスト表（開始日が #{CostRulesYearStamp::DEFAULT_FROM} 以後の版）が無い#{chosen}"
      nil
    end

    def load_cards
      PlayerCard.registrable
                .includes(:card_set,
                          { player_card_defenses: :condition },
                          { player_card_traits: [ :trait_definition, :condition ] },
                          { player_card_abilities: [ :ability_definition, :condition ] },
                          { player: [ :cost_players, { player_cards: [ :card_set, :player_card_defenses ] } ] })
                .order(:card_seq, :id)
                .to_a
    end

    def original?(card) = card.card_set.effective_series == CardSet::ORIGINAL_SERIES

    def label(card) = "card_seq=#{card.card_seq.inspect} #{clean(card.player.name)}"

    def check_card(card)
      @errors << "CSV に行が無い: #{label(card)}" unless card.card_seq && @printed.key?(card.card_seq.to_s)
      @errors << "区分（original_kind）が無いか不正: #{label(card)}" if original?(card) && !PlayerCard::ORIGINAL_KINDS.include?(card.original_kind)
    end

    # PM のカードは 1 枚で 1 人。ほかはカードセット・選手・版が同じ投手カードと野手カードを 1 人にまとめる。並びは投手、野手
    def group(cards)
      groups = cards.group_by { |c| original?(c) ? c.id : [ c.card_set_id, c.player_id, c.variant.to_s ] }.values
      groups.map do |members|
        sorted = members.sort_by { |c| [ c.is_pitcher ? 0 : 1, c.card_seq.to_i ] }
        @errors << "1 人にまとまるカードが 3 枚以上ある: #{sorted.map { |c| label(c) }.join(' / ')}" if sorted.size > 2
        sorted
      end
    end

    def build_entry(members)
      head = members.first
      _, printed_name = @printed[head.card_seq.to_s]
      variant = clean(head.variant)
      name = clean(printed_name)
      @errors << "CSV の名前が無い: #{label(head)}" if name.nil? && @printed.key?(head.card_seq.to_s)
      { id: head.card_seq.to_s, name: strip_variant_suffix(name, variant), variant: variant,
        set: set_key(head.card_set), pool: original?(head) ? head.original_kind : head.card_set.effective_series,
        character: nfkc_key(head.player.character_key.presence || Player.character_key_for(head.player.name)),
        cards: members.map { |c| build_card(c) } }
    end

    def build_card(card)
      number, = @printed[card.card_seq.to_s]
      throws, bats = card.handedness.to_s.split("/")
      { seq: card.card_seq, kind: card.is_pitcher ? "pitcher" : "fielder", number: number.presence,
        throws: HANDS[throws], bats: HANDS[bats], speed: card.speed, bunt: card.bunt,
        steal: card.steal_start && [ card.steal_start, card.steal_end ], injury: card.injury_rate,
        starterStamina: card.starter_stamina, reliefStamina: card.relief_stamina, reliefOnly: card.is_relief_only == true,
        defenses: build_defenses(card),
        traits: build_skills(card.player_card_traits, :trait_definition),
        abilities: build_skills(card.player_card_abilities, :ability_definition),
        uniqueTraits: card.unique_traits.presence&.gsub("\r\n", "\n"),
        injuryTraits: build_injury_traits(card),
        image: nil }
    end

    def build_defenses(card)
      rows = card.player_card_defenses.map do |d|
        @errors << "守備位置が不正: #{label(card)} #{d.position}" unless POSITION_ORDER.include?(d.position)
        { position: d.position, range: d.range_value, error: d.error_rank.presence, throwing: d.throwing.presence, condition: clean(d.condition&.name) }
      end
      rows.sort_by { |d| [ POSITION_ORDER.index(d[:position]).to_i, d[:condition].to_s ] }
    end

    def build_skills(rows, definition)
      rows.sort_by { |r| [ r.sort_order.to_i, r.id ] }.map do |r|
        { name: clean(r.public_send(definition).name), condition: clean(r.condition&.name), role: r.role.presence }
      end
    end

    def build_injury_traits(card)
      list = card.injury_traits || []
      unless list.is_a?(Array) && list.all? { |t| valid_injury_trait?(t) }
        @errors << "けがの特徴の形が不正: #{label(card)}"
        return []
      end

      list.map { |t| { type: t["type"], days: t["days"], exemptions: t["exemptions"], repeating: t["repeating"] } }
    end

    def valid_injury_trait?(trait)
      trait.is_a?(Hash) && trait["type"].is_a?(String) && [ NilClass, Integer ].include?(trait["days"].class) &&
        trait["exemptions"].is_a?(Integer) && [ true, false ].include?(trait["repeating"])
    end

    # ---- コスト ----

    def build_cost(members)
      contracts = members.map { |c| contracts_for(c) }
      if contracts.uniq.size > 1
        @errors << "2 枚組の契約が違う: #{members.map { |c| label(c) }.join(' / ')} #{contracts.map(&:to_json).join(' / ')}"
      end
      { contracts: contracts.first, fieldCost: field_cost(members.last) }
    end

    # 値を引いた行にあって選べる契約が候補。候補が無く「通常」の値があればそれ。値と呼び名は、保存しない所属で Dugout の計算を呼ぶ
    def contracts_for(card)
      player = card.player
      has_value = ->(type) { player.cost_value_or_nil(type, @cost, exact_player_card_id: card.id).present? }
      available = player.available_cost_types_at(@rule_set, card)
      types = CostPlayer::VALUE_COLUMNS.map(&:to_s).select { |t| available.include?(t) && has_value.call(t) }
      types = [ "normal_cost" ] if types.empty? && has_value.call("normal_cost")

      values = types.each_with_object({}) do |type, found|
        probe = TeamMembership.new(player: player, player_card: card, selected_cost_type: type)
        value = probe.selected_cost_value(@cost)
        found[CONTRACT_KEYS.fetch(probe.contract_kind(@rule_set))] = value if value.positive?
      end
      # オープナー可の投手。定義の有無は見ず、カードに能力がある時だけ。値は中継ぎ、無ければ投手と同じ（+1 はしない）
      if card.is_pitcher && card.opener_capable?(true)
        base = values["rel"] || values["pit"]
        values["opn"] = base if base
      end
      CONTRACT_ORDER.filter_map { |k| [ k, values[k] ] if values[k] }.to_h
    end

    def field_cost(card)
      role, value = card.player.field_role_and_cost(card, @cost)
      role == "pitcher" ? 1 : value
    end

    # ---- 共通の値 ----

    def build_sets(cards)
      cards.map(&:card_set).uniq
           .sort_by { |s| [ SERIES_ORDER.index(s.effective_series) || SERIES_ORDER.size, s.year, s.name ] }
           .map { |s| { key: set_key(s), name: s.name, series: s.effective_series } }
    end

    def set_key(card_set)
      key, = CardSet::IMPORT_DEFINITIONS.find { |_k, d| d[:name] == card_set.name }
      @errors << "card_set_definitions.yml に無いカードセット: #{card_set.name}" unless key
      key
    end

    def clean(text) = text.to_s.gsub(/[\p{Cf}\p{Cc}]/, "").strip.presence

    def nfkc_key(text) = text.to_s.unicode_normalize(:nfkc).gsub(/[\s\p{Cf}\p{Cc}]/, "")

    def strip_variant_suffix(name, variant)
      match = name && variant && name.match(/\A(.*?)\s*[（(]([^()（）]+)[）)]\z/)
      match && nfkc_key(match[2]) == nfkc_key(variant) ? match[1] : name
    end

    # ---- 画像 ----

    # カードの画像の添付を読み、出力の画像の名前を入れる。添付は PlayerCard の card_image の関連からだけ引く
    def attach_images(data)
      ActiveRecord::Associations::Preloader.new(records: @cards, associations: { card_image_attachment: :blob }).call
      entries = data[:entries].flat_map { |e| e[:cards] }.index_by { |c| c[:seq] }
      data[:images] = {}
      @cards.each do |card|
        blob = card.card_image_attachment&.blob
        next @errors << "画像が無い: #{label(card)}" unless blob

        name = "#{card.card_seq}-#{Digest::SHA256.hexdigest("#{blob.checksum}|#{IMAGE_SPEC}")[0, 12]}.webp"
        data[:images][name] = [ card.card_seq, blob ]
        entries.fetch(card.card_seq)[:image] = name
      end
    end

    def convert_images(images, work)
      return [] if @images == "none"

      have = @have_path ? File.readlines(@have_path, chomp: true).map(&:strip).to_set : Set.new
      images.reject { |name, _| have.include?(name) }.filter_map do |name, (seq, blob)|
        blob.open do |file|
          Vips::Image.thumbnail(file.path, IMAGE_SIZE).webpsave(File.join(work, name), Q: IMAGE_QUALITY)
        end
        name
      rescue StandardError => e
        @errors << "画像を変換できない: card_seq=#{seq} (#{e.class})"
        nil
      end
    end

    # ---- 書く ----

    def write(data, work)
      FileUtils.mkdir_p([ File.join(@out_dir, "costs"), File.join(@out_dir, "img") ])
      data[:new_images].each { |name| FileUtils.mv(File.join(work, name), File.join(@out_dir, "img", name)) }

      files = {
        "cards.json" => json(format: FORMAT, sets: data[:sets], entries: data[:entries]),
        "costs/#{COMPETITION}.json" => json(format: FORMAT, competition: COMPETITION, costName: @cost.name, rulesYear: RULES_YEAR, entries: data[:costs])
      }
      files.each { |path, body| File.write(File.join(@out_dir, path), body) }
      write_at_once(File.join(@out_dir, "meta.json"), json(meta(data, files)))
    end

    # 書き終えてから名前を付ける。途中で失敗しても meta.json は作られない
    def write_at_once(path, body)
      temporary = "#{path}.tmp"
      File.write(temporary, body)
      File.rename(temporary, path)
    ensure
      FileUtils.rm_f(temporary)
    end

    def no_cost_count(data) = data[:costs].values.count { |c| c && c[:contracts].empty? }

    def meta(data, files)
      config = Team::COST_LIMIT_CONFIG
      { format: FORMAT, exportedAt: Time.current.in_time_zone("Asia/Tokyo").iso8601, dugoutVersion: @version,
        counts: { entries: data[:entries].size, cards: data[:card_count], images: data[:images].size,
                  noCost: no_cost_count(data) },
        limits: { totalCap: config["team_total_max_cost"],
                  firstCaps: config["first_squad_tiers"].map { |t| [ t["min_players"], t["max_cost"] ] },
                  firstMin: config["first_squad_minimum_players"], firstMax: RosterConstraintChecker::FIRST_SQUAD_MAX,
                  outsideMax: Team::OUTSIDE_WORLD_LIMIT, fieldCap: @rule_set.field_cost_limit },
        sha256: files.transform_values { |body| Digest::SHA256.hexdigest(body) } }
    end

    def json(object) = "#{JSON.pretty_generate(object)}\n"
  end
end
