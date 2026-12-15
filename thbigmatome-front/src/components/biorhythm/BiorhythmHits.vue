<template>
  <ul
    v-if="sorted.length"
    class="bio-hits"
    data-testid="bio-hits"
    :aria-label="t('biorhythm.label')"
  >
    <li
      v-for="hit in sorted"
      :key="`${hit.team_membership_id}-${hit.card_id}`"
      class="bio-hit"
      :class="{ 'bio-hit--second': showSquad && !hit.first }"
      data-testid="bio-hit"
    >
      <span v-if="showSquad" class="bio-squad" data-testid="bio-squad">{{
        hit.first ? t('biorhythm.squad.first') : t('biorhythm.squad.second')
      }}</span>
      <span class="bio-name" data-testid="bio-name">{{ hit.player_name }}</span>
      <span v-if="hit.effect" class="bio-effect" data-testid="bio-effect">{{ hit.effect }}</span>
    </li>
  </ul>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import type { BiorhythmHit } from '@/types/biorhythmDisplay'
import { sortBiorhythmHits } from './biorhythm'

// その日に当たる自チームの選手と効果。該当 0 人なら欄そのものを出さない。
// showSquad: 1 軍・2 軍の印を付ける（試合日ページは 1 軍だけが来るので付けない）
const props = defineProps<{ hits?: BiorhythmHit[] | null; showSquad?: boolean }>()
const { t } = useI18n()
const sorted = computed(() => sortBiorhythmHits(props.hits))
</script>

<style scoped>
.bio-hits {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
  margin: 0;
  padding: 0;
  list-style: none;
}
.bio-hit {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 2px 10px;
  border-radius: 12px;
  font-size: 0.875rem;
  line-height: 1.5;
  background: rgb(var(--v-theme-zone-roster));
  color: rgb(var(--v-theme-on-zone-roster));
}
/* 2 軍は塗らず、枠だけにして 1 軍と見分ける */
.bio-hit--second {
  background: transparent;
  color: rgb(var(--v-theme-on-surface-variant));
  box-shadow: inset 0 0 0 1px rgb(var(--v-theme-border-strong));
}
.bio-squad {
  font-size: 0.75rem;
  font-weight: 700;
}
.bio-name {
  font-weight: 600;
}
.bio-effect {
  font-size: 0.8125rem;
  padding-left: 6px;
  border-left: 1px solid currentColor;
}
@media (max-width: 599.98px) {
  .bio-hits {
    gap: 4px;
  }
  .bio-hit {
    padding: 2px 8px;
    font-size: 0.8125rem;
  }
}
</style>
