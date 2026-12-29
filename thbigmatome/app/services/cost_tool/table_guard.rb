module CostTool
  # 書き出しが許した表の外を読んでいないかを調べる（context/thbig-team-builder-design.md §4.5 の 3）。
  #
  # SQL の文字は読まない。PostgreSQL は読んだ表・view・シーケンスのロックをトランザクションの終わりまで持つので、
  # pg_locks を読めば、大文字・U&"..."・schema 付き・問い合わせの名前に関係なく、触った物が分かる。
  # そのため呼ぶ側は、書き出しだけのトランザクションで使う（ほかの処理が持ったロックがあれば、失敗に倒れる）。
  #
  # ロックでは分からない物は、実行の通知で止める: ロックを手放す巻き戻しと終了、別の接続、SQL を使わないはずの区間の SQL。
  class TableGuard
    CARD_TABLES = %w[
      player_cards card_sets players costs cost_players
      player_card_defenses player_card_traits player_card_abilities
      trait_definitions trait_conditions ability_definitions
    ].freeze
    # カードの画像の添付。行は絞れないので、画像を読み込む段より前は読んだだけで違反にする（Exporter が段を分ける）
    IMAGE_TABLES = %w[active_storage_attachments active_storage_blobs].freeze

    LOCKED_RELATIONS_SQL = <<~SQL.freeze
      SELECT DISTINCT CASE WHEN n.nspname = 'public' THEN c.relname ELSE n.nspname || '.' || c.relname END
      FROM pg_locks l
      JOIN pg_class c ON c.oid = l.relation
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation'
        AND c.relkind IN ('r', 'p', 'v', 'm', 'f', 'S')
        AND n.nspname NOT IN ('pg_catalog', 'information_schema', 'pg_toast')
      ORDER BY 1
    SQL

    attr_reader :violations

    def initialize(connection = ActiveRecord::Base.connection)
      @connection = connection
      @violations = []
      @sql_forbidden = false
    end

    def watch
      thread = Thread.current
      callback = lambda do |_name, _start, _finish, _id, payload|
        inspect_sql(payload) if Thread.current == thread
      end
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
    end

    # ここまでに読んだ物が allowed の中かを調べる
    def check_locks(allowed)
      outside = @connection.select_values(LOCKED_RELATIONS_SQL) - allowed
      add("読んではいけない表を読んだ: #{outside.join(', ')}") if outside.any?
    end

    def forbid_sql
      @sql_forbidden = true
      yield
    ensure
      @sql_forbidden = false
    end

    private

    def inspect_sql(payload)
      add("画像の変換の間に SQL を実行した") if @sql_forbidden
      add("読み取りの跡が消える巻き戻しかトランザクションの終了があった") if payload[:sql].match?(/\A\s*(ROLLBACK|COMMIT|ABORT|END)\b/i)
      add("別の接続で SQL を実行した") if payload[:connection] && !payload[:connection].equal?(@connection)
    end

    def add(message)
      @violations << message unless @violations.include?(message)
    end
  end
end
