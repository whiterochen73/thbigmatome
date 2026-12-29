<template>
  <PageLayout>
    <AsyncState
      framed
      skeleton="article"
      :loading="loading"
      :error="fetchFailed"
      :error-message="errorMessage"
      :empty="!card"
      empty-icon="mdi-card-off-outline"
      empty-message="選手カードが見つかりません"
      @retry="fetchCard"
    >
      <v-card v-if="card" class="detail-card">
        <div class="detail-body">
          <!-- 基本情報セクションヘッダー -->
          <div class="section-header-row">
            <span class="section-header-title">基本情報</span>
            <span class="type-chip-header" :class="card.card_type" data-testid="card-type-chip">
              {{ card.card_type === 'pitcher' ? '投手' : '野手' }}
            </span>
            <v-btn
              v-if="isCommissioner"
              size="x-small"
              variant="outlined"
              prepend-icon="mdi-pencil"
              @click="openBasicEditDialog"
              >編集</v-btn
            >
          </div>

          <!-- 上段: 画像 + 基本情報グリッド -->
          <div class="detail-top">
            <!-- カード画像 -->
            <div class="card-img-wrap">
              <!-- v-img は aria-label / title を内側の img へ渡すため、押せる要素は外側の div にする -->
              <div
                v-if="card.image_url"
                class="card-img-clickable rounded"
                role="button"
                tabindex="0"
                aria-label="拡大"
                title="拡大"
                @click="imageDialog = true"
                @keydown.enter.prevent="imageDialog = true"
                @keydown.space.prevent="imageDialog = true"
              >
                <v-img :src="card.image_url" width="100%" height="100%" cover></v-img>
              </div>
              <div v-else class="card-img-placeholder">
                <v-icon size="36" class="on-surface-variant">mdi-card-account-details</v-icon>
                <span>カード画像</span>
              </div>
            </div>

            <!-- 基本情報グリッド -->
            <div class="basic-info-grid">
              <div class="info-item">
                <div class="info-label">走力</div>
                <div class="info-val">{{ card.speed }}</div>
              </div>
              <div class="info-item">
                <div class="info-label">バント</div>
                <div class="info-val">{{ card.bunt }}</div>
              </div>
              <div class="info-item">
                <div class="info-label">盗塁開始</div>
                <div class="info-val">{{ card.steal_start }}</div>
              </div>
              <div class="info-item">
                <div class="info-label">盗塁終了</div>
                <div class="info-val">{{ card.steal_end }}</div>
              </div>
              <div class="info-item">
                <div class="info-label">怪我レベル</div>
                <div class="info-val">{{ card.injury_rate }}</div>
              </div>
              <div class="info-item">
                <div class="info-label">利き腕/打席</div>
                <div class="info-val">{{ handednessToJa(card.handedness) }}</div>
              </div>
              <template v-if="card.card_type === 'pitcher' || card.is_pitcher">
                <div class="info-item">
                  <div class="info-label">先発スタミナ</div>
                  <div class="info-val">{{ card.starter_stamina ?? '—' }}</div>
                </div>
                <div class="info-item">
                  <div class="info-label">リリーフ</div>
                  <div class="info-val">{{ card.relief_stamina ?? '—' }}</div>
                </div>
              </template>
              <div class="info-item" v-if="card.biorhythm_period">
                <div class="info-label">バイオリズム</div>
                <div class="info-val">{{ card.biorhythm_period }}</div>
              </div>

              <!-- フラグチップ -->
              <div class="flag-row">
                <span v-if="card.is_closer" class="flag-chip chip-closer">クローザー</span>
                <span v-if="card.is_relief_only" class="flag-chip chip-relief">リリーフ専任</span>
                <span v-if="card.is_switch_hitter" class="flag-chip chip-switch">スイッチ</span>
                <span v-if="card.is_dual_wielder" class="flag-chip chip-dual">二刀流</span>
              </div>
            </div>
          </div>

          <!-- 中段: 守備値 + 特徴・能力 -->
          <div class="detail-mid">
            <!-- 守備値 -->
            <div class="section-box defense-box">
              <div class="section-title-bar">
                🏟 守備値
                <v-btn
                  v-if="isCommissioner"
                  size="x-small"
                  variant="text"
                  @click="openDefenseEditDialog"
                  class="ml-auto"
                  >編集</v-btn
                >
              </div>
              <div v-if="card.defenses && card.defenses.length > 0" class="section-body pa-1">
                <table class="def-table">
                  <thead>
                    <tr>
                      <th>ポジション</th>
                      <th>範囲</th>
                      <th>エラー</th>
                      <th>送球</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr v-for="d in card.defenses" :key="d.id">
                      <td>{{ d.position }}</td>
                      <td>{{ d.range_value }}</td>
                      <td>{{ d.error_rank }}</td>
                      <td>{{ d.throwing ?? '—' }}</td>
                    </tr>
                  </tbody>
                </table>
              </div>
              <div v-else class="section-body on-surface-variant text-caption pa-2">守備値なし</div>
            </div>

            <!-- 特徴・能力 -->
            <div class="section-box">
              <div class="section-title-bar">
                ✨ 特徴・能力
                <v-btn
                  v-if="isCommissioner"
                  size="x-small"
                  variant="text"
                  @click="openTraitEditDialog"
                  class="ml-auto"
                  >編集</v-btn
                >
              </div>
              <div class="section-body">
                <template v-if="card.trait_list && card.trait_list.length > 0">
                  <span class="chip-section-label">特徴</span>
                  <div class="trait-chips">
                    <span
                      v-for="t in card.trait_list"
                      :key="t.id"
                      class="trait-chip"
                      :title="traitTooltip(t)"
                    >
                      <template v-if="t.condition_name">
                        <span class="condition-text">{{ t.condition_name }}/</span>
                      </template>
                      {{ t.name }}
                    </span>
                  </div>
                </template>
                <template v-if="card.ability_list && card.ability_list.length > 0">
                  <span class="chip-section-label">能力</span>
                  <div class="trait-chips mt-1">
                    <span
                      v-for="a in card.ability_list"
                      :key="a.id"
                      class="ability-chip"
                      :title="a.description ?? ''"
                    >
                      <template v-if="a.condition_name">
                        <span class="condition-text">{{ a.condition_name }}/</span>
                      </template>
                      {{ a.name }}
                    </span>
                  </div>
                </template>
                <div
                  v-if="
                    (!card.trait_list || !card.trait_list.length) &&
                    (!card.ability_list || !card.ability_list.length)
                  "
                  class="on-surface-variant text-caption"
                >
                  特徴・能力なし
                </div>
                <template v-if="card.unique_traits">
                  <div class="unique-traits-box mt-2">{{ card.unique_traits }}</div>
                </template>
                <template v-if="card.injury_traits">
                  <div class="chip-section-label mt-2">怪我特徴</div>
                  <pre class="text-caption text-wrap">{{
                    JSON.stringify(card.injury_traits, null, 2)
                  }}</pre>
                </template>
              </div>
            </div>
          </div>

          <!-- コスト一覧 -->
          <div v-if="card.costs && card.costs.length > 0" class="section-box mb-2">
            <div class="section-title-bar">💴 コスト</div>
            <div class="section-body pa-1">
              <table class="def-table">
                <thead>
                  <tr>
                    <th style="text-align: left">改定</th>
                    <th v-if="showNormalColumn">{{ normalCostHeader }}</th>
                    <th>投専</th>
                    <th>野専</th>
                    <th>RL専</th>
                    <th>二刀</th>
                  </tr>
                </thead>
                <tbody>
                  <tr
                    v-for="(c, idx) in card.costs"
                    :key="idx"
                    :class="{ 'cost-row-current': c.is_current }"
                  >
                    <td style="text-align: left">
                      {{ c.cost_name }}
                      <span v-if="c.is_current" class="cost-current-badge">現行</span>
                    </td>
                    <td v-if="showNormalColumn">{{ c.normal_cost ?? '—' }}</td>
                    <td>{{ c.pitcher_only_cost ?? '—' }}</td>
                    <td>{{ c.fielder_only_cost ?? '—' }}</td>
                    <td>{{ c.relief_only_cost ?? '—' }}</td>
                    <td>{{ c.two_way_cost ?? '—' }}</td>
                  </tr>
                </tbody>
              </table>
            </div>
          </div>

          <!-- 投球P列 (投手のみ) -->
          <div
            v-if="
              (card.card_type === 'pitcher' || card.is_pitcher) &&
              card.pitching_table &&
              card.pitching_table.length > 0
            "
            class="section-box mb-2"
          >
            <div class="section-title-bar">
              🎯 投球P列（{{ card.pitching_table.length }}スロット）
            </div>
            <div class="section-body">
              <div class="pitch-bar">
                <div
                  v-for="(p, idx) in card.pitching_table"
                  :key="idx"
                  class="pitch-cell"
                  :class="pitchCellClass(String(p))"
                >
                  <span class="p-idx">P{{ idx + 1 }}</span>
                  {{ p }}
                </div>
              </div>
            </div>
          </div>

          <!-- 打撃結果表 -->
          <div v-if="card.batting_table && card.batting_table.length > 0" class="section-box">
            <div class="section-title-bar">
              🎲 打撃結果表（{{ card.batting_table.length }}行 ×
              {{ card.batting_table[0].length }}列）
            </div>
            <div class="section-body pa-1">
              <div class="overflow-x-auto">
                <BattingTable :table="card.batting_table" />
              </div>
            </div>
          </div>
        </div>
        <!-- /detail-body -->
      </v-card>
    </AsyncState>

    <!-- ■ 基本情報編集ダイアログ -->
    <v-dialog v-model="basicEditDialog" max-width="640px" persistent>
      <v-card>
        <v-card-title>基本情報を編集</v-card-title>
        <v-card-text>
          <v-row density="compact">
            <v-col cols="6">
              <v-select
                v-model="basicForm.card_type"
                :items="[
                  { title: '投手', value: 'pitcher' },
                  { title: '野手', value: 'batter' },
                ]"
                item-title="title"
                item-value="value"
                label="種別"
                density="compact"
              ></v-select>
            </v-col>
            <v-col cols="6">
              <v-text-field
                v-model="basicForm.handedness"
                label="利き腕/打席（右/左/両）"
                density="compact"
              ></v-text-field>
            </v-col>
            <v-col cols="6">
              <v-text-field
                v-model.number="basicForm.speed"
                label="走力 (1-5)"
                type="number"
                density="compact"
                :rules="[(v) => (v >= 1 && v <= 5) || '1-5で入力']"
              ></v-text-field>
            </v-col>
            <v-col cols="6">
              <v-text-field
                v-model.number="basicForm.bunt"
                label="バント (1-10)"
                type="number"
                density="compact"
              ></v-text-field>
            </v-col>
            <v-col cols="6">
              <v-text-field
                v-model.number="basicForm.steal_start"
                label="盗塁開始"
                type="number"
                density="compact"
              ></v-text-field>
            </v-col>
            <v-col cols="6">
              <v-text-field
                v-model.number="basicForm.steal_end"
                label="盗塁終了"
                type="number"
                density="compact"
              ></v-text-field>
            </v-col>
            <v-col cols="6">
              <v-text-field
                v-model.number="basicForm.injury_rate"
                label="怪我レベル (0-7)"
                type="number"
                density="compact"
                :rules="[(v) => (v >= 0 && v <= 7) || '0-7で入力']"
              ></v-text-field>
            </v-col>
            <v-col cols="6">
              <v-text-field
                v-model="basicForm.biorhythm_period"
                label="バイオリズム"
                density="compact"
              ></v-text-field>
            </v-col>
            <template v-if="basicForm.card_type === 'pitcher'">
              <v-col cols="6">
                <v-text-field
                  v-model.number="basicForm.starter_stamina"
                  label="先発スタミナ (4-9)"
                  type="number"
                  density="compact"
                ></v-text-field>
              </v-col>
              <v-col cols="6">
                <v-text-field
                  v-model.number="basicForm.relief_stamina"
                  label="リリーフスタミナ (0-3)"
                  type="number"
                  density="compact"
                ></v-text-field>
              </v-col>
            </template>
            <v-col cols="12" class="d-flex flex-wrap gap-4">
              <v-switch
                v-model="basicForm.is_relief_only"
                label="リリーフ専任"
                density="compact"
                hide-details
              ></v-switch>
              <v-switch
                v-model="basicForm.is_closer"
                label="クローザー"
                density="compact"
                hide-details
              ></v-switch>
              <v-switch
                v-model="basicForm.is_switch_hitter"
                label="スイッチ"
                density="compact"
                hide-details
              ></v-switch>
              <v-switch
                v-model="basicForm.is_dual_wielder"
                label="二刀流"
                density="compact"
                hide-details
              ></v-switch>
            </v-col>
          </v-row>
          <v-alert v-if="editError" type="error" variant="tonal" class="mt-2">
            {{ editError }}
          </v-alert>
        </v-card-text>
        <v-card-actions>
          <v-spacer></v-spacer>
          <v-btn @click="basicEditDialog = false">キャンセル</v-btn>
          <v-btn color="action" variant="flat" :loading="saving" @click="saveBasicInfo">保存</v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>

    <!-- ■ 守備値編集ダイアログ -->
    <v-dialog v-model="defenseEditDialog" max-width="900px" persistent>
      <v-card>
        <v-card-title>守備値を編集</v-card-title>
        <v-card-text>
          <v-table density="compact">
            <thead>
              <tr>
                <th>ポジション</th>
                <th>範囲</th>
                <th>エラーランク</th>
                <th>送球</th>
                <th></th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="(d, idx) in defenseForm" :key="idx">
                <td>
                  <v-text-field
                    v-model="d.position"
                    density="compact"
                    hide-details
                    variant="underlined"
                    style="min-width: 60px"
                  ></v-text-field>
                </td>
                <td>
                  <v-text-field
                    v-model.number="d.range_value"
                    type="number"
                    density="compact"
                    hide-details
                    variant="underlined"
                    style="min-width: 60px"
                  ></v-text-field>
                </td>
                <td>
                  <v-text-field
                    v-model="d.error_rank"
                    density="compact"
                    hide-details
                    variant="underlined"
                    style="min-width: 60px"
                  ></v-text-field>
                </td>
                <td>
                  <v-text-field
                    v-model="d.throwing"
                    density="compact"
                    hide-details
                    variant="underlined"
                    style="min-width: 60px"
                  ></v-text-field>
                </td>
                <td>
                  <v-btn
                    icon
                    size="x-small"
                    color="danger-ink"
                    variant="outlined"
                    @click="removeDefenseRow(idx)"
                  >
                    <v-icon>mdi-delete-outline</v-icon>
                  </v-btn>
                </td>
              </tr>
            </tbody>
          </v-table>
          <v-btn size="small" prepend-icon="mdi-plus" class="mt-2" @click="addDefenseRow"
            >行を追加</v-btn
          >
          <v-alert v-if="editError" type="error" variant="tonal" class="mt-2">
            {{ editError }}
          </v-alert>
        </v-card-text>
        <v-card-actions>
          <v-spacer></v-spacer>
          <v-btn @click="defenseEditDialog = false">キャンセル</v-btn>
          <v-btn color="action" variant="flat" :loading="saving" @click="saveDefenses">保存</v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>

    <!-- ■ カード画像ライトボックス -->
    <v-dialog v-model="imageDialog" max-width="90vw">
      <v-card>
        <v-card-actions>
          <v-spacer />
          <v-btn icon @click="imageDialog = false"><v-icon>mdi-close</v-icon></v-btn>
        </v-card-actions>
        <v-img v-if="card" :src="card.image_url ?? ''" max-height="85vh" contain />
      </v-card>
    </v-dialog>

    <!-- ■ 特徴・能力編集ダイアログ -->
    <v-dialog v-model="traitEditDialog" max-width="640px" persistent>
      <v-card>
        <v-card-title>特徴・能力を編集</v-card-title>
        <v-card-text>
          <!-- 特徴 -->
          <div class="text-subtitle-2 mb-2">特徴</div>
          <div class="d-flex flex-wrap gap-1 mb-2">
            <v-chip
              v-for="(t, idx) in traitForm"
              :key="idx"
              closable
              @click:close="removeTrait(idx)"
              size="small"
            >
              <template v-if="t.condition_name">{{ t.condition_name }}/</template>{{ t.name }}
            </v-chip>
          </div>
          <v-row density="compact">
            <v-col cols="5">
              <v-text-field
                v-model.number="newTraitDefId"
                label="特徴定義ID"
                type="number"
                density="compact"
                hide-details
              ></v-text-field>
            </v-col>
            <v-col cols="4">
              <v-text-field
                v-model="newTraitRole"
                label="ロール"
                density="compact"
                hide-details
              ></v-text-field>
            </v-col>
            <v-col cols="3">
              <v-btn size="small" prepend-icon="mdi-plus" @click="addTrait">追加</v-btn>
            </v-col>
          </v-row>

          <v-divider class="my-3"></v-divider>

          <!-- 能力 -->
          <div class="text-subtitle-2 mb-2">能力</div>
          <div class="d-flex flex-wrap gap-1 mb-2">
            <v-chip
              v-for="(a, idx) in abilityForm"
              :key="idx"
              closable
              @click:close="removeAbility(idx)"
              size="small"
              color="state-neutral"
              variant="flat"
            >
              <template v-if="a.condition_name">{{ a.condition_name }}/</template>{{ a.name }}
            </v-chip>
          </div>
          <v-row density="compact">
            <v-col cols="5">
              <v-text-field
                v-model.number="newAbilityDefId"
                label="能力定義ID"
                type="number"
                density="compact"
                hide-details
              ></v-text-field>
            </v-col>
            <v-col cols="4">
              <v-text-field
                v-model="newAbilityRole"
                label="ロール"
                density="compact"
                hide-details
              ></v-text-field>
            </v-col>
            <v-col cols="3">
              <v-btn size="small" prepend-icon="mdi-plus" @click="addAbility">追加</v-btn>
            </v-col>
          </v-row>

          <v-divider class="my-3"></v-divider>

          <!-- 固有特徴 -->
          <div class="text-subtitle-2 mb-2">固有特徴 (unique_traits)</div>
          <v-textarea
            v-model="uniqueTraitsForm"
            density="compact"
            rows="3"
            hide-details
          ></v-textarea>

          <v-alert v-if="editError" type="error" variant="tonal" class="mt-2">
            {{ editError }}
          </v-alert>
        </v-card-text>
        <v-card-actions>
          <v-spacer></v-spacer>
          <v-btn @click="traitEditDialog = false">キャンセル</v-btn>
          <v-btn color="action" variant="flat" :loading="saving" @click="saveTraits">保存</v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>
  </PageLayout>
</template>

<script setup lang="ts">
import { computed, ref, onMounted } from 'vue'
import { useRoute } from 'vue-router'
import axios from '@/plugins/axios'
import BattingTable from '@/components/BattingTable.vue'
import AsyncState from '@/components/shared/AsyncState.vue'
import PageLayout from '@/components/shared/PageLayout.vue'
import { useAuth } from '@/composables/useAuth'
import { useAppBarTitle } from '@/composables/useAppBarTitle'
import { cardVersionText } from '@/lib/cardVersion'
import { useI18n } from 'vue-i18n'
import { normalKindsLabel } from '@/lib/contractLabel'

const HANDEDNESS_MAP: Record<string, string> = {
  right_throw: '右投',
  left_throw: '左投',
  right_bat: '右打',
  left_bat: '左打',
  switch_bat: '両打',
}

function handednessToJa(val: string | null | undefined): string {
  if (!val) return '—'
  return val
    .split('/')
    .map((part) => HANDEDNESS_MAP[part] ?? part)
    .join('/')
}

interface DefenseItem {
  id?: number
  position: string
  range_value: number
  error_rank: string
  throwing: string | null
}

interface TraitItem {
  id?: number
  name: string
  description: string | null
  role: string | null
  condition_name: string | null
  condition_description: string | null
  trait_definition_id?: number
  category?: string | null
}

interface AbilityItem {
  id?: number
  name: string
  description: string | null
  role: string | null
  condition_name: string | null
  condition_description: string | null
  ability_definition_id?: number
}

interface CostItem {
  cost_name: string
  is_current: boolean
  normal_cost: number | null
  pitcher_only_cost: number | null
  fielder_only_cost: number | null
  relief_only_cost: number | null
  two_way_cost: number | null
}

interface PlayerCardDetail {
  id: number
  card_type: 'pitcher' | 'batter'
  handedness: string | null
  speed: number
  bunt: number
  steal_start: number
  steal_end: number
  injury_rate: number
  is_pitcher: boolean
  is_relief_only: boolean
  is_closer: boolean
  is_switch_hitter: boolean
  is_dual_wielder: boolean
  starter_stamina: number | null
  relief_stamina: number | null
  biorhythm_period: string | null
  unique_traits: string | null
  injury_traits: Record<string, unknown> | null
  image_url: string | null
  variant?: string | null
  version_label?: string | null
  player: { id: number; name: string; number: string } | null
  card_set: { id: number; name: string } | null
  defenses: DefenseItem[]
  trait_list: TraitItem[]
  ability_list: AbilityItem[]
  batting_table: string[][]
  pitching_table: string[]
  cost?: number | null
  costs?: CostItem[]
  normal_cost_contract_kinds?: string[]
  normal_cost_column_hidden?: boolean
}

const route = useRoute()
const { isCommissioner } = useAuth()
const card = ref<PlayerCardDetail | null>(null)
const { t } = useI18n()
// 今のコストの版が 2027 の版の時は、「通常」の列を契約の呼び名（投手契約・野手契約）で出す
// 通常の値で保存できる契約が無い選手は、2027 の版の行しか無ければ列ごと出さない（判定はサーバー）
const showNormalColumn = computed(() => !card.value?.normal_cost_column_hidden)
const normalCostHeader = computed(
  () => normalKindsLabel(t, card.value?.normal_cost_contract_kinds) ?? '通常',
)
const loading = ref(true)
const fetchFailed = ref(false)
const errorMessage = '選手カードの取得に失敗しました'

// ヘッダーバー: タイトル=選手名、サブタイトル=背番号 ・ カードセット、戻り先=選手カード（取得前・失敗時も戻れるよう常に宣言する）
useAppBarTitle(() => {
  const number = card.value?.player?.number
  const cardSetName = card.value?.card_set?.name
  const cardSet = cardSetName ? cardVersionText(cardSetName, card.value) : undefined
  const subtitle = [number ? `#${number}` : '', cardSet ?? ''].filter(Boolean).join(' ・ ')
  return {
    title: card.value?.player?.name ?? '選手カード詳細',
    subtitle: subtitle || null,
    back: { to: '/player-cards', label: '選手カード' },
  }
})
const saving = ref(false)
const editError = ref('')
const imageDialog = ref(false)

// --- Basic edit dialog ---
const basicEditDialog = ref(false)
const basicForm = ref({
  card_type: 'batter' as 'pitcher' | 'batter',
  handedness: '' as string | null,
  speed: 3,
  bunt: 5,
  steal_start: 10,
  steal_end: 10,
  injury_rate: 3,
  biorhythm_period: '' as string | null,
  starter_stamina: null as number | null,
  relief_stamina: null as number | null,
  is_relief_only: false,
  is_closer: false,
  is_switch_hitter: false,
  is_dual_wielder: false,
})

// --- Defense edit dialog ---
const defenseEditDialog = ref(false)
const defenseForm = ref<DefenseItem[]>([])
const deletedDefenseIds = ref<number[]>([])

// --- Trait edit dialog ---
const traitEditDialog = ref(false)
const traitForm = ref<TraitItem[]>([])
const abilityForm = ref<AbilityItem[]>([])
const deletedTraitIds = ref<number[]>([])
const deletedAbilityIds = ref<number[]>([])
const newTraitDefId = ref<number | null>(null)
const newTraitRole = ref('')
const newAbilityDefId = ref<number | null>(null)
const newAbilityRole = ref('')
const uniqueTraitsForm = ref('')

onMounted(() => {
  fetchCard()
})

async function fetchCard() {
  loading.value = true
  fetchFailed.value = false
  try {
    const id = route.params.id
    const response = await axios.get<PlayerCardDetail>(`/player_cards/${id}`)
    card.value = response.data
  } catch (error) {
    fetchFailed.value = true
    console.error('Error fetching player card:', error)
  } finally {
    loading.value = false
  }
}

// ---- Trait tooltip helper ----
function traitTooltip(t: TraitItem): string {
  const parts = []
  if (t.condition_description) parts.push(`条件: ${t.condition_description}`)
  if (t.description) parts.push(t.description)
  return parts.join('\n')
}

// ---- Pitching cell class (prototype準拠) ----
function pitchCellClass(val: string): string {
  if (val.includes('*')) return 'p-cell-wp'
  const n = parseInt(val)
  if (n >= 1 && n <= 5) return `p-cell-${n}`
  return 'p-cell-6'
}

// ---- Basic info ----
function openBasicEditDialog() {
  if (!card.value) return
  basicForm.value = {
    card_type: card.value.card_type,
    handedness: card.value.handedness,
    speed: card.value.speed,
    bunt: card.value.bunt,
    steal_start: card.value.steal_start,
    steal_end: card.value.steal_end,
    injury_rate: card.value.injury_rate,
    biorhythm_period: card.value.biorhythm_period,
    starter_stamina: card.value.starter_stamina,
    relief_stamina: card.value.relief_stamina,
    is_relief_only: card.value.is_relief_only,
    is_closer: card.value.is_closer,
    is_switch_hitter: card.value.is_switch_hitter,
    is_dual_wielder: card.value.is_dual_wielder,
  }
  editError.value = ''
  basicEditDialog.value = true
}

async function saveBasicInfo() {
  saving.value = true
  editError.value = ''
  try {
    const id = route.params.id
    const response = await axios.patch<PlayerCardDetail>(`/player_cards/${id}`, {
      player_card: basicForm.value,
    })
    card.value = response.data
    basicEditDialog.value = false
  } catch (error: unknown) {
    editError.value = extractErrorMessage(error)
  } finally {
    saving.value = false
  }
}

// ---- Defense ----
function openDefenseEditDialog() {
  if (!card.value) return
  defenseForm.value = card.value.defenses.map((d) => ({ ...d }))
  deletedDefenseIds.value = []
  editError.value = ''
  defenseEditDialog.value = true
}

function addDefenseRow() {
  defenseForm.value.push({ position: '', range_value: 3, error_rank: 'B', throwing: null })
}

function removeDefenseRow(idx: number) {
  const d = defenseForm.value[idx]
  if (d.id) deletedDefenseIds.value.push(d.id)
  defenseForm.value.splice(idx, 1)
}

async function saveDefenses() {
  saving.value = true
  editError.value = ''
  try {
    const id = route.params.id
    const attrs = [
      ...defenseForm.value.map((d) => ({
        id: d.id,
        position: d.position,
        range_value: d.range_value,
        error_rank: d.error_rank,
        throwing: d.throwing || null,
      })),
      ...deletedDefenseIds.value.map((did) => ({ id: did, _destroy: true })),
    ]
    const response = await axios.patch<PlayerCardDetail>(`/player_cards/${id}`, {
      player_card: { player_card_defenses_attributes: attrs },
    })
    card.value = response.data
    defenseEditDialog.value = false
  } catch (error: unknown) {
    editError.value = extractErrorMessage(error)
  } finally {
    saving.value = false
  }
}

// ---- Traits & Abilities ----
function openTraitEditDialog() {
  if (!card.value) return
  traitForm.value = card.value.trait_list.map((t) => ({ ...t }))
  abilityForm.value = card.value.ability_list.map((a) => ({ ...a }))
  deletedTraitIds.value = []
  deletedAbilityIds.value = []
  uniqueTraitsForm.value = card.value.unique_traits ?? ''
  newTraitDefId.value = null
  newTraitRole.value = ''
  newAbilityDefId.value = null
  newAbilityRole.value = ''
  editError.value = ''
  traitEditDialog.value = true
}

function addTrait() {
  if (!newTraitDefId.value) return
  traitForm.value.push({
    trait_definition_id: newTraitDefId.value,
    name: `定義ID:${newTraitDefId.value}`,
    description: null,
    role: newTraitRole.value || null,
    condition_name: null,
    condition_description: null,
  })
  newTraitDefId.value = null
  newTraitRole.value = ''
}

function removeTrait(idx: number) {
  const t = traitForm.value[idx]
  if (t.id) deletedTraitIds.value.push(t.id)
  traitForm.value.splice(idx, 1)
}

function addAbility() {
  if (!newAbilityDefId.value) return
  abilityForm.value.push({
    ability_definition_id: newAbilityDefId.value,
    name: `定義ID:${newAbilityDefId.value}`,
    description: null,
    role: newAbilityRole.value || null,
    condition_name: null,
    condition_description: null,
  })
  newAbilityDefId.value = null
  newAbilityRole.value = ''
}

function removeAbility(idx: number) {
  const a = abilityForm.value[idx]
  if (a.id) deletedAbilityIds.value.push(a.id)
  abilityForm.value.splice(idx, 1)
}

async function saveTraits() {
  saving.value = true
  editError.value = ''
  try {
    const id = route.params.id
    const traitAttrs = [
      ...traitForm.value
        .filter((t) => !t.id)
        .map((t) => ({
          trait_definition_id: t.trait_definition_id,
          role: t.role,
        })),
      ...deletedTraitIds.value.map((tid) => ({ id: tid, _destroy: true })),
    ]
    const abilityAttrs = [
      ...abilityForm.value
        .filter((a) => !a.id)
        .map((a) => ({
          ability_definition_id: a.ability_definition_id,
          role: a.role,
        })),
      ...deletedAbilityIds.value.map((aid) => ({ id: aid, _destroy: true })),
    ]
    const response = await axios.patch<PlayerCardDetail>(`/player_cards/${id}`, {
      player_card: {
        unique_traits: uniqueTraitsForm.value || null,
        player_card_traits_attributes: traitAttrs,
        player_card_abilities_attributes: abilityAttrs,
      },
    })
    card.value = response.data
    traitEditDialog.value = false
  } catch (error: unknown) {
    editError.value = extractErrorMessage(error)
  } finally {
    saving.value = false
  }
}

// ---- Utilities ----
function extractErrorMessage(error: unknown): string {
  if (
    error &&
    typeof error === 'object' &&
    'response' in error &&
    error.response &&
    typeof error.response === 'object' &&
    'data' in error.response
  ) {
    const data = error.response.data as { errors?: string[] }
    return data.errors?.join(', ') || '保存に失敗しました'
  }
  return '保存に失敗しました'
}
</script>

<style scoped>
/* ── 種別チップ（基本情報の見出し行） ── */
.type-chip-header {
  padding: 2px 9px;
  border-radius: 10px;
  font-size: 0.75em;
  font-weight: bold;
  display: inline-block;
}

.type-chip-header.pitcher {
  background: rgb(var(--v-theme-tag-pitcher));
  color: rgb(var(--v-theme-on-tag-pitcher));
}

.type-chip-header.batter {
  background: rgb(var(--v-theme-tag-fielder));
  color: rgb(var(--v-theme-on-tag-fielder));
}

/* ── デタイルボディ ── */
.detail-body {
  padding: 10px 14px;
}

/* ── セクションヘッダー行 ── */
.section-header-row {
  display: flex;
  align-items: center;
  gap: 8px;
  margin-bottom: 8px;
}

.section-header-title {
  font-size: 0.85em;
  font-weight: bold;
  color: rgb(var(--v-theme-on-surface-variant));
  background: rgb(var(--v-theme-surface-variant));
  padding: 3px 10px;
  border-radius: 3px;
}

/* ── 上段: 画像 + 基本情報 ── */
.detail-top {
  display: flex;
  gap: 12px;
  margin-bottom: 10px;
}

.card-img-wrap {
  flex-shrink: 0;
  width: 108px;
}

.card-img-clickable {
  width: 108px;
  height: 150px;
  overflow: hidden;
  border: 1px solid rgb(var(--v-theme-border-strong));
  cursor: zoom-in;
  transition:
    box-shadow 0.15s ease,
    transform 0.15s ease;
}

.card-img-clickable:hover {
  box-shadow: 0 2px 8px rgba(0, 0, 0, 0.25);
  transform: scale(1.02);
}

.card-img-placeholder {
  width: 108px;
  height: 150px;
  background: rgb(var(--v-theme-surface-variant));
  border: 2px solid rgb(var(--v-theme-border-strong));
  border-radius: 4px;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  color: rgb(var(--v-theme-on-surface-variant));
  font-size: 0.73em;
  text-align: center;
  gap: 4px;
}

.basic-info-grid {
  flex: 1;
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  gap: 4px 10px;
  align-content: start;
}

.info-item {
}

.info-label {
  font-size: 0.68em;
  color: rgb(var(--v-theme-on-surface-variant));
  line-height: 1.2;
}

.info-val {
  font-size: 0.9em;
  font-weight: bold;
  color: rgb(var(--v-theme-on-surface));
}

.flag-row {
  grid-column: 1 / -1;
  display: flex;
  flex-wrap: wrap;
  gap: 4px;
  margin-top: 4px;
}

.flag-chip {
  padding: 1px 7px;
  border-radius: 8px;
  font-size: 0.71em;
  font-weight: bold;
}

.chip-closer {
  background: rgb(var(--v-theme-state-todo));
  color: rgb(var(--v-theme-on-state-todo));
  border: 1px solid rgb(var(--v-theme-border-strong));
}

.chip-relief {
  background: rgb(var(--v-theme-state-info));
  color: rgb(var(--v-theme-on-state-info));
  border: 1px solid rgb(var(--v-theme-border-strong));
}

.chip-switch {
  background: rgb(var(--v-theme-state-done));
  color: rgb(var(--v-theme-on-state-done));
  border: 1px solid rgb(var(--v-theme-border-strong));
}

.chip-dual {
  background: rgb(var(--v-theme-state-neutral));
  color: rgb(var(--v-theme-on-state-neutral));
  border: 1px solid rgb(var(--v-theme-border-strong));
}

/* ── 中段: 守備値 + 特徴 ── */
.detail-mid {
  display: flex;
  gap: 8px;
  margin-bottom: 8px;
}

.section-box {
  border: 1px solid rgb(var(--v-theme-border-strong));
  border-radius: 4px;
  overflow: hidden;
  flex: 1;
}

.defense-box {
  flex: 0 0 260px;
}

.section-title-bar {
  background: rgb(var(--v-theme-surface-variant));
  color: rgb(var(--v-theme-on-surface-variant));
  padding: 4px 10px;
  font-size: 0.74em;
  font-weight: bold;
  letter-spacing: 0.04em;
  border-bottom: 1px solid rgb(var(--v-theme-border-strong));
  display: flex;
  align-items: center;
}

.section-body {
  padding: 6px 8px;
}

/* ── 守備テーブル ── */
.def-table {
  width: 100%;
  border-collapse: collapse;
  font-size: 0.8em;
}

.def-table th {
  padding: 2px 6px;
  text-align: center;
  color: rgb(var(--v-theme-on-surface-variant));
  font-size: 0.82em;
  font-weight: normal;
  border-bottom: 1px solid rgb(var(--v-theme-border-strong));
  white-space: nowrap;
}

.def-table th:first-child {
  text-align: left;
}

.def-table td {
  padding: 2px 6px;
  text-align: center;
  border-bottom: 1px solid rgb(var(--v-theme-border-strong));
}

.def-table td:first-child {
  text-align: left;
  font-weight: bold;
}

.def-table tr:last-child td {
  border-bottom: none;
}

/* ── 特徴チップ ── */
.trait-chips {
  display: flex;
  flex-wrap: wrap;
  gap: 3px;
}

.trait-chip {
  background: rgb(var(--v-theme-surface-variant));
  border: 1px solid rgb(var(--v-theme-border-strong));
  padding: 2px 7px;
  border-radius: 3px;
  font-size: 0.75em;
  color: rgb(var(--v-theme-on-surface-variant));
  cursor: default;
}

.ability-chip {
  background: rgb(var(--v-theme-surface-variant));
  border: 1px solid rgb(var(--v-theme-border-strong));
  padding: 2px 7px;
  border-radius: 3px;
  font-size: 0.75em;
  color: rgb(var(--v-theme-on-surface-variant));
}

.chip-section-label {
  font-size: 0.67em;
  color: rgb(var(--v-theme-on-surface-variant));
  display: block;
  margin: 4px 0 2px;
}

.condition-text {
  color: rgb(var(--v-theme-on-surface-variant));
}

.unique-traits-box {
  font-size: 0.76em;
  color: rgb(var(--v-theme-on-surface-variant));
  background: rgb(var(--v-theme-surface-variant));
  border: 1px solid rgb(var(--v-theme-border-strong));
  border-radius: 3px;
  padding: 4px 7px;
}

/* ── 投球P列 ── */
.pitch-bar {
  display: flex;
  flex-wrap: wrap;
  gap: 3px;
  padding: 4px 0;
}

.pitch-cell {
  min-width: 34px;
  padding: 2px 4px;
  text-align: center;
  border-radius: 3px;
  font-size: 0.76em;
  font-weight: bold;
  border: 1px solid;
  position: relative;
}

.p-idx {
  font-size: 0.62em;
  color: rgb(var(--v-theme-on-surface-variant));
  display: block;
  line-height: 1;
  margin-bottom: 1px;
}

.p-cell-1 {
  background: rgb(var(--v-theme-state-info));
  border-color: rgb(var(--v-theme-border-strong));
  color: rgb(var(--v-theme-on-state-info));
}
.p-cell-2 {
  background: rgb(var(--v-theme-state-done));
  border-color: rgb(var(--v-theme-border-strong));
  color: rgb(var(--v-theme-on-state-done));
}
.p-cell-3 {
  background: rgb(var(--v-theme-state-todo));
  border-color: rgb(var(--v-theme-border-strong));
  color: rgb(var(--v-theme-on-state-todo));
}
.p-cell-4 {
  background: rgb(var(--v-theme-state-warn));
  border-color: rgb(var(--v-theme-border-strong));
  color: rgb(var(--v-theme-on-state-warn));
}
.p-cell-5 {
  background: rgb(var(--v-theme-state-neutral));
  border-color: rgb(var(--v-theme-border-strong));
  color: rgb(var(--v-theme-on-state-neutral));
}
.p-cell-6 {
  background: rgb(var(--v-theme-tag-fielder));
  border-color: rgb(var(--v-theme-border-strong));
  color: rgb(var(--v-theme-on-tag-fielder));
}
.p-cell-wp {
  background: rgb(var(--v-theme-tag-pitcher));
  border-color: rgb(var(--v-theme-border-strong));
  color: rgb(var(--v-theme-on-tag-pitcher));
  font-style: italic;
}

/* ── 現行コスト強調 ── */
.cost-row-current {
  background: rgb(var(--v-theme-state-todo));
  font-weight: bold;
}

.cost-row-current td {
  color: rgb(var(--v-theme-on-state-todo));
}

.cost-current-badge {
  display: inline-block;
  background: rgb(var(--v-theme-state-todo));
  color: rgb(var(--v-theme-on-state-todo));
  font-size: 0.65em;
  font-weight: bold;
  padding: 0px 5px;
  border-radius: 3px;
  margin-left: 4px;
  vertical-align: middle;
}
</style>
