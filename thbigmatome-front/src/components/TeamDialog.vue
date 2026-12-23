<template>
  <v-dialog v-model="isOpen" max-width="500px" persistent>
    <v-card>
      <v-card-title>
        <span class="text-h5">{{
          isNew ? t('teamDialog.title.add') : t('teamDialog.title.edit')
        }}</span>
      </v-card-title>

      <v-card-text>
        <v-container>
          <v-row>
            <v-col cols="12">
              <v-text-field
                v-model="editedTeam.name"
                :label="t('teamDialog.form.name')"
                :rules="[rules.required]"
                required
              ></v-text-field>
            </v-col>
            <v-col cols="12">
              <v-text-field
                v-model="editedTeam.short_name"
                :label="t('teamDialog.form.shortName')"
              ></v-text-field>
            </v-col>
            <v-col v-if="isCommissioner" cols="12">
              <v-autocomplete
                :readonly="!!props.defaultManagerId"
                v-model="editedTeam.director_id"
                :items="managers"
                item-title="name"
                item-value="id"
                :item-props="managerItemProps"
                :label="t('teamDialog.form.director')"
              ></v-autocomplete>
            </v-col>
            <v-col cols="12">
              <div class="text-body-2 mb-1">{{ t('teamDialog.form.teamType') }}</div>
              <v-radio-group v-model="editedTeam.team_type" inline :disabled="!isNew">
                <v-radio value="normal" :label="t('teamDialog.form.teamTypeNormal')"></v-radio>
                <v-radio value="hachinai" :label="t('teamDialog.form.teamTypeHachinai')"></v-radio>
              </v-radio-group>
              <div v-if="!isNew" class="text-caption text-medium-emphasis">
                {{ t('teamDialog.form.teamTypeReadonly') }}
              </div>
            </v-col>
            <v-col v-if="isCommissioner" cols="12">
              <v-checkbox
                v-model="editedTeam.is_active"
                :label="t('teamDialog.form.isActive')"
              ></v-checkbox>
            </v-col>
          </v-row>
        </v-container>
      </v-card-text>

      <v-card-actions>
        <v-spacer></v-spacer>
        <v-btn variant="text" @click="close">
          {{ t('actions.cancel') }}
        </v-btn>
        <v-btn
          color="action"
          variant="flat"
          @click="save"
          :loading="saving"
          :disabled="!isFormValid || saving"
        >
          {{ t('actions.save') }}
        </v-btn>
      </v-card-actions>
    </v-card>
  </v-dialog>
</template>

<script lang="ts" setup>
import { ref, watch, computed } from 'vue'
import { useI18n } from 'vue-i18n'
import axios from '@/plugins/axios'
import { useSnackbar } from '@/composables/useSnackbar'
import { useAuth } from '@/composables/useAuth'
import { type Team } from '@/types/team'
import { type Manager } from '@/types/manager'
import { type PaginatedResponse } from '@/types/pagination'

const { t } = useI18n()
const { showSnackbar } = useSnackbar()
const { isCommissioner, refreshUserState } = useAuth()

interface Props {
  team: Team | null
  defaultManagerId?: number | null
}

const props = withDefaults(defineProps<Props>(), {
  team: null,
  defaultManagerId: null,
})

const emit = defineEmits(['save'])

const isOpen = defineModel<boolean>('isVisible', { default: false })

interface EditedTeam {
  name: string
  short_name: string
  is_active: boolean
  team_type: 'normal' | 'hachinai'
  director_id?: number | null
}

const defaultTeam: EditedTeam = {
  name: '',
  short_name: '',
  is_active: true,
  team_type: 'normal',
  director_id: null,
}
const editedTeam = ref<EditedTeam>({ ...defaultTeam })

const managers = ref<Manager[]>([])
// 送信中。成功した時は閉じ切るまで残し、次に開く時に戻す
const saving = ref(false)

const isNew = computed(() => !props.team)

const rules = {
  required: (value: string) => !!value || t('validation.required'),
}

const isFormValid = computed(() => !!editedTeam.value.name)

const fetchManagers = async () => {
  try {
    const response = await axios.get<PaginatedResponse<Manager>>('/managers', {
      params: { unpaginated: true },
    })
    managers.value = response.data.data
  } catch (error) {
    console.error('Error fetching managers:', error)
    showSnackbar(t('teamDialog.notifications.fetchManagersFailed'), 'error')
  }
}

watch(isOpen, (newVal) => {
  if (newVal) {
    saving.value = false
    if (props.team) {
      // Edit
      editedTeam.value = {
        name: props.team.name,
        short_name: props.team.short_name,
        is_active: props.team.is_active,
        team_type: props.team.team_type ?? 'normal',
        director_id: props.team.director?.id,
      }
    } else {
      // New
      editedTeam.value = { ...defaultTeam, director_id: props.defaultManagerId ?? null }
    }

    if (isCommissioner.value) fetchManagers()
  }
})

watch(
  () => props.defaultManagerId,
  (newManagerId) => {
    if (newManagerId && !props.team) {
      editedTeam.value.director_id = newManagerId
    }
  },
  { immediate: true },
)

const managerItemProps = (manager: Manager) => {
  const count = manager.active_director_team_count ?? 0
  const isAtCapacity = count >= 2 && manager.id !== editedTeam.value.director_id
  return {
    disabled: isAtCapacity,
    subtitle: isAtCapacity ? t('teamDialog.form.directorAtCapacity') : undefined,
  }
}

const close = () => {
  isOpen.value = false
}

const save = async () => {
  if (!isFormValid.value || saving.value) return
  saving.value = true

  const teamData: EditedTeam = { ...editedTeam.value }

  try {
    if (isNew.value) {
      // 一般の追加で選べるのは名前・短縮名・種別だけ（監督は本人になる）
      const { name, short_name, team_type } = teamData
      await axios.post('/teams', {
        team: isCommissioner.value ? teamData : { name, short_name, team_type },
      })
      showSnackbar(t('teamDialog.notifications.addSuccess'), 'success')
      await refreshUserState()
    } else {
      await axios.patch(`/teams/${props.team?.id}`, { team: teamData })
      showSnackbar(t('teamDialog.notifications.updateSuccess'), 'success')
    }
    emit('save')
    close()
  } catch (error: unknown) {
    console.error('Error saving team:', error)
    saving.value = false
    const axiosError = error as { response?: { data?: { errors?: Record<string, string[]> } } }
    if (axiosError.response?.data?.errors) {
      const errorMessages = Object.values(axiosError.response.data.errors).flat().join('\n')
      showSnackbar(
        t('teamDialog.notifications.saveFailedWithErrors', { errors: errorMessages }),
        'error',
      )
    } else {
      showSnackbar(t('teamDialog.notifications.saveFailed'), 'error')
    }
  }
}
</script>
