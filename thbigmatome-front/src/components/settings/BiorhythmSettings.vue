<template>
  <GenericMasterSettings
    :title="t('settings.biorhythm.title')"
    icon="mdi-chart-line"
    endpoint="/biorhythms"
    i18n-key="settings.biorhythm"
    :dialog-component="BiorhythmDialog"
    :has-description-column="false"
    :editable="isCommissioner"
    :additional-headers="additionalHeaders"
  >
    <!-- eslint-disable-next-line vue/valid-v-slot -->
    <template #item.kind="{ item }">
      {{ t(`settings.biorhythm.kinds.${item.kind}`) }}
    </template>
    <!-- eslint-disable-next-line vue/valid-v-slot -->
    <template #item.start_date="{ item }">
      {{ formatDate(item.start_date) }}
    </template>
    <!-- eslint-disable-next-line vue/valid-v-slot -->
    <template #item.end_date="{ item }">
      {{ formatDate(item.end_date) }}
    </template>
  </GenericMasterSettings>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { useAuth } from '@/composables/useAuth'
import GenericMasterSettings from '@/components/settings/GenericMasterSettings.vue'
import BiorhythmDialog from '@/components/settings/BiorhythmDialog.vue'
import { tableCell } from '@/components/shared/tableCells'

const { t } = useI18n()
const { isCommissioner } = useAuth()

// 暦の年・種別を要点に、期間は補足の行に並べる。表の日付は暦の年で区別するので「M/D」だけ出す
const additionalHeaders = computed(() => [
  {
    title: t('settings.biorhythm.headers.calendar_year'),
    key: 'calendar_year',
    sortable: true,
    cellProps: tableCell.sub1Labeled,
  },
  {
    title: t('settings.biorhythm.headers.kind'),
    key: 'kind',
    sortable: true,
    cellProps: tableCell.sub2Labeled,
  },
  {
    title: t('settings.biorhythm.headers.start_date'),
    key: 'start_date',
    sortable: true,
    cellProps: tableCell.noteLabeled,
  },
  {
    title: t('settings.biorhythm.headers.end_date'),
    key: 'end_date',
    sortable: true,
    cellProps: tableCell.note2Labeled,
  },
])

const formatDate = (dateString: string) =>
  dateString ? dateString.substring(5).replace('-', '/') : ''
</script>
