<template>
  <ul
    v-if="hits?.length"
    class="bio-hits"
    data-testid="bio-hits"
    :aria-label="t('biorhythm.label')"
  >
    <li
      v-for="(hit, i) in hits"
      :key="`${hit.player_id}-${i}`"
      class="bio-hit"
      data-testid="bio-hit"
    >
      <span class="bio-name" data-testid="bio-name">{{ hit.player_name }}</span>
      <span v-if="hit.effect" class="bio-effect" data-testid="bio-effect">{{ hit.effect }}</span>
    </li>
  </ul>
</template>

<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import type { BiorhythmPlayer } from '@/types/biorhythmDisplay'

// その日に当たる選手（カードの全員）と、結果の記載があるカードの効果。並びは渡された順。該当 0 人なら欄そのものを出さない
defineProps<{ hits?: BiorhythmPlayer[] | null }>()
const { t } = useI18n()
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
