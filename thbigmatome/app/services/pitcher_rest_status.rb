# 投手休養（試合間）の判定表と離脱日数の計算。
# PitcherGameStatesController（休養表示）と PitcherStarterFatigue（先発の試合前疲労P）が
# 同じ表を使うための共有モジュール。ルール: rulebook 08-pitcher-management.md §8.3.1 / §8.6
module PitcherRestStatus
  module_function

  # 先発→先発の補正表（§8.3.1）。キー: 前登板の result_category → 中日数 → 補正
  #   [:set, n]   疲労P を n に置き換える（中3日の P0）
  #   [:minus, n] カード疲労P から n を引く（下限 0）
  # 中日数が表に無い（カード値に戻る）場合は補正なし。
  # calculate_projected_status（休養表示）と同じ表であることは spec で突き合わせる。
  STARTER_REST_TABLE = {
    "normal" => { 3 => [ :set, 0 ], 4 => [ :minus, 3 ], 5 => [ :minus, 1 ] },
    "ko" => { 3 => [ :minus, 3 ] },
    "no_game" => { 3 => [ :minus, 3 ] },
    "long_loss" => { 3 => [ :set, 0 ], 4 => [ :minus, 4 ], 5 => [ :minus, 2 ], 6 => [ :minus, 1 ] }
  }.freeze

  # リリーフ→先発のスラッシュ選手（§8.3.4）。キー: 直近リリーフ登板直後の累積イニング区分 → 中日数 → 補正
  #   通常選手は STARTER_REST_TABLE["normal"] と同じ表（§8.3.4 通常選手）
  SLASH_AFTER_RELIEF_TABLE = {
    2 => { 3 => [ :minus, 1 ] },                                  # 累積2I以下
    3 => { 3 => [ :minus, 3 ], 4 => [ :minus, 1 ] },              # 累積3I
    4 => { 3 => [ :set, 0 ], 4 => [ :minus, 3 ], 5 => [ :minus, 1 ] } # 累積4I以上
  }.freeze

  # 先発の登板可否の下限。中2日以内は登板不可。
  MAX_UNAVAILABLE_REST_DAYS = 2

  # 中10日リセット（疲労P をカード値へ・累積イニング 0）の実日数差。離脱期間は関与しない（AMB-04 追補）。
  RESET_REST_DAYS = 10

  # 先発の試合前疲労P（補正後）を返す。登板不可の中日数では nil。
  def starter_fatigue_p(card_fatigue_p, result_category, rest_days)
    return nil if rest_days <= MAX_UNAVAILABLE_REST_DAYS

    rule = STARTER_REST_TABLE.fetch(result_category || "normal", STARTER_REST_TABLE["normal"])[rest_days]
    apply_rule(card_fatigue_p, rule)
  end

  # 前回がリリーフ/オープナーだったスラッシュ選手が先発する時の試合前疲労P（§8.3.4）。
  # cumulative_innings: 直近リリーフ登板の累積イニング（その登板を加算した直後の値）
  def slash_starter_fatigue_p_after_relief(card_fatigue_p, cumulative_innings, rest_days)
    return nil if rest_days <= MAX_UNAVAILABLE_REST_DAYS

    bucket = [ [ cumulative_innings.to_i, 2 ].max, 4 ].min
    apply_rule(card_fatigue_p, SLASH_AFTER_RELIEF_TABLE.fetch(bucket)[rest_days])
  end

  def apply_rule(card_fatigue_p, rule)
    return card_fatigue_p if rule.nil?

    kind, n = rule
    kind == :set ? n : [ card_fatigue_p - n, 0 ].max
  end

  # [from_date, to_date] (両端含む) 内の離脱日数合計を返す
  # end_date は排他的（復帰可能日）
  def absence_days_in_range(absences, from_date, to_date)
    return 0 if absences.empty? || from_date > to_date
    absences.sum do |pa|
      i_start = [ pa[:start_date], from_date ].max
      i_end_excl = pa[:end_date] ? pa[:end_date] : to_date + 1
      i_end_clamped = [ i_end_excl, to_date + 1 ].min
      days = (i_end_clamped - i_start).to_i
      days > 0 ? days : 0
    end
  end

  # 実日数の中日数 (target - last) - 1。離脱を差し引かない。
  def raw_rest_days(last_date, target_date)
    (target_date - last_date).to_i - 1
  end

  # 画面の判定に使う中日数。実日数差が中10日以上ならリセット成立で、離脱を差し引かない実日数を返す
  # （控除後の中日数が2日以内でも登板不可にしない。AMB-04 追補2）。リセット不成立なら負傷を差し引いた値。
  def effective_rest_days(absences, last_date, target_date)
    raw = raw_rest_days(last_date, target_date)
    return raw if rest_reset?(last_date, target_date)

    raw - absence_days_in_range(absences, last_date + 1, target_date - 1)
  end

  # 中10日リセットの判定（AMB-04 追補 / rulebook §8.6 訂正 2026-09-13）。
  # 離脱の有無・長短にかかわらず、実日数差が中10日以上ならリセットする。
  # 離脱を差し引いた中日数（登板可否・累積イニングの減衰に使う）とは別の量なので、同じ変数で持ち回らない。
  def rest_reset?(last_date, target_date)
    raw_rest_days(last_date, target_date) >= RESET_REST_DAYS
  end

  # 中日数の控除・減衰凍結に使う離脱（負傷のみ）。出場停止・再調整は含めない（AMB-04「出場停止と負傷は別枠」2026-09-12）。
  # 出場可否の表示（build_injured_set）はここを通さない。全種別の離脱を見る。
  # 戻り値: { team_membership_id => [{start_date:, end_date:}, ...] }（離脱が無い id は [] で引ける）
  #   start_date は離脱の最初の日（試合中の負傷は試合日の翌日。AMB-25）。end_date は復帰可能日（排他的）。nil は無期限離脱。
  def injury_absences(team_membership_ids)
    result = Hash.new { |_hash, _key| [] }
    PlayerAbsence.injury.where(team_membership_id: team_membership_ids).each do |pa|
      result[pa.team_membership_id] += [ { start_date: pa.effective_start_date.to_date, end_date: pa.effective_end_date&.to_date } ]
    end
    result
  end

  # projected_status: 今日登板した場合の疲労ステータス予測
  # 戻り値: "full" / "reduced_N" / "injury_check" / "unavailable" / "injured"（前回リリーフは reliever_status_after_reliever の値）
  # card_fatigue_p: カードの先発疲労P（先発の引き算の判定に使う。nil = 記載なし → 既定値）
  # 前回リリーフの累積4以上・前日登板の制限（AMB-41）はここでは見ない（role_states が見る）
  def calculate_projected_status(last_role, rest_days, last_result_category, cumulative_innings, is_injured, consecutive_short_rest_count,
                                 card_fatigue_p:)
    return "injured" if is_injured
    return "full" if last_role.nil?

    if last_role == "starter"
      return "full" if rest_days.nil?
      return "unavailable" if rest_days <= 2

      cat = last_result_category || "normal"
      status = case cat
      when "ko", "no_game"
        case rest_days
        # 連続 3 回の先発で間隔がどちらも中4日以下なら 3 回目で負傷チェック（AMB-23。中3日も含む）
        when 3 then consecutive_short_rest_count >= 1 ? "injury_check" : "reduced_3"
        when 4 then consecutive_short_rest_count >= 1 ? "injury_check" : "full" # 2回連続の中4日で負傷チェック（§8.3.1）
        else "full"
        end
      when "long_loss"
        case rest_days
        when 3 then "injury_check"
        when 4 then consecutive_short_rest_count >= 1 ? "injury_check" : "reduced_4" # 同上

        when 5 then "reduced_2"
        when 6 then "reduced_1"
        else "full"
        end
      else # normal
        case rest_days
        when 3 then "injury_check"
        when 4
          consecutive_short_rest_count >= 1 ? "injury_check" : "reduced_3"
        when 5 then "reduced_1"
        else "full"
        end
      end
      injury_check_if_zeroed(status, card_fatigue_p)
    else # reliever / opener
      reliever_status_after_reliever(cumulative_innings, rest_days)
    end
  end

  # 先発: カードの疲労P から引いた結果が 0 以下になる "reduced_N" は、疲労P0 の先発なので負傷チェック（AMB-40・§8.5.1 条件1）。
  # 先発→先発とリリーフ→先発で共有する。リリーフの "reduced_0" には使わない
  def injury_check_if_zeroed(status, card_fatigue_p)
    n = status[/\Areduced_(\d+)\z/, 1]
    n && (card_fatigue_p || PitcherGameState::DEFAULT_STARTER_FATIGUE_P) <= n.to_i ? "injury_check" : status
  end

  # ─── 投手ごとの「先発なら」「リリーフなら」（cmd_1775 第3段 E9・E10）────────────────────
  #
  # status の値（既存の値に 3 つ足した）:
  #   full / reduced_N / injury_check / unavailable / injured    … 既存
  #   fatigued_start        登板の最初から疲労状態（AMB-19 追補。疲労P0 とは別の状態）
  #   fatigued_start_check  最初から疲労状態 + 登板後の負傷チェック（累積3I 以上のリリーフ登板 §8.3.2・§8.5.1 条件3）
  #   unavailable           先発→リリーフ（§8.3.3）の表の最短行より短い中日数は、リリーフも登板不可（AMB-22・2026-10-26 Operator）
  #                         累積4I 以上で前日登板し、前の登板で負傷チェックを受けていないリリーフも登板不可（AMB-41・2026-12-24 Operator）
  #   injury_check          先発は、カードの疲労P から引いて 0 以下になる場合も含む（AMB-40・2026-12-24 Operator）
  #   unavailable           「要中10日」の投手は、実日数差が中10日に届くまで先発もリリーフも不可（§8.3.5・AMB-62）。注記 ten_days_rest
  # 注記（notes）:
  #   previous_day_one_inning_only        累積4I 以上で前日登板（前の登板で負傷チェックあり）: その負傷チェックに合格していれば
  #                                       1 イニング限定で登板可（§8.3.2）。合否は記録しないので、画面に注意書きだけ出す（Operator 決定 2026-10-26）
  #   previous_day_no_injury_check        累積4I 以上で前日登板・前の登板で負傷チェックなし: status は unavailable（AMB-41）
  # 「オープナーなら」（as_opener。「オープナー可」アビリティを持つ投手だけ。持たない投手は nil）:
  #   status は「リリーフなら」と同じ（オープナー本人はこの登板をリリーフ扱い §8.4.2）。notes は負傷チェックの理由（§8.4.3）
  #   opener_check_consecutive    中2日以内の連続オープナー登板（前回の登板が opener で、負傷控除後の中日数が 2 以下）
  #   opener_check_previous_day   前日登板（離脱を差し引かない実日数が 0）
  #   opener_check_cumulative     累積1I 以上での登板（上限を掛けた後の累積）
  #   previous_day_one_inning_only / previous_day_no_injury_check は「リリーフなら」と同じ条件で付く（リリーフ扱いなので）

  # 先発→リリーフ（§8.3.3）。キー: 前登板の result_category → [P0 になる中日数, カード値に戻る中日数]
  RELIEVER_AFTER_STARTER_TABLE = {
    "normal" => [ 3, 4 ],
    "ko" => [ 2, 3 ],
    "no_game" => [ 2, 3 ],
    "long_loss" => [ 4, 5 ]
  }.freeze

  # スラッシュ選手（先発もリリーフもできるカード）は先発→リリーフが各ケース 1 日短い（§8.3.3）
  SLASH_RELIEVER_SHORTENING_DAYS = 1

  # リリーフの中日数による回復の上限（AMB-21）。中5日 → 累積1以下（P0）、中6日以上 → 累積0（カード値）
  RELIEVER_RECOVERY_CAP = { 5 => 1 }.freeze
  RELIEVER_FULL_RECOVERY_DAYS = 6

  # 累積3I 以上で登板すると試合後に負傷チェック（§8.3.2・§8.5.1 条件3）
  RELIEVER_INJURY_CHECK_CUMULATIVE = 3
  # オープナーの負傷チェック（§8.4.3）: 中2日以内の連続オープナー登板 / 前日登板 / 累積1I 以上
  OPENER_CONSECUTIVE_REST_DAYS = 2
  OPENER_INJURY_CHECK_CUMULATIVE = 1
  # 累積4I 以上で前日登板した時の制限（§8.3.2）
  PREVIOUS_DAY_LIMIT_CUMULATIVE = 4

  # 休養日数による回復の上限を掛けた累積。累積の減衰でそれより良ければそのまま（中5日で P0 に悪化させない）。
  # rest_days は負傷控除後の値（nil は登板歴なし）。
  def capped_reliever_cumulative(cumulative_innings, rest_days)
    return cumulative_innings if rest_days.nil?
    return 0 if rest_days >= RELIEVER_FULL_RECOVERY_DAYS

    cap = RELIEVER_RECOVERY_CAP[rest_days]
    cap ? [ cumulative_innings, cap ].min : cumulative_innings
  end

  # リリーフ→リリーフ（§8.3.2）の登板時の状態
  def reliever_status_after_reliever(cumulative_innings, rest_days)
    case capped_reliever_cumulative(cumulative_innings, rest_days)
    when 0 then "full"
    when 1 then "reduced_0"
    when 2 then "fatigued_start"
    else "fatigued_start_check"
    end
  end

  # 先発→リリーフ（§8.3.3）の登板時の状態。表の最短行（P0）より短い間隔はリリーフも登板不可（AMB-22）
  def reliever_status_after_starter(result_category, rest_days, slash)
    zero_day, card_day = RELIEVER_AFTER_STARTER_TABLE.fetch(result_category || "normal", RELIEVER_AFTER_STARTER_TABLE["normal"])
    if slash
      zero_day -= SLASH_RELIEVER_SHORTENING_DAYS
      card_day -= SLASH_RELIEVER_SHORTENING_DAYS
    end
    if rest_days >= card_day then "full"
    elsif rest_days == zero_day then "reduced_0"
    else "unavailable" # 表の最短行（P0）より短い間隔は登板不可（AMB-22）
    end
  end

  # リリーフ/オープナー→先発（§8.3.4）の登板時の状態。中2日以内は先発不可（§8.7.2）。
  # relief_cumulative: 直近リリーフ登板直後の累積（減衰前）。スラッシュ選手の表選びに使う（AMB-18 追補）
  def starter_status_after_reliever(rest_days, slash, relief_cumulative, card_fatigue_p)
    return "unavailable" if rest_days <= MAX_UNAVAILABLE_REST_DAYS

    rule = if slash
      bucket = [ [ relief_cumulative.to_i, 2 ].max, 4 ].min
      SLASH_AFTER_RELIEF_TABLE.fetch(bucket)[rest_days]
    else
      STARTER_REST_TABLE["normal"][rest_days]
    end
    injury_check_if_zeroed(status_from_rule(rule), card_fatigue_p)
  end

  # 補正ルール → 状態。P0 に置き換える中3日は負傷チェック（§8.5.1 条件1）
  def status_from_rule(rule)
    return "full" if rule.nil?

    kind, n = rule
    return "injury_check" if kind == :set && n.zero?

    "reduced_#{n}"
  end

  # 登板時の状態を「先発なら」「リリーフなら」で並べて返す。表示の省略（リリーフ専門の「先発なら」など）は呼び出し側で行う。
  #
  # 引数:
  #   last_role / rest_days（負傷控除後。リセット成立時は差し引かない実日数）/ raw_rest_days（実日数差）/
  #   reset（実日数差で中10日リセット成立）/ last_result_category（前回登板の区分）/
  #   cumulative_innings（対象日時点の累積・減衰後）/ relief_cumulative_after_last（直近リリーフ登板直後の累積）/
  #   consecutive_short_rest_count（直近の登板に保存された連続中4日の回数）/ is_injured / slash /
  #   opener_capable（「オープナー可」アビリティの有無。PlayerCard#opener_capable?）
  #   short_rest_capable（【中4日可】の有無。PlayerCard#short_rest_capable?。true なら連続中4日の負傷チェックを免除）/
  #   card_fatigue_p（カードの先発疲労P。nil は記載なし → 既定値）/
  #   ten_days_rest_required（能力「要中10日」の有無。PlayerCard#ten_days_rest_required?）/
  #   previous_injury_checked（前の登板で負傷チェックを受けたか。previous_day_limit? が true の時だけ使う。nil は受けていない扱い）
  # 戻り値: { as_starter: { status:, notes: [] }, as_reliever: { status:, notes: [] }, as_opener: { status:, notes: [] } | nil }
  def role_states(last_role:, rest_days:, raw_rest_days:, reset:, last_result_category:, cumulative_innings:,
                  relief_cumulative_after_last:, consecutive_short_rest_count:, is_injured:, slash:, opener_capable:,
                  card_fatigue_p:, previous_injury_checked:, short_rest_capable: false, ten_days_rest_required: false)
    return both_states("injured", opener_capable) if is_injured
    # 中10日リセットは前回の役割・中日数に依らず最優先（AMB-04 追補 2）。累積は 0、疲労P はカード値
    return both_states("full", opener_capable) if last_role.nil? || reset || rest_days.nil?
    # 要中10日は中10日リセット（上の reset。実日数差で、離脱は引かない）が成立するまで役割を問わず登板不可
    return both_states("unavailable", opener_capable, notes: [ "ten_days_rest" ]) if ten_days_rest_required

    if last_role == "starter"
      # 【中4日可】は連続中4日の負傷チェック（条件 2）を受けない。保存されたカウントは記録として残し、判定でだけ 0 とみなす
      effective_count = short_rest_capable ? 0 : consecutive_short_rest_count
      as_starter = calculate_projected_status("starter", rest_days, last_result_category, 0, false, effective_count,
                                              card_fatigue_p: card_fatigue_p)
      as_reliever = reliever_status_after_starter(last_result_category, rest_days, slash)
      reliever_notes = []
    else
      as_starter = starter_status_after_reliever(rest_days, slash, relief_cumulative_after_last, card_fatigue_p)
      as_reliever = reliever_status_after_reliever(cumulative_innings, rest_days)
      reliever_notes = []
      if previous_day_limit?(cumulative_innings, rest_days, raw_rest_days)
        if previous_injury_checked
          reliever_notes = [ "previous_day_one_inning_only" ]
        else
          as_reliever = "unavailable"
          reliever_notes = [ "previous_day_no_injury_check" ]
        end
      end
    end

    {
      as_starter: { status: as_starter, notes: [] },
      as_reliever: { status: as_reliever, notes: reliever_notes },
      as_opener: opener_capable ? opener_state(as_reliever, last_role, rest_days, raw_rest_days, cumulative_innings, reliever_notes) : nil
    }
  end

  def both_states(status, opener_capable = false, notes: [])
    {
      as_starter: { status: status, notes: notes },
      as_reliever: { status: status, notes: notes },
      as_opener: opener_capable ? { status: status, notes: notes } : nil
    }
  end

  # 累積4I 以上の前日登板の制限（§8.3.2）にかかるか。上限を掛けた後の累積で決め、前日登板は離脱を差し引かない実日数で見る
  def previous_day_limit?(cumulative_innings, rest_days, raw_rest_days)
    capped_reliever_cumulative(cumulative_innings, rest_days) >= PREVIOUS_DAY_LIMIT_CUMULATIVE && raw_rest_days == 0
  end

  # オープナーなら（§8.4.2: 状態はリリーフ扱い。§8.4.3: 負傷チェックの発動条件）。
  # 登板できない状態には負傷チェックの注記を付けず、「リリーフなら」側の注記（登板不可の理由）だけ出す
  def opener_state(reliever_status, last_role, rest_days, raw_rest_days, cumulative_innings, reliever_notes)
    return { status: reliever_status, notes: reliever_notes } if reliever_status == "unavailable"

    checks = opener_check_reasons(last_role, rest_days, raw_rest_days, cumulative_innings)
    { status: reliever_status, notes: checks + reliever_notes }
  end

  # オープナーの負傷チェックの発動理由（§8.4.3）。previous_role と中日数は、その登板の直前の登板から見た値
  def opener_check_reasons(previous_role, rest_days, raw_rest_days, cumulative_innings)
    checks = []
    checks << "opener_check_consecutive" if previous_role == "opener" && rest_days <= OPENER_CONSECUTIVE_REST_DAYS
    checks << "opener_check_previous_day" if raw_rest_days == 0
    checks << "opener_check_cumulative" if capped_reliever_cumulative(cumulative_innings, rest_days) >= OPENER_INJURY_CHECK_CUMULATIVE
    checks
  end

  # リリーフ/オープナーの登板で負傷チェックが発動したか（§8.5.1 条件3・§8.4.3）。
  # 引数はその登板の時点の値（cumulative_innings は減衰後・登板分の加算前）。精神崩壊（§8.8）は記録が無いので見ない
  def injury_check_triggered?(role:, previous_role:, rest_days:, raw_rest_days:, cumulative_innings:)
    return true if capped_reliever_cumulative(cumulative_innings, rest_days) >= RELIEVER_INJURY_CHECK_CUMULATIVE

    role == "opener" && opener_check_reasons(previous_role, rest_days, raw_rest_days, cumulative_innings).any?
  end

  # 保存された登板（リリーフ/オープナー）の時点の値を組み立てて injury_check_triggered? に渡す。
  # absences は負傷のみ。問い合わせは累積の 2 回と直前の登板の 1 回
  def injury_checked_appearance?(team_id, appearance, absences)
    date = appearance.schedule_date.to_date
    previous = PitcherGameState
      .where(pitcher_id: appearance.pitcher_id, team_id: team_id)
      .where("schedule_date < ?", date.to_s)
      .order(schedule_date: :desc, id: :desc)
      .first
    previous_date = previous&.schedule_date&.to_date

    injury_check_triggered?(
      role: appearance.role,
      previous_role: previous&.role,
      rest_days: previous_date && effective_rest_days(absences, previous_date, date),
      raw_rest_days: previous_date && raw_rest_days(previous_date, date),
      cumulative_innings: cumulative_innings(team_id, appearance.pitcher_id, date, absences)
    )
  end

  # 指定日時点のリリーフ/オープナーの累積イニング（減衰込み）。離脱中は減衰凍結（absences は負傷のみを渡す）。
  # 実日数差が中10日以上ならリセット（離脱の有無は関与しない）。
  # PitcherGameStatesController（休養表示）と PitcherStarterFatigue（リリーフ→先発の補正）で共有する。
  def cumulative_innings(team_id, pitcher_id, target_date, absences = [])
    cumulative_innings_by_pitcher(team_id, [ pitcher_id ], target_date, { pitcher_id => absences })[pitcher_id]
  end

  # 複数投手の指定日時点の累積イニングを、投手の人数に依らない問い合わせ数（登板 1 回・同じ試合の投球回 1 回）で求める。
  # 戻り値: { pitcher_id => 累積 }（登板歴の無い投手も 0 で引ける）。absences_by_pitcher は { pitcher_id => 負傷の離脱期間 }
  # 試合日ページの登板記録が、翌日（登板日 + 1）の累積を登板した投手ぶんまとめて出すのに使う。
  def cumulative_innings_by_pitcher(team_id, pitcher_ids, target_date, absences_by_pitcher = {})
    ids = pitcher_ids.uniq
    return {} if ids.empty?

    appearances = PitcherGameState
      .where(pitcher_id: ids, team_id: team_id, role: %w[reliever opener])
      .where("schedule_date < ?", target_date.to_s)
      .order(:schedule_date, :id)
      .to_a
    prior_outs = prior_outs_by_appearance(team_id, appearances)
    by_pitcher = appearances.group_by(&:pitcher_id)

    ids.index_with do |pitcher_id|
      entries = (by_pitcher[pitcher_id] || []).map do |app|
        involvement = PitcherInnings.involvement(app.innings_pitched, prior_outs: prior_outs.fetch(app.id), no_out_exit: app.no_out_exit)
        { date: app.schedule_date.to_date, involvement: involvement }
      end
      fold_cumulative(entries, target_date, absences_by_pitcher[pitcher_id] || [])
    end
  end

  # 登板ごとの「同じ試合で自分より前に投げた同チーム投手の通算アウト数」{ pitcher_game_state.id => アウト数 }。
  # 関与イニング（§8.2.4）の入った回の算出に使う。同じ試合の投手は役割を問わず数える。
  def prior_outs_by_appearance(team_id, appearances)
    return {} if appearances.empty?

    outs_by_game = PitcherGameState
      .where(game_id: appearances.map(&:game_id).uniq, team_id: team_id)
      .pluck(:game_id, :appearance_order, :innings_pitched)
      .group_by(&:first)
    appearances.to_h do |app|
      prior = (outs_by_game[app.game_id] || []).select { |(_, order, _)| order < app.appearance_order }
      [ app.id, prior.sum { |(_, _, ip)| PitcherInnings.outs_from_innings(ip) } ]
    end
  end

  # 登板の列（日付の昇順。{ date:, involvement: }）を、登板ごとの加算と登板しなかった日ごとの減衰で畳む。
  def fold_cumulative(entries, target_date, absences)
    cumulative = 0
    prev_date = nil

    entries.each do |entry|
      cumulative = decayed_cumulative(cumulative, prev_date, entry[:date], absences) if prev_date
      cumulative += [ entry[:involvement], 1 ].max
      prev_date = entry[:date]
    end

    # 最後の登板から target_date までの減衰
    cumulative = decayed_cumulative(cumulative, prev_date, target_date, absences) if prev_date && prev_date < target_date

    [ cumulative, 0 ].max
  end

  # from_date の登板から to_date までに登板しなかった日の減衰（累積 3 以下は 1 日 -2、4 以上は 1 日 -1。下限 0）。
  # 実日数中10日以上は全快（累積 0）。負傷で離脱していた日は数えない
  def decayed_cumulative(cumulative, from_date, to_date, absences)
    return 0 if rest_reset?(from_date, to_date)

    idle_days = (to_date - from_date).to_i - 1
    absent_days = absence_days_in_range(absences, from_date + 1, to_date - 1)
    effective_idle = [ idle_days - absent_days, 0 ].max
    effective_idle.times do
      cumulative = cumulative <= 3 ? [ cumulative - 2, 0 ].max : cumulative - 1
    end
    cumulative
  end
end
