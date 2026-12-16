<template>
  <v-autocomplete
    v-if="props.showDirector"
    v-model="selectedTeam"
    :items="directorItems"
    item-title="title"
    item-value="id"
    :custom-filter="directorFilter"
  ></v-autocomplete>
  <v-select
    v-else
    v-model="selectedTeam"
    :items="props.teams"
    :item-title="displayNameType"
    item-value="id"
  ></v-select>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import type { Team } from '@/types/team'

const selectedTeam = defineModel()
const props = defineProps({
  teams: {
    type: Array as () => Team[],
    required: true,
  },
  displayNameType: {
    type: String,
    default: 'name',
  },
  // true の時は「正式名（監督名）」表示で、名前・略称・監督名で絞り込める欄にする
  showDirector: {
    type: Boolean,
    default: false,
  },
})

const displayNameType = computed(() => {
  return props.displayNameType === 'short_name' ? 'short_name' : 'name'
})

interface DirectorItem {
  id: number
  title: string
  searchText: string
}

const directorItems = computed<DirectorItem[]>(() =>
  props.teams.map((team) => {
    const directorName = team.director?.name
    return {
      id: team.id,
      title: directorName ? `${team.name}（${directorName}）` : team.name,
      searchText: [team.name, team.short_name, directorName].filter(Boolean).join(' '),
    }
  }),
)

const directorFilter = (_value: unknown, query: string, item?: { raw: DirectorItem }) => {
  const q = query.trim().toLowerCase()
  if (!q) return true
  return (item?.raw.searchText ?? '').toLowerCase().includes(q)
}
</script>
