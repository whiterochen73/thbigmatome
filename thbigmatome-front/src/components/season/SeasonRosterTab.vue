<!-- eslint-disable vue/valid-v-slot -->
<template>
  <div>
    <v-row
      v-if="keyPlayerSelectable && !readonly && canSetKeyPlayer"
      class="mt-2"
      data-testid="key-player-card"
    >
      <v-col cols="12">
        <v-card variant="outlined">
          <v-card-title class="d-flex">
            {{ t('activeRoster.keyPlayerSelection') }}
            <v-spacer></v-spacer>
            <v-btn
              color="action"
              variant="flat"
              :prepend-icon="gameDayActions ? 'mdi-content-save-outline' : undefined"
              @click="saveKeyPlayer"
            >
              {{ t('activeRoster.saveKeyPlayer') }}
            </v-btn>
          </v-card-title>
          <v-card-text>
            <v-select
              v-model="selectedKeyPlayerId"
              :items="availableKeyPlayers"
              item-title="player_name"
              item-value="team_membership_id"
              :label="t('activeRoster.selectKeyPlayer')"
              :hint="t('activeRoster.selectKeyPlayerHint')"
              clearable
            ></v-select>
          </v-card-text>
        </v-card>
      </v-col>
    </v-row>

    <AbsenceInfo
      :season-id="seasonId"
      :current-date="currentDateFormatted"
      ref="absenceInfo"
      class="mt-2"
    />

    <PromotionCooldownInfo
      :cooldown-players="cooldownPlayers"
      :current-date="currentDateFormatted"
      class="mt-2"
    />

    <!-- 離脱終了間近の選手通知 -->
    <v-row v-if="nearEndAbsencePlayers.length > 0" class="mt-2">
      <v-col cols="12">
        <v-alert type="info" density="compact" elevation="2">
          <template #title>
            {{ t('activeRoster.absenceEndingSoon') }}
          </template>
          <p v-for="player in nearEndAbsencePlayers" :key="player.team_membership_id" class="mb-0">
            {{ player.player_name ?? '(名前未設定)' }}:
            {{ t(`enums.player_absence.absence_type.${player.absence_info!.absence_type}`) }}
            — {{ t('activeRoster.remainingDays', { days: player.absence_info!.remaining_days }) }}
          </p>
        </v-alert>
      </v-col>
    </v-row>

    <!-- 1軍制限サマリー alerts -->
    <v-row class="mt-2">
      <v-col cols="12">
        <v-alert
          v-if="firstSquadCostLimit !== null && firstSquadTotalCost > firstSquadCostLimit"
          type="warning"
          density="compact"
          class="mb-2"
        >
          {{
            t('activeRoster.costLimitExceeded', {
              cost: firstSquadTotalCost,
              limit: firstSquadCostLimit,
            })
          }}
        </v-alert>
        <v-alert
          v-if="firstSquadCostLimit === null && firstSquadPlayers.length > 0"
          type="error"
          density="compact"
          class="mb-2"
        >
          {{ t('activeRoster.belowMinimumPlayers', { min: FIRST_SQUAD_MIN_PLAYERS }) }}
        </v-alert>
        <v-alert
          v-if="outsideWorldFirstSquadCount > OUTSIDE_WORLD_LIMIT"
          type="warning"
          density="compact"
          class="mb-2"
        >
          {{
            t('activeRoster.outsideWorldLimitExceeded', {
              count: outsideWorldFirstSquadCount,
              limit: OUTSIDE_WORLD_LIMIT,
            })
          }}
        </v-alert>
      </v-col>
    </v-row>

    <!-- コストバー -->
    <v-row class="mt-1 mb-1">
      <v-col cols="12">
        <div class="d-flex justify-space-between align-center mb-1 text-body-2">
          <span>
            <strong>{{ t('seasonRosterTab.firstSquadCostLabel') }}: </strong>
            <span
              class="d-inline-flex align-center ga-1 font-weight-bold text-no-wrap"
              :class="costState ? `text-${LIMIT_APPEARANCE[costState].color}` : undefined"
              data-testid="cost-status"
            >
              <LimitMark :state="costState" />
              {{ firstSquadTotalCost }} / {{ firstSquadCostLimit ?? '-' }}
            </span>
          </span>
          <span class="text-caption d-flex align-center justify-end flex-wrap ga-2">
            <span
              class="d-inline-flex align-center ga-1 font-weight-bold text-no-wrap"
              :class="`text-${LIMIT_APPEARANCE[countState].color}`"
              data-testid="count-status"
            >
              <LimitMark :state="countState" :size="16" />
              {{ firstSquadPlayers.length }}/{{ MAX_FIRST_SQUAD_PLAYERS }}人
            </span>
            <span
              class="d-inline-flex align-center ga-1 font-weight-bold text-no-wrap"
              :class="`text-${LIMIT_APPEARANCE[outsideState].color}`"
              data-testid="outside-status"
            >
              <LimitMark :state="outsideState" :size="16" />
              {{
                t('activeRoster.outsideWorldCount', {
                  count: outsideWorldFirstSquadCount,
                  max: OUTSIDE_WORLD_LIMIT,
                })
              }}
            </span>
            <span class="text-no-wrap on-surface-variant" data-testid="outside-breakdown"
              >（{{ formatOutsideWorldBreakdown(outsideBreakdown) }}）</span
            >
            <v-tooltip location="top" max-width="260">
              <template #activator="{ props }">
                <v-icon v-bind="props" size="x-small" class="on-surface-variant"
                  >mdi-help-circle-outline</v-icon
                >
              </template>
              <span
                >外の世界枠：チーム種別によって異なります。通常チームは東方以外（ハチナイ・球詠・オリジナル等）、ハチナイチームは東方・オリジナルの選手が外枠になります。1軍に最大4人まで登録できます。</span
              >
            </v-tooltip>
          </span>
        </div>
        <v-progress-linear
          v-if="firstSquadCostLimit"
          :model-value="costBarValue"
          :color="costBarColor"
          height="8"
          rounded
        />
      </v-col>
    </v-row>

    <!-- 凡例 -->
    <v-row class="mb-2">
      <v-col cols="12">
        <div class="d-flex flex-wrap ga-2">
          <v-chip size="small" variant="flat" color="state-neutral" prepend-icon="mdi-lock">{{
            t('seasonRosterTab.specialLabel')
          }}</v-chip>
          <v-chip
            size="small"
            variant="flat"
            :color="ABSENCE_APPEARANCE.injury.color"
            :prepend-icon="ABSENCE_APPEARANCE.injury.icon"
          >
            {{ t('activeRoster.legend.injury') }}
          </v-chip>
          <v-chip
            size="small"
            variant="flat"
            :color="ABSENCE_APPEARANCE.suspension.color"
            :prepend-icon="ABSENCE_APPEARANCE.suspension.icon"
          >
            {{ t('activeRoster.legend.suspension') }}
          </v-chip>
          <v-chip
            size="small"
            variant="flat"
            :color="ABSENCE_APPEARANCE.reconditioning.color"
            :prepend-icon="ABSENCE_APPEARANCE.reconditioning.icon"
          >
            {{ t('activeRoster.legend.reconditioning') }}
          </v-chip>
          <v-chip
            size="small"
            variant="flat"
            :color="ABSENCE_APPEARANCE.cooldown.color"
            :prepend-icon="ABSENCE_APPEARANCE.cooldown.icon"
          >
            {{ t('activeRoster.legend.cooldown') }}
          </v-chip>
          <v-chip size="small" variant="flat" color="state-info" prepend-icon="mdi-earth">{{
            t('seasonRosterTab.outsideWorldLabel')
          }}</v-chip>
        </div>
      </v-col>
    </v-row>

    <!-- 1軍 / 2軍 2カラム -->
    <v-row align="start">
      <!-- 1軍 -->
      <v-col cols="12" md="6">
        <v-card variant="outlined">
          <v-card-title>
            <div class="d-flex align-center">
              <v-icon class="mr-1" color="primary">mdi-star</v-icon>
              {{ t('activeRoster.firstSquad') }}
              <v-spacer />
              <span class="text-body-2 text-medium-emphasis">
                {{ firstSquadPlayers.length }}/{{ MAX_FIRST_SQUAD_PLAYERS }}
              </span>
            </div>
          </v-card-title>
          <v-card-text class="pa-0">
            <v-table density="compact" class="roster-table">
              <thead>
                <tr>
                  <th class="text-left">#</th>
                  <th class="text-left">{{ t('activeRoster.headers.name') }}</th>
                  <th class="text-left">{{ t('activeRoster.headers.position') }}</th>
                  <th class="text-left">{{ t('activeRoster.headers.cost_type') }}</th>
                  <th class="text-right">{{ t('activeRoster.headers.cost') }}</th>
                  <th class="text-left">{{ t('seasonRosterTab.statusHeader') }}</th>
                  <th></th>
                </tr>
              </thead>
              <tbody>
                <template v-for="group in firstSquadGroups" :key="group.label">
                  <tr class="group-header-row">
                    <td colspan="7">{{ group.label }}</td>
                  </tr>
                  <tr
                    v-for="item in group.players"
                    :key="item.team_membership_id"
                    :class="getFirstSquadRowClass(item)"
                  >
                    <td class="text-caption">{{ item.number }}</td>
                    <td>
                      <div class="d-flex flex-column">
                        <div class="d-flex align-center flex-wrap ga-1">
                          <PlayerNameLink
                            :player-id="item.player_id"
                            :player-name="item.player_name"
                            :player-card-id="item.player_card_id ?? undefined"
                            :cost-type="item.selected_cost_type"
                          />
                          <v-icon v-if="isKeyPlayer(item)" color="link" size="x-small"
                            >mdi-star</v-icon
                          >
                          <v-chip
                            v-if="item.is_outside_world"
                            size="x-small"
                            color="state-info"
                            variant="flat"
                            prepend-icon="mdi-earth"
                            >{{ t('seasonRosterTab.outsideWorldShort') }}</v-chip
                          >
                        </div>
                        <div
                          v-if="item.player_types && item.player_types.length"
                          class="d-flex flex-wrap ga-1 mt-1"
                        >
                          <v-chip
                            v-for="pt in item.player_types"
                            :key="pt"
                            size="x-small"
                            variant="outlined"
                            density="compact"
                            >{{ pt }}</v-chip
                          >
                        </div>
                      </div>
                    </td>
                    <td class="text-caption">
                      {{ item.position ? t(`baseball.shortPositions.${item.position}`) : '—' }}
                    </td>
                    <td>
                      <v-chip
                        v-if="item.selected_cost_type && item.selected_cost_type !== 'normal_cost'"
                        size="x-small"
                        variant="flat"
                        :color="contractChipColor(item.selected_cost_type)"
                      >
                        {{ t(`baseball.construction.${item.selected_cost_type}`) }}
                      </v-chip>
                    </td>
                    <td class="text-right text-caption font-weight-bold">
                      <v-chip
                        v-if="item.opener_surcharge === 1"
                        size="x-small"
                        variant="flat"
                        color="state-warn"
                        class="mr-1"
                        data-testid="opener-surcharge-mark"
                        :aria-label="t('activeRoster.openerSurcharge')"
                        >+1</v-chip
                      >{{ item.cost }}
                    </td>
                    <td>
                      <v-tooltip
                        v-if="isKeyPlayer(item)"
                        :text="t('activeRoster.keyPlayerLocked')"
                        location="top"
                      >
                        <template #activator="{ props }">
                          <v-chip
                            v-bind="props"
                            size="x-small"
                            color="state-neutral"
                            variant="flat"
                            prepend-icon="mdi-lock"
                          >
                            {{ t('activeRoster.chip.special') }}
                          </v-chip>
                        </template>
                      </v-tooltip>
                      <v-tooltip
                        v-else-if="item.is_absent && item.absence_info"
                        :text="getAbsenceDetailTooltip(item)"
                        location="top"
                      >
                        <template #activator="{ props }">
                          <v-chip
                            v-bind="props"
                            size="x-small"
                            :color="getAbsenceColor(item)"
                            :prepend-icon="
                              ABSENCE_APPEARANCE[item.absence_info?.absence_type ?? '']?.icon
                            "
                            variant="flat"
                          >
                            {{ absenceStatusLabel(item) }}
                          </v-chip>
                        </template>
                      </v-tooltip>
                    </td>
                    <td>
                      <template v-if="!readonly">
                        <!-- 特例選手: 降格不可 -->
                        <v-tooltip
                          v-if="isKeyPlayer(item)"
                          :text="t('activeRoster.keyPlayerLocked')"
                          location="top"
                        >
                          <template #activator="{ props }">
                            <span v-bind="props">
                              <v-btn
                                size="x-small"
                                variant="outlined"
                                :style="{ borderColor: 'rgb(var(--v-theme-border-strong))' }"
                                rounded
                                disabled
                                class="demote-btn"
                              >
                                <v-icon>mdi-arrow-down</v-icon>
                              </v-btn>
                            </span>
                          </template>
                        </v-tooltip>
                        <!-- 離脱中: 降格ボタン有効+ツールチップ -->
                        <v-tooltip
                          v-else-if="item.is_absent && item.absence_info"
                          :text="getAbsenceDetailTooltip(item)"
                          location="top"
                        >
                          <template #activator="{ props }">
                            <v-btn
                              v-bind="props"
                              size="x-small"
                              variant="outlined"
                              :style="{ borderColor: 'rgb(var(--v-theme-border-strong))' }"
                              rounded
                              class="demote-btn"
                              @click="movePlayer(item, 'second')"
                            >
                              <v-icon :class="'on-' + getAbsenceColor(item)">mdi-arrow-down</v-icon>
                            </v-btn>
                          </template>
                        </v-tooltip>
                        <!-- 通常: 降格ボタン -->
                        <v-btn
                          v-else
                          size="x-small"
                          variant="outlined"
                          :style="{ borderColor: 'rgb(var(--v-theme-border-strong))' }"
                          rounded
                          class="demote-btn"
                          @click="movePlayer(item, 'second')"
                        >
                          <v-icon>mdi-arrow-down</v-icon>
                        </v-btn>
                      </template>
                    </td>
                  </tr>
                </template>
                <tr v-if="firstSquadPlayers.length === 0">
                  <td colspan="7" class="text-center py-4 text-caption text-medium-emphasis">
                    1軍選手が登録されていません。2軍の選手を昇格させてください。
                  </td>
                </tr>
              </tbody>
            </v-table>
          </v-card-text>
        </v-card>
      </v-col>

      <!-- 2軍 -->
      <v-col cols="12" md="6">
        <v-card variant="outlined">
          <v-card-title>
            <div class="d-flex align-center">
              <v-icon class="mr-1">mdi-account-multiple</v-icon>
              {{ t('activeRoster.secondSquad') }}
            </div>
          </v-card-title>
          <v-card-text class="pa-0">
            <v-table density="compact" class="roster-table">
              <thead>
                <tr>
                  <th></th>
                  <th class="text-left">#</th>
                  <th class="text-left">{{ t('activeRoster.headers.name') }}</th>
                  <th class="text-left">{{ t('activeRoster.headers.position') }}</th>
                  <th class="text-left">{{ t('activeRoster.headers.cost_type') }}</th>
                  <th class="text-right">{{ t('activeRoster.headers.cost') }}</th>
                  <th class="text-left">{{ t('seasonRosterTab.statusHeader') }}</th>
                </tr>
              </thead>
              <tbody>
                <tr
                  v-for="item in secondSquadPlayers"
                  :key="item.team_membership_id"
                  :class="getSecondSquadRowClass(item)"
                >
                  <td>
                    <template v-if="!readonly">
                      <!-- 再調整中: 昇格不可 -->
                      <v-tooltip
                        v-if="
                          item.is_absent &&
                          item.absence_info &&
                          item.absence_info.absence_type === 'reconditioning'
                        "
                        :text="t('activeRoster.reconditioningBlocked')"
                        location="top"
                      >
                        <template #activator="{ props }">
                          <v-chip
                            v-bind="props"
                            size="x-small"
                            :color="ABSENCE_APPEARANCE.reconditioning.color"
                            variant="flat"
                            :prepend-icon="ABSENCE_APPEARANCE.reconditioning.icon"
                          >
                            {{ t('activeRoster.chip.reconditioning') }}
                          </v-chip>
                        </template>
                      </v-tooltip>
                      <!-- 昇格クールダウン中。コミッショナーは確認して昇格できる -->
                      <div v-else-if="isPlayerOnCooldown(item)" class="d-flex align-center ga-1">
                        <v-tooltip :text="getCooldownTooltip(item)" location="top">
                          <template #activator="{ props }">
                            <v-chip
                              v-bind="props"
                              size="x-small"
                              :color="ABSENCE_APPEARANCE.cooldown.color"
                              variant="flat"
                              :prepend-icon="ABSENCE_APPEARANCE.cooldown.icon"
                            >
                              {{ t('activeRoster.chip.cooldown') }}
                            </v-chip>
                          </template>
                        </v-tooltip>
                        <v-btn
                          v-if="isCommissioner"
                          size="x-small"
                          variant="outlined"
                          :style="{ borderColor: 'rgb(var(--v-theme-border-strong))' }"
                          rounded
                          class="promote-btn"
                          data-testid="promote-cooldown"
                          :aria-label="t('activeRoster.cooldownConfirm.title')"
                          @click="promoteOnCooldown(item)"
                        >
                          <v-icon>mdi-arrow-up</v-icon>
                        </v-btn>
                      </div>
                      <!-- 離脱中(負傷/出場停止): 昇格ボタン有効+ツールチップ -->
                      <v-tooltip
                        v-else-if="item.is_absent && item.absence_info"
                        :text="getAbsenceDetailTooltip(item)"
                        location="top"
                      >
                        <template #activator="{ props }">
                          <v-btn
                            v-bind="props"
                            size="x-small"
                            variant="outlined"
                            :style="{ borderColor: 'rgb(var(--v-theme-border-strong))' }"
                            rounded
                            class="promote-btn"
                            @click="handlePromotePlayer(item)"
                          >
                            <v-icon :class="'on-' + getAbsenceColor(item)">mdi-arrow-up</v-icon>
                          </v-btn>
                        </template>
                      </v-tooltip>
                      <!-- 通常: 昇格ボタン -->
                      <v-btn
                        v-else
                        size="x-small"
                        color="primary"
                        variant="elevated"
                        rounded
                        class="promote-btn"
                        @click="handlePromotePlayer(item)"
                      >
                        <v-icon>mdi-arrow-up</v-icon>
                      </v-btn>
                    </template>
                  </td>
                  <td class="text-caption">{{ item.number }}</td>
                  <td>
                    <div class="d-flex flex-column">
                      <div class="d-flex align-center flex-wrap ga-1">
                        <PlayerNameLink
                          :player-id="item.player_id"
                          :player-name="item.player_name"
                          :player-card-id="item.player_card_id ?? undefined"
                          :cost-type="item.selected_cost_type"
                        />
                        <v-chip
                          v-if="item.is_outside_world"
                          size="x-small"
                          color="state-info"
                          variant="flat"
                          prepend-icon="mdi-earth"
                          >{{ t('seasonRosterTab.outsideWorldShort') }}</v-chip
                        >
                      </div>
                      <div
                        v-if="item.player_types && item.player_types.length"
                        class="d-flex flex-wrap ga-1 mt-1"
                      >
                        <v-chip
                          v-for="pt in item.player_types"
                          :key="pt"
                          size="x-small"
                          variant="outlined"
                          density="compact"
                          >{{ pt }}</v-chip
                        >
                      </div>
                    </div>
                  </td>
                  <td class="text-caption">
                    {{ item.position ? t(`baseball.shortPositions.${item.position}`) : '—' }}
                  </td>
                  <td>
                    <v-chip
                      v-if="item.selected_cost_type && item.selected_cost_type !== 'normal_cost'"
                      size="x-small"
                      variant="flat"
                      :color="contractChipColor(item.selected_cost_type)"
                    >
                      {{ t(`baseball.construction.${item.selected_cost_type}`) }}
                    </v-chip>
                  </td>
                  <td class="text-right text-caption font-weight-bold">
                    <v-chip
                      v-if="item.opener_surcharge === 1"
                      size="x-small"
                      variant="flat"
                      color="state-warn"
                      class="mr-1"
                      data-testid="opener-surcharge-mark"
                      :aria-label="t('activeRoster.openerSurcharge')"
                      >+1</v-chip
                    >{{ item.cost }}
                  </td>
                  <td>
                    <v-chip
                      v-if="
                        item.is_absent &&
                        item.absence_info &&
                        item.absence_info.absence_type !== 'reconditioning'
                      "
                      size="x-small"
                      :color="getAbsenceColor(item)"
                      :prepend-icon="
                        ABSENCE_APPEARANCE[item.absence_info?.absence_type ?? '']?.icon
                      "
                      variant="flat"
                    >
                      {{ absenceStatusLabel(item) }}
                    </v-chip>
                  </td>
                </tr>
                <tr v-if="secondSquadPlayers.length === 0">
                  <td colspan="7" class="text-center py-4 text-caption text-medium-emphasis">
                    2軍選手が登録されていません。チームメンバー登録でチームに選手を追加してください。
                  </td>
                </tr>
              </tbody>
            </v-table>
          </v-card-text>
        </v-card>
      </v-col>
    </v-row>

    <ViolationList :violations="violations" class="mt-4" />

    <v-row v-if="!readonly" class="mt-4">
      <v-col>
        <v-btn
          color="action"
          variant="flat"
          :prepend-icon="gameDayActions ? 'mdi-content-save-outline' : undefined"
          data-testid="save-roster"
          @click="saveRoster"
          >{{ t('activeRoster.saveRoster') }}</v-btn
        >
      </v-col>
    </v-row>

    <!-- 離脱中選手の昇格確認ダイアログ -->
    <v-dialog v-model="absenceConfirmDialog" max-width="400px" persistent>
      <v-card>
        <v-card-title>{{ t('activeRoster.absenceWarning.title') }}</v-card-title>
        <v-card-text v-if="absenceConfirmPlayer">
          {{
            t('activeRoster.absenceWarning.message', {
              name: absenceConfirmPlayer.player_name,
              type: t(
                `enums.player_absence.absence_type.${absenceConfirmPlayer.absence_info!.absence_type}`,
              ),
              remaining:
                absenceConfirmPlayer.absence_info!.remaining_days != null
                  ? t('activeRoster.absenceWarning.remaining', {
                      days: absenceConfirmPlayer.absence_info!.remaining_days,
                    })
                  : t('activeRoster.absenceWarning.unknownEnd'),
            })
          }}
        </v-card-text>
        <v-card-actions>
          <v-spacer />
          <v-btn @click="absenceConfirmDialog = false">{{ t('actions.cancel') }}</v-btn>
          <v-btn color="action" variant="flat" @click="confirmPromoteAbsentPlayer">{{
            t('actions.ok')
          }}</v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>

    <ConfirmDialog ref="confirmDialog" />
  </div>
</template>

<script setup lang="ts">
import { ref, onMounted, computed, watch } from 'vue'
import axios from 'axios'
import { useI18n } from 'vue-i18n'
import AbsenceInfo from '@/components/AbsenceInfo.vue'
import ConfirmDialog from '@/components/ConfirmDialog.vue'
import PromotionCooldownInfo from '@/components/PromotionCooldownInfo.vue'
import ViolationList from '@/components/season/ViolationList.vue'
import type { RosterViolation } from '@/types/rosterViolation'
import PlayerNameLink from '@/components/shared/PlayerNameLink.vue'
import { useSnackbar } from '@/composables/useSnackbar'
import { useAuth } from '@/composables/useAuth'
import { useTeamSelectionStore } from '@/stores/teamSelection'
import type { RosterPlayer } from '@/types/rosterPlayer'
import { ABSENCE_APPEARANCE } from '@/components/gameDay/gameDayStatus'
import LimitMark from '@/components/shared/LimitMark.vue'
import {
  FIRST_SQUAD_MIN_PLAYERS,
  LIMIT_APPEARANCE,
  MAX_FIRST_SQUAD_PLAYERS,
  OUTSIDE_WORLD_LIMIT,
  costLimitForCount,
  costLimitState,
  countLimitState,
  formatOutsideWorldBreakdown,
  outsideWorldBreakdownFromKinds,
  outsideWorldLimitState,
} from '@/components/shared/rosterLimits'

// asOfDate / phase: 読む日付と区分。GET と POST の両方に同じ値を送る（省略時は GET の応答の current_date と pre_game を POST に送り返す）。
// readonly: 操作できない日（試合日ページで「今の範囲」の外の日）。昇降格・保存の操作を出さない。
const props = defineProps<{
  gameDayActions?: boolean
  teamId: number
  asOfDate?: string
  phase?: string
  readonly?: boolean
}>()
// 保存に成功した時。シーズン画面が他のタブの読み直しに使う
const emit = defineEmits<{ changed: [] }>()

const { t } = useI18n()
const { showSnackbar } = useSnackbar()
const { isCommissioner } = useAuth()
const teamSelectionStore = useTeamSelectionStore()
// 特例選手の指定はシーズン開始の準備なので、運営かそのチームの担当者だけ
const canSetKeyPlayer = computed(
  () => isCommissioner.value || teamSelectionStore.isOwnTeam(props.teamId),
)
const seasonId = ref<number | null>(null)

const rosterPlayers = ref<RosterPlayer[]>([])
const currentDate = ref(new Date())
const currentDateFormatted = computed(() => currentDate.value.toISOString().split('T')[0])

const selectedKeyPlayerId = ref<number | null>(null)

const confirmDialog = ref<InstanceType<typeof ConfirmDialog> | null>(null)
// 10日の途中の昇格を確認した選手（team_membership_id）。読み直したら空に戻す
const cooldownConfirmedIds = ref<number[]>([])
// 読み込んだ時点で 1軍だった選手。画面で下げても保存するまでは降格していないので、10日の途中の扱いにしない
const loadedFirstSquadIds = ref(new Set<number>())

// 保存が後の日付の検査で止まった時の違反（422 の violations）
const violations = ref<RosterViolation[]>([])
// 保存に送る日付。読んだ日付（応答の current_date）をそのまま送り返す
const targetDateKey = computed(() => currentDate.value.toISOString().split('T')[0])
const targetPhase = computed(() => props.phase ?? 'pre_game')
const keyPlayerSelectable = ref(false)

const fetchRoster = async () => {
  try {
    const params: Record<string, string> = {}
    if (props.asOfDate) params.target_date = props.asOfDate
    if (props.asOfDate || props.phase) params.phase = targetPhase.value
    const response = await axios.get(`/teams/${props.teamId}/roster`, { params })
    violations.value = []
    cooldownConfirmedIds.value = []
    keyPlayerSelectable.value = !!response.data.key_player_selectable
    rosterPlayers.value = response.data.roster
    loadedFirstSquadIds.value = new Set(firstSquadPlayers.value.map((p) => p.team_membership_id))
    seasonId.value = response.data.season_id
    if (response.data.current_date) {
      currentDate.value = new Date(response.data.current_date)
    }
    if (response.data.key_player_id) {
      selectedKeyPlayerId.value = response.data.key_player_id
    }
  } catch (error) {
    console.error('Failed to fetch roster:', error)
  }
}

const firstSquadPlayers = computed(() => {
  return rosterPlayers.value.filter((p) => p.squad === 'first')
})

const secondSquadPlayers = computed(() => {
  return rosterPlayers.value.filter((p) => p.squad === 'second')
})

const cooldownPlayers = computed(() => {
  // 1軍にいる選手（コミッショナーが確認して上げた等）は「昇格不可」の欄に出さない
  return rosterPlayers.value.filter((p) => p.squad === 'second' && isPlayerOnCooldown(p))
})

const firstSquadTotalCost = computed(() => {
  return firstSquadPlayers.value.reduce((sum, player) => sum + player.cost, 0)
})

const firstSquadCostLimit = computed(() => {
  return costLimitForCount(firstSquadPlayers.value.length)
})

const outsideWorldFirstSquadCount = computed(() => {
  return firstSquadPlayers.value.filter((p) => p.is_outside_world).length
})

// 外の世界枠の内訳。区分はサーバが行ごとに返す pitcher_fielder_kind を使い、1軍を入れ替えるたびに数え直す
const outsideBreakdown = computed(() =>
  outsideWorldBreakdownFromKinds(
    firstSquadPlayers.value.filter((p) => p.is_outside_world).map((p) => p.pitcher_fielder_kind),
  ),
)

// 投手・野手の 2 つのまとまり。投手は先発・救援を分けず 1 つにする。並びは従来のまま（救援専任以外 → 救援専任）
const firstSquadGroups = computed(() => {
  const isPitcher = (p: RosterPlayer) => p.position === 'pitcher' || p.is_pitcher === true
  const pitchers = firstSquadPlayers.value.filter(isPitcher)
  const fielders = firstSquadPlayers.value.filter((p) => !isPitcher(p))
  const sorted = [
    ...pitchers.filter((p) => p.selected_cost_type !== 'relief_only_cost'),
    ...pitchers.filter((p) => p.selected_cost_type === 'relief_only_cost'),
  ]
  return [
    { label: t('seasonRosterTab.groups.pitcher'), players: sorted },
    { label: t('seasonRosterTab.groups.fielder'), players: fielders },
  ].filter((g) => g.players.length > 0)
})

// コストバー
const costBarValue = computed(() => {
  if (!firstSquadCostLimit.value) return 0
  return Math.min((firstSquadTotalCost.value / firstSquadCostLimit.value) * 100, 100)
})

// 規定内（上限ちょうどまで）は緑のチェック、規定外は赤の✕。途中の段階は無い（ギリギリで運用するのが常）
const costState = computed(() =>
  costLimitState(firstSquadTotalCost.value, firstSquadCostLimit.value),
)
const countState = computed(() => countLimitState(firstSquadPlayers.value.length))
// 人数が上限以下で、内訳（投手側・野手側）も規定内なら緑のチェック。どちらかが外れたら赤の✕
const outsideState = computed(() =>
  outsideWorldLimitState(
    outsideWorldFirstSquadCount.value,
    OUTSIDE_WORLD_LIMIT,
    outsideBreakdown.value.balance_ok,
  ),
)

const costBarColor = computed((): string =>
  costState.value ? LIMIT_APPEARANCE[costState.value].color : 'border-strong',
)

// 行ハイライト (カスタムテーブル用)
const getFirstSquadRowClass = (item: RosterPlayer): string => {
  if (isKeyPlayer(item)) return 'key-player-row'
  if (item.is_absent && item.absence_info) {
    return `absence-row--${ABSENCE_APPEARANCE[item.absence_info.absence_type]?.color ?? 'state-neutral'}`
  }
  return ''
}

const getSecondSquadRowClass = (item: RosterPlayer): string => {
  if (isPlayerOnCooldown(item)) return 'absence-row--absence-cooldown'
  if (item.is_absent && item.absence_info) {
    return `absence-row--${ABSENCE_APPEARANCE[item.absence_info.absence_type]?.color ?? 'state-neutral'}`
  }
  return ''
}

// 離脱状態ラベル (ロスタービュー用)
const absenceStatusLabel = (player: RosterPlayer): string => {
  if (!player.absence_info) return ''
  const days = player.absence_info.remaining_days
  switch (player.absence_info.absence_type) {
    case 'injury':
      return days != null
        ? t('seasonRosterTab.absenceLabel.injuryWithDays', { days })
        : t('seasonRosterTab.absenceLabel.injury')
    case 'suspension':
      return days != null
        ? t('seasonRosterTab.absenceLabel.suspensionWithDays', { days })
        : t('seasonRosterTab.absenceLabel.suspension')
    case 'reconditioning':
      return t('seasonRosterTab.absenceLabel.reconditioning')
    default:
      return ''
  }
}

// 契約状態チップ色
const contractChipColor = (costType: string): string => {
  switch (costType) {
    case 'relief_only_cost':
      return 'tag-pitcher'
    case 'pitcher_only_cost':
      return 'tag-pitcher'
    case 'fielder_only_cost':
      return 'tag-fielder'
    case 'two_way_cost':
      return 'state-neutral'
    default:
      return ''
  }
}

const availableKeyPlayers = computed(() => {
  return firstSquadPlayers.value
})

const isKeyPlayer = (player: RosterPlayer): boolean => {
  return (
    selectedKeyPlayerId.value !== null && player.team_membership_id === selectedKeyPlayerId.value
  )
}

const getAbsenceColor = (player: RosterPlayer): string => {
  return ABSENCE_APPEARANCE[player.absence_info?.absence_type ?? '']?.color ?? 'state-neutral'
}

const getCooldownTooltip = (player: RosterPlayer): string => {
  if (!player.cooldown_until) return ''
  const cooldownDate = new Date(player.cooldown_until)
  const formattedDate = cooldownDate.toLocaleDateString('ja-JP', {
    month: 'long',
    day: 'numeric',
  })
  return t('activeRoster.cooldownTooltip', { date: formattedDate })
}

const getAbsenceDetailTooltip = (player: RosterPlayer): string => {
  if (!player.absence_info) return ''
  const absenceType = t(`enums.player_absence.absence_type.${player.absence_info.absence_type}`)
  const reason = player.absence_info.reason ? `${player.absence_info.reason} ` : ''
  if (player.absence_info.remaining_days != null) {
    if (player.absence_info.duration_unit === 'games') {
      return t('activeRoster.absenceGamesTooltip', {
        type: absenceType,
        reason,
        days: player.absence_info.remaining_days,
      })
    }
    return t('activeRoster.absenceDaysTooltip', {
      type: absenceType,
      reason,
      days: player.absence_info.remaining_days,
    })
  }
  return `${absenceType}: ${reason}`
}

const nearEndAbsencePlayers = computed(() => {
  return rosterPlayers.value.filter((p) => {
    if (!p.is_absent || !p.absence_info) return false
    const remaining = p.absence_info.remaining_days
    return remaining !== null && remaining > 0 && remaining <= 3
  })
})

const absenceConfirmDialog = ref(false)
const absenceConfirmPlayer = ref<RosterPlayer | null>(null)

const handlePromotePlayer = (player: RosterPlayer) => {
  if (player.is_absent && player.absence_info) {
    absenceConfirmPlayer.value = player
    absenceConfirmDialog.value = true
  } else {
    movePlayer(player, 'first')
  }
}

const confirmPromoteAbsentPlayer = () => {
  if (absenceConfirmPlayer.value) {
    movePlayer(absenceConfirmPlayer.value, 'first')
  }
  absenceConfirmDialog.value = false
  absenceConfirmPlayer.value = null
}

// コミッショナーが 10日の途中の選手を上げる時。確認した選手の id を保存で送る
const promoteOnCooldown = async (player: RosterPlayer) => {
  const date = new Date(player.cooldown_until!).toLocaleDateString('ja-JP', {
    month: 'long',
    day: 'numeric',
  })
  const confirmed = await confirmDialog.value?.open(
    t('activeRoster.cooldownConfirm.title'),
    t('activeRoster.cooldownConfirm.message', { name: player.player_name, date }),
  )
  if (!confirmed) return
  cooldownConfirmedIds.value.push(player.team_membership_id)
  handlePromotePlayer(player)
}

const movePlayer = (player: RosterPlayer, targetSquad: 'first' | 'second') => {
  const index = rosterPlayers.value.findIndex(
    (p) => p.team_membership_id === player.team_membership_id,
  )
  if (index !== -1) {
    rosterPlayers.value[index].squad = targetSquad
  }
}

const isPlayerOnCooldown = (player: RosterPlayer) => {
  if (loadedFirstSquadIds.value.has(player.team_membership_id)) return false
  if (player.cooldown_until) {
    const cooldownDate = new Date(player.cooldown_until)
    return currentDate.value < cooldownDate
  }
  return false
}

const saveRoster = async () => {
  try {
    const updates = rosterPlayers.value.map((player) => ({
      team_membership_id: player.team_membership_id,
      squad: player.squad,
    }))
    // 確認の後で 2軍へ戻した選手の分は送らない
    const confirmedIds = updates
      .filter(
        (u) => u.squad === 'first' && cooldownConfirmedIds.value.includes(u.team_membership_id),
      )
      .map((u) => u.team_membership_id)
    const response = await axios.post<{ warnings?: Array<string | { message?: string }> }>(
      `/teams/${props.teamId}/roster`,
      {
        roster_updates: updates,
        target_date: targetDateKey.value,
        phase: targetPhase.value,
        ...(confirmedIds.length > 0 ? { cooldown_confirmed_ids: confirmedIds } : {}),
      },
    )
    showSnackbar(t('activeRoster.saveSuccess'), 'success')
    for (const warning of response.data?.warnings ?? []) {
      const message = typeof warning === 'string' ? warning : (warning.message ?? '')
      if (message) showSnackbar(t('activeRoster.warningLine', { message }), 'warning')
    }
    fetchRoster()
    emit('changed')
  } catch (error: unknown) {
    console.error('Failed to save roster:', error)
    const axiosError = error as {
      response?: { data?: { error?: string; violations?: RosterViolation[] } }
      message?: string
    }
    violations.value = axiosError.response?.data?.violations ?? []
    showSnackbar(
      `${t('activeRoster.saveFailed')}: ${axiosError.response?.data?.error || axiosError.message}`,
      'error',
    )
  }
}

const saveKeyPlayer = async () => {
  try {
    await axios.post(`/teams/${props.teamId}/key_player`, {
      key_player_id: selectedKeyPlayerId.value,
    })
    showSnackbar(t('activeRoster.keyPlayerSaveSuccess'), 'success')
  } catch (error: unknown) {
    console.error('Failed to save key player:', error)
    const axiosError = error as { response?: { data?: { error?: string } }; message?: string }
    showSnackbar(
      `${t('activeRoster.keyPlayerSaveFailed')}: ${axiosError.response?.data?.error || axiosError.message}`,
      'error',
    )
  }
}

onMounted(fetchRoster)
watch(() => [props.asOfDate, props.phase], fetchRoster)
</script>

<style scoped>
.absence-row--absence-out {
  background: rgba(var(--v-theme-absence-out), 0.35);
}
.absence-row--absence-adjust {
  background: rgba(var(--v-theme-absence-adjust), 0.35);
}
.absence-row--absence-cooldown {
  background: rgba(var(--v-theme-absence-cooldown), 0.35);
}
.key-player-row {
  background: rgba(var(--v-theme-zone-game), 0.35);
}
.promote-btn,
.demote-btn {
  transition: box-shadow 0.2s ease;
  min-width: 32px !important;
}
.promote-btn:hover:not(:disabled),
.demote-btn:hover:not(:disabled) {
  box-shadow: 0 4px 8px rgba(0, 0, 0, 0.3) !important;
}

/* 投手グループヘッダー行 */
.group-header-row td {
  background-color: rgb(var(--v-theme-surface-variant)) !important;
  color: rgb(var(--v-theme-on-surface-variant));
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.03em;
  padding: 4px 12px !important;
}

/* テーブルセルの余白調整 */
.roster-table :deep(td),
.roster-table :deep(th) {
  padding: 4px 8px !important;
}
</style>
