# 第3章: シーズンと日程

**状態**: 実装済み
**品質基準**: エミュレーターがシーズン管理・日程生成・大会運営の処理を実装できるレベル

---

## 概要

東方BIG野球のリーグ運営は、シーズン制度・日程管理・クールダウン制度・大会ルール・離脱管理で構成される。これらは試合の公平性と運営の安定性を維持するために設けられている。

本章では、シーズンのライフサイクル・日程構造・メンバー変更制約・大会の上書き機構・離脱管理を定義する。

---

## 3.1 シーズン制度

### 1チーム1シーズン

```
ルール: 1つのチームにつき、存在するシーズンは常に1つだけ
制約:  team_id に対するユニーク制約
```

→ `game_rules.yaml`: `lpena.season.one_team_one_season` (value: true)

複数シーズンの並行管理は行わない。シーズン管理を単純化し、二重管理を防ぐ。

### シーズン作成条件

- チームがロスター制約（第2章）を満たしていること
- 試合未実施時はロスター下限（25人）のバリデーションをスキップ（一時保存を許容）

### シーズンの構成要素

| 要素 | 説明 |
|------|------|
| name | シーズン名 |
| team | 所属チーム（1対1） |
| key_player | キープレイヤー（チームの中心選手） |
| season_schedules | 日程表（1対多） |
| player_absences | 離脱管理（1対多） |

---

## 3.2 日程（SeasonSchedule）

### 日程エントリの構造

1つの日程エントリは1日分の予定を表す。

| フィールド | 型 | 説明 |
|-----------|-----|------|
| date | 日付 | 試合日・休養日等の日付 |
| date_type | 文字列 | 日程の種別（後述） |
| home_away | "home" / "visitor" | ホーム/ビジター |
| opponent_team | チーム | 対戦相手 |
| announced_starter | チームメンバー | 予告先発投手 |
| game_number | 整数 | 試合番号（自動計算可能） |
| designated_hitter_enabled | 真偽値 | DH制の有無 |
| score / opponent_score | 整数 | 試合結果スコア |
| winning_pitcher / losing_pitcher / save_pitcher | 選手 | 勝利/敗戦/セーブ投手 |

### 日程種別（date_type）

| date_type | 意味 |
|-----------|------|
| game_day | 通常試合日 |
| interleague_game_day | インターリーグ（交流戦）試合日 |
| rest_day | 休養日 |
| travel_day | 移動日 |
| reserve_day | 予備日（未使用） |
| interleague_reserve_day | 交流戦予備日（未使用） |

**予備日は「枠」ではなく、日程にあらかじめ置かれた日である。** シーズン編成の時点で `reserve_day` /
`interleague_reserve_day` としてスケジュールに座っており、使用（順延の吸収）とは、その日の
`date_type` を `game_day` / `interleague_game_day` へ**書き換える**操作を指す。行を追加・削除する
操作ではない（→4.5 天候チェック）。

**予備日の残数 = まだ書き換えられていない `reserve_day` / `interleague_reserve_day` の行数。**
別途の残数カウンタは持たない。日程表から `date_type in ["reserve_day", "interleague_reserve_day"]`
の行を数えれば残数になる。

> 出典: 実運用（雨天中止時に予備日から試合日を捻出し、条件を満たすと運営が代替試合日を指示する）。
> 裁定: `context/thbig-bench-rule-adjudications.md`（multi-agent-shogun リポジトリ）AMB-11 節（Operator 裁定 2026-09-12）

### 試合番号の計算

```python
def calculated_game_number(schedule_entry):
    """date_typeがgame_day/interleague_game_dayのエントリを数えて試合番号を算出"""
    if schedule_entry.game_number is not None:
        return schedule_entry.game_number
    
    return count(
        s for s in season.schedules
        if s.date_type in ["game_day", "interleague_game_day"]
        and s.date < schedule_entry.date
    ) + 1
```

`reserve_day` / `interleague_reserve_day` はこの集合に含まれないため、未使用の予備日は試合番号に
数えられない。使用（`date_type` の書き換え）後は `game_day` / `interleague_game_day` になるため、
このロジックを変更しなくても自動的に数えられるようになる。

### 試合結果の判定

```python
def game_result(schedule_entry):
    if schedule_entry.score > schedule_entry.opponent_score:
        return "win"
    elif schedule_entry.score < schedule_entry.opponent_score:
        return "lose"
    else:
        return "draw"
```

---

## 3.3 クールダウン制度

### 基本ルール

```
ルール: メンバー変更（1軍→2軍降格）後、10日間は再変更不可
```

→ `game_rules.yaml`: `lpena.season.cooldown_days` (value: 10)

**例外**: コミッショナーはクールダウン制限なしでメンバー変更可能。ただし Dugout は、10日の途中の昇格では確認を取り、警告を出す。

> Operator「コミッショナーは現状を記録するので、警告と確認はするが制限はしない形にする。」（2026-12-25。`context/thbig-bench-rule-adjudications.md`（yoshino-harness リポジトリ） AMB-65）
> - Dugout は確認が無ければ保存しない。確認は選手ごとに取る（本体の読み）
> - 2軍再調整として離脱に入っている選手は、コミッショナーでも上げられない（Dugout の以前からの扱いで、この裁定は変えていない。本体の読み）

起点は 1軍から 2軍へ落とした日。1軍へ上げてから 10日以内に落とすことは妨げない（§10.2 も同じ。本体の読み）。

### 2軍再調整（コスト6以上の投手は 30日）

投手コストが 6以上の投手を2軍へ落とした時は、再調整期間として、1軍へ再登録するまで 30日を要する。落とした日が D なら D+30 から上げられる（例: 7/1 に落としたら 7/31 から。数え方は下の「クールダウンの計算」と同じ。本体の読み）。

次のどれかに当たれば適用しない。適用しない時も、上の 10日のクールダウンは掛かる（本体の読み）。

| 適用しない場合 | 補足 |
|----------------|------|
| 謹慎または負傷で落とした | |
| 最後の登板がリリーフである投手（抑えも含む） | |
| コスト5以下 | |
| 「要中10日」と記載のある選手 | 選手の特徴が優先される |
| 落とした日が 7/13〜7/27（オールスター前の期間） | 見るのは落とした日。7/12 以前に落とした投手は、この期間に入っても 30日が短くならない |

> 欠落補充（2026-12-24）: 旧版にはこの決まりが無かった。出典は Wiki「幻想郷ペナントレースR」（2026-12-20 更新）5.04
> - 例外の期間を落とした日で見ることは Operator 裁定。問い「7/1 に 2 軍へ落とした先発は、例外の期間（7/13〜7/27）に入れば 7/13 に上げられますか、それとも 7/31 まで待ちますかー」→「落とした日が基準になる。」（2026-12-24。`context/thbig-bench-rule-adjudications.md`（yoshino-harness リポジトリ） AMB-57）
> - 「コスト6以上」を投手コストで見ることは Operator「30日制限は投手コストで見る。」（2026-12-24。`context/thbig-bench-rule-adjudications.md`（yoshino-harness リポジトリ） AMB-64）。二刀流契約などで 1軍のコストが投手コストと違う選手も、投手コストで決める（本体の読み）
> - Dugout はこの 30日を自動では付けない。離脱の種類「再調整」（§3.5 の `reconditioning`）として人が入れる

### クールダウンの計算

```python
def calculate_cooldown(team_membership, current_date):
    """直近の降格日から10日間のクールダウンを計算"""
    
    # 直近の2軍登録（降格）を取得
    last_demotion = team_membership.season_rosters
        .where(squad="second")
        .order_by(registered_on="desc")
        .first()
    
    if not last_demotion:
        return None  # 降格歴なし → クールダウンなし
    
    # 降格前の直近の1軍登録（昇格）を確認（降格と同じ日の昇格も含む）
    previous_promotion = team_membership.season_rosters
        .where(squad="first")
        .where(registered_on <= last_demotion.registered_on)  # 同じ日は、降格より先に記録されたもの
        .order_by(registered_on="desc")
        .first()
    
    if not previous_promotion:
        return None  # 昇格歴なし → クールダウンなし
    
    cooldown_end = last_demotion.registered_on + 10  # 日
    
    if current_date >= cooldown_end:
        return None  # クールダウン終了済み
    
    return {
        "cooldown_until": cooldown_end,
        "demotion_date": last_demotion.registered_on
    }
```

### 同じ日の昇格と降格

同じ日に 1軍へ上げて 2軍へ落とした選手にも、10日のクールダウンが掛かる。同じ日だけの例外は無い。

間違えて入力した時は、打ち消しの記録を重ねず、間違えた記録を消して直す（本体の読み）。登板した日の昇格の記録も消せて、試合日ページに「要確認」が出る。

> Operator「これは取り消しがうまく実装できていない時期の仕様が残っている。なので互換性のために3が残っている。うまく整理したうえで修正するのが良さそう。」（2026-12-24。3 は「同日免除を今のまま残す」という選択肢。`context/thbig-bench-rule-adjudications.md`（yoshino-harness リポジトリ） AMB-65）
> - 免除を全部外して過去の記録は書き換えないこと、登板した日の昇格の記録を今のまま消せることは、設計の問いへの Operator「質問は、そのとおりとする。」（2026-12-25）。「そのとおり」を案 A と今のままの扱いに当てるのは本体の読み

---

## 3.4 大会（Competition）

### 大会エントリー

| ルール | 値 |
|--------|-----|
| 重複エントリー禁止 | 同一チームが同一大会に2回以上エントリー不可 |
| 重複ロスター禁止 | 同一大会ロスターに同一選手カードの重複登録不可 |

→ `game_rules.yaml`: `lpena.competition.no_duplicate_entry`, `no_duplicate_roster`

### ルール値の上書き機構

大会ごとに、`game_rules.yaml`のデフォルト値を上書きできる。

```
優先順: 大会固有ルール > game_rules.yaml デフォルト値
```

→ `game_rules.yaml`: `lpena.competition.override_mechanism`

例えば、特定の大会でコスト上限を変更したり、外の世界枠の制限を緩和することが可能。

### 大会ロスターのバリデーション

大会ロスターは通常のチームロスターとは別に管理される。大会固有のルール値が設定されている場合はそちらで検証する。

```python
def validate_competition_roster(competition_entry):
    """大会ロスターのバリデーション（CostValidatorが担当）"""
    
    first_squad = competition_entry.rosters.where(squad="first")
    
    # 1. 1軍人数チェック（25〜29人）
    # 2. 1軍コスト上限チェック（段階制）
    # 3. チーム全体コスト上限チェック（≤ 200）
    # → 大会固有ルール値がある場合はそちらを適用
    
    return errors
```

---

## 3.5 離脱管理（PlayerAbsence）

### 離脱の構造

| フィールド | 型 | 説明 |
|-----------|-----|------|
| absence_type | enum | injury（怪我）/ suspension（出場停止）/ reconditioning（調整） |
| start_date | 日付 | 離脱開始日 |
| duration | 整数 | 離脱期間（正の整数） |
| duration_unit | 文字列 | "days"（日数）/ "games"（試合数） |

### 離脱終了日の計算

```python
def effective_end_date(absence):
    """離脱期間の終了日を計算（排他的: この日に復帰可能）"""
    
    if absence.duration_unit == "days":
        return absence.start_date + absence.duration  # 日
    
    elif absence.duration_unit == "games":
        # start_date以降のN試合目の翌日
        game_dates = season.schedules
            .where(date_type in ["game_day", "interleague_game_day"])
            .where(date >= absence.start_date)
            .order_by(date="asc")
            .limit(absence.duration)
            .pluck("date")
        
        if len(game_dates) < absence.duration:
            return None  # 試合数不足
        
        return game_dates[-1] + 1  # 日
```

### 離脱と投手休養の関係

負傷離脱中の投手について:
- 離脱期間は「中○日」カウントに含めない（離脱日は中日数に不算入）
- 離脱除外で中10日以上空けば、疲労なし（カード記載疲労P）で登板可能
- → 詳細は投手休養ルール（第9章）を参照

---

## 3.6 スタメン変更・登録変更のタイミング

### 変更可能なタイミング

| 操作 | タイミング | 制約 |
|------|-----------|------|
| 1軍⇔2軍移動 | シーズン中のどの日でも（試合日・移動日を問わない。下記の訂正注記） | クールダウン10日。コスト6以上の投手は再調整30日の場合がある（§3.3） |
| スタメン変更 | 試合前 | なし（シーズン中随時） |
| 予告先発の変更 | 試合前 | なし |
| 代打・代走・投手交代 | 試合中 | イニング内で随時 |

> 訂正（2026-10-28、Operator 裁定）: 旧版は 1軍⇔2軍移動のタイミングを「試合日以外（またはクールダウン終了後）」と書いていたが誤り。公示はシーズン中のどの日もできる（試合日・移動日を問わない）。日による制限は無く、残る制約は同じ選手の再移動のクールダウン10日のみ。
> 補足（2026-12-24）: この訂正の後に、コスト6以上の投手の再調整30日を §3.3 に足した。日による制限が無いことは変わらない
> 裁定: `context/thbig-bench-rule-adjudications.md`（multi-agent-shogun リポジトリ）AMB-24 節（Operator 裁定 2026-10-28）

### 試合未実施時の特例

試合が1試合も行われていない場合:
- ロスター下限（25人）のバリデーションをスキップ
- チーム構成の一時保存状態を許容

→ `game_rules.yaml`: `lpena.team_composition.roster.exception`

---

---

## 3.7 特例選手ルール

### 概要

シーズン開始時に、各チームは1選手を「聖域」として指定できる。

| ルール | 値 |
|--------|-----|
| 1チームあたりの指定数 | 1人 |
| 野手特例と投手特例の同時使用 | **不可**（どちらか一方のみ） |
| 条件喪失時の扱い | 無効化（別選手への再指定不可） |

---

### 3.7.1 野手特例（怪我の回避）

**有効条件**: フルイニング出場継続中のみ有効

**効果**: あらゆる怪我を無効化（下記を除く）

**例外（無効化できないもの）**:
- 投手酷使による負傷チェック
- 精神疲労による負傷チェック
- 怪我以外の退場（乱闘退場・危険球退場等）

**けが特徴への処置**:

| 状況 | 処置 |
|------|------|
| 怪我特徴が「けが」の場合 | 【特例起用】特徴を使用 |
| 特徴が2つない場合 | 投球から振り直し |
| バイオリズムの期間中 | バイオリズムが先（§11.8、AMB-78） |

**運用制約**（下記は一切不可）:
- 2軍落ち
- スタメン外し
- DH出場（指名打者としての出場）
- 途中交代

> チームはこの選手を「聖域として守る義務」を負う。

**失効条件**:
- 退場等の**不可抗力**でフルイニング出場が途切れた場合 → 失効（やむを得ない場合）
- 自分から下げた（スタメン外し・交代指示）場合 → 失効（かつ再指定不可）

---

### 3.7.2 投手特例（怪我の無効）

**有効条件**: 規定投球回以上で有効

| 役割 | 規定投球回の基準 |
|------|---------------|
| 先発 | 試合数と同じイニング数以上 |
| リリーフ | 試合数の1/3を超える登板回数 |

**例外**: 開幕投手は規定到達前でも有効

**有効条件の判定タイミングと未達時の扱い**: 有効条件は**各試合前**に判定する。規定投球回を一時的に
下回った場合、**その試合で効果（怪我判定の無効化）が働かないだけ**であり、**特例選手の指定そのもの
は失効しない**。基準を再び満たせば、次の試合では効果が戻る。つまり有効条件は指定の存続条件ではなく、
試合ごとに評価される**ゲート**である。§3.7 概要表の「条件喪失時の扱い: 無効化（別選手への再指定不可）」
は、この一時的な未達を指すものではない。明文の失効条件（不可抗力・自主的な降格による失効）を持つのは
3.7.1 の野手特例のほうであり、投手特例には同じ失効条件は掛からない。

> 出典: 実運用（規定投球回の一時未達は「その試合の効果が休止する」だけで指定は継続する）。
> 裁定: `context/thbig-bench-rule-adjudications.md`（multi-agent-shogun リポジトリ）AMB-14 節（Operator 裁定 2026-09-12）

**効果**: 怪我判定を無効化（下記を除く）

**例外（無効化できないもの）**:
- 精神疲労による負傷チェック
- 投手酷使による負傷チェック

**けが特徴への処置**:

| 状況 | 処置 |
|------|------|
| 「けが**日」特徴の場合 | 無効化し【特例起用】を使用 |
| 日数の無い「けが」特徴の場合 | 同じ（例: 741 パチュリー・ノーレッジは【特例起用】の「対右」） |
| 【特例起用】が無い場合 | もう一方の特徴を使用（例: 247 一二三 ゆりは「DB」） |
| 代わりに使う特徴が無い場合 | 投球から振り直し（593 takky (2)・184 新田 美奈子・202 初瀬 麻里安） |

> 「日数の無い「けが」」と「【特例起用】が無い」の行の裁定: AMB-68（2026-12-25 Operator「DBになる、パチュリーも対右」）。489 鈴仙・優曇華院・イナバの「対右」、532 初瀬 麻里安 (湘南) の「対右/WP」も同じ扱いとする（本体の読み。番号は card_seq）。
> 表の一番下の行の裁定: AMB-77（2026-12-25 Operator「投球から振り直す」）。593 は「けが（するごと）」だけ、184・202 は「けが」だけのカード。

**＊（怪我免除）と日数の付いた「けが」**: 特例が効いている間は、＊は減らない（UP 表の負傷を引いた時も、特徴確認で【特例起用】の特徴になった時も）。
裁定 AMB-74（2026-12-25 Operator「減らない」）。日数の付いた「けが」も使われず残る（本体の読み）。
投手酷使の負傷チェックは特例で防げず、＊でも防げない（＊は減らない。AMB-73）。

**運用制約**:
- 2軍落とし不可（規定に届いていない時に負傷しても落とせず、治るまで1軍の枠を使う。Operator 裁定 2026-12-24、AMB-59）

---

## 関連章

- → 第2章: チーム構成ルール（ロスター制約・コスト制度・借金特例）
- → 第9章: 投手休養ルール（中日数計算・離脱期間の不算入）
- → 第10章: 負傷とけが判定（離脱期間の決定方法）
