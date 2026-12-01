<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import CampaignLayout from 'dashboard/components-next/Campaigns/CampaignLayout.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import ApiClient from 'dashboard/api/ApiClient';

const store = useStore();
const inboxes = computed(() => store.getters['inboxes/getInboxes']);
const api = new ApiClient('broadcast_campaigns', { accountScoped: true });

const isCreating = ref(false);
const isEditing = ref(false);
const editingCampaignId = ref(null);
const inboxId = ref('');
const title = ref('');
const template = ref('');
const windowStart = ref('08:00');
const windowEnd = ref('15:30');
const messagesPerWindow = ref(5);
const minGapMinutes = ref(30);
const countMode = ref('fixed');
const startMode = ref('now');
const startDate = ref('');
const eligibleCount = ref(0);
const todayDateStr = new Date().toISOString().slice(0, 10);
const examples = ref([]);
const variationCount = ref(1);
const imageFiles = ref([]);
const imagePreviews = ref([]);
const existingImages = ref([]);
const removedImageIds = ref([]);
const MAX_IMAGE_SIZE = 10 * 1024 * 1024;
const STATUS_CLASSES = {
  active: 'bg-n-teal-2 text-n-teal-11',
  paused: 'bg-n-amber-2 text-n-amber-11',
  completed: 'bg-n-slate-3 text-n-slate-11',
  cancelled: 'bg-n-slate-3 text-n-slate-11',
};
const STATUS_LABELS = {
  active: 'Aktif',
  paused: 'Dijeda',
  completed: 'Selesai',
  cancelled: 'Dibatalkan',
};
const campaigns = ref([]);
const campaign = ref(null);
const logs = ref([]);
const search = ref('');
const statusFilter = ref('');
const page = ref(1);
const pageSize = 25;
const totalLogs = ref(0);
const totalPages = ref(1);
let searchTimeout;

const fetchEligibleCount = async () => {
  if (!inboxId.value) {
    eligibleCount.value = 0;
    return;
  }
  const { data } = await window.axios.get(`${api.url}/eligible_count`, {
    params: { inbox_id: inboxId.value },
  });
  eligibleCount.value = data.count || 0;
};

const finishEstimate = computed(() => {
  const effectiveDaily =
    countMode.value === 'random'
      ? (Number(messagesPerWindow.value || 5) + 1) / 2
      : Number(messagesPerWindow.value || 5);
  const estDays = Math.ceil(eligibleCount.value / (effectiveDaily || 1));
  const base =
    startMode.value === 'custom' && startDate.value
      ? new Date(startDate.value)
      : new Date();
  const finishDate = new Date(
    base.getTime() + Math.max(0, estDays - 1) * 86400000
  );
  return { effectiveDaily, estDays, finishDate };
});

watch(inboxId, fetchEligibleCount);

watch(template, val => {
  if (!val || !val.trim()) {
    examples.value = [];
    variationCount.value = 0;
  }
});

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
  const text = value || '';
  const matches = text.match(/\{[^{}]*\}/g);
  if (!matches) return 1;
  return matches.reduce((count, match) => {
    const inner = match.slice(1, -1);
    const options = inner.split('|');
    return count * (options.length || 1);
  }, 1);
};

const preview = () => {
  if (!template.value || !template.value.trim()) {
    examples.value = [];
    variationCount.value = 0;
    return;
  }

  variationCount.value = countVariations(template.value);
  examples.value = Array.from({ length: 3 }, () => spin(template.value));
};

const loadLogs = async () => {
  if (!campaign.value) return;
  const { data } = await window.axios.get(
    `${api.url}/${campaign.value.id}/messages`,
    {
      params: {
        q: search.value,
        status: statusFilter.value || undefined,
        page: page.value,
        per_page: pageSize,
      },
    }
  );
  logs.value = data.data || [];
  totalLogs.value = data.total || 0;
  totalPages.value =
    data.total_pages || Math.max(1, Math.ceil(totalLogs.value / pageSize));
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

const saveCampaign = async () => {
  const filesToUpload = [...imageFiles.value];
  const wasEditing = isEditing.value;
  try {
    const formData = new FormData();
    if (!isEditing.value)
      formData.append('broadcast_campaign[inbox_id]', inboxId.value);
    formData.append('broadcast_campaign[title]', title.value);
    formData.append('broadcast_campaign[template]', template.value);
    formData.append('broadcast_campaign[window_start]', windowStart.value);
    formData.append('broadcast_campaign[window_end]', windowEnd.value);
    formData.append(
      'broadcast_campaign[messages_per_window]',
      messagesPerWindow.value
    );
    formData.append('broadcast_campaign[min_gap_minutes]', minGapMinutes.value);
    formData.append('broadcast_campaign[count_mode]', countMode.value);
    if (!isEditing.value) {
      formData.append(
        'broadcast_campaign[start_date]',
        startMode.value === 'custom' ? startDate.value : ''
      );
    } else {
      removedImageIds.value.forEach(id =>
        formData.append('broadcast_campaign[remove_image_ids][]', id)
      );
    }
    filesToUpload.forEach(file => {
      formData.append('broadcast_campaign[images][]', file);
    });
    const endpoint = isEditing.value
      ? `${api.url}/${editingCampaignId.value}`
      : api.url;
    const { data } = isEditing.value
      ? await window.axios.patch(endpoint, formData)
      : await window.axios.post(endpoint, formData);
    campaign.value = data;
    imageFiles.value = [];
    imagePreviews.value.forEach(image => URL.revokeObjectURL(image.url));
    imagePreviews.value = [];
    existingImages.value = [];
    removedImageIds.value = [];
    isEditing.value = false;
    editingCampaignId.value = null;
    isCreating.value = false;
    await loadCampaigns();
    useAlert(
      wasEditing
        ? 'Kampanye berhasil diperbarui'
        : 'Kampanye berhasil dijadwalkan'
    );
  } catch (error) {
    useAlert(
      error.response?.data?.error || error.message || 'Gagal menyimpan kampanye'
    );
  }
};

const openEdit = () => {
  if (!campaign.value || !['active', 'paused'].includes(campaign.value.status))
    return;
  isEditing.value = true;
  isCreating.value = true;
  editingCampaignId.value = campaign.value.id;
  inboxId.value = String(campaign.value.inbox_id);
  title.value = campaign.value.title;
  template.value = campaign.value.template;
  windowStart.value = campaign.value.window_start;
  windowEnd.value = campaign.value.window_end;
  messagesPerWindow.value = campaign.value.messages_per_window;
  minGapMinutes.value = campaign.value.min_gap_minutes;
  countMode.value = campaign.value.count_mode;
  existingImages.value = [...(campaign.value.images || [])];
  removedImageIds.value = [];
};

const removeExistingImage = image => {
  removedImageIds.value.push(image.id);
  existingImages.value = existingImages.value.filter(
    item => item.id !== image.id
  );
};

const cancelCampaign = async () => {
  if (
    !campaign.value ||
    !window.confirm(
      `Batalkan campaign ini? Sisa antrean (${campaign.value.pending || 0} pesan) akan dihapus dan tidak akan terkirim.`
    )
  )
    return;
  try {
    await window.axios.post(`${api.url}/${campaign.value.id}/cancel`);
    await loadCampaigns();
    useAlert('Campaign berhasil dibatalkan');
  } catch (error) {
    useAlert(
      error.response?.data?.error ||
        error.message ||
        'Gagal membatalkan campaign'
    );
  }
};

const deleteScheduledMessage = async item => {
  if (
    !window.confirm(
      'Hapus nomor ini dari antrean? Sisa antrean akan dihitung ulang.'
    )
  )
    return;
  try {
    await window.axios.delete(
      `${api.url}/${campaign.value.id}/messages/${item.id}`
    );
    await loadCampaigns();
    useAlert('Nomor dihapus dari antrean');
  } catch (error) {
    useAlert(
      error.response?.data?.error || error.message || 'Gagal menghapus nomor'
    );
    await loadLogs();
  }
};

const addImages = event => {
  Array.from(event.target.files || []).forEach(file => {
    if (file.size > MAX_IMAGE_SIZE) {
      useAlert(`Ukuran ${file.name} melebihi batas maksimal 10 MB`);
      return;
    }
    imageFiles.value.push(file);
    imagePreviews.value.push({ file, url: URL.createObjectURL(file) });
  });
  event.target.value = '';
};

const removeImage = index => {
  URL.revokeObjectURL(imagePreviews.value[index].url);
  imageFiles.value.splice(index, 1);
  imagePreviews.value.splice(index, 1);
};

const updateCampaignStatus = async action => {
  try {
    await window.axios.post(`${api.url}/${campaign.value.id}/${action}`);
    await loadCampaigns();
  } catch (error) {
    useAlert(error.message || 'Gagal memperbarui kampanye');
  }
};

const onStatusFilterChange = () => {
  page.value = 1;
  loadLogs();
};

const visibleLogs = computed(() => logs.value);
const formatDate = value =>
  value ? new Date(value).toLocaleDateString('id-ID') : '—';
const formatDateTime = value =>
  value
    ? new Date(value).toLocaleString('id-ID', {
        day: '2-digit',
        month: '2-digit',
        year: 'numeric',
        hour: '2-digit',
        minute: '2-digit',
        hour12: false,
      })
    : '—';
const pageNumbers = computed(() => {
  const pages = new Set([
    1,
    totalPages.value,
    page.value - 1,
    page.value,
    page.value + 1,
  ]);
  return [...pages]
    .filter(value => value >= 1 && value <= totalPages.value)
    .sort((a, b) => a - b);
});
const pageRangeStart = computed(() =>
  totalLogs.value ? (page.value - 1) * pageSize + 1 : 0
);
const pageRangeEnd = computed(() =>
  Math.min(page.value * pageSize, totalLogs.value)
);
const summaryStats = computed(() => [
  { label: 'Total', value: campaign.value?.total },
  { label: 'Terkirim', value: campaign.value?.sent },
  { label: 'Terjadwal', value: campaign.value?.pending },
  { label: 'Gagal', value: campaign.value?.failed },
  { label: 'Opt-out', value: campaign.value?.opt_out },
]);
const statusBadgeClass = computed(() => STATUS_CLASSES[campaign.value?.status]);
const modeSummary = computed(() => {
  if (campaign.value?.count_mode === 'random') {
    const dailyQuota = campaign.value.daily_quota || 0;
    const dailyLimit = campaign.value.messages_per_window;
    return `Acak · ${dailyQuota}/${dailyLimit} hari ini`;
  }
  return `Tetap · ${campaign.value?.messages_per_window}/hari`;
});
const estimatedFinishLabel = computed(() => {
  if (
    campaign.value?.progress === 100 ||
    campaign.value?.status === 'completed'
  ) {
    return 'Selesai';
  }
  return formatDateTime(campaign.value?.estimated_finish_at);
});
const scheduleSearch = () => {
  clearTimeout(searchTimeout);
  page.value = 1;
  searchTimeout = setTimeout(loadLogs, 300);
};
const changePage = nextPage => {
  page.value = nextPage;
  loadLogs();
};
const statusLabel = computed(() => STATUS_LABELS[campaign.value?.status] || '');
onMounted(async () => {
  if (!inboxes.value.length) await store.dispatch('inboxes/get');
  const preferred = inboxes.value.find(item =>
    item.name?.toLowerCase().includes('hayybrew')
  );
  inboxId.value = String((preferred || inboxes.value[0])?.id || '');
  await fetchEligibleCount();
  await loadCampaigns();
});
</script>

<template>
  <!-- eslint-disable @intlify/vue-i18n/no-raw-text -->
  <CampaignLayout
    header-title="Broadcast WhatsApp"
    :button-label="isCreating ? 'Tutup Form' : 'Buat Kampanye'"
    @click="
      isCreating = !isCreating;
      isEditing = false;
    "
  >
    <div class="flex flex-col gap-6">
      <!-- Form Buat Kampanye -->
      <section
        v-if="isCreating"
        class="p-6 bg-n-surface-2 rounded-xl border border-n-weak flex flex-col gap-4"
      >
        <h2 class="text-heading-2">
          {{
            isEditing
              ? 'Ubah Kampanye Broadcast'
              : 'Buat Kampanye Broadcast Baru'
          }}
        </h2>
        <label class="flex flex-col gap-1">
          <span class="text-body-main font-medium">Inbox pengirim</span>
          <select v-model="inboxId" class="form-input" :disabled="isEditing">
            <option
              v-for="item in inboxes"
              :key="item.id"
              :value="String(item.id)"
            >
              {{ item.name }}
            </option>
          </select>
          <span v-if="isEditing" class="text-body-sub text-n-slate-11"
            >Inbox tidak bisa diubah saat campaign berjalan.</span
          >
        </label>
        <fieldset class="flex flex-col gap-2">
          <legend class="text-body-main font-medium">Tanggal mulai</legend>
          <label class="flex items-center gap-2">
            <input
              v-model="startMode"
              :disabled="isEditing"
              type="radio"
              value="now"
              name="startMode"
            />
            <span>Mulai sekarang (hari ini)</span>
          </label>
          <label class="flex items-center gap-2">
            <input
              v-model="startMode"
              :disabled="isEditing"
              type="radio"
              value="custom"
              name="startMode"
            />
            <span>Jadwalkan tanggal tertentu</span>
          </label>
          <input
            v-if="startMode === 'custom'"
            v-model="startDate"
            :disabled="isEditing"
            type="date"
            :min="todayDateStr"
            class="form-input"
          />
        </fieldset>
        <label class="flex flex-col gap-1">
          <span class="text-body-main font-medium">Judul kampanye</span>
          <input
            v-model="title"
            class="form-input"
            placeholder="Misal: Promo Weekend HayyBrew"
          />
        </label>
        <label class="flex flex-col gap-1">
          <span class="text-body-main font-medium"
            >Template pesan (mendukung spintax)</span
          >
          <textarea
            v-model="template"
            class="form-input"
            rows="4"
            placeholder="{Halo|Hai} {kak|mas}, ..."
          />
        </label>
        <div class="flex flex-col gap-2">
          <div>
            <NextButton
              label="Lihat Contoh Variasi"
              size="sm"
              type="button"
              :disabled="!template || !template.trim()"
              @click.prevent="preview"
            />
          </div>
          <p v-if="examples.length" class="text-body-sub text-n-slate-11">
            Perkiraan variasi: {{ variationCount }}
          </p>
          <ul
            v-if="examples.length"
            class="list-disc pl-5 text-body-sub text-n-slate-12"
          >
            <li v-for="(example, index) in examples" :key="index">
              {{ example }}
            </li>
          </ul>
        </div>
        <div class="grid grid-cols-1 md:grid-cols-5 gap-4">
          <label class="flex flex-col gap-1">
            <span class="text-body-main font-medium">Jam mulai</span>
            <input v-model="windowStart" type="time" class="form-input" />
          </label>
          <label class="flex flex-col gap-1">
            <span class="text-body-main font-medium">Jam selesai</span>
            <input v-model="windowEnd" type="time" class="form-input" />
          </label>
          <p class="md:col-span-5 text-body-sub text-n-slate-11">
            {{
              eligibleCount === 0
                ? 'Belum ada kontak yang bisa dikirimi di inbox ini'
                : `Dari ${eligibleCount} kontak di inbox ini, dengan ~${finishEstimate.effectiveDaily} pesan/hari, perkiraan selesai ~${finishEstimate.estDays} hari (${formatDate(finishEstimate.finishDate)})`
            }}
          </p>
          <label class="flex flex-col gap-1">
            <span class="text-body-main font-medium">Maks pesan / jendela</span>
            <input
              v-model.number="messagesPerWindow"
              type="number"
              min="1"
              class="form-input"
            />
          </label>
          <div class="flex flex-col gap-1">
            <span class="text-body-main font-medium">Mode jumlah</span>
            <div class="flex items-center gap-4 h-10">
              <label class="flex items-center gap-2 cursor-pointer">
                <input
                  v-model="countMode"
                  type="radio"
                  value="fixed"
                  name="countModeRadio"
                />
                <span class="text-body-main">Tetap</span>
              </label>
              <label class="flex items-center gap-2 cursor-pointer">
                <input
                  v-model="countMode"
                  type="radio"
                  value="random"
                  name="countModeRadio"
                />
                <span class="text-body-main">Acak</span>
              </label>
            </div>
          </div>
          <label class="flex flex-col gap-1">
            <span class="text-body-main font-medium">Jeda min. (menit)</span>
            <input
              v-model.number="minGapMinutes"
              type="number"
              min="0"
              class="form-input"
            />
          </label>
        </div>
        <section class="flex flex-col gap-2">
          <label class="flex flex-col gap-1">
            <span class="text-body-main font-medium">Gambar (opsional)</span>
            <input
              type="file"
              accept="image/*"
              multiple
              class="form-input"
              @change="addImages"
            />
          </label>
          <p class="text-body-sub text-n-slate-11">
            Gambar bersifat opsional. Jika mengunggah lebih dari 1 gambar, satu
            gambar akan dipilih secara acak untuk tiap pengiriman (spintax
            gambar). Teks pesan di atas akan menjadi caption.
          </p>
          <p class="text-body-sub text-n-slate-12">
            {{
              imageFiles.length
                ? `${imageFiles.length} variasi gambar diunggah`
                : 'Belum ada gambar (pesan teks saja)'
            }}
          </p>
          <div
            v-if="isEditing && existingImages.length"
            class="flex flex-wrap gap-3"
          >
            <div
              v-for="image in existingImages"
              :key="image.id"
              class="relative"
            >
              <img
                :src="image.url"
                :alt="image.filename"
                class="h-20 w-20 rounded object-cover"
              />
              <button
                type="button"
                class="absolute -top-2 -end-2 rounded-full bg-n-surface-1 p-1"
                :aria-label="`Hapus ${image.filename}`"
                @click="removeExistingImage(image)"
              >
                ×
              </button>
            </div>
          </div>
          <div class="flex flex-wrap gap-3">
            <div
              v-for="(image, index) in imagePreviews"
              :key="image.url"
              class="relative"
            >
              <img
                :src="image.url"
                :alt="image.file.name"
                class="h-20 w-20 rounded object-cover"
              />
              <button
                type="button"
                class="absolute -top-2 -end-2 rounded-full bg-n-surface-1 p-1"
                :aria-label="`Hapus ${image.file.name}`"
                @click="removeImage(index)"
              >
                ×
              </button>
            </div>
          </div>
        </section>
        <div class="flex justify-end gap-3 pt-2">
          <NextButton
            label="Batal"
            color="slate"
            type="button"
            @click="isCreating = false"
          />
          <NextButton
            :label="isEditing ? 'Simpan Perubahan' : 'Jadwalkan Kampanye'"
            type="button"
            :disabled="!inboxId || !title || !template"
            @click="saveCampaign"
          />
        </div>
      </section>

      <!-- Empty State jika belum ada kampanye -->
      <section
        v-if="!campaigns.length && !isCreating"
        class="flex flex-col items-center justify-center p-12 bg-n-surface-2 rounded-xl border border-n-weak text-center gap-4"
      >
        <div class="i-lucide-send text-4xl text-n-slate-10" />
        <h3 class="text-heading-2">Belum ada kampanye broadcast</h3>
        <p class="text-body-main text-n-slate-11 max-w-md">
          Kirim pengumuman otomatis ke pelanggan WhatsApp dengan variasi spintax
          dan jeda aman anti-ban.
        </p>
        <NextButton
          label="Buat Kampanye Pertama"
          icon="i-lucide-plus"
          type="button"
          @click="isCreating = true"
        />
      </section>

      <!-- Ringkasan & Log jika sudah ada kampanye -->
      <section v-if="campaigns.length" class="flex flex-col gap-6">
        <div
          class="p-6 bg-n-surface-2 rounded-xl border border-n-weak flex flex-col gap-4"
        >
          <div class="flex flex-wrap items-center justify-between gap-3">
            <div class="flex items-center gap-3">
              <h2 class="text-heading-2">Ringkasan Kampanye</h2>
              <span
                v-if="campaign"
                class="rounded-full px-2.5 py-1 text-xs font-medium"
                :class="statusBadgeClass"
              >
                {{ statusLabel }}
              </span>
            </div>
            <select
              v-model="campaign"
              class="form-input max-w-xs"
              @change="
                page = 1;
                loadLogs();
              "
            >
              <option v-for="item in campaigns" :key="item.id" :value="item">
                {{ item.title }}
              </option>
            </select>
          </div>

          <div v-if="campaign" class="flex flex-col gap-4">
            <div class="grid grid-cols-2 sm:grid-cols-5 gap-2.5">
              <div
                v-for="stat in summaryStats"
                :key="stat.label"
                class="rounded-lg border border-n-weak bg-n-surface-1 p-3"
              >
                <div class="text-xl font-semibold text-n-slate-12">
                  {{ stat.value }}
                </div>
                <div class="text-xs text-n-slate-11">{{ stat.label }}</div>
              </div>
            </div>
            <div class="flex flex-col gap-2">
              <div class="flex items-center gap-3">
                <div
                  class="h-2 flex-1 overflow-hidden rounded-full bg-n-slate-3"
                >
                  <div
                    class="h-full rounded-full bg-n-brand"
                    :style="{ width: `${campaign.progress}%` }"
                  />
                </div>
                <span class="text-sm font-semibold text-n-slate-12">
                  {{ campaign.progress }}%
                </span>
              </div>
              <div
                class="flex flex-wrap gap-x-5 gap-y-1 text-xs text-n-slate-11"
              >
                <span>
                  Mode:
                  <strong class="text-n-slate-12">{{ modeSummary }}</strong>
                </span>
                <span>
                  Mulai:
                  <strong class="text-n-slate-12">
                    {{
                      campaign.start_date
                        ? formatDate(campaign.start_date)
                        : 'Hari ini'
                    }}
                  </strong>
                </span>
                <span>
                  Estimasi selesai:
                  <strong class="text-n-slate-12">
                    {{ estimatedFinishLabel }}
                  </strong>
                </span>
              </div>
            </div>
            <div class="flex justify-end gap-2">
              <NextButton
                v-if="campaign.status === 'active'"
                label="Jeda"
                size="sm"
                color="amber"
                variant="outline"
                type="button"
                @click="updateCampaignStatus('pause')"
              />
              <NextButton
                v-if="['active', 'paused'].includes(campaign.status)"
                label="Ubah"
                size="sm"
                variant="outline"
                type="button"
                @click="openEdit"
              />
              <NextButton
                v-if="['active', 'paused'].includes(campaign.status)"
                label="Batalkan"
                size="sm"
                color="slate"
                variant="outline"
                type="button"
                @click="cancelCampaign"
              />
              <NextButton
                v-if="campaign.status === 'paused'"
                label="Lanjutkan"
                size="sm"
                color="teal"
                type="button"
                @click="updateCampaignStatus('resume')"
              />
            </div>
          </div>
        </div>

        <!-- Log Pesan -->
        <div
          class="p-6 bg-n-surface-2 rounded-xl border border-n-weak flex flex-col gap-4"
        >
          <div
            class="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between"
          >
            <h2 class="text-heading-2 shrink-0">Log Pesan</h2>
            <div
              class="flex flex-col gap-3 sm:flex-row sm:items-center w-full sm:w-auto"
            >
              <input
                v-model="search"
                class="form-input !mb-0 h-10 w-full sm:w-72 md:w-80 rounded-lg border border-n-weak bg-n-background px-3 py-2 text-body-main text-n-slate-12 placeholder:text-n-slate-10"
                placeholder="Cari kontak atau teks..."
                @input="scheduleSearch"
              />
              <select
                v-model="statusFilter"
                class="form-input !mb-0 h-10 w-full sm:w-44 shrink-0 rounded-lg border border-n-weak bg-n-background px-3 py-2 text-body-main text-n-slate-12"
                @change="onStatusFilterChange"
              >
                <option value="">Semua status</option>
                <option value="scheduled">Terjadwal</option>
                <option value="processing">Diproses</option>
                <option value="sent">Terkirim</option>
                <option value="failed">Gagal</option>
                <option value="opt_out">Opt-out</option>
              </select>
            </div>
          </div>

          <div class="overflow-x-auto">
            <table class="min-w-full text-start text-body-main">
              <thead>
                <tr class="border-b border-n-weak text-n-slate-11">
                  <th class="p-2">Kontak</th>
                  <th class="p-2">Jadwal</th>
                  <th class="p-2">Terkirim</th>
                  <th class="p-2">Status</th>
                  <th class="p-2">Teks Hasil Spin</th>
                  <th class="p-2">Gambar Terkirim</th>
                  <th class="p-2">Error</th>
                  <th class="p-2">Aksi</th>
                </tr>
              </thead>
              <tbody>
                <tr v-if="!visibleLogs.length">
                  <td colspan="8" class="p-6 text-center text-n-slate-11">
                    Tidak ada pesan yang cocok
                  </td>
                </tr>
                <tr
                  v-for="item in visibleLogs"
                  :key="item.id"
                  class="border-b border-n-weak"
                >
                  <td class="p-2">
                    <div class="font-medium">{{ item.contact_name }}</div>
                    <div class="text-body-sub text-n-slate-11">
                      {{ item.phone_number }}
                    </div>
                  </td>
                  <td class="p-2 whitespace-nowrap">
                    {{ formatDateTime(item.scheduled_at) }}
                  </td>
                  <td class="p-2 whitespace-nowrap">
                    {{ formatDateTime(item.sent_at) }}
                  </td>
                  <td class="p-2">
                    <span class="capitalize font-medium">{{
                      item.status
                    }}</span>
                  </td>
                  <td class="p-2 max-w-xs truncate">
                    {{ item.spun_text || '—' }}
                  </td>
                  <td class="p-2">
                    <a
                      v-if="item.sent_image"
                      :href="item.sent_image.url"
                      target="_blank"
                      rel="noopener noreferrer"
                      :aria-label="item.sent_image.filename"
                    >
                      <img
                        :src="item.sent_image.url"
                        :alt="item.sent_image.filename"
                        class="h-10 w-10 rounded object-cover"
                      />
                    </a>
                    <span v-else>—</span>
                  </td>
                  <td class="p-2 text-red-500">
                    {{ item.error_message || '—' }}
                  </td>
                  <td class="p-2">
                    <NextButton
                      v-if="item.status === 'scheduled'"
                      label="Hapus"
                      icon="i-lucide-trash-2"
                      size="xs"
                      color="slate"
                      variant="ghost"
                      type="button"
                      @click="deleteScheduledMessage(item)"
                    />
                  </td>
                </tr>
              </tbody>
            </table>
          </div>

          <div class="flex flex-wrap items-center justify-between gap-3 pt-2">
            <span class="text-body-sub text-n-slate-11">
              Menampilkan {{ pageRangeStart }}–{{ pageRangeEnd }} dari
              {{ totalLogs }} pesan (Halaman {{ page }} dari {{ totalPages }})
            </span>
            <div class="flex gap-2">
              <NextButton
                label="Sebelumnya"
                size="sm"
                type="button"
                :disabled="page <= 1"
                @click="changePage(page - 1)"
              />
              <template v-for="(number, index) in pageNumbers" :key="number">
                <span
                  v-if="index && number - pageNumbers[index - 1] > 1"
                  class="px-1 text-n-slate-10"
                  >...</span
                >
                <NextButton
                  :label="String(number)"
                  size="sm"
                  type="button"
                  :variant="number === page ? 'solid' : 'outline'"
                  :disabled="number === page"
                  @click="changePage(number)"
                />
              </template>
              <NextButton
                label="Selanjutnya"
                size="sm"
                type="button"
                :disabled="page >= totalPages"
                @click="changePage(page + 1)"
              />
            </div>
          </div>
        </div>
      </section>
    </div>
  </CampaignLayout>
</template>
