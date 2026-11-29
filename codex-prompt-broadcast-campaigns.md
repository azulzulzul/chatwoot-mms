# Codex prompt — Pindahkan Broadcast ke submenu Campaigns + samakan UI-nya

## Konteks
Repo ini adalah fork Chatwoot (branch `develop`). Fitur "Auto-Send Broadcast" (kirim pengumuman WhatsApp otomatis via Baileys/Evolution, dengan spintax) sudah diimplementasikan di commit `24a58ce` dan sudah ter-deploy. Saat ini menunya ada di **Settings** (entry "Broadcast" di sidebar Settings, setelah "Jam Istirahat") dan halamannya di `app/javascript/dashboard/routes/dashboard/settings/broadcast/Index.vue` dengan route `broadcast_settings`.

Masalahnya: menu "Campaigns" bawaan Chatwoot (Live chat / SMS / WhatsApp) dan menu "Broadcast" kita gampang ketuker, dan Broadcast lebih cocok tinggal di dalam Campaigns. Tugas ini memindahkan Broadcast ke submenu Campaigns dan menyamakan UI-nya dengan halaman-halaman Campaigns yang lain — fungsinya tetap sama, cuma lokasi menu dan tampilannya yang berubah.

## Yang harus dilakukan

### 1. Pindahkan entry sidebar
- Di `app/javascript/dashboard/components-next/sidebar/Sidebar.vue`: **hapus** entry "Broadcast" dari section Settings (yang sekarang ada setelah entry "Jam Istirahat").
- Tambahkan entry **"Broadcast"** sebagai child di section **"Campaigns"** (yang sekarang berisi Live chat, SMS, WhatsApp), mengarah ke route baru `campaigns_broadcast_index`.
- Label tetap "Broadcast". Ikon jangan pakai `i-lucide-megaphone` lagi (itu ikonnya section Campaigns, bikin ketuker) — pakai ikon yang beda, misalnya `i-lucide-send`.

### 2. Pindahkan dan samakan UI halaman
- Pindahkan halaman Broadcast dari `app/javascript/dashboard/routes/dashboard/settings/broadcast/Index.vue` ke `app/javascript/dashboard/routes/dashboard/campaigns/pages/BroadcastCampaignsPage.vue`.
- Samakan tampilannya dengan pola halaman Campaigns yang sudah ada — baca dan tiru file-file ini:
  - `app/javascript/dashboard/routes/dashboard/campaigns/pages/WhatsAppCampaignsPage.vue` (list + empty state)
  - `app/javascript/dashboard/routes/dashboard/campaigns/pages/WhatsAppCampaignFormPage.vue` (form buat/edit)
  - Komponen yang dipakai halaman-halaman itu: `CampaignLayout` (`dashboard/components-next/Campaigns/CampaignLayout.vue`, header + tombol "New campaign"), `CampaignList` (`dashboard/components-next/Campaigns/Pages/CampaignPage/CampaignList.vue`), dan pola EmptyState (`dashboard/components-next/Campaigns/EmptyState/`).
- Halaman Broadcast harus memakai `CampaignLayout` (header + tombol buat kampanye baru), daftar kampanye dengan pola `CampaignList` (atau yang setara), dan EmptyState saat belum ada kampanye — supaya kelihatan seperti halaman Campaigns bawaan, bukan halaman Settings.
- **Semua fungsi Broadcast harus tetap ada, jangan ada yang hilang:**
  - Dropdown inbox pengirim (default HayyBrew, tidak di-hardcode).
  - Template pesan spintax + hitung jumlah variasi + preview contoh (3 contoh).
  - Jendela kirim (jam mulai/selesai) + jumlah pesan per jendela + jeda minimum.
  - **Mode jumlah pesan (Tetap / Acak)** — pemilih mode di samping input jumlah. Angka yang diinput adalah **jumlah maks. per jendela**. Mode Tetap: tiap jendela dikirim tepat sebanyak maks. Mode Acak: tiap jendela jumlahnya diundi acak 1..maks. (misal maks 5 → hari ini 5, besok 4, lusa 4, besoknya 5). Ringkasan kampanye harus menampilkan mode dan jumlah yang diundi hari itu (misal "hari ini: 4 dari maks. 5").
  - Ringkasan kampanye (total, terkirim, terjadwal, gagal, opt-out, progres %, perkiraan selesai).
  - Log per pesan (nama + nomor kontak, jam terjadwal, jam terkirim, status terjadwal/terkirim/gagal/dibalas/opt-out, teks hasil spin yang terkirim, pesan error) dengan pencarian, filter status, dan paginasi.
  - Tombol Jeda / Lanjutkan kampanye.
  - Aturan Safety tetap berlaku: kirim hanya di dalam jendela (tidak pernah malam), hanya ke kontak inbox pengirim, `spin()` dipanggil saat kirim, auto-pause setelah 3 gagal beruntun, balasan STOP/BERHENTI langsung masuk blacklist, peringatan bahwa ini WhatsApp tidak resmi dan nomor bisa di-ban, tidak boleh burst.

### 3. Pindahkan route
- Di `app/javascript/dashboard/routes/dashboard/campaigns/campaigns.routes.js`: tambahkan child route `broadcast` (path `broadcast`, nama `campaigns_broadcast_index`, `meta` yang sama seperti halaman Campaigns lain — `featureFlag: FEATURE_FLAGS.CAMPAIGNS`, `permissions: ['administrator']`), komponennya `BroadcastCampaignsPage`, di bawah parent `CampaignsPageRouteView` seperti halaman Campaigns lainnya.
- Hapus route broadcast lama dari `app/javascript/dashboard/routes/dashboard/settings/broadcast/broadcast.routes.js` dan hapus impornya di `settings.routes.js`. Tambahkan redirect dari URL lama (`accounts/:accountId/settings/broadcast`) ke URL baru (`accounts/:accountId/campaigns/broadcast`) supaya link lama tidak mati.

### 4. Tambahan: mode jumlah pesan (Tetap / Acak) — fitur baru
- Tambahkan kolom `count_mode` di tabel `broadcast_campaigns` (string, `'fixed'` atau `'random'`, default `'fixed'`) via migrasi baru. Kolom `messages_per_window` yang sudah ada artinya **jumlah maks. per jendela** (bukan jumlah pasti).
- Di UI form kampanye: tambahkan pemilih mode (Tetap / Acak) di samping input jumlah maks. pesan per jendela.
- Di penjadwal (`BroadcastCampaignScheduler` atau service yang mengatur jadwal): sebelum membagi jendela jadi slot, tentukan dulu N untuk jendela hari itu — mode Tetap: N = `messages_per_window`; mode Acak: N = angka acak 1..`messages_per_window` yang diundi **sekali per jendela** (bukan per pesan). Setelah N didapat, bagi jendela jadi N slot seperti biasa. Jumlah yang diundi hari itu dicatat di kampanye supaya tampil di ringkasan (misal "hari ini: 4 dari maks. 5").
- Jangan ubah cara kerja lainnya (spintax, jeda minimum, safety, log).

### 5. Jangan diubah / jangan dirusak
- Backend Broadcast **tidak berubah, kecuali tambahan di atas** (kolom `count_mode` + penjadwal mengundi N per jendela). API controller (`app/controllers/api/v1/accounts/broadcast_campaigns_controller.rb`), job, `SpintaxService`, model, dan migrasi yang sudah ada — jangan disentuh selain yang disebut di atas.
- Halaman Campaigns bawaan (Live chat, SMS, WhatsApp) dan halaman Settings lainnya (termasuk Jam Istirahat) harus tetap jalan seperti biasa.
- Jangan ubah `jam-istirahat-reply-v2.sh`, `break-config.json`, atau halaman Jam Istirahat.

## Verifikasi
1. Build berhasil (tidak ada error `assets:precompile`).
2. Menu "Broadcast" muncul di **submenu Campaigns** (di bawah Live chat / SMS / WhatsApp), dan **tidak ada lagi** di Settings.
3. Membuka Broadcast menampilkan layout ala Campaigns (header `CampaignLayout` + daftar kampanye), bukan tampilan halaman Settings.
4. Membuat kampanye baru dan melihat log pesannya tetap berfungsi seperti sebelum dipindah.
5. URL lama `settings/broadcast` redirect ke `campaigns/broadcast`.
6. Mode jumlah pesan: mode Tetap dengan maks. 5 mengirim tepat 5 pesan per jendela; mode Acak dengan maks. 5 mengundi jumlah 1..5 sekali per jendela (jumlah hariannya berubah-ubah, tidak pernah lebih dari 5), dan jumlah yang diundi tampil di ringkasan kampanye.
7. Jalankan test/lint yang relevan. Kalau ada test atau lint yang gagal karena perubahan ini, perbaiki atau jelaskan kenapa.
