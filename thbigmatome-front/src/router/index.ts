// src/router/index.ts
import { createRouter, createWebHistory, type RouteRecordRaw } from 'vue-router'
import { authGuard } from './authGuard'
import { installChunkReload } from './chunkReload'
import { useSnackbar } from '@/composables/useSnackbar'
import axios from '@/plugins/axios'
import LoginForm from '@/views/LoginForm.vue'
import DefaultLayout from '@/layouts/DefaultLayout.vue'
import ManagerList from '@/views/ManagerList.vue'
import Players from '@/views/Players.vue'
import CostAssignment from '@/views/CostAssignment.vue'

import Settings from '@/views/Settings.vue'

const routes: RouteRecordRaw[] = [
  {
    path: '/login',
    name: 'Login',
    component: LoginForm,
    meta: { requiresAuth: false },
  },
  {
    path: '/',
    component: DefaultLayout,
    meta: { requiresAuth: true },
    children: [
      {
        path: '',
        name: 'ホーム',
        component: () => import('@/views/HomePortalView.vue'),
        meta: { requiresAuth: true, title: 'ホーム' },
      },
      {
        path: 'managers',
        name: '監督一覧',
        component: ManagerList,
        meta: { requiresAuth: true, requiresCommissioner: true, title: '監督一覧' },
      },
      {
        path: '/teams',
        name: 'TeamList',
        component: () => import('@/views/TeamList.vue'),
        meta: { requiresAuth: true, title: 'チーム一覧' },
      },
      {
        path: '/teams/:teamId/members',
        name: 'TeamMembers',
        component: () => import('@/views/TeamMembers.vue'),
        // シーズンのあるチームはシーズン画面のチーム編成タブへ回す。無い・取得失敗ならこの画面で編成できる
        beforeEnter: async (to) => {
          try {
            const { data } = await axios.get(`/teams/${to.params.teamId}`)
            if (data?.has_season) {
              return { name: 'SeasonPortal', params: { teamId: to.params.teamId }, query: { tab: 'members' } }
            }
          } catch {
            // 取得できなければ回さない
          }
          return true
        },
        meta: { requiresAuth: true, title: 'チーム編成' },
      },
      {
        path: '/players',
        name: 'Players',
        component: Players,
        meta: { requiresAuth: true, title: '選手一覧' },
      },
      {
        path: '/players/:id',
        name: 'PlayerDetail',
        component: () => import('@/views/PlayerDetailView.vue'),
        meta: { requiresAuth: true, title: '選手詳細' },
      },
      {
        path: '/cost_assignment',
        name: 'CostAssignment',
        component: CostAssignment,
        meta: { requiresAuth: true, requiresCommissioner: true, title: 'コスト登録' },
      },
      {
        path: 'settings',
        name: '各種設定',
        component: Settings,
        meta: { title: '設定' },
      },
      {
        path: 'commissioner/dashboard',
        name: 'CommissionerDashboard',
        component: () => import('@/views/commissioner/CommissionerDashboardView.vue'),
        meta: { requiresAuth: true, requiresCommissioner: true, title: 'ダッシュボード' },
      },
      {
        path: 'commissioner/leagues',
        redirect: '/commissioner/competitions',
      },
      {
        path: 'commissioner/stadiums',
        name: 'Stadiums',
        component: () => import('@/views/commissioner/StadiumsView.vue'),
        meta: { requiresAuth: true, requiresCommissioner: true, title: '球場管理' },
      },
      {
        path: 'commissioner/card_sets',
        name: 'CardSets',
        component: () => import('@/views/commissioner/CardSetsView.vue'),
        meta: { requiresAuth: true, requiresCommissioner: true, title: 'カードセット' },
      },
      {
        path: 'commissioner/competitions',
        name: 'Competitions',
        component: () => import('@/views/commissioner/CompetitionsView.vue'),
        meta: { requiresAuth: true, requiresCommissioner: true, title: '大会管理' },
      },
      {
        path: 'commissioner/players',
        redirect: '/players',
      },
      {
        path: 'commissioner/users',
        name: 'Users',
        component: () => import('@/views/commissioner/UsersView.vue'),
        meta: { requiresAuth: true, requiresCommissioner: true, title: 'ユーザー管理' },
      },
      {
        path: '/teams/:teamId/season',
        name: 'SeasonPortal',
        component: () => import('@/views/SeasonPortal.vue'),
        meta: { requiresAuth: true, title: 'シーズン' },
      },
      {
        path: '/teams/:teamId/roster',
        redirect: (to) => ({ path: `/teams/${to.params.teamId}/season`, query: { tab: 'roster' } }),
      },
      {
        path: '/teams/:teamId/season/games/:scheduleId',
        name: 'GameResult',
        component: () => import('@/views/GameResult.vue'),
        meta: { requiresAuth: true, title: '試合結果入力' },
      },
      {
        path: '/teams/:teamId/season/player_absences',
        redirect: (to) => ({
          path: `/teams/${to.params.teamId}/season`,
          query: { tab: 'absences' },
        }),
      },
      {
        path: '/competitions/:id/roster/:teamId',
        name: 'CompetitionRoster',
        component: () => import('@/views/CompetitionRosterView.vue'),
        meta: { requiresAuth: true, title: '大会ロスター' },
      },
      {
        path: '/player-cards',
        name: 'PlayerCards',
        component: () => import('@/views/PlayerCardsView.vue'),
        meta: { requiresAuth: true, title: '選手カード' },
      },
      {
        path: '/player-cards/:id',
        name: 'PlayerCardDetail',
        component: () => import('@/views/PlayerCardDetailView.vue'),
        meta: { requiresAuth: true, title: '選手カード詳細' },
      },
    ],
  },
  {
    path: '/:pathMatch(.*)*',
    redirect: '/',
  },
]

const router = createRouter({
  history: createWebHistory(import.meta.env.BASE_URL),
  routes,
})

// 認証ガードを適用
router.beforeEach(authGuard)

// 更新で古くなった部品が読めない時は読み直す。認証ガードの後に置く
installChunkReload(router, {
  notify: () =>
    useSnackbar().showSnackbar('画面を読み込めませんでした。再読み込みしてください', 'error'),
})

export default router
