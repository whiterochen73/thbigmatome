<!-- eslint-disable vue/valid-v-slot -->
<template>
  <div>
    <div v-if="!readonly" class="d-flex justify-end mb-2">
      <v-btn
        data-testid="add-absence"
        :color="gameDayActions ? 'action' : undefined"
        :variant="gameDayActions ? 'flat' : 'outlined'"
        :prepend-icon="gameDayActions ? 'mdi-plus' : undefined"
        @click="editAbsence(null)"
      >
        {{ t('playerAbsenceHistory.addAbsence') }}
      </v-btn>
    </div>

    <!-- 現在の離脱者 -->
    <AsyncState
      framed
      :loading="loading"
      :error="fetchFailed"
      :error-message="t('seasonAbsenceTab.fetchFailed')"
      :empty="activeAbsences.length === 0"
      empty-icon="mdi-account-check-outline"
      :empty-message="t('seasonAbsenceTab.noActiveAbsences')"
      class="mb-4"
      @retry="fetchSeason"
    >
      <v-card variant="outlined">
        <v-card-title class="text-subtitle-1">
          <v-icon class="mr-2" size="small">mdi-account-off</v-icon>
          {{ t('seasonAbsenceTab.currentAbsences') }}
        </v-card-title>
        <v-card-text class="pa-0">
          <v-data-table
            :headers="activeHeaders"
            :items="activeAbsences"
            item-key="id"
            density="compact"
            class="ui-table--rows"
            mobile-breakpoint="sm"
            hide-default-footer
            items-per-page="-1"
            :row-props="getRowProps"
          >
            <template v-slot:item.player_name="{ item }">
              <PlayerNameLink :player-id="item.player_id" :player-name="item.player_name" />
            </template>
            <template v-slot:item.start_date="{ item }">
              {{ formatDate(item.start_date) }}
            </template>
            <template v-slot:item.phase="{ item }">
              <v-chip
                size="small"
                variant="flat"
                :color="ABSENCE_PHASE_APPEARANCE[item.phase]?.color ?? 'state-neutral'"
                :prepend-icon="
                  ABSENCE_PHASE_APPEARANCE[item.phase]?.icon ?? 'mdi-help-circle-outline'
                "
                :data-testid="`phase-${item.id}`"
              >
                {{ t(`enums.player_absence.phase.${item.phase}`) }}
              </v-chip>
            </template>
            <template v-slot:item.absence_type="{ item }">
              <v-chip
                :color="ABSENCE_APPEARANCE[item.absence_type]?.color ?? 'state-neutral'"
                size="small"
                variant="flat"
                :prepend-icon="ABSENCE_APPEARANCE[item.absence_type]?.icon ?? 'mdi-alert'"
              >
                {{ t(`enums.player_absence.absence_type.${item.absence_type}`) }}
              </v-chip>
            </template>
            <template v-slot:item.remaining="{ item }">
              <template v-if="getRemainingCount(item) !== null">
                <v-chip
                  :color="getRemainingCount(item)! <= 2 ? 'state-done' : undefined"
                  :variant="getRemainingCount(item)! <= 2 ? 'flat' : 'text'"
                  :prepend-icon="
                    getRemainingCount(item)! <= 2 ? 'mdi-clock-check-outline' : undefined
                  "
                  size="small"
                >
                  {{ getRemainingCount(item)
                  }}{{ t(`enums.player_absence.duration_unit.${item.duration_unit}`) }}
                </v-chip>
              </template>
              <span v-else class="text-caption text-medium-emphasis">{{
                t('seasonAbsenceTab.unknownRemaining')
              }}</span>
            </template>
            <template v-slot:item.actions="{ item }">
              <div v-if="!readonly" class="row-actions">
                <RowIconButton
                  icon="mdi-pencil"
                  :label="t('seasonAbsenceTab.editAbsence', { name: item.player_name })"
                  data-testid="edit-absence"
                  @click="editAbsence(item)"
                />
                <RowIconButton
                  icon="mdi-delete-outline"
                  danger
                  :label="t('seasonAbsenceTab.deleteAbsence', { name: item.player_name })"
                  data-testid="delete-absence"
                  @click="deleteAbsence(item)"
                />
              </div>
            </template>
          </v-data-table>
        </v-card-text>
      </v-card>
    </AsyncState>

    <!-- これからの離脱・過去の離脱履歴（折りたたみ） -->
    <v-expansion-panels v-model="openPanels" variant="accordion" multiple>
      <v-expansion-panel
        v-for="section in foldedSections"
        :key="section.value"
        :value="section.value"
      >
        <v-expansion-panel-title>
          <v-icon class="mr-2" size="small">{{ section.icon }}</v-icon>
          {{ t(section.title, { count: section.items.length }) }}
        </v-expansion-panel-title>
        <v-expansion-panel-text class="pa-0">
          <v-data-table
            :headers="pastHeaders"
            :items="section.items"
            density="compact"
            class="ui-table--rows"
            mobile-breakpoint="sm"
            hide-default-footer
            items-per-page="-1"
          >
            <template v-slot:item.player_name="{ item }">
              <PlayerNameLink :player-id="item.player_id" :player-name="item.player_name" />
            </template>
            <template v-slot:item.start_date="{ item }">
              {{ formatDate(item.start_date) }}
            </template>
            <template v-slot:item.absence_type="{ item }">
              <v-chip
                :color="ABSENCE_APPEARANCE[item.absence_type]?.color ?? 'state-neutral'"
                :prepend-icon="ABSENCE_APPEARANCE[item.absence_type]?.icon ?? 'mdi-alert'"
                size="small"
                variant="flat"
              >
                {{ t(`enums.player_absence.absence_type.${item.absence_type}`) }}
              </v-chip>
            </template>
            <template v-slot:item.phase="{ item }">
              <v-chip
                size="small"
                variant="flat"
                :color="ABSENCE_PHASE_APPEARANCE[item.phase]?.color ?? 'state-neutral'"
                :prepend-icon="
                  ABSENCE_PHASE_APPEARANCE[item.phase]?.icon ?? 'mdi-help-circle-outline'
                "
              >
                {{ t(`enums.player_absence.phase.${item.phase}`) }}
              </v-chip>
            </template>
            <template v-slot:item.effective_end_date="{ item }">
              {{
                item.effective_end_date
                  ? formatDate(item.effective_end_date)
                  : t('seasonAbsenceTab.unknownEndDate')
              }}
            </template>
            <template v-slot:item.duration="{ item }">
              {{ item.duration }}{{ t(`enums.player_absence.duration_unit.${item.duration_unit}`) }}
            </template>
            <template v-slot:item.actions="{ item }">
              <div v-if="!readonly" class="row-actions">
                <RowIconButton
                  icon="mdi-pencil"
                  :label="t('seasonAbsenceTab.editAbsence', { name: item.player_name })"
                  data-testid="edit-absence"
                  @click="editAbsence(item)"
                />
                <RowIconButton
                  icon="mdi-delete-outline"
                  danger
                  :label="t('seasonAbsenceTab.deleteAbsence', { name: item.player_name })"
                  data-testid="delete-absence"
                  @click="deleteAbsence(item)"
                />
              </div>
            </template>
          </v-data-table>
        </v-expansion-panel-text>
      </v-expansion-panel>
    </v-expansion-panels>

    <PlayerAbsenceFormDialog
      v-model="isDialogOpen"
      :team-id="teamId"
      :season-id="season?.id || 0"
      :initial-absence="selectedAbsence"
      :initial-start-date="initialStartDateForDialog"
      :initial-phase="defaultPhase"
      :game-day-actions="gameDayActions"
      @saved="handleAbsenceSaved"
    />
  </div>
</template>

<script setup lang="ts">
import { ref, onMounted, computed } from 'vue'
import { useSnackbar } from '@/composables/useSnackbar'
import axios from 'axios'
import { useI18n } from 'vue-i18n'
import type { SeasonDetail } from '@/types/seasonDetail'
import type { AbsencePhase, PlayerAbsence } from '@/types/playerAbsence'
import PlayerAbsenceFormDialog from '@/components/PlayerAbsenceFormDialog.vue'
import AsyncState from '@/components/shared/AsyncState.vue'
import PlayerNameLink from '@/components/shared/PlayerNameLink.vue'
import RowIconButton from '@/components/shared/RowIconButton.vue'
import { tableCell } from '@/components/shared/tableCells'
import { ABSENCE_APPEARANCE, ABSENCE_PHASE_APPEARANCE } from '@/components/gameDay/gameDayStatus'

// defaultPhase: 新規登録ダイアログの区分の既定値。
// asOfDate: その日に有効な離脱を「現在の離脱者」として出し、新規登録の開始日の既定にする（省略時はシーズンの現在日）。
// readonly: 操作できない日（試合日ページで「今の範囲」の外の日）。追加・編集・削除を出さない。
const props = withDefaults(
  defineProps<{
    teamId: number
    defaultPhase?: AbsencePhase
    gameDayActions?: boolean
    asOfDate?: string
    readonly?: boolean
  }>(),
  { defaultPhase: 'pre_game' },
)
const emit = defineEmits<{ changed: [] }>()

const { t } = useI18n()
const { showSnackbar } = useSnackbar()

const season = ref<SeasonDetail | null>(null)
const playerAbsences = ref<PlayerAbsence[]>([])
const loading = ref(true)
const fetchFailed = ref(false)
const isDialogOpen = ref(false)
const selectedAbsence = ref<PlayerAbsence | null>(null)

const activeHeaders = computed(() => [
  {
    title: t('playerAbsenceHistory.tableHeaders.playerName'),
    key: 'player_name',
    cellProps: tableCell.title,
  },
  {
    title: t('playerAbsenceHistory.tableHeaders.absenceType'),
    key: 'absence_type',
    cellProps: tableCell.sub1,
  },
  { title: t('playerAbsenceHistory.tableHeaders.reason'), key: 'reason' },
  { title: t('playerAbsenceHistory.tableHeaders.startDate'), key: 'start_date' },
  { title: t('playerAbsenceHistory.tableHeaders.phase'), key: 'phase', cellProps: tableCell.sub2 },
  {
    title: t('seasonAbsenceTab.headers.remaining'),
    key: 'remaining',
    sortable: false,
    cellProps: tableCell.noteLabeled,
  },
  {
    title: t('playerAbsenceHistory.tableHeaders.actions'),
    key: 'actions',
    sortable: false,
    cellProps: tableCell.act,
  },
])

const pastHeaders = computed(() => [
  {
    title: t('playerAbsenceHistory.tableHeaders.playerName'),
    key: 'player_name',
    cellProps: tableCell.title,
  },
  {
    title: t('playerAbsenceHistory.tableHeaders.absenceType'),
    key: 'absence_type',
    cellProps: tableCell.sub1,
  },
  { title: t('playerAbsenceHistory.tableHeaders.reason'), key: 'reason' },
  { title: t('playerAbsenceHistory.tableHeaders.startDate'), key: 'start_date' },
  { title: t('playerAbsenceHistory.tableHeaders.phase'), key: 'phase', cellProps: tableCell.sub2 },
  {
    title: t('seasonAbsenceTab.headers.returnDate'),
    key: 'effective_end_date',
    cellProps: tableCell.noteLabeled,
  },
  { title: t('seasonAbsenceTab.headers.duration'), key: 'duration' },
  {
    title: t('playerAbsenceHistory.tableHeaders.actions'),
    key: 'actions',
    sortable: false,
    cellProps: tableCell.act,
  },
])

const initialStartDateForDialog = computed(() => {
  if (props.asOfDate) return props.asOfDate
  if (!season.value) return new Date().toISOString().split('T')[0]
  return new Date(season.value?.current_date).toISOString().split('T')[0]
})

const currentSeasonDate = computed(() => {
  if (props.asOfDate) return new Date(props.asOfDate)
  return season.value?.current_date ? new Date(season.value.current_date) : new Date()
})

// 境目は effective_start_date でなく start_date で切る（試合中の離脱を、入れた日のうちは入れた場所から見えるように）
const isUpcoming = (a: PlayerAbsence) => new Date(a.start_date) > currentSeasonDate.value
const isPast = (a: PlayerAbsence) =>
  !isUpcoming(a) &&
  !!a.effective_end_date &&
  new Date(a.effective_end_date) <= currentSeasonDate.value

const activeAbsences = computed(() =>
  playerAbsences.value.filter((a) => !isUpcoming(a) && !isPast(a)),
)
const upcomingAbsences = computed(() => playerAbsences.value.filter(isUpcoming))
const pastAbsences = computed(() => playerAbsences.value.filter(isPast))

// 折りたたみの 2 枚。これからの離脱は 1 件以上ある時だけ出し、開いた状態で始める
const foldedSections = computed(() => [
  ...(upcomingAbsences.value.length > 0
    ? [
        {
          value: 'upcoming',
          icon: 'mdi-calendar-clock',
          title: 'seasonAbsenceTab.upcomingAbsences',
          items: upcomingAbsences.value,
        },
      ]
    : []),
  {
    value: 'past',
    icon: 'mdi-history',
    title: 'seasonAbsenceTab.pastAbsences',
    items: pastAbsences.value,
  },
])
const openPanels = ref<string[]>([])
let panelsInitialized = false

const getRemainingCount = (absence: PlayerAbsence): number | null => {
  if (!absence.effective_end_date) return null
  const endDate = new Date(absence.effective_end_date)
  // 試合中の離脱は、試合に出た日（start_date）を離脱に数えない。その日に見ても翌日（effective_start_date）から数える
  let from = currentSeasonDate.value.getTime()
  if (absence.phase === 'in_game' && absence.effective_start_date) {
    from = Math.max(from, new Date(absence.effective_start_date).getTime())
  }
  const diffMs = endDate.getTime() - from
  return Math.max(0, Math.ceil(diffMs / (1000 * 60 * 60 * 24)))
}

const getRowProps = ({ item }: { item: PlayerAbsence }) => {
  const remaining = getRemainingCount(item)
  if (remaining !== null && remaining <= 2) {
    return { class: 'bg-state-done' }
  }
  return {}
}

const formatDate = (dateStr: string) => {
  return new Date(dateStr).toLocaleDateString('ja-JP', { month: 'long', day: 'numeric' })
}

const fetchSeason = async () => {
  loading.value = true
  fetchFailed.value = false
  try {
    const response = await axios.get(`/teams/${props.teamId}/season`)
    season.value = response.data
    if (season.value) {
      await fetchPlayerAbsences()
    }
  } catch (error) {
    console.error('Failed to fetch season data:', error)
    fetchFailed.value = true
  } finally {
    loading.value = false
  }
}

// 失敗は呼び出し側（fetchSeason の再読み込み・保存後の再取得）へ投げず、画面の取得失敗に反映する
const fetchPlayerAbsences = async () => {
  if (!season.value) return
  try {
    const response = await axios.get(`/player_absences`, {
      params: { season_id: season.value.id },
    })
    playerAbsences.value = response.data
    fetchFailed.value = false
    if (!panelsInitialized) {
      panelsInitialized = true
      if (upcomingAbsences.value.length > 0) openPanels.value = ['upcoming']
    }
  } catch (error) {
    console.error('Failed to fetch player absences:', error)
    fetchFailed.value = true
  }
}

const handleAbsenceSaved = () => {
  isDialogOpen.value = false
  selectedAbsence.value = null
  fetchPlayerAbsences()
  emit('changed')
}

const editAbsence = (absence: PlayerAbsence | null) => {
  selectedAbsence.value = absence
  isDialogOpen.value = true
}

const deleteAbsence = async (absence: PlayerAbsence) => {
  if (confirm(t('playerAbsenceHistory.confirmDelete', { playerName: absence.player_name }))) {
    try {
      await axios.delete(`/player_absences/${absence.id}`)
      fetchPlayerAbsences()
      emit('changed')
    } catch (error) {
      console.error('Failed to delete player absence:', error)
      showSnackbar(t('seasonAbsenceTab.deleteFailed'), 'error')
    }
  }
}

onMounted(() => {
  fetchSeason()
})
</script>
