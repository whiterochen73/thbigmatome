# 試合日で選べる球場（config/game_stadiums.yml の 17 件）を持つ値オブジェクト。DB を持たない（cmd_2006）。
# 既存の ActiveRecord モデル Stadium（使っていない stadiums テーブル）とは別物。season_schedules.stadium_code にはこの code を入れる。
class GameStadium
  CONFIG_PATH = Rails.root.join("config/game_stadiums.yml")
  LOCAL_CODE = "local".freeze
  KINDS = %w[home sub_home gensokyo local].freeze

  # lookup の結果。stadium: GameStadium、local_name: 地方球場の名前（無ければ nil）、inferred: 都市名などからの推定か
  Lookup = Struct.new(:stadium, :local_name, :inferred, keyword_init: true)

  attr_reader :code, :name, :kind, :club, :aliases, :inferred_aliases, :local_names

  def initialize(code:, name:, kind:, club: nil, aliases: [], inferred_aliases: [], local_names: [])
    raise ArgumentError, "unknown kind: #{kind.inspect}" unless KINDS.include?(kind)

    @code = code
    @name = name
    @kind = kind
    @club = club
    @aliases = aliases.freeze
    @inferred_aliases = inferred_aliases.freeze
    @local_names = local_names.freeze
    freeze
  end

  def local?
    code == LOCAL_CODE
  end

  # 選択欄の 1 件（GET /game/:id の stadium_choices）
  def as_choice
    { code: code, name: name, kind: kind }
  end

  class << self
    # yml の並び順
    def all
      table.values
    end

    def codes
      table.keys
    end

    # 無ければ nil
    def find(code)
      table[code.to_s]
    end

    def choices
      all.map(&:as_choice)
    end

    # 照合用に整える: 全角半角をそろえ（NFKC）、空白を落とし、英字は小文字にする
    def squash(text)
      text.to_s.unicode_normalize(:nfkc).gsub(/[[:space:]]+/, "").downcase
    end

    # 既存の自由記述の文字列（またはマクロが出した名前）を球場に引く。引けなければ nil（未知の値を地方球場にしない）。
    #   - 「地方球場（長崎）」「地方（保土ヶ谷）」は地方球場で、括弧の中が地方球場名
    #   - 名前・略称・球団名、都市名（inferred_aliases）、名前だけで書いた地方球場（local_names）
    #   - 末尾の括弧（日付の付記・補足）は、そのままで引けなかった時に落として引き直す
    def lookup(text)
      normalized = text.to_s.unicode_normalize(:nfkc).gsub(/[[:space:]]+/, " ").strip
      return nil if normalized.empty?

      if (m = normalized.match(/\A(?:地方球場|地方)\s*\((.*)\)\z/))
        name = m[1].strip
        name = nil if name.match?(/\A(?:天然|人工)芝\z/) # マクロの「地方球場(天然芝)」の芝の種別は名前ではない
        return Lookup.new(stadium: find(LOCAL_CODE), local_name: name.presence, inferred: false)
      end

      key = squash(normalized)
      loop do
        return index[key] if index.key?(key)

        stripped = key.sub(/\([^()]*\)\z/, "")
        return nil if stripped == key

        key = stripped
      end
    end

    private

    def table
      @table ||= YAML.safe_load_file(CONFIG_PATH).to_h do |code, values|
        v = values.symbolize_keys
        [ code, new(code: code, name: v.fetch(:name), kind: v.fetch(:kind), club: v[:club], aliases: v.fetch(:aliases, []),
                    inferred_aliases: v.fetch(:inferred_aliases, []), local_names: v.fetch(:local_names, [])) ]
      end.freeze
    end

    # squash した文字列 → Lookup。同じ文字列が 2 つの球場に付いたら読み込みで落とす（どちらに引くか決められないため）
    def index
      @index ||= begin
        entries = {}
        add = lambda do |text, lookup|
          key = squash(text)
          raise ArgumentError, "duplicate stadium alias: #{text.inspect}" if entries.key?(key)

          entries[key] = lookup
        end
        all.each do |s|
          if s.local?
            ([ s.name ] + s.aliases).each { |t| add.call(t, Lookup.new(stadium: s, local_name: nil, inferred: false)) }
            s.local_names.each { |t| add.call(t, Lookup.new(stadium: s, local_name: t, inferred: false)) }
          else
            ([ s.name ] + s.aliases).each { |t| add.call(t, Lookup.new(stadium: s, local_name: nil, inferred: false)) }
            s.inferred_aliases.each { |t| add.call(t, Lookup.new(stadium: s, local_name: nil, inferred: true)) }
          end
        end
        entries.freeze
      end
    end
  end
end
