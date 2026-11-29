# Codex prompt — Perbaiki lint-backend (RuboCop) pada kode Broadcast

## Konteks
Repo ini adalah fork Chatwoot (branch `develop`). Workflow "Run Chatwoot CE spec / lint-backend" di GitHub Actions gagal pada kode Broadcast yang baru ditambahkan. Ini RuboCop, bukan error runtime — Docker image tetap berhasil di-build dan Chatwoot tetap jalan. Tapi lint harus dibersihkan supaya kodenya sesuai standar Chatwoot.

## Masalah yang sudah diketahui (tolong perbaiki semuanya)
1. **Semua file Ruby baru Broadcast tidak punya `# frozen_string_literal: true` di baris pertama** — padahal semua file Ruby Chatwoot wajib punya itu (lihat `.rubocop.yml`, `Style/FrozenStringLiteralComment`, dan contoh `app/models/inbox.rb` yang baris pertamanya `# frozen_string_literal: true`).
2. **Ada baris yang lebih dari 150 karakter** (batas di `.rubocop.yml`, `Layout/LineLength`, `Max: 150`) — terutama di controller dan listener.

## File yang harus diperbaiki
Tambahkan `# frozen_string_literal: true` sebagai baris pertama di setiap file ini (kalau belum ada):
- `app/controllers/api/v1/accounts/broadcast_campaigns_controller.rb`
- `app/services/spintax_service.rb`
- `app/services/broadcast_campaign_scheduler.rb`
- `app/jobs/broadcast_message_sender_job.rb`
- `app/listeners/broadcast_listener.rb`
- `app/models/broadcast_campaign.rb`
- `app/models/broadcast_message.rb`
- `app/models/broadcast_opt_out.rb`
- Semua file migrasi broadcast baru di `db/migrate/` (misal `20261129000001_create_broadcast_campaigns.rb`, `20261129000002_create_broadcast_messages.rb`, `20261129000003_create_broadcast_opt_outs.rb`, `20261129000004_add_count_mode_to_broadcast_campaigns.rb`) — cek apakah file migrasi Chatwoot yang lain memakai komentar ini; kalau iya, tambahkan juga.

Lalu pecah baris-baris yang lebih dari 150 karakter di file-file di atas (paling banyak di `broadcast_campaigns_controller.rb` — ada baris sampai ~203 karakter — dan `broadcast_listener.rb` ~167 karakter) supaya tidak ada baris yang melebihi 150 karakter. Gunakan cara yang biasa dipakai di codebase ini (pecah hash/argumen ke beberapa baris, atau pindah ke variabel lokal).

## Jangan diubah
- Jangan ubah perilaku/logika apa pun — ini murni perbaikan gaya (style) supaya lolos RuboCop.
- Jangan ubah file lain di luar daftar di atas, kecuali kalau RuboCop menunjuk file lain yang juga bermasalah karena perubahan ini.

## Verifikasi
1. Jalankan `bundle exec rubocop` pada file-file di atas (atau `bundle exec rubocop --only Layout/LineLength,Style/FrozenStringLiteralComment` untuk file-file itu) — hasilnya harus 0 offense.
2. Pastikan tidak ada perubahan perilaku: build tetap berhasil dan halaman Broadcast tetap jalan.
