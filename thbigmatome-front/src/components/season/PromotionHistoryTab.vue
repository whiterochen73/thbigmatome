<template>
  <div>
    <AsyncState
      :loading="loading"
      :error="fetchFailed"
      :error-message="t('promotionHistory.fetchFailed')"
      :empty="changes.length === 0"
      empty-icon="mdi-swap-vertical"
      :empty-message="t('promotionHistory.noHistory')"
      @retry="fetchHistory"
    >
      <v-table density="compact" class="history-table">
        <thead>
          <tr>
            <th class="text-left">{{ t('promotionHistory.headers.date') }}</th>
            <th class="text-left">{{ t('promotionHistory.headers.phase') }}</th>
            <th class="text-left">{{ t('promotionHistory.headers.player') }}</th>
            <th class="text-left">{{ t('promotionHistory.headers.type') }}</th>
            <th class="text-left">{{ t('promotionHistory.headers.actions') }}</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="change in sortedChanges" :key="change.id">
            <td class="text-caption">{{ formatDate(change.date) }}</td>
            <td class="text-caption">{{ phaseLabel(change.phase) }}</td>
            <td>
              <PlayerNameLink :player-id="change.player_id" :player-name="change.player_name" />
            </td>
            <td>
              <v-chip
                size="x-small"
                :color="change.type === 'promote' ? 'zone-game' : 'state-neutral'"
                variant="flat"
                :prepend-icon="change.type === 'promote' ? 'mdi-arrow-up' : 'mdi-arrow-down'"
              >
                {{ typeLabel(change) }}
              </v-chip>
            </td>
            <td>
              <div class="row-actions">
                <RowIconButton
                  v-if="inSeason(change.date)"
                  icon="mdi-calendar-arrow-right"
                  :label="
                    t(
                      isRelease(change)
                        ? 'promotionHistory.openMembers'
                        : 'promotionHistory.openRoster',
                      {
                        name: change.player_name,
                        date: formatDate(change.date),
                      },
                    )
                  "
                  data-testid="open-history-row"
                  @click="openAt(change)"
                />
                <RowIconButton
                  v-if="!isRelease(change)"
                  icon="mdi-delete-outline"
                  danger
                  :label="
                    t('promotionHistory.delete', {
                      name: change.player_name,
                      date: formatDate(change.date),
                      type: typeLabel(change),
                    })
                  "
                  data-testid="delete-history-row"
                  @click="deleteChange(change)"
                />
              </div>
            </td>
          </tr>
        </tbody>
      </v-table>
    </AsyncState>
    <ViolationList :violations="violations" action="delete" class="mt-3" />
    <ConfirmDialog ref="confirmDialog" />
  </div>
</template>

<script setup lang="ts">
import { ref, computed, onMounted, watch } from 'vue'
import axios from 'axios'
import { useI18n } from 'vue-i18n'
import AsyncState from '@/components/shared/AsyncState.vue'
import PlayerNameLink from '@/components/shared/PlayerNameLink.vue'
import RowIconButton from '@/components/shared/RowIconButton.vue'
import ConfirmDialog from '@/components/ConfirmDialog.vue'
import ViolationList from '@/components/season/ViolationList.vue'
import { useSnackbar } from '@/composables/useSnackbar'
import type { RosterViolation } from '@/types/rosterViolation'

type Phase = 'pre_game' | 'in_game' | 'post_game'
const PHASE_ORDER: Record<string, number> = { pre_game: 0, in_game: 1, post_game: 2 }

interface RosterChange {
  id: number
  team_membership_id: number
  type: 'promote' | 'demote'
  player_id: number
  player_name: string
  number: string
  date: string
  phase: Phase
  release_change_id: number | null
}

// seasonStart / seasonEnd: 日程の範囲。外の日には「この日で開く」を出さない（開く先の日付の帯が範囲で止まるため）
const props = defineProps<{
  teamId: number
  seasonId: number | null
  seasonStart?: string
  seasonEnd?: string
}>()

const emit = defineEmits<{
  changed: []
  'open-at': [target: { tab: 'roster' | 'members'; date: string; phase: Phase }]
}>()

const { t } = useI18n()
const { showSnackbar } = useSnackbar()
const confirmDialog = ref<InstanceType<typeof ConfirmDialog> | null>(null)
const violations = ref<RosterViolation[]>([])

const formatDate = (dateStr: string) => {
  const [, month, day] = dateStr.split('-')
  return `${parseInt(month)}月${parseInt(day)}日`
}
const loading = ref(Boolean(props.seasonId))
const fetchFailed = ref(false)
const changes = ref<RosterChange[]>([])

// 日付・区分・API の順（作成順）の降順
const sortedChanges = computed(() => {
  const indexed = changes.value.map((change, index) => ({ change, index }))
  indexed.sort(
    (a, b) =>
      b.change.date.localeCompare(a.change.date) ||
      (PHASE_ORDER[b.change.phase] ?? 0) - (PHASE_ORDER[a.change.phase] ?? 0) ||
      b.index - a.index,
  )
  return indexed.map((entry) => entry.change)
})

const isRelease = (change: RosterChange) => change.release_change_id != null
const typeLabel = (change: RosterChange) =>
  isRelease(change)
    ? t('promotionHistory.release')
    : change.type === 'promote'
      ? t('promotionHistory.promote')
      : t('promotionHistory.demote')
const phaseLabel = (phase: string) =>
  phase in PHASE_ORDER ? t(`asOfBar.phaseLabel.${phase}`) : phase
const inSeason = (date: string) =>
  (!props.seasonStart || date >= props.seasonStart.slice(0, 10)) &&
  (!props.seasonEnd || date <= props.seasonEnd.slice(0, 10))

const openAt = (change: RosterChange) => {
  emit('open-at', {
    tab: isRelease(change) ? 'members' : 'roster',
    date: change.date,
    phase: change.phase,
  })
}

type DeleteWarning = string | { message?: string }

const deleteChange = async (change: RosterChange) => {
  const dialog = confirmDialog.value
  if (!dialog) return
  const ok = await dialog.open(
    t('promotionHistory.confirmDelete', {
      name: change.player_name,
      date: formatDate(change.date),
      phase: phaseLabel(change.phase),
      type: typeLabel(change),
    }),
    undefined,
    { destructive: true },
  )
  if (!ok) return
  violations.value = []
  try {
    const response = await axios.delete<{ warnings?: DeleteWarning[] }>(
      `/teams/${props.teamId}/roster_entries/${change.id}`,
    )
    showSnackbar(t('promotionHistory.deleted'), 'success')
    for (const warning of response.data?.warnings ?? []) {
      const message = typeof warning === 'string' ? warning : (warning.message ?? '')
      if (message) showSnackbar(t('promotionHistory.warningLine', { message }), 'warning')
    }
    await fetchHistory()
    emit('changed')
  } catch (error: unknown) {
    console.error('Failed to delete roster entry:', error)
    const axiosError = error as {
      response?: { data?: { error?: string; violations?: RosterViolation[] } }
      message?: string
    }
    violations.value = axiosError.response?.data?.violations ?? []
    showSnackbar(
      axiosError.response?.data?.error || axiosError.message || t('promotionHistory.deleteFailed'),
      'error',
    )
  }
}

const fetchHistory = async () => {
  if (!props.seasonId) return
  loading.value = true
  fetchFailed.value = false
  try {
    const response = await axios.get(`/teams/${props.teamId}/roster_changes`, {
      params: { season_id: props.seasonId },
    })
    changes.value = response.data.changes
  } catch (error) {
    console.error('Failed to fetch promotion history:', error)
    fetchFailed.value = true
  } finally {
    loading.value = false
  }
}

watch(() => props.seasonId, fetchHistory)
onMounted(fetchHistory)
</script>

<style scoped>
.history-table :deep(td),
.history-table :deep(th) {
  padding: 4px 8px !important;
}
.history-table :deep(tbody tr:nth-child(even)) {
  background-color: rgba(0, 0, 0, 0.04);
}
.row-actions {
  display: flex;
  gap: 4px;
}
</style>
