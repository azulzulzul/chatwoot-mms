<script setup>
import { computed, onMounted, ref } from 'vue';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import NextButton from 'dashboard/components-next/button/Button.vue';
import ApiClient from 'dashboard/api/ApiClient';

const store = useStore();
const inboxes = computed(() => store.getters['inboxes/getInboxes']);
const api = new ApiClient('broadcast_campaigns', { accountScoped: true });
const inboxId = ref('');
const title = ref('');
const template = ref('');
const windowStart = ref('08:00');
const windowEnd = ref('15:30');
const messagesPerWindow = ref(5);
const minGapMinutes = ref(30);
const examples = ref([]);
const variationCount = ref(1);
const campaigns = ref([]);
const campaign = ref(null);
const logs = ref([]);
const search = ref('');
const statusFilter = ref('');
const page = ref(1);
const pageSize = 25;

const spin = value => {
  let text = value || '';
  while (/\{[^{}]*\}/.test(text)) {
    text = text.replace(/\{([^{}]*)\}/g, (_match, group) => {
      const options = group.split('|');
      return options[Math.floor(Math.random() * options.length)] || '';
    });
  }
  return text;
};

const countVariations = value => {
  let text = value || '';
  let count = 1;
  while (/\{[^{}]*\}/.test(text)) {
    text = text.replace(/\{([^{}]*)\}/g, (_match, group) => {
      const options = group.split('|');
      count *= options.length;
      return options[0] || '';
    });
  }
  return count;
};

const preview = () => {
  variationCount.value = countVariations(template.value);
  examples.value = Array.from({ length: 3 }, () => spin(template.value));
};

const loadCampaigns = async () => {
  const { data } = await api.get();
  campaigns.value = data;
  if (campaign.value) {
    campaign.value = data.find(item => item.id === campaign.value.id) || null;
  }
  if (!campaign.value) campaign.value = data[0] || null;
  if (campaign.value) await loadLogs();
};

const loadLogs = async () => {
  if (!campaign.value) return;
  const { data } = await window.axios.get(`${api.url}/${campaign.value.id}/messages`, {
    params: { q: search.value, status: statusFilter.value || undefined, page: page.value },
  });
  logs.value = data.data || [];
};

const saveCampaign = async () => {
  try {
    const { data } = await api.create({ broadcast_campaign: {
      inbox_id: inboxId.value,
      title: title.value,
      template: template.value,
      window_start: windowStart.value,
      window_end: windowEnd.value,
      messages_per_window: messagesPerWindow.value,
      min_gap_minutes: minGapMinutes.value,
    } });
    campaign.value = data;
    await loadCampaigns();
    useAlert('Kampanye berhasil dijadwalkan');
  } catch (error) {
    useAlert(error.message || 'Gagal menyimpan kampanye');
  }
};

const updateCampaignStatus = async action => {
  try {
    await window.axios.post(`${api.url}/${campaign.value.id}/${action}`);
    await loadCampaigns();
  } catch (error) {
    useAlert(error.message || 'Gagal memperbarui kampanye');
  }
};

const filteredLogs = computed(() => logs.value.filter(item => {
  const matchesStatus = !statusFilter.value || item.status === statusFilter.value;
  const query = search.value.trim().toLowerCase();
  const matchesSearch = !query || `${item.contact_name} ${item.phone_number} ${item.spun_text || ''}`.toLowerCase().includes(query);
  return matchesStatus && matchesSearch;
}));
const totalPages = computed(() => Math.max(1, Math.ceil(filteredLogs.value.length / pageSize)));
const visibleLogs = computed(() => filteredLogs.value.slice((page.value - 1) * pageSize, page.value * pageSize));
const formatDate = value => value ? new Date(value).toLocaleString() : '—';

onMounted(async () => {
  if (!inboxes.value.length) await store.dispatch('inboxes/get');
  const preferred = inboxes.value.find(item => item.name?.toLowerCase().includes('hayybrew'));
  inboxId.value = String((preferred || inboxes.value[0])?.id || '');
  await loadCampaigns();
});
</script>

<template>
  <section class="w-full max-w-5xl p-6 flex flex-col gap-6">
    <header>
      <h1 class="text-heading-1">Pengaturan Broadcast</h1>
      <p class="text-body-main text-n-slate-11 mt-2">Kelola pengumuman terjadwal untuk kontak yang memenuhi kriteria kampanye.</p>
    </header>

    <div class="flex flex-col gap-4">
      <label class="flex flex-col gap-1">Inbox pengirim
        <select v-model="inboxId" class="form-input"><option v-for="item in inboxes" :key="item.id" :value="String(item.id)">{{ item.name }}</option></select>
      </label>
      <label class="flex flex-col gap-1">Judul kampanye<input v-model="title" class="form-input" /></label>
      <label class="flex flex-col gap-1">Template pesan<textarea v-model="template" class="form-input" rows="4" placeholder="{Halo|Hai} {kak|mas}, ..." /></label>
      <div class="flex flex-col gap-2">
        <NextButton label="Lihat Contoh Variasi" @click="preview" />
        <p v-if="examples.length">Perkiraan variasi: {{ variationCount }}</p>
        <ul class="list-disc pl-5"><li v-for="(example, index) in examples" :key="index">{{ example }}</li></ul>
      </div>
      <div class="grid grid-cols-1 md:grid-cols-4 gap-4">
        <label class="flex flex-col gap-1">Jam mulai<input v-model="windowStart" type="time" class="form-input" /></label>
        <label class="flex flex-col gap-1">Jam selesai<input v-model="windowEnd" type="time" class="form-input" /></label>
        <label class="flex flex-col gap-1">Pesan per jendela<input v-model.number="messagesPerWindow" type="number" min="1" class="form-input" /></label>
        <label class="flex flex-col gap-1">Jeda minimum (menit)<input v-model.number="minGapMinutes" type="number" min="0" class="form-input" /></label>
      </div>
      <NextButton label="Simpan / Mulai Kampanye" :disabled="!inboxId || !title || !template" @click="saveCampaign" />
    </div>

    <section v-if="campaigns.length" class="flex flex-col gap-4">
      <h2 class="text-heading-2">Ringkasan Kampanye</h2>
      <select v-model="campaign" class="form-input" @change="page = 1; loadLogs()"><option v-for="item in campaigns" :key="item.id" :value="item">{{ item.title }}</option></select>
      <div v-if="campaign" class="flex flex-wrap gap-4 items-center">
        <span>Total: {{ campaign.total }}</span><span>Terkirim: {{ campaign.sent }}</span><span>Terjadwal: {{ campaign.pending }}</span><span>Gagal: {{ campaign.failed }}</span><span>Opt-out: {{ campaign.opt_out }}</span><span>Status: {{ campaign.status }}</span><span>Progres: {{ campaign.progress }}%</span>
        <NextButton v-if="campaign.status === 'active'" label="Jeda" @click="updateCampaignStatus('pause')" />
        <NextButton v-if="campaign.status === 'paused'" label="Lanjutkan" @click="updateCampaignStatus('resume')" />
      </div>
      <h2 class="text-heading-2">Log Pesan</h2>
      <div class="flex gap-3"><input v-model="search" class="form-input" placeholder="Cari kontak atau teks" @input="page = 1; loadLogs()" /><select v-model="statusFilter" class="form-input" @change="page = 1; loadLogs()"><option value="">Semua status</option><option value="scheduled">Terjadwal</option><option value="sent">Terkirim</option><option value="failed">Gagal</option><option value="opt_out">Opt-out</option></select></div>
      <div class="overflow-x-auto"><table class="min-w-full text-start"><thead><tr><th class="p-2">Kontak</th><th class="p-2">Jadwal</th><th class="p-2">Terkirim</th><th class="p-2">Status</th><th class="p-2">Teks hasil spin</th><th class="p-2">Error</th></tr></thead><tbody><tr v-for="item in visibleLogs" :key="item.id" class="border-t border-n-weak"><td class="p-2">{{ item.contact_name }}<br />{{ item.phone_number }}</td><td class="p-2">{{ formatDate(item.scheduled_at) }}</td><td class="p-2">{{ formatDate(item.sent_at) }}</td><td class="p-2">{{ item.status }}</td><td class="p-2">{{ item.spun_text || '—' }}</td><td class="p-2">{{ item.error_message || '—' }}</td></tr></tbody></table></div>
      <div class="flex items-center gap-3"><NextButton label="Sebelumnya" :disabled="page <= 1" @click="page--; loadLogs()" /><span>Halaman {{ page }} / {{ totalPages }}</span><NextButton label="Berikutnya" :disabled="page >= totalPages" @click="page++; loadLogs()" /></div>
    </section>
  </section>
</template>
