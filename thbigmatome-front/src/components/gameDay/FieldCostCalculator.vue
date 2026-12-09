<template>
  <div class="field-cost" data-testid="field-cost-calculator">
    <div class="field-cost__bar">
      <div class="field-cost__modes" role="group">
        <button
          v-for="m in modes"
          :key="m.value"
          type="button"
          class="field-cost__mode"
          :class="{ 'field-cost__mode--on': mode === m.value }"
          :aria-pressed="mode === m.value"
          :data-testid="`fc-mode-${m.value}`"
          @click="mode = m.value"
        >
          <v-icon size="small" aria-hidden="true">{{ m.icon }}</v-icon>
          {{ t(m.labelKey) }}
        </button>
      </div>
      <v-btn
        size="small"
        variant="text"
        prepend-icon="mdi-eraser"
        data-testid="fc-clear"
        @click="clearAll"
      >
        {{ t('fieldCost.clear') }}
      </v-btn>
    </div>

    <div class="field-cost__body">
      <table class="field-cost__table">
        <thead>
          <tr>
            <th>{{ t('fieldCost.order') }}</th>
            <th>{{ t('fieldCost.player') }}</th>
            <th class="text-right">{{ t('fieldCost.cost') }}</th>
            <th>{{ t('fieldCost.mound') }}</th>
          </tr>
        </thead>
        <tbody>
          <tr
            v-for="(slot, i) in slots"
            :key="i"
            :class="{ 'field-cost__row--swapped': result.swapped[i] }"
          >
            <td>{{ i + 1 }}</td>
            <td>
              <select
                class="field-cost__select"
                :value="slot.playerId === null ? '' : String(slot.playerId)"
                :aria-label="`${t('fieldCost.order')} ${i + 1} ${t('fieldCost.player')}`"
                :data-testid="`fc-select-${i}`"
                @change="onSelect(i, ($event.target as HTMLSelectElement).value)"
              >
                <option value=""></option>
                <option v-for="p in optionsFor(i)" :key="p.player_id" :value="String(p.player_id)">
                  {{ p.player_name }}
                </option>
              </select>
              <span
                v-if="chipLabel(slot.playerId)"
                class="field-cost__chip"
                :data-testid="`fc-chip-${i}`"
              >
                {{ chipLabel(slot.playerId) }}
              </span>
              <span
                v-if="result.swapped[i]"
                class="field-cost__chip field-cost__chip--swapped"
                :data-testid="`fc-swapped-${i}`"
              >
                <v-icon size="x-small" aria-hidden="true">mdi-swap-horizontal</v-icon>
                {{ t('fieldCost.swapped') }}
                {{ nameOf(slot.startPlayerId) }}
              </span>
            </td>
            <td class="text-right" :data-testid="`fc-cost-${i}`">
              {{ costLabel(i) }}
            </td>
            <td>
              <button
                type="button"
                class="field-cost__mound"
                :class="{ 'field-cost__mound--on': moundSlot === i }"
                :aria-pressed="moundSlot === i"
                :data-testid="`fc-mound-${i}`"
                @click="moundSlot = toggleMoundSlot(moundSlot, i)"
              >
                <v-icon size="x-small" aria-hidden="true">mdi-baseball</v-icon>
                {{ t('fieldCost.mound') }}
              </button>
            </td>
          </tr>
        </tbody>
      </table>

      <div class="field-cost__out">
        <div class="field-cost__total" data-testid="fc-total">
          <span class="field-cost__total-num">{{ result.total }}</span>
          <span v-if="limit !== null && limit !== undefined" class="field-cost__limit">
            / {{ limit }}
          </span>
        </div>
        <div
          v-if="result.diff"
          class="field-cost__diff"
          :class="`text-${LIMIT_APPEARANCE[result.diff.state === 'ok' ? 'ok' : 'ng'].color}`"
          :data-state="result.diff.state"
          data-testid="fc-diff"
        >
          <v-icon
            :icon="LIMIT_APPEARANCE[result.diff.state === 'ok' ? 'ok' : 'ng'].icon"
            size="small"
            aria-hidden="true"
          />
          {{
            result.diff.state === 'ok'
              ? t('fieldCost.remaining', { n: result.diff.amount })
              : t('fieldCost.over', { n: result.diff.amount })
          }}
        </div>
        <dl class="field-cost__facts">
          <dt>{{ t('fieldCost.start') }}</dt>
          <dd data-testid="fc-start-total">{{ result.startTotal }}</dd>
          <dt>{{ t('fieldCost.swapped') }}</dt>
          <dd data-testid="fc-swap-count">
            {{ t('fieldCost.swapCount', { n: result.swapCount }) }}
          </dd>
          <dt>{{ t('fieldCost.firstSquad') }}</dt>
          <dd data-testid="fc-first-squad">{{ firstSquadCost }}</dd>
        </dl>
        <div class="field-cost__announce">
          <span class="field-cost__announce-label">{{ t('fieldCost.announce') }}</span>
          <span data-testid="fc-announce">{{ announceText }}</span>
          <v-btn
            size="x-small"
            variant="tonal"
            prepend-icon="mdi-content-copy"
            data-testid="fc-copy"
            @click="copyAnnounce"
          >
            {{ copied ? t('fieldCost.copied') : t('fieldCost.copy') }}
          </v-btn>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import axios from 'axios'
import type { RosterPlayer } from '@/types/rosterPlayer'
import { LIMIT_APPEARANCE } from '@/components/shared/rosterLimits'
import {
  FIELD_COST_SLOT_COUNT,
  assignPlayer,
  calcFieldCost,
  slotCost,
  toggleMoundSlot,
  type FieldCostMode,
  type FieldCostPlayer,
  type FieldCostSlot,
} from '@/composables/useFieldCost'

// 何も保存しない（API にも localStorage にも書かない）。上限は props で受け取り、画面に数字を持たない。
const props = defineProps<{
  teamId: number
  gameDate: string
  limit?: number | null
}>()

const { t } = useI18n()

const modes = [
  {
    value: 'start' as FieldCostMode,
    labelKey: 'fieldCost.start',
    icon: 'mdi-clipboard-list-outline',
  },
  {
    value: 'game' as FieldCostMode,
    labelKey: 'fieldCost.inGame',
    icon: 'mdi-baseball-diamond-outline',
  },
]

const emptySlots = (): FieldCostSlot[] =>
  Array.from({ length: FIELD_COST_SLOT_COUNT }, () => ({ startPlayerId: null, playerId: null }))

const roster = ref<RosterPlayer[]>([])
const slots = ref<FieldCostSlot[]>(emptySlots())
const moundSlot = ref<number | null>(null)
const mode = ref<FieldCostMode>('start')
const copied = ref(false)

const rosterById = computed(() => new Map(roster.value.map((p) => [p.player_id, p])))
const playersById = computed(
  () =>
    new Map<number, FieldCostPlayer>(
      roster.value.map((p) => [
        p.player_id,
        { player_id: p.player_id, field_cost: p.field_cost, field_role: p.field_role },
      ]),
    ),
)
const selectable = computed(() => roster.value.filter((p) => p.squad === 'first' && !p.is_absent))

const result = computed(() =>
  calcFieldCost({
    slots: slots.value,
    moundSlot: moundSlot.value,
    players: playersById.value,
    limit: props.limit,
  }),
)

const firstSquadCost = computed(() =>
  roster.value.filter((p) => p.squad === 'first').reduce((sum, p) => sum + p.cost, 0),
)
const announceText = computed(
  () =>
    `${t('fieldCost.firstSquad')} ${firstSquadCost.value} / ${t('gameDay.sections.fieldCost')} ${result.value.startTotal}`,
)

function optionsFor(index: number): RosterPlayer[] {
  const usedElsewhere = new Set(slots.value.filter((_, i) => i !== index).map((s) => s.playerId))
  return selectable.value.filter((p) => !usedElsewhere.has(p.player_id))
}

function onSelect(index: number, value: string) {
  slots.value = assignPlayer(slots.value, index, value === '' ? null : Number(value), mode.value)
}

function nameOf(id: number | null): string {
  return id === null ? '' : (rosterById.value.get(id)?.player_name ?? '')
}

function chipLabel(id: number | null): string {
  if (id === null) return ''
  const p = rosterById.value.get(id)
  if (!p) return ''
  if (p.pitcher_fielder_kind === 'two_way') return t('teamMembers.costTypes.two_way_cost')
  if (p.field_role === 'pitcher') return t('teamMembers.positionPitcher')
  return ''
}

function costLabel(index: number): string {
  const id = slots.value[index].playerId
  if (id === null) return ''
  const p = playersById.value.get(id)
  if (
    p &&
    p.field_role !== 'pitcher' &&
    (p.field_cost ?? null) === null &&
    moundSlot.value !== index
  ) {
    return '—'
  }
  return String(slotCost(p, moundSlot.value === index))
}

function clearAll() {
  slots.value = emptySlots()
  moundSlot.value = null
}

async function copyAnnounce() {
  try {
    await navigator.clipboard.writeText(announceText.value)
    copied.value = true
    setTimeout(() => (copied.value = false), 2000)
  } catch {
    copied.value = false
  }
}

onMounted(async () => {
  try {
    const res = await axios.get<{ roster: RosterPlayer[] }>(`/teams/${props.teamId}/roster`, {
      params: { target_date: props.gameDate, phase: 'in_game' },
    })
    roster.value = res.data.roster ?? []
  } catch (e) {
    console.error('Failed to load roster for field cost:', e)
  }
})
</script>

<style scoped>
.field-cost__bar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  margin-bottom: 8px;
}
.field-cost__modes {
  display: inline-flex;
  gap: 4px;
}
.field-cost__mode,
.field-cost__mound {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  padding: 2px 10px;
  border: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
  border-radius: 12px;
  font-size: 0.8125rem;
  cursor: pointer;
}
.field-cost__mode--on,
.field-cost__mound--on {
  background: rgb(var(--v-theme-primary));
  color: rgb(var(--v-theme-on-primary));
}
.field-cost__body {
  display: grid;
  grid-template-columns: minmax(0, 3fr) minmax(0, 2fr);
  gap: 16px;
}
@media (max-width: 760px) {
  .field-cost__body {
    grid-template-columns: minmax(0, 1fr);
  }
  .field-cost__select {
    min-width: 7em;
  }
  .field-cost__table th,
  .field-cost__table td {
    padding: 4px 3px;
  }
  .field-cost__mound {
    padding: 2px 6px;
  }
}
.field-cost__table {
  width: 100%;
  border-collapse: collapse;
}
.field-cost__table th,
.field-cost__table td {
  padding: 4px 6px;
  text-align: left;
  border-bottom: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
}
.field-cost__table .text-right {
  text-align: right;
}
.field-cost__row--swapped {
  background: rgba(var(--v-theme-warning), 0.15);
}
.field-cost__select {
  min-width: 8em;
  max-width: 100%;
  height: 36px;
  padding: 0 8px;
  background: transparent;
  color: rgba(var(--v-theme-on-surface), var(--v-high-emphasis-opacity));
  font: inherit;
  border: 1px solid rgba(var(--v-border-color), var(--v-medium-emphasis-opacity));
  border-radius: 4px;
}
.field-cost__select:hover {
  border-color: rgba(var(--v-theme-on-surface), var(--v-high-emphasis-opacity));
}
.field-cost__select:focus {
  outline: none;
  border-color: rgb(var(--v-theme-primary));
  box-shadow: 0 0 0 1px rgb(var(--v-theme-primary));
}
.field-cost__select option {
  background: rgb(var(--v-theme-surface));
  color: rgb(var(--v-theme-on-surface));
}
.field-cost__table th:nth-child(1),
.field-cost__table td:nth-child(1),
.field-cost__table th:nth-child(3),
.field-cost__table td:nth-child(3),
.field-cost__table th:nth-child(4),
.field-cost__table td:nth-child(4) {
  white-space: nowrap;
}
.field-cost__chip {
  display: inline-flex;
  align-items: center;
  gap: 2px;
  margin-left: 6px;
  padding: 0 8px;
  border: 1px solid currentColor;
  border-radius: 10px;
  font-size: 0.75rem;
  white-space: nowrap;
}
.field-cost__total-num {
  font-size: 2.5rem;
  font-weight: 700;
}
.field-cost__limit {
  margin-left: 4px;
  font-size: 1.125rem;
}
.field-cost__diff {
  font-weight: 700;
}
.field-cost__facts {
  display: grid;
  grid-template-columns: auto 1fr;
  gap: 2px 12px;
  margin: 12px 0;
}
.field-cost__facts dd {
  margin: 0;
  font-weight: 700;
}
.field-cost__announce {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px;
}
.field-cost__announce-label {
  font-size: 0.75rem;
  opacity: 0.7;
}
</style>
