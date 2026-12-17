<template>
  <div data-testid="membership-change-history">
    <v-expansion-panels variant="accordion">
      <v-expansion-panel eager>
        <v-expansion-panel-title>
          <v-icon class="mr-2" size="small">mdi-history</v-icon>
          {{ t('membershipChanges.title', { count: changes.length }) }}
        </v-expansion-panel-title>
        <v-expansion-panel-text class="pa-0">
          <AsyncState
            :loading="loading"
            :error="fetchFailed"
            :error-message="t('membershipChanges.fetchFailed')"
            :empty="changes.length === 0"
            empty-icon="mdi-history"
            :empty-message="t('membershipChanges.noHistory')"
            @retry="fetchChanges"
          >
            <v-table density="compact" class="history-table">
              <thead>
                <tr>
                  <th class="text-left">{{ t('membershipChanges.headers.date') }}</th>
                  <th class="text-left">{{ t('membershipChanges.headers.phase') }}</th>
                  <th class="text-left">{{ t('membershipChanges.headers.player') }}</th>
                  <th class="text-left">{{ t('membershipChanges.headers.type') }}</th>
                  <th class="text-left">{{ t('membershipChanges.headers.contract') }}</th>
                  <th class="text-left">{{ t('membershipChanges.headers.card') }}</th>
                  <th class="text-left">{{ t('membershipChanges.headers.actions') }}</th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="change in sortedChanges" :key="change.id">
                  <td class="text-caption">{{ formatDate(change.effective_on) }}</td>
                  <td class="text-caption">{{ phaseLabel(change.phase) }}</td>
                  <td>
                    <PlayerNameLink
                      :player-id="change.player_id"
                      :player-name="change.player_name"
                    />
                  </td>
                  <td>
                    <v-chip size="x-small" color="state-neutral" variant="flat">
                      {{ typeLabel(change) }}
                    </v-chip>
                  </td>
                  <td class="text-caption">{{ contractText(change) }}</td>
                  <td class="text-caption">{{ change.card_set_name ?? '' }}</td>
                  <td>
                    <div class="row-actions">
                      <RowIconButton
                        v-if="inSeason(change.effective_on)"
                        icon="mdi-calendar-arrow-right"
                        :label="
                          t('membershipChanges.openMembers', {
                            name: change.player_name,
                            date: formatDate(change.effective_on),
                          })
                        "
                        data-testid="open-membership-row"
                        @click="openAt(change)"
                      />
                      <RowIconButton
                        icon="mdi-delete-outline"
                        danger
                        :label="
                          t('membershipChanges.delete', {
                            name: change.player_name,
                            date: formatDate(change.effective_on),
                            type: typeLabel(change),
                          })
                        "
                        data-testid="delete-membership-row"
                        @click="deleteChange(change)"
                      />
                    </div>
                  </td>
                </tr>
              </tbody>
            </v-table>
          </AsyncState>
          <ViolationList :violations="violations" action="delete" class="mt-3" />
        </v-expansion-panel-text>
      </v-expansion-panel>
    </v-expansion-panels>
    <ConfirmDialog ref="confirmDialog" />
  </div>
</template>

<script setup lang="ts">
import { ref, computed, onMounted } from 'vue'
import axios from 'axios'
import { useI18n } from 'vue-i18n'
import AsyncState from '@/components/shared/AsyncState.vue'
import PlayerNameLink from '@/components/shared/PlayerNameLink.vue'
import RowIconButton from '@/components/shared/RowIconButton.vue'
import ConfirmDialog from '@/components/ConfirmDialog.vue'
import ViolationList from '@/components/season/ViolationList.vue'
import { useSnackbar } from '@/composables/useSnackbar'
import { contractLabel, type ContractCostType } from '@/lib/contractLabel'
import type { RosterViolation } from '@/types/rosterViolation'

type Phase = 'pre_game' | 'in_game' | 'post_game'
const PHASE_ORDER: Record<string, number> = { pre_game: 0, in_game: 1, post_game: 2 }

interface MembershipChange {
  id: number
  team_membership_id: number
  player_id: number
  player_name: string
  number: string
  kind: 'join' | 'contract' | 'release'
  effective_on: string
  phase: Phase
  selected_cost_type: string | null
  player_card_id: number | null
  card_set_name: string | null
  contract_named_2027?: boolean
  contract_kind?: string
}

// seasonStart / seasonEnd: 日程の範囲。外の日には「この日で開く」を出さない
const props = defineProps<{
  teamId: number
  seasonStart?: string
  seasonEnd?: string
}>()

const emit = defineEmits<{
  changed: []
  'open-at': [target: { tab: 'members'; date: string; phase: Phase }]
}>()

const { t } = useI18n()
const { showSnackbar } = useSnackbar()
const confirmDialog = ref<InstanceType<typeof ConfirmDialog> | null>(null)
const violations = ref<RosterViolation[]>([])
const loading = ref(true)
const fetchFailed = ref(false)
const changes = ref<MembershipChange[]>([])

const formatDate = (dateStr: string) => {
  const [, month, day] = dateStr.slice(0, 10).split('-')
  return `${parseInt(month)}月${parseInt(day)}日`
}

// 日付・区分・API の順（作成順）の降順
const sortedChanges = computed(() => {
  const indexed = changes.value.map((change, index) => ({ change, index }))
  indexed.sort(
    (a, b) =>
      b.change.effective_on.localeCompare(a.change.effective_on) ||
      (PHASE_ORDER[b.change.phase] ?? 0) - (PHASE_ORDER[a.change.phase] ?? 0) ||
      b.index - a.index,
  )
  return indexed.map((entry) => entry.change)
})

const typeLabel = (change: MembershipChange) => t(`membershipChanges.${change.kind}`)
const contractText = (change: MembershipChange) =>
  change.selected_cost_type
    ? contractLabel(
        t,
        change.contract_named_2027,
        change.contract_kind,
        change.selected_cost_type as ContractCostType,
      )
    : ''
const phaseLabel = (phase: string) =>
  phase in PHASE_ORDER ? t(`asOfBar.phaseLabel.${phase}`) : phase
const inSeason = (date: string) =>
  (!props.seasonStart || date.slice(0, 10) >= props.seasonStart.slice(0, 10)) &&
  (!props.seasonEnd || date.slice(0, 10) <= props.seasonEnd.slice(0, 10))

const openAt = (change: MembershipChange) => {
  emit('open-at', { tab: 'members', date: change.effective_on.slice(0, 10), phase: change.phase })
}

type DeleteWarning = string | { message?: string }

const deleteChange = async (change: MembershipChange) => {
  const dialog = confirmDialog.value
  if (!dialog) return
  const ok = await dialog.open(
    t('membershipChanges.confirmDelete', {
      name: change.player_name,
      date: formatDate(change.effective_on),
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
      `/teams/${props.teamId}/team_membership_changes/${change.id}`,
    )
    showSnackbar(t('membershipChanges.deleted'), 'success')
    for (const warning of response.data?.warnings ?? []) {
      const message = typeof warning === 'string' ? warning : (warning.message ?? '')
      if (message) showSnackbar(t('membershipChanges.warningLine', { message }), 'warning')
    }
    await fetchChanges()
    emit('changed')
  } catch (error: unknown) {
    console.error('Failed to delete team membership change:', error)
    const axiosError = error as {
      response?: { data?: { error?: string; violations?: RosterViolation[] } }
      message?: string
    }
    violations.value = axiosError.response?.data?.violations ?? []
    showSnackbar(
      axiosError.response?.data?.error || axiosError.message || t('membershipChanges.deleteFailed'),
      'error',
    )
  }
}

const fetchChanges = async () => {
  loading.value = true
  fetchFailed.value = false
  try {
    const response = await axios.get<MembershipChange[]>(
      `/teams/${props.teamId}/team_membership_changes`,
    )
    changes.value = response.data
  } catch (error) {
    console.error('Failed to fetch team membership changes:', error)
    fetchFailed.value = true
  } finally {
    loading.value = false
  }
}

onMounted(fetchChanges)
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
