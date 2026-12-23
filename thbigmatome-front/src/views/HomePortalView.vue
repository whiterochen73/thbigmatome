<template>
  <!-- ローディング中 -->
  <PageLayout v-if="loading">
    <AsyncState loading empty skeleton="article" />
  </PageLayout>

  <!-- コミッショナー: ダッシュボードのみ表示（リリース向けUI整理: 自チーム・全チーム管理タブは非表示。ポストリリースで復活予定） -->
  <PageLayout v-else-if="isCommissioner">
    <CommissionerDashboard />
  </PageLayout>

  <!-- 非コミッショナー: 既存表示 -->
  <!-- チーム0件 -->
  <PageLayout v-else-if="myTeams.length === 0">
    <AsyncState
      empty
      empty-icon="mdi-account-group-outline"
      :empty-message="
        canAddTeam
          ? 'チームが登録されていません'
          : 'チームが割り当てられていません。コミッショナーにお問い合わせください。'
      "
    >
      <template #empty-actions>
        <div class="d-flex flex-wrap justify-center ga-2">
          <v-btn
            v-if="canAddTeam"
            color="action"
            variant="flat"
            prepend-icon="mdi-plus"
            @click="dialogVisible = true"
          >
            チーム追加
          </v-btn>
          <v-btn
            color="link"
            variant="outlined"
            prepend-icon="mdi-shield-account"
            :style="{ borderColor: 'rgb(var(--v-theme-border-strong))' }"
            to="/teams"
          >
            チーム一覧
          </v-btn>
        </div>
      </template>
    </AsyncState>
    <TeamDialog v-if="canAddTeam" v-model:isVisible="dialogVisible" :team="null" />
  </PageLayout>

  <!-- チーム1件: 即SeasonPortal表示（バーのタイトルはシーズンが宣言する） -->
  <SeasonPortal v-else-if="myTeams.length === 1" :key="myTeams[0].id" :team-id="myTeams[0].id" />

  <!-- チーム2件以上: タブ切り替え -->
  <template v-else>
    <PageLayout width="wide" class="home-team-tabs">
      <template #tabs>
        <v-tabs v-model="selectedTeamId" color="link">
          <v-tab v-for="team in myTeams" :key="team.id" :value="team.id">
            {{ team.name }}
          </v-tab>
        </v-tabs>
      </template>
    </PageLayout>
    <SeasonPortal :key="selectedTeamId" :team-id="selectedTeamId" />
  </template>
</template>

<script setup lang="ts">
import { ref, computed, watch } from 'vue'
import { useTeamSelectionStore } from '@/stores/teamSelection'
import { useAuth } from '@/composables/useAuth'
import { type Team } from '@/types/team'
import SeasonPortal from '@/views/SeasonPortal.vue'
import CommissionerDashboard from '@/components/commissioner/CommissionerDashboard.vue'
import TeamDialog from '@/components/TeamDialog.vue'
import AsyncState from '@/components/shared/AsyncState.vue'
import PageLayout from '@/components/shared/PageLayout.vue'

const teamSelectionStore = useTeamSelectionStore()
const { isCommissioner, canAddTeam } = useAuth()

// チームの追加の後は store が取り直されるので、写しを持たずに追従する
const myTeams = computed(() => teamSelectionStore.myTeams as unknown as Team[])
// teamsLoadedはuseAuth(login/checkAuth)で保証済み → loading初期値はfalse固定
const loading = ref(false)
const selectedTeamId = ref<number>(0)
const dialogVisible = ref(false)

// リリース非表示: タブ関連変数（ポストリリースで復活予定）
// const allTeams = computed(() => teamSelectionStore.allTeams)
// const activeTab = ref('myTeams')
// const selectedAllTeamId = ref<number | null>(null)

watch(selectedTeamId, (id) => {
  const team = myTeams.value.find((t) => t.id === id)
  if (team) teamSelectionStore.selectTeam(team.id, team.name)
})

// 選択中が一覧に無ければ、前回の選択か先頭にする（上の watch より後に置き、初回の選択も書き込ませる）
watch(
  myTeams,
  (teams) => {
    if (teams.length === 0 || teams.some((t) => t.id === selectedTeamId.value)) return
    const found = teams.find((t) => t.id === teamSelectionStore.selectedTeamId)
    selectedTeamId.value = found ? found.id : teams[0].id
  },
  { immediate: true },
)
</script>

<style scoped>
/* チーム切り替えのタブだけの帯。下の SeasonPortal が自分の上余白を持つので、ここは下余白を詰める */
.home-team-tabs {
  padding-bottom: 0;
}
</style>
