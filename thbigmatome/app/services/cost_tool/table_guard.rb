module CostTool
  # 書き出しの間に実行した SQL を記録し、許した表の外を読んでいないかを調べる（context/thbig-team-builder-design.md §4.5 の 3）。
  # SQL の文の中に出る表の名前を全部拾う。取りこぼすより余計に止める側に倒し、表の名前が 1 つも無い文も違反にする。
  class TableGuard
    ALLOWED_TABLES = %w[
      player_cards card_sets players costs cost_players
      player_card_defenses player_card_traits player_card_abilities
      trait_definitions trait_conditions ability_definitions
      active_storage_attachments active_storage_blobs
    ].freeze

    attr_reader :violations

    def initialize(connection = ActiveRecord::Base.connection)
      # 表の一覧は記録を始める前に取る（列の定義だけを調べる問い合わせは対象外）
      @tables = connection.data_sources
      @violations = []
    end

    def watch
      thread = Thread.current
      callback = lambda do |_name, _start, _finish, _id, payload|
        inspect_sql(payload) if Thread.current == thread
      end
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
    end

    private

    def inspect_sql(payload)
      return if %w[SCHEMA TRANSACTION].include?(payload[:name])

      sql = payload[:sql]
      used = @tables.select { |t| sql.match?(/(?<![A-Za-z0-9_])#{Regexp.escape(t)}(?![A-Za-z0-9_])/) }
      return add("表の分からない SQL を実行した: #{sql[0, 80]}") if used.empty?

      outside = used - ALLOWED_TABLES
      add("読んではいけない表を読んだ: #{outside.join(', ')}") if outside.any?
      add("カードの画像でない添付を読んだ") if used.include?("active_storage_attachments") && !card_image_query?(payload)
    end

    def card_image_query?(payload)
      binds = payload[:type_casted_binds]
      binds = binds.call if binds.respond_to?(:call)
      text = "#{payload[:sql]} #{Array(binds).join(' ')}"
      text.include?("PlayerCard") && text.include?("card_image")
    end

    def add(message)
      @violations << message unless @violations.include?(message)
    end
  end
end
