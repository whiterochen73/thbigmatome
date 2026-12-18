class SeasonSchedule < ApplicationRecord
  belongs_to :season
  belongs_to :announced_starter, class_name: "TeamMembership", optional: true
  belongs_to :opponent_team, class_name: "Team", foreign_key: "opponent_team_id", optional: true
  belongs_to :winning_pitcher, class_name: "Player", optional: true
  belongs_to :losing_pitcher, class_name: "Player", optional: true
  belongs_to :save_pitcher, class_name: "Player", optional: true

  validates :home_away, inclusion: { in: [ "home", "visitor" ] }, allow_blank: true

  # 「試合日とみなす種別」の唯一の定義（cmd_1784 段4。設計書 §4.6）。1軍の最低人数の検査・試合数の換算・現在日の導出・点検・
  # 画面（GET /teams/:id/season の game_date_types）がすべてこれを使う。プレーオフ日も含む。
  # ノーゲームは種別ではなく真偽値 no_game で表す（種別 "no_game" は作れない。NO_GAME_DATE_TYPE）。
  GAME_DATE_TYPES = %w[game_day interleague_game_day playoff_day].freeze
  # 試合日のうちプレーオフ日（レギュラーの試合数と分けて数える。SeasonGameProgress）
  PLAYOFF_DATE_TYPE = "playoff_day".freeze
  # 廃止した種別（ノーゲームは真偽値 no_game に一本化した）。新規には作れない
  NO_GAME_DATE_TYPE = "no_game".freeze

  validate :date_type_is_not_no_game, if: :will_save_change_to_date_type?

  # ルールの年の印（cmd_2000 / Y27-E03）。null は 2026 までのルール（legacy）。書くのは seasons#create（日程マスタの値を写す）と、今のチームの現在日以降の行へ印を付ける rake contract:stamp_rules_year（cmd_2010。RulesYearStamp）
  validates :rules_year, inclusion: { in: ->(_) { RuleSet.years } }, allow_nil: true

  # DH を選べるかの基準日（dh-registration-design DH-R03）。この日以降は DH あり固定。境目はここの 1 か所だけ。
  # 日本時間の 2026-12-20 00:00 = 日付が 2026-12-20 以降（Operator 2026-12-18。ルールの切り替わりはコスト会議 12/19）（real_date は日付・登録時刻と今日は日本時間の日付へ直して比べる）
  DH_FIXED_FROM = Date.new(2026, 12, 20)
  DH_TIME_ZONE = "Asia/Tokyo".freeze

  # 結果が初めて入った保存の時刻を付ける（DH-R01）。検証に先立って付け、検証なしの保存でも付くよう before_save でも走らせる
  before_validation :stamp_result_registered_at
  before_save :stamp_result_registered_at
  validate :designated_hitter_not_off_when_fixed, if: :dh_state_changing?

  def rule_set
    RuleSet.for_year(rules_year)
  end

  # DH の選択可否の基準日。real_date があればその日付、無ければ結果の初回保存の日（日本時間）、それも無ければ今日（日本時間）
  def dh_reference_date
    real_date || dh_reference_date_without_real_date
  end

  # real_date を無いものとした基準日。画面が real_date を消した時の当て直しに使う（show が dh_selectable_without_real_date で返す）
  def dh_reference_date_without_real_date
    result_registered_at&.in_time_zone(DH_TIME_ZONE)&.to_date || Time.current.in_time_zone(DH_TIME_ZONE).to_date
  end

  def dh_selectable_without_real_date?
    dh_reference_date_without_real_date < DH_FIXED_FROM
  end

  # DH を選べるか（DH-R03）。選べない行は DH あり固定
  def dh_selectable?
    dh_reference_date < DH_FIXED_FROM
  end

  # 試合日（種別が GAME_DATE_TYPES）。登録・疲労・負傷の計算と 1軍最低人数の検査はノーゲームの日も対象（台帳 D-11）
  scope :game_days, -> { where(date_type: GAME_DATE_TYPES) }
  # 試合数に数える日 = 試合日のうちノーゲームでない日。ノーゲームの試合は数えず、振り替えた試合（予備日などを試合日にして入力した日）が
  # 1 試合として数えられる（Operator 2026-11-01）。試合番号・離脱の「N試合」・残り試合数がこれを使う
  scope :counted_games, -> { game_days.where(no_game: false) }

  # 開催球場（IRC のチャンネル）。stadium（ゲーム内の球場）とは別の列。
  VENUES = %w[ch1 ch2 ch3 ch4 ch5 tlb].freeze
  # 大まかな開始時刻は 30 分刻み（"00:00"〜"23:30"）
  REAL_START_TIME_FORMAT = /\A([01]\d|2[0-3]):(00|30)\z/

  # 画面の「未選択」は空文字で届くことがある。日付列が空文字を nil にするのと揃え、空文字・空白だけは nil として保存する
  normalizes :real_start_time, :venue, with: ->(value) { value.presence }

  validates :real_start_time, format: { with: REAL_START_TIME_FORMAT }, allow_nil: true
  validates :venue, inclusion: { in: VENUES }, allow_nil: true

  # ゲーム内の球場（cmd_2006）。選んだ球場のコードと、地方球場の時だけ名前。一覧は GameStadium（config/game_stadiums.yml）。
  # 自由記述の stadium は入力された元の記録として残し、画面からは書かない（permit しない）。空文字・空白だけは nil にする
  LOCAL_STADIUM_NAME_MAX = 50
  normalizes :stadium_code, with: ->(value) { value.presence }
  normalizes :local_stadium_name, with: ->(value) { value.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "").presence }

  validates :stadium_code, inclusion: { in: ->(_) { GameStadium.codes } }, allow_nil: true
  validates :local_stadium_name, length: { maximum: LOCAL_STADIUM_NAME_MAX }
  validate :local_stadium_name_only_for_local_stadium
  # 地方球場から別の球場へ替えた（または空にした）のに名前を一緒に直していない時は、残った名前を落とす
  before_validation :clear_local_stadium_name,
                    if: -> { will_save_change_to_stadium_code? && !will_save_change_to_local_stadium_name? && stadium_code != GameStadium::LOCAL_CODE }

  # 試合ログの原文（解析はしない。保存するだけ）。上限は 1MB。文字数ではなくバイト数で数える（日本語は 1 文字 3 バイト）。
  # 空文字は null に正規化する（空白だけのログは内容として残すので presence は使わない）
  GAME_LOG_MAX_BYTES = 1_048_576
  normalizes :game_log, with: ->(value) { value.empty? ? nil : value }
  validate :game_log_within_limit
  validate :game_log_without_nul

  # 得点が保存・変更されたら、その試合の自チーム先発の result_category を作り直す（E2）。
  # 区分は登板記録の保存時にだけ計算されていたため、得点を後から直しても長イニング敗戦・KO が残っていた。
  # 得点が消された（未入力に戻った）時は「負けではない」として作り直す。
  # ノーゲーム（no_game）が立った・外れた時も作り直す（立てば no_game、外せば得点から戻す。cmd_1775 第3段 E12）。
  # 作り直しが想定外のエラーで落ちても、得点の保存は取り消さない（pitcher_rebuild_error に残し、呼び出し側が警告にする）。
  before_save { @pitcher_rebuild_error = nil }
  after_save :rebuild_pitcher_result_categories,
             if: -> { saved_change_to_score? || saved_change_to_opponent_score? || saved_change_to_no_game? }

  # 直近の保存で、投手の判定の作り直しが失敗した時の例外。成功・未実行なら nil。
  attr_reader :pitcher_rebuild_error

  # チームの、ある日の日程の行（チームのシーズンの行。日付で絞る）。登板の紐づけ（PitcherGameState）と勝敗の判定が使う
  def self.of_team_on(team_id, date)
    joins(:season).where(seasons: { team_id: team_id }, date: date)
  end

  # この試合日の自チームの登板記録の件数（pitcher_game_states の行数）。シーズン画面が入力漏れの印に使う。
  # 一覧を返す側（SeasonDetailSerializer）が日付ごとの件数をまとめて入れる（行ごとの問い合わせを避ける）。
  # 入っていない時は、この試合日の分だけ問い合わせて求める。
  attr_writer :pitcher_appearance_count

  def pitcher_appearance_count
    @pitcher_appearance_count ||= PitcherGameState.on_day(team_id: season.team_id, date: date).count
  end

  def calculated_game_number
    game_number || season.season_schedules
      .counted_games
      .where("date < ?", date)
      .count + 1
  end

  # シーズン画面の勝敗の印。ノーゲームは勝ち・負け・引き分けにせず result "no_game" を返し、得点も出さない
  # （得点が入っていても成績ではない。台帳 D-11 再確認 2026-10-26）。得点が未入力でもノーゲームの印は返す。
  def game_result_hash
    return { opponent_short_name: opponent_team&.short_name, score: nil, result: "no_game" } if no_game
    return nil if score.blank? || opponent_score.blank?

    result = if score > opponent_score then "win"
    elsif score < opponent_score then "lose"
    else "draw"
    end

    {
      opponent_short_name: opponent_team&.short_name,
      score: "#{score} - #{opponent_score}",
      result: result
    }
  end

  private

  def result_entered?
    !score.nil? || !opponent_score.nil? || no_game == true
  end

  def stamp_result_registered_at
    self.result_registered_at ||= Time.current if result_entered?
  end

  # DH・基準日の元（real_date・結果の初回保存）が今回の保存で変わる時だけ検査する（既に false の行の無関係な保存は止めない）
  def dh_state_changing?
    will_save_change_to_designated_hitter_enabled? || will_save_change_to_real_date? || will_save_change_to_result_registered_at?
  end

  # 保存後に DH を選べない状態になる行で、DH が false の保存は断る（DH-R05）
  def designated_hitter_not_off_when_fixed
    return if no_game # 試合が無いので DH に意味が無い（NoGameDateNormalizer の save! を止めない。DH-R05）
    return unless designated_hitter_enabled == false && !dh_selectable?

    errors.add(:designated_hitter_enabled, "は、#{DH_FIXED_FROM.strftime("%Y-%m-%d")} 以降に登録された試合では false にできません（DH ありで固定です）")
  end

  # 地方球場名は、選んだ球場が地方球場の時だけ持てる
  def local_stadium_name_only_for_local_stadium
    return if local_stadium_name.nil? || stadium_code == GameStadium::LOCAL_CODE

    errors.add(:local_stadium_name, "は、球場に地方球場を選んだ時だけ入力できます")
  end

  def clear_local_stadium_name
    self.local_stadium_name = nil
  end

  # 種別の変更でだけ検査する（移行前に種別 no_game のまま残っている行の、ほかの列の保存は止めない）
  def date_type_is_not_no_game
    return unless date_type == NO_GAME_DATE_TYPE

    errors.add(:date_type, "に no_game は指定できません。ノーゲームは試合結果の「ノーゲーム」で表します（日付の種類は元の種類のままにします）")
  end

  # PostgreSQL の text 列は NUL 文字（\u0000）を保存できず、そのまま渡すと 500 になる。
  # ログは無加工で保存する方針なので NUL を取り除いて通さず、422 で断る（他の制御文字・タブは通す）。
  def game_log_without_nul
    return if game_log.nil? || !game_log.include?("\u0000")

    errors.add(:game_log, "に NUL 文字（\\u0000）は含められません。取り除いてから保存してください")
  end

  def game_log_within_limit
    return if game_log.nil? || game_log.bytesize <= GAME_LOG_MAX_BYTES

    errors.add(:game_log, "は #{GAME_LOG_MAX_BYTES} バイト（1MB）以下にしてください（現在 #{game_log.bytesize} バイト）")
  end

  # 作り直しは得点の保存と同じトランザクションの中で走る。落ちた時に得点ごと取り消さないよう、PitcherHistoryRebuild.guarded が
  # セーブポイントの中で走らせ、例外を握ってログに残す（pitcher_rebuild_error に持つ。作り直しは後で rake で再実行できる）。
  # 作り直す範囲はその試合日の先発と、その投手のそれ以降の先発。ただし得点未入力の先発は、その試合日の分だけ「負けではない」として
  # 作り直し、それ以降の得点未入力の先発（まだ得点を入れていない試合）の保存値は動かさない
  def rebuild_pitcher_result_categories
    outcome = PitcherHistoryRebuild.guarded(
      team_id: season.team_id, date: date,
      pitcher_ids: PitcherGameState.on_day(team_id: season.team_id, date: date).where(role: "starter").distinct.pluck(:pitcher_id),
      unscored: :skip, unscored_not_loss_on: date, recompute_no_game_on: saved_change_to_no_game? ? date : nil
    )
    @pitcher_rebuild_error = outcome.error
  end
end
