<script setup>
import { computed, onMounted, ref } from 'vue';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import Button from 'dashboard/components-next/button/Button.vue';

const store = useStore();
const inboxes = computed(() => store.getters['inboxes/getInboxes']);
const inboxId = ref('');
const config = ref({
  enabled: false,
  start: '12:00',
  end: '13:00',
  days: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
  message: '',
  message_short: '',
  timezone: 'Asia/Jakarta',
});
const breakImageFile = ref(null);
const breakImagePreview = ref('');
const removeBreakImage = ref(false);
const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const selectedInbox = computed(() =>
  inboxes.value.find(item => String(item.id) === String(inboxId.value))
);
const loadConfig = () => {
  config.value = {
    enabled: false,
    start: '12:00',
    end: '13:00',
    days: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
    message: '',
    message_short: '',
    timezone: 'Asia/Jakarta',
    ...(selectedInbox.value?.break_config || {}),
  };
  breakImagePreview.value = selectedInbox.value?.break_image_url || '';
  breakImageFile.value = null;
  removeBreakImage.value = false;
};
onMounted(async () => {
  if (!inboxes.value.length) await store.dispatch('inboxes/get');
  inboxId.value = String(inboxes.value[0]?.id || '');
  loadConfig();
});
const onBreakImageChange = event => {
  const [file] = event.target.files || [];
  if (!file) return;
  breakImageFile.value = file;
  breakImagePreview.value = URL.createObjectURL(file);
  removeBreakImage.value = false;
};
const removeBreakImageFile = () => {
  breakImageFile.value = null;
  breakImagePreview.value = '';
  removeBreakImage.value = true;
};
const save = async () => {
  try {
    const imageFile = breakImageFile.value;
    const shouldRemoveImage = removeBreakImage.value;
    await store.dispatch('inboxes/updateInbox', {
      id: selectedInbox.value.id,
      formData: false,
      break_config: config.value,
      channel: {},
    });
    if (imageFile) {
      await store.dispatch('inboxes/updateInbox', {
        id: selectedInbox.value.id,
        formData: true,
        break_image: imageFile,
        channel: {},
      });
      breakImageFile.value = null;
    } else if (shouldRemoveImage) {
      await store.dispatch('inboxes/updateInbox', {
        id: selectedInbox.value.id,
        formData: true,
        remove_break_image: true,
        channel: {},
      });
      removeBreakImage.value = false;
    }
    useAlert('Pengaturan jam istirahat tersimpan');
  } catch (error) {
    useAlert(error.message);
  }
};
</script>

<template>
  <!-- eslint-disable vue/no-bare-strings-in-template, @intlify/vue-i18n/no-raw-text -->
  <section class="w-full max-w-3xl p-6">
    <h1 class="text-heading-1 mb-6">Jam Istirahat</h1>
    <label class="block mb-4"
      >Inbox<select v-model="inboxId" class="form-input" @change="loadConfig">
        <option
          v-for="inbox in inboxes"
          :key="inbox.id"
          :value="String(inbox.id)"
        >
          {{ inbox.name }}
        </option>
      </select></label
    >
    <div v-if="selectedInbox" class="flex flex-col gap-4">
      <label
        ><input v-model="config.enabled" type="checkbox" /> Aktifkan balasan jam
        istirahat</label
      >
      <label>
        Mulai
        <input
          v-model="config.start"
          type="time"
          class="form-input"
        />
      </label>
      <label>
        Selesai
        <input
          v-model="config.end"
          type="time"
          class="form-input"
        />
      </label>
      <fieldset>
        <legend>Hari</legend>
        <label
          v-for="day in days"
          :key="day"
          class="inline-flex gap-1 mr-3"
        >
          <input
            v-model="config.days"
            type="checkbox"
            :value="day"
          />{{ day }}
        </label>
      </fieldset>
      <label
        >Pesan balasan<textarea
          v-model="config.message"
          class="form-input"
          rows="4"
        />
      </label>
      <div>
        <img
          v-if="breakImagePreview"
          :src="breakImagePreview"
          alt="Pratinjau gambar balasan istirahat"
          class="max-h-48 rounded-lg mb-2"
        />
        <div class="flex gap-2 items-center">
          <label class="cursor-pointer"
            ><span class="text-n-brand">{{
              breakImagePreview ? 'Ganti gambar' : 'Upload gambar'
            }}</span
            ><input
              type="file"
              accept="image/*"
              class="sr-only"
              @change="onBreakImageChange"
          /></label>
          <button
            v-if="breakImagePreview"
            type="button"
            class="text-n-ruby-9"
            @click="removeBreakImageFile"
          >
            Hapus gambar
          </button>
        </div>
      </div>
      <Button type="button" label="Simpan" @click="save" />
    </div>
  </section>
</template>
