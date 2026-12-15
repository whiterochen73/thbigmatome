<template>
  <span v-if="names.length" class="bio-term" data-testid="bio-term"
    ><v-icon size="x-small" class="bio-term__icon" aria-hidden="true">mdi-leaf</v-icon
    >{{ names.join('・') }}</span
  >
</template>

<script setup lang="ts">
// 節気名（土用と重なる日は「清明・春の土用」）。名前が空なら何も出さない
defineProps<{ names: string[] }>()
</script>

<style scoped>
.bio-term {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  padding: 2px 10px;
  border-radius: 12px;
  font-size: 0.875rem;
  font-weight: 600;
  line-height: 1.5;
  background: rgb(var(--v-theme-state-done));
  color: rgb(var(--v-theme-on-state-done));
}
</style>
