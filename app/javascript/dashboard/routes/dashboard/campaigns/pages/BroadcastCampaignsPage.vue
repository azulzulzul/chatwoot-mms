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
const MAX_IMAGE_SIZE = 10 * 1024 * 1024;
const campaigns = ref([]);
const campaign = ref(null);
const logs = ref([]);
const search = ref('');
const statusFilter = ref('');
const page = ref(1);
const pageSize = 25;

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
      },
    }
  );
  logs.value = data.data || [];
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
  try {
    const formData = new FormData();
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
    formData.append(
      'broadcast_campaign[start_date]',
      startMode.value === 'custom' ? startDate.value : ''
    );
    filesToUpload.forEach(file => {
      formData.append('broadcast_campaign[images][]', file);
    });
    const { data } = await window.axios.post(api.url, formData);
    campaign.value = data;
    imageFiles.value = [];
    imagePreviews.value.forEach(image => URL.revokeObjectURL(image.url));
    imagePreviews.value = [];
    isCreating.value = false;
    await loadCampaigns();
    useAlert('Kampanye berhasil dijadwalkan');
  } catch (error) {
    useAlert(error.message || 'Gagal menyimpan kampanye');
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

const filteredLogs = computed(() =>
  logs.value.filter(item => {
    const matchesStatus =
      !statusFilter.value || item.status === statusFilter.value;
    const query = search.value.trim().toLowerCase();
    const matchesSearch =
      !query ||
      `${item.contact_name} ${item.phone_number} ${item.spun_text || ''}`
        .toLowerCase()
        .includes(query);
    return matchesStatus && matchesSearch;
  })
);

const totalPages = computed(() =>
  Math.max(1, Math.ceil(filteredLogs.value.length / pageSize))
);
const visibleLogs = computed(() =>
  filteredLogs.value.slice((page.value - 1) * pageSize, page.value * pageSize)
);
const formatDate = value => (value ? new Date(value).toLocaleDateString() : '—');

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
    @click="isCreating = !isCreating"
  >
    <div class="flex flex-col gap-6">
      <!-- Form Buat Kampanye -->
      <section
        v-if="isCreating"
        class="p-6 bg-n-surface-2 rounded-xl border border-n-weak flex flex-col gap-4"
      >
        <h2 class="text-heading-2">Buat Kampanye Broadcast Baru</h2>
        <label class="flex flex-col gap-1">
          <span class="text-body-main font-medium">Inbox pengirim</span>
          <select v-model="inboxId" class="form-input">
            <option
              v-for="item in inboxes"
              :key="item.id"
              :value="String(item.id)"
            >
              {{ item.name }}
            </option>
          </select>
        </label>
        <fieldset class="flex flex-col gap-2">
          <legend class="text-body-main font-medium">Tanggal mulai</legend>
          <label class="flex items-center gap-2">
            <input
              v-model="startMode"
              type="radio"
              value="now"
              name="startMode"
            />
            <span>Mulai sekarang (hari ini)</span>
          </label>
          <label class="flex items-center gap-2">
            <input
              v-model="startMode"
              type="radio"
              value="custom"
              name="startMode"
            />
            <span>Jadwalkan tanggal tertentu</span>
          </label>
          <input
            v-if="startMode === 'custom'"
            v-model="startDate"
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
            label="Jadwalkan Kampanye"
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
          <div class="flex items-center justify-between">
            <h2 class="text-heading-2">Ringkasan Kampanye</h2>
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

          <div
            v-if="campaign"
            class="flex flex-wrap gap-4 items-center text-body-main text-n-slate-12"
          >
            <span
              >Total: <strong>{{ campaign.total }}</strong></span
            >
            <span
              >Terkirim: <strong>{{ campaign.sent }}</strong></span
            >
            <span
              >Terjadwal: <strong>{{ campaign.pending }}</strong></span
            >
            <span
              >Gagal: <strong>{{ campaign.failed }}</strong></span
            >
            <span
              >Opt-out: <strong>{{ campaign.opt_out }}</strong></span
            >
            <span>
              Mode:
              <strong>
                {{
                  campaign.count_mode === 'random'
                    ? 'Acak (Hari ini: ' +
                      (campaign.daily_quota || campaign.messages_per_window) +
                      ' dari maks ' +
                      campaign.messages_per_window +
                      ')'
                    : 'Tetap (' + campaign.messages_per_window + ')'
                }}
              </strong>
            </span>
            <span
              >Status:
              <strong class="capitalize">{{ campaign.status }}</strong></span
            >
            <span>
              Mulai:
              {{ campaign.start_date ? formatDate(campaign.start_date) : 'Hari ini' }}
            </span>
            <span>
              {{
                campaign.progress === 100 || campaign.status === 'completed'
                  ? 'Perkiraan selesai: Selesai'
                  : `Perkiraan selesai: ${campaign.estimated_days_left} hari lagi (${formatDate(campaign.estimated_finish_at)})`
              }}
            </span>
            <span
              >Progres: <strong>{{ campaign.progress }}%</strong></span
            >
            <div class="ml-auto flex gap-2">
              <NextButton
                v-if="campaign.status === 'active'"
                label="Jeda"
                size="sm"
                color="amber"
                type="button"
                @click="updateCampaignStatus('pause')"
              />
              <NextButton
                v-if="campaign.status === 'paused'"
                label="Lanjutkan"
                size="sm"
                color="green"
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
          <div class="flex flex-wrap items-center justify-between gap-3">
            <h2 class="text-heading-2">Log Pesan</h2>
            <div class="flex gap-3">
              <input
                v-model="search"
                class="form-input"
                placeholder="Cari kontak atau teks..."
                @input="
                  page = 1;
                  loadLogs();
                "
              />
              <select
                v-model="statusFilter"
                class="form-input"
                @change="
                  page = 1;
                  loadLogs();
                "
              >
                <option value="">Semua status</option>
                <option value="scheduled">Terjadwal</option>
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
                </tr>
              </thead>
              <tbody>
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
                  <td class="p-2">{{ formatDate(item.scheduled_at) }}</td>
                  <td class="p-2">{{ formatDate(item.sent_at) }}</td>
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
                      rel="noreferrer"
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
                </tr>
              </tbody>
            </table>
          </div>

          <div class="flex items-center justify-between pt-2">
            <span class="text-body-sub text-n-slate-11"
              >Halaman {{ page }} dari {{ totalPages }}</span
            >
            <div class="flex gap-2">
              <NextButton
                label="Sebelumnya"
                size="sm"
                type="button"
                :disabled="page <= 1"
                @click="
                  page--;
                  loadLogs();
                "
              />
              <NextButton
                label="Berikutnya"
                size="sm"
                type="button"
                :disabled="page >= totalPages"
                @click="
                  page++;
                  loadLogs();
                "
              />
            </div>
          </div>
        </div>
      </section>
    </div>
  </CampaignLayout>
</template>
