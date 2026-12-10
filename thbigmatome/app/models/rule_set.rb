# ルールの年ごとの値（config/rule_sets.yml）を持つ値オブジェクト。DB を持たない（cmd_2000 / Y27-E02）。
# 年と挙動の対応はこの表にだけ書き、呼び出し側は年を比べずにこの値を見る。
class RuleSet
  CONFIG_PATH = Rails.root.join("config/rule_sets.yml")

  attr_reader :year, :dh_always, :field_cost_limit, :opener_surcharge, :normal_contract

  def initialize(year:, dh_always:, field_cost_limit:, opener_surcharge:, normal_contract:)
    @year = year
    @dh_always = dh_always
    @field_cost_limit = field_cost_limit
    @opener_surcharge = opener_surcharge
    # 通常契約を契約として選べるか。2027 は false（4.01 に通常の名は無い。契約切り替えの設計 §6.1）
    @normal_contract = normal_contract
    freeze
  end

  class << self
    # year が nil なら legacy。表に無い年は ArgumentError
    def for_year(year)
      return table.fetch(nil) if year.nil?

      table.fetch(Integer(year)) { raise ArgumentError, "unknown rules year: #{year.inspect}" }
    end

    # legacy を除いた年のキーの一覧
    def years
      table.keys.compact.sort
    end

    # 最大の年の値
    def latest
      table.fetch(years.max)
    end

    private

    def table
      @table ||= YAML.safe_load_file(CONFIG_PATH).to_h do |key, values|
        year = key.to_s == "legacy" ? nil : Integer(key)
        [ year, new(year: year, **values.symbolize_keys) ]
      end.freeze
    end
  end
end
