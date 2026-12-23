# シーズン管理

## 概要

シーズン管理は、チームごとの年間シーズン進行を管理する機能である。日程表（Schedule）を元にシーズンを初期化し、カレンダーUI上で現在日と今の範囲の表示（日程の結果から自動で導く）、日程種別の変更、試合結果の確認、キープレイヤーの設定を行う。

1チームにつき1シーズンのみ存在可能（`team_id` に uniqueness バリデーション）。シーズン作成時に日程表テンプレート（`Schedule` + `ScheduleDetail`）から `SeasonSchedule` レコードを一括生成し、以降はシーズン固有のデータとして独立管理する。

シーズンには関連機能として、ロスター管理（09_roster_management）、試合管理（10_game_management）、選手離脱（11_player_absence）が紐づく。

試合結果データ（`game_number`、`score`、`opponent_score`等）は `season_schedules` テーブルに統合されており、独立した `games` テーブルは存在しない（DESIGN-008,009 による設計統合）。

## 画面構成（フロントエンド）

### シーズンポータル画面（SeasonPortal）

- **パス**: `/teams/:teamId/season`
- **コンポーネント**: `src/views/SeasonPortal.vue`
- **ルート名**: `SeasonPortal`
- **API呼び出し**: `GET /teams/:teamId/season`（シーズン詳細取得）
- **ルート設定**: `meta: { requiresAuth: true, title: 'シーズンポータル' }`

#### 権限による表示の違い

画面はログインした人なら、どのチームの分も開ける。

| 場面 | コミッショナー・自分のチーム | 他チーム（一般） |
|------|------------------------|---------------|
| シーズンが無い | 開始フォームを表示 | 「シーズンデータが見つかりません」と「チーム編成」ボタンを表示 |
| 日程種別の変更 | できる | できる |
| ロスター画面の特例選手（キープレイヤー）の指定（シーズン初日だけ） | 欄を表示 | 欄を表示しない |

「自分のチーム」は、`teams.user_id` が本人か、本人にひも付く監督が監督・コーチを務めるチームを指す。

#### チームナビゲーション

画面上部に `TeamNavigation` コンポーネントが配置され、以下のタブでチーム関連画面を切り替えられる:

| タブ | ルート名 | パス | アイコン |
|------|----------|------|---------|
| チームメンバー登録 | `TeamMembers` | `/teams/:teamId/members` | `mdi-account-group` |
| 出場選手登録 | `SeasonRoster` | `/teams/:teamId/roster` | `mdi-clipboard-list` |
| シーズンポータル | `SeasonPortal` | `/teams/:teamId/season` | `mdi-calendar` |
| 離脱履歴 | `PlayerAbsenceHistory` | `/teams/:teamId/absence-history` | `mdi-account-off` |

#### ツールバー

| 要素 | 色 | 動作 | 条件 |
|------|-----|------|------|
| タイトル（h1） | — | 表示のみ。シーズンに題は付けないので、チーム名（`GET /teams/:teamId` の `name`）を出す | — |
| 試合結果入力ボタン | primary（outlined） | `GameResult` 画面へ遷移 | 当日が試合日（`game_day`, `interleague_game_day`, `playoff_day`。サーバが `game_date_types` で返す）の場合のみ有効 |
| 離脱登録ボタン | teal（outlined） | `PlayerAbsenceFormDialog` を開く | 常時有効。アイコン: `mdi-hospital-box` |
| 現在日付表示 | — | `ja-JP` ロケールで「○月○日」形式。日程の結果から導いた現在日（今の範囲の最後の日）を表示するだけで、手で動かす操作は無い | — |

**注意**: 「登録選手」「離脱履歴」ボタンは `TeamNavigation` タブに移行されたため、ツールバーからは削除されている。

#### カレンダー表示

- **グリッド**: 7列（月曜始まり）× 動的行数
- **曜日ヘッダー**: `Intl.DateTimeFormat('ja-JP', { weekday: 'short' })` で生成
- **セルの色分け**:
  - 土曜: `#e0f2f7`（水色）
  - 日曜: `#ffebee`（薄赤）
  - 当日（current_date）: `#FFFDE7`（薄黄）+ 黄色ボーダー
  - 当月外: `#f9f9f9`（グレー）

#### 日程種別ボタンと変更

各日のセルに日程種別ボタンが表示され、クリックすると `v-menu` で種別変更が可能。

| 日程種別 | 表示色 | 試合結果入力リンク |
|----------|--------|-------------------|
| `game_day` | blue | あり |
| `interleague_game_day` | deep-purple | あり |
| `playoff_day` | pink | あり |
| `travel_day` | grey | なし |
| `reserve_day` | blue-grey | なし |
| `interleague_reserve_day` | brown | なし |
| `no_game_day` | red | なし |
| `postponed` | indigo | なし |
| `no_game`（廃止。移行前の行の表示のみ） | indigo | なし |

- `current_date` より前の日付のボタンは `disabled`（変更不可）
- 日程種別変更時: `PATCH /teams/:teamId/season/season_schedules/:id` を呼び出し、ローカルの `season_schedules` 配列も即時更新

#### 試合結果表示（カレンダーセル内）

試合日（`game_day`, `interleague_game_day`, `playoff_day`）のセルには追加情報を表示:

- **試合結果あり**: `vs. {opponent_short_name} {score}` + 勝敗チップ（win=success/○, lose=error/×, draw=grey/△）
- **試合結果なし・先発予告あり**: `先発予告: {announced_starter.name}`

#### 月移動

- ◀ / ▶ ボタンで `currentDate` の月を±1切り替え
- カレンダーグリッドは `currentDate` の月を基準に再計算

#### 離脱情報

- `AbsenceInfo` コンポーネント（`ref="absenceInfo"`）がカレンダー上部に表示
- 離脱登録ダイアログ保存後、`absenceInfo.fetchPlayerAbsences()` を呼び出して再取得

### シーズン初期化ダイアログ（SeasonInitializationDialog）

- **コンポーネント**: `src/components/SeasonInitializationDialog.vue`
- **表示トリガー**: 親コンポーネントから `isVisible` prop で制御

#### フォームフィールド

| フィールド | v-model | 入力形式 | 説明 |
|-----------|---------|---------|------|
| 日程表選択 | `selectedSchedule` | `v-select`（`item-title="name"`, `item-value="id"`） | 必須。`ScheduleList[]` から選択 |

#### Props

| Prop | 型 | 説明 |
|------|-----|------|
| `isVisible` | `boolean` | ダイアログ表示状態 |
| `schedules` | `ScheduleList[]` | 選択可能な日程表一覧 |
| `selectedTeam` | `Team \| null` | シーズンを初期化するチーム |

#### 動作フロー

1. ユーザーが日程表を選択（シーズンの題の入力欄は無い）
2. 「初期化」ボタンクリック → `POST /seasons` に `{ team_id, schedule_id }` を送信
3. 成功時: フォームリセット + `emit('save')` で親に通知 + ダイアログ閉じる
4. ダイアログ非表示時: `watch` でフォーム値を自動リセット

## APIエンドポイント

### 共通事項

- **ベースURL**: `/api/v1`
- **コントローラー継承**: `Api::V1::SeasonsController`、`Api::V1::TeamSeasonsController`、`Api::V1::TeamKeyPlayersController` はいずれも `Api::V1::BaseController` を継承
- **認証**: `Api::V1::BaseController` の `before_action :authenticate_user!` により全アクションで認証が必須。未認証の場合は `401 Unauthorized`（`{ error: 'ログインが必要です' }`）を返す
- **認可**: 操作ごとに次のとおり。全 API の一覧は [`thbigmatome/docs/api-endpoints.md`「権限の区分」](../thbigmatome/docs/api-endpoints.md#権限の区分) を参照

| 操作 | 通る人 |
|------|------|
| シーズン詳細取得・日程種別更新 | ログインした人（チームは問わない） |
| シーズン作成・キープレイヤー設定（初日だけ） | 自分のチームの人とコミッショナー |
| キープレイヤーの後からの変更（`PATCH /seasons/:id`）・シーズン削除（`DELETE /seasons/:id`） | コミッショナー |

### シーズン作成

```
POST /api/v1/seasons
```

**コントローラー**: `Api::V1::SeasonsController#create`

**認可**: 自分のチーム、またはコミッショナー（`authorize_own_team!`）

**パラメータ**:

| パラメータ | 型 | 必須 | 説明 |
|-----------|-----|------|------|
| `team_id` | integer | ○ | チームID |
| `schedule_id` | integer | ○ | 日程表テンプレートID |

`name` は受け取らない。シーズンに題は付けず、列 `name`（NOT NULL）にはモデルが作成時にチーム名を入れる。

**処理フロー**（トランザクション内）:

1. `Team.find(params[:team_id])` でチーム取得
2. `Schedule.find(params[:schedule_id])` で日程表テンプレート取得
3. `Season.create!` で新シーズン作成（`current_date` は `schedule.start_date` で初期化）
4. `schedule.schedule_details` を全件ループし、各 `ScheduleDetail` から `SeasonSchedule.create!` を実行
   - `date` → `detail.date`
   - `date_type` → `detail.date_type`

**レスポンス**:

| ステータス | 条件 | Body |
|-----------|------|------|
| `201 Created` | 成功 | `{ season: Season, schedule_count: Integer }` |
| `403 Forbidden` | 一般ユーザーが他チームのシーズンを作ろうとした | `{ errors: ['Forbidden'] }` |
| `404 Not Found` | チームが存在しない | `{ errors: ['Team not found'] }` |
| `404 Not Found` | 日程表が存在しない | `{ error: message }` |
| `422 Unprocessable Entity` | バリデーションエラー（チーム重複等） | `{ error: message }` |

### シーズン詳細取得

```
GET /api/v1/teams/:team_id/season
```

**コントローラー**: `Api::V1::TeamSeasonsController#show`

**認可**: ログインした人（チームは問わない）

**処理**: `team.season` を取得し、`SeasonDetailSerializer` でシリアライズ

**レスポンス**:

| ステータス | 条件 | Body |
|-----------|------|------|
| `200 OK` | シーズンあり | `SeasonDetailSerializer` の出力（後述） |
| `404 Not Found` | チームが存在しない | `{ errors: ['Team not found'] }` |
| `404 Not Found` | チームにシーズンなし | `{ error: 'Season not found for this team' }` |

### 現在日と今の範囲（日程の結果から導く）

```
GET /api/v1/teams/:team_id/season
```

現在日を手で動かす `PATCH /api/v1/teams/:team_id/season` は廃止した（ルートが無い）。現在日は日程の結果から毎回導く（`SeasonCurrentRange`、`Season#current_date` / `Season#current_range`）。

- **今の範囲** = 最後に結果が入った日の翌日〜次の試合日（移動日・予備日などを含む）。レスポンスの `current_range` は `{ start_date, end_date }`。最終試合日に結果が入った後は最終試合日の 1 日（`start_date` = `end_date`）。試合日がひとつも無い日程などで範囲が無い時は `null`
- **現在日** `current_date` = 範囲の最後の日（次の試合日）。範囲が無い時は最後に結果が入った日
- 「結果が入った」= 得点（自軍・相手とも）が保存済み、または真偽値 `no_game`。結果を保存すると、範囲は次へ進む
- 列 `seasons.current_date` は、日程が 1 行も無いシーズンの初期値としてだけ読む

### シーズン日程種別更新

```
PATCH /api/v1/teams/:team_id/season/season_schedules/:id
```

**コントローラー**: `Api::V1::TeamSeasonsController#update_season_schedule`

**認可**: ログインした人（チームは問わない）

**対象**: URL の `:team_id` のシーズンの日程だけ。別のチームの日程の `:id` を送ると 404 になる

**パラメータ**: `season_schedule[date_type]`（string）

**Strong Parameters**: `params.require(:season_schedule).permit(:date_type)`

**レスポンス**:

| ステータス | 条件 | Body |
|-----------|------|------|
| `200 OK` | 成功 | `SeasonSchedule` のJSON |
| `404 Not Found` | チームが存在しない | `{ errors: ['Team not found'] }` |
| `404 Not Found` | そのチームの日程でない、またはシーズンが無い | `{ errors: ['Season schedule not found'] }` |
| `422 Unprocessable Entity` | 更新失敗 | バリデーションエラー |

### キープレイヤー設定

```
POST /api/v1/teams/:team_id/key_player
```

**コントローラー**: `Api::V1::TeamKeyPlayersController#create`

**認可**: 自分のチーム、またはコミッショナー（`authorize_own_team!`）

**パラメータ**:

| パラメータ | 型 | 必須 | 説明 |
|-----------|-----|------|------|
| `key_player_id` | integer / null | — | `TeamMembership` のID。null で未設定 |

**ビジネスルール**: シーズン初日（`season_schedules` の最小日付）にのみ設定可能。`current_date != start_date` の場合はエラー。

**レスポンス**:

| ステータス | 条件 | Body |
|-----------|------|------|
| `200 OK` | 成功 | `{ message: 'Key player set successfully' }` |
| `400 Bad Request` | シーズン未初期化 | `{ error: 'Season not initialized for this team' }` |
| `400 Bad Request` | シーズン初日でない | `{ error: 'キープレイヤーはシーズン初日のみ設定可能です。' }` |
| `403 Forbidden` | 一般ユーザーが他チームに設定しようとした | `{ errors: ['Forbidden'] }` |
| `404 Not Found` | チームが存在しない | `{ errors: ['Team not found'] }` |
| `422 Unprocessable Entity` | 更新失敗 | `{ error: message }` |

## ルーティング定義

```ruby
# config/routes.rb（抜粋）
resources :teams, only: [...] do
  resource :season, only: [:show, :update], controller: 'team_seasons' do
    patch 'season_schedules/:id', to: 'team_seasons#update_season_schedule'
  end
  resource :key_player, only: [:create], controller: 'team_key_players'
end

resources :seasons, only: [:create]
```

**ポイント**:
- `season` は `resource`（単数リソース）— チームに対して1つしか存在しないため
- `season_schedules/:id` は `season` のネスト内でカスタムルート
- `key_player` も `resource`（単数リソース）で `teams` のネスト内
- `seasons`（複数リソース）の `create` は独立ルートとして定義（チームネスト外）

## データモデル

### seasons テーブル

| カラム | 型 | NULL | デフォルト | 説明 |
|--------|-----|------|-----------|------|
| `id` | bigint | NO | (auto) | 主キー |
| `team_id` | bigint | NO | — | 所属チーム（FK → teams） |
| `name` | string | NO | — | 使わない列（画面はチーム名をタイトルにする）。作成時にモデルがチーム名を入れる。既存の行は書き換えない |
| `current_date` | date | NO | — | 現在進行中の日付（シーズン作成時は `schedule.start_date`） |
| `key_player_id` | bigint | YES | — | キープレイヤー（FK → team_memberships） |
| `team_type` | string | YES | — | チーム種別（用途未使用） |
| `created_at` | datetime | NO | — | 作成日時 |
| `updated_at` | datetime | NO | — | 更新日時 |

**インデックス**:
- `index_seasons_on_team_id` (`team_id`)
- `index_seasons_on_key_player_id` (`key_player_id`)

**外部キー制約**:
- `team_id` → `teams.id`
- `key_player_id` → `team_memberships.id`

### season_schedules テーブル

日程管理と試合結果を統合したテーブル。DESIGN-008,009 に基づき、従来の独立した `games` モデルの機能を `season_schedules` に統合している。日程関連カラム（`date`, `date_type` 等）と試合結果カラム（`game_number`, `score`, `opponent_score` 等）を1つのテーブルで管理する。

| カラム | 型 | NULL | デフォルト | 説明 |
|--------|-----|------|-----------|------|
| `id` | bigint | NO | (auto) | 主キー |
| `season_id` | bigint | NO | — | 所属シーズン（FK → seasons） |
| `date` | date | NO | — | 日付 |
| `date_type` | string | YES | — | 日程種別（後述） |
| `announced_starter_id` | bigint | YES | — | 先発予告投手（FK → team_memberships） |
| `opponent_team_id` | bigint | YES | — | 対戦相手チーム（FK → teams） |
| `game_number` | integer | YES | — | 試合番号（統合: 旧gameモデル由来） |
| `stadium` | string | YES | — | 球場名 |
| `home_away` | string | YES | — | ホーム/アウェイ（`"home"` or `"visitor"`。バリデーション有） |
| `designated_hitter_enabled` | boolean | YES | — | DH制有無 |
| `score` | integer | YES | — | 自チームスコア（統合: 旧gameモデル由来） |
| `opponent_score` | integer | YES | — | 相手チームスコア（統合: 旧gameモデル由来） |
| `winning_pitcher_id` | bigint | YES | — | 勝利投手（FK → players） |
| `losing_pitcher_id` | bigint | YES | — | 敗戦投手（FK → players） |
| `save_pitcher_id` | bigint | YES | — | セーブ投手（FK → players） |
| `scoreboard` | jsonb | YES | — | スコアボード（イニング別得点等） |
| `starting_lineup` | jsonb | YES | — | 自チームスターティングラインナップ |
| `opponent_starting_lineup` | jsonb | YES | — | 相手チームスターティングラインナップ |
| `created_at` | datetime | NO | — | 作成日時 |
| `updated_at` | datetime | NO | — | 更新日時 |

**インデックス**:
- `index_season_schedules_on_season_id`
- `index_season_schedules_on_announced_starter_id`
- `index_season_schedules_on_opponent_team_id`
- `index_season_schedules_on_winning_pitcher_id`
- `index_season_schedules_on_losing_pitcher_id`
- `index_season_schedules_on_save_pitcher_id`

**外部キー制約**:
- `season_id` → `seasons.id`
- `announced_starter_id` → `team_memberships.id`
- `opponent_team_id` → `teams.id`
- `winning_pitcher_id` → `players.id`
- `losing_pitcher_id` → `players.id`
- `save_pitcher_id` → `players.id`

### date_type の値一覧

| 値 | 意味 |
|----|------|
| `game_day` | 通常試合日 |
| `interleague_game_day` | 交流戦試合日 |
| `playoff_day` | プレーオフ試合日 |
| `travel_day` | 移動日 |
| `reserve_day` | 予備日 |
| `interleague_reserve_day` | 交流戦予備日 |
| `no_game_day` | 試合なし日 |
| `postponed` | 延期 |
| `no_game`（廃止） | cmd_1784 段4 で廃止。ノーゲームは試合結果の真偽値 `no_game` で表し、日付の種類は元のまま |

### リレーション

```
Season
  belongs_to :team                    # 1チームに1シーズン
  belongs_to :key_player              # class_name: 'TeamMembership', optional: true
  has_many   :season_schedules        # dependent: :destroy
  has_many   :player_absences         # dependent: :destroy

SeasonSchedule
  belongs_to :season
  belongs_to :announced_starter       # class_name: 'TeamMembership', optional: true
  belongs_to :opponent_team           # class_name: 'Team', foreign_key: 'opponent_team_id', optional: true
  belongs_to :winning_pitcher         # class_name: 'Player', optional: true
  belongs_to :losing_pitcher          # class_name: 'Player', optional: true
  belongs_to :save_pitcher            # class_name: 'Player', optional: true

Team
  has_one :season                     # dependent: :restrict_with_error
```

### バリデーション

**Season**:
- `name`: 検証なし。作成時（`before_validation`, `on: :create`）に空ならチーム名を入れる
- `team_id`: uniqueness（1チーム1シーズン。メッセージ: 「は既にシーズンが開始されています。」）

**SeasonSchedule**:
- `home_away`: `inclusion: { in: ["home", "visitor"] }, allow_blank: true` — 設定する場合は `"home"` または `"visitor"` のみ許可。未設定（`nil` / 空文字）も許容

### SeasonSchedule のインスタンスメソッド

#### `calculated_game_number`

試合番号を返す。`game_number` カラムに値が設定されている場合はそれを返し、未設定の場合はシーズン内の試合日（`game_day` / `interleague_game_day` / `playoff_day`）のうちノーゲームでない日程のうち、当該日付より前のレコード数 + 1 を動的に計算して返す。

```ruby
def calculated_game_number
  game_number || season.season_schedules
    .counted_games # 試合日の種別で、no_game が偽の日
    .where("date < ?", date)
    .count + 1
end
```

#### `game_result_hash`

試合結果をハッシュで返す。`score` と `opponent_score` の両方が存在する場合のみ結果を生成し、いずれかが未設定の場合は `nil` を返す。

```ruby
def game_result_hash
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
```

このメソッドは `SeasonScheduleSerializer#game_result` から呼び出され、シリアライズ時に試合結果を出力する。

## シリアライザー

### SeasonDetailSerializer

```ruby
class SeasonDetailSerializer < ActiveModel::Serializer
  attributes :id, :current_date, :start_date, :end_date
  has_many :season_schedules, serializer: SeasonScheduleSerializer
end
```

**計算属性**:
- `start_date`: `season_schedules.minimum(:date)` — シーズンスケジュールの最小日付
- `end_date`: `season_schedules.maximum(:date)` — シーズンスケジュールの最大日付

**出力例**:
```json
{
  "id": 1,
  "current_date": "2025-04-01",
  "start_date": "2025-03-28",
  "end_date": "2025-10-15",
  "season_schedules": [...]
}
```

### SeasonScheduleSerializer

```ruby
class SeasonScheduleSerializer < ActiveModel::Serializer
  attributes :id, :date, :date_type, :announced_starter, :game_result

  def announced_starter
    return nil unless object.announced_starter_id
    player = object.announced_starter&.player
    return nil unless player
    {
      id: player.id,
      name: player.name
    }
  end

  def game_result
    object.game_result_hash
  end
end
```

**計算属性**:

- `announced_starter`: `announced_starter_id` が設定されている場合、関連する `TeamMembership` → `Player` から `{ id, name }` を返す。未設定時は `nil`。
- `game_result`: `SeasonSchedule#game_result_hash` メソッドに委譲。`score` と `opponent_score` が両方存在する場合のみ生成。
  ```json
  {
    "opponent_short_name": "チームA",
    "score": "5 - 3",
    "result": "win"  // "win" | "lose" | "draw"
  }
  ```
  - `result` の判定: `score > opponent_score` → `"win"`, `score < opponent_score` → `"lose"`, 同点 → `"draw"`

## ビジネスロジック

### シーズン初期化

1. 既に `team_id` に紐づくシーズンが存在する場合、uniqueness バリデーションにより作成失敗（422）
2. `Schedule` の `start_date` が `Season.current_date` の初期値となる
3. `ScheduleDetail` の全レコードが `SeasonSchedule` にコピーされる（`date`, `date_type` のみ。試合結果系カラムは NULL）

### 日付進行

- 現在日は日程の結果から自動で導く。手で動かす ◀ / ▶ ボタンと `PATCH /teams/:team_id/season` は廃止した
- 今の範囲 = 最後に結果が入った日の翌日〜次の試合日、現在日 = 範囲の最後の日（次の試合日）。試合日の結果を保存すると次の範囲へ進む
- 試合日ページで選手登録・昇降格・負傷・出場停止を操作できるのは、開いた日が今の範囲の時だけ。範囲の外は読み取り専用にして、過去分の修正はシーズン画面（日付と試合前／試合後を指定）へ案内する

### キープレイヤー設定

- **設定可能条件**: `season.current_date == season_schedules.minimum(:date)`（シーズン初日のみ）
- **対象**: `TeamMembership` のID（チーム所属選手）。`null` 送信でキープレイヤー解除
- **保存先**: `seasons.key_player_id`
- **設定できる人**: 自分のチームの人とコミッショナー
- **制約**: シーズン初日を過ぎると、この API では変更不可。後からの変更はコミッショナーが `PATCH /seasons/:id` で行う

### 日程種別変更

- ログインした人なら、どのチームの日程も変更できる
- `current_date` 以降の日程のみ変更可能（フロントエンドで制御。`isDateBeforeCurrent()` で判定）
- バックエンド側には日付制限のバリデーションなし（フロントエンドのみで制御）

## フロントエンド実装詳細

### コンポーネント構成

| コンポーネント | パス | 役割 |
|---------------|------|------|
| `SeasonPortal` | `src/views/SeasonPortal.vue` | シーズンメイン画面。カレンダー表示・日付進行・日程変更 |
| `TeamNavigation` | `src/components/TeamNavigation.vue` | チーム関連画面間のタブナビゲーション（TeamMembers、SeasonRoster、SeasonPortal、PlayerAbsenceHistory） |
| `SeasonInitializationDialog` | `src/components/SeasonInitializationDialog.vue` | シーズン初期化ダイアログ |
| `AbsenceInfo` | `src/components/AbsenceInfo.vue` | 現在日付の離脱選手情報表示 |
| `PlayerAbsenceFormDialog` | `src/components/PlayerAbsenceFormDialog.vue` | 離脱登録フォームダイアログ |

### 型定義

#### SeasonDetail (`src/types/seasonDetail.ts`)

```typescript
import type { SeasonSchedule } from './seasonSchedule';

export interface SeasonDetail {
  id: number;
  name: string;
  current_date: string;   // "YYYY-MM-DD"
  start_date: string;     // "YYYY-MM-DD"（サーバー計算値）
  end_date: string;       // "YYYY-MM-DD"（サーバー計算値）
  season_schedules: SeasonSchedule[];
}
```

#### SeasonSchedule (`src/types/seasonSchedule.ts`)

```typescript
export interface SeasonSchedule {
  id: number;
  date: string;           // "YYYY-MM-DD"
  date_type: string;      // date_type の値一覧参照
  announced_starter?: { id: number; name: string };
  game_result?: {
    opponent_short_name: string;
    score: string;         // "5 - 3" 形式
    result: 'win' | 'lose' | 'draw';
  };
}
```

### API呼び出し一覧

| 操作 | HTTP | URL | タイミング |
|------|------|-----|-----------|
| シーズン詳細取得 | GET | `/teams/:teamId/season` | `onMounted` |
| 日程種別変更 | PATCH | `/teams/:teamId/season/season_schedules/:id` | 日程種別メニュー選択時 |
| シーズン初期化 | POST | `/seasons` | SeasonInitializationDialog で初期化実行時 |
| キープレイヤー設定 | POST | `/teams/:teamId/key_player` | キープレイヤー設定時 |

### 状態管理

- `season`: `ref<SeasonDetail | null>` — サーバーから取得したシーズン詳細
- `currentDate`: `ref<Date>` — カレンダー表示・日付進行の基準日
- `formattedCurrentDate`: `computed` — `currentDate` を `YYYY-MM-DD` 形式に変換
- `isDialogOpen`: `ref<boolean>` — 離脱登録ダイアログの開閉状態

状態はコンポーネントローカルで管理され、Vuex/Pinia 等のグローバルストアは使用しない。`fetchSeason()` でサーバーから再取得することでデータの一貫性を保つ。
