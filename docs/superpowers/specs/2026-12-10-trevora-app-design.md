# Trevora App (client) — Design

Tanggal: 2026-12-10. Status: draft, menunggu persetujuan pemilik.

Sumber kebenaran API: `/Users/isal/Documents/AplikasiAlba/AplikasiAlba-Backend/docs` (khususnya `03-api/*`, `06-realtime-chat.md`, `07-business-rules-state-machines.md`, `04-auth-security.md`) dan kode di `.../AplikasiAlba-Backend/internal`. Docs sendiri menyatakan kode adalah sumber kebenaran: bila keduanya berbeda, kode menang dan perbedaannya dicatat. Catatan temuan backend dari proyek dashboard admin ada di `/Users/isal/Documents/AplikasiAlba/AplikasiAlbaAdminDash/docs/backend-findings.md`. Produk sebelumnya bernama "Alba"; nama sekarang **Trevora** (backend dan dashboard admin sudah diganti).

## 1. Tujuan dan alasan

Membangun aplikasi client Trevora, asisten digital untuk perjalanan internasional, untuk dua role pengguna: **traveller** dan **tour guide**. Satu aplikasi, dua tampilan yang dipilih otomatis dari role akun saat login. Target platform: **web dan Android**, satu kodebase Flutter. Web didahulukan, Android menyusul.

Alasan: ini tugas sekolah pemilik. Tidak dirilis ke Google Play, tetapi harus berfungsi seperti aplikasi production: semua alur berjalan di backend sungguhan, error ditangani rapi, dan ada tes. Semua fitur yang ada di backend untuk dua role itu harus selesai.

Siklus produk yang dilayani (dari docs backend): PLAN (trip, AI planner) → PREPARE (paspor, visa, dokumen) → BOOK (cari guide, booking, bayar) → TRAVEL (itinerary, peta, chat, lokasi) → SUPPORT (chat admin, notifikasi).

## 2. Goals, non-goals, anti-goals

Goals:
- Traveller bisa menjalankan seluruh siklus di atas. Guide bisa mengelola profil dan KYC, jadwal tour, booking, pendapatan, dan chat.
- Login, refresh token, dan logout tangguh. Sesi tidak putus oleh refresh paralel atau jaringan yang goyah.
- Tampilan ramah, rapi di layar lebar (web) dan sempit (HP/Android), satu bahasa: Indonesia.
- Setiap fitur lolos uji terhadap backend lokal yang sungguhan, bukan hanya mock.

Non-goals:
- Tidak ada iOS. Tidak ada rilis Play Store. Tidak ada multi-bahasa.
- Tidak mengubah backend. Celah backend dicatat, bukan ditambal dari app. Perkecualian: konfigurasi (misalnya `CORS_ALLOWED_ORIGINS`) boleh diubah karena itu bukan kode.
- App tidak melayani role admin. Admin yang mencoba login diarahkan ke dashboard admin.
- Tidak ada fitur di luar endpoint yang ada.

Anti-goals (gagal walau secara teknis jalan):
- Menampilkan "terkonfirmasi" atau "lunas" berdasarkan klaim app. Status bayar selalu dari server (`payment_status` pada booking).
- Menampilkan crowd, hasil AI, hasil OCR, atau info visa tanpa label jujur dan disclaimer yang dikirim backend.
- Memakai `double` untuk uang atau menjumlah nominal lintas mata uang.
- Angka tunable (URL, ukuran halaman, interval, batas) tersebar sebagai literal di widget.
- Token atau data sensitif (paspor, bukti transfer, rekening) masuk log atau dicache lebih lama dari perlu.
- Aplikasi web yang hanya "mobile app yang dilebarkan": layout lebar harus dirancang, bukan sekadar diregangkan.

## 3. Batasan

Dari backend (fakta, bukan pilihan):
- Base URL `/api/v1`. Response seragam `{ success, data, meta }` atau `{ success:false, error:{code,message,details} }`. `error.code` stabil dan dipakai untuk logika UI, bukan status HTTP. Nominal uang berupa **string desimal** plus `currency`. Timestamp ISO 8601 UTC; pengecualian: tanggal dan jam tour/itinerary adalah waktu lokal destinasi dengan field `timezone`.
- Access token 15 menit, refresh token opaque 30 hari yang **berotasi sekali pakai**. Memakai ulang refresh token lama mencabut semua sesi user (`401 INVALID_REFRESH_TOKEN`). Tidak ada jendela toleransi: respons refresh yang hilang di jalan berarti sesi hilang (temuan 5.1 backend). Perubahan role atau penonaktifan mengembalikan `401 TOKEN_REVOKED`.
- Rate limit: 120/menit per IP untuk publik, 300/menit per user, `/auth/*` 30/menit per IP, login 10 percobaan/15 menit per akun, AI 10/menit dan 200/hari. Client harus menangani `429` dengan `Retry-After`.
- Booking hanya bisa dibuat bila email terverifikasi (`403 EMAIL_NOT_VERIFIED`). Pembayaran adalah transfer bank manual: traveller unggah bukti, admin menyetujui. Tidak ada gateway dan tidak ada webhook; client memantau status dengan polling `GET /bookings/{id}` atau notifikasi.
- File (foto profil, dokumen, KYC, bukti transfer, lampiran chat) di-upload langsung ke storage lewat presigned PUT (`POST /uploads/presign`), tidak lewat API. Dari browser, bucket storage harus mengizinkan CORS dari origin app.
- WebSocket: minta ticket sekali pakai (`POST /ws/ticket`, 60 detik), lalu `GET /ws?ticket=`. Server menutup koneksi saat redeploy (close code 1012) dan saat akses dicabut (1008). Client wajib reconnect dengan backoff dan meminta ticket baru.
- Backend sudah punya middleware CORS dengan daftar putih `CORS_ALLOWED_ORIGINS` (header yang diizinkan: `Authorization`, `Content-Type`, `Idempotency-Key`, `X-Request-ID`). Origin web app wajib didaftarkan di sana, juga untuk origin check WebSocket. Ini konfigurasi, bukan perubahan kode. Server dev Flutter web harus memakai port tetap (`--web-port`) agar origin-nya stabil.
- Backend tidak punya OpenAPI. Model data ditulis dari docs dan diverifikasi ke kode Go.
- **Email OTP butuh SMTP keluar.** Railway memblokir SMTP keluar (port 25, 465, 587, dan sebagian laporan 2525) di paket Free/Trial/Hobby, dan paket gratisnya hanya kredit percobaan $5. Tanpa email OTP, akun baru tidak bisa memverifikasi email, dan traveller yang belum terverifikasi tidak bisa membuat booking (`403 EMAIL_NOT_VERIFIED`). Karena itu **backend tidak di-deploy di Railway**: keputusan pemilik 2026-12-10 adalah memakai VM Google milik pemilik (§5), tempat server email pemilik berjalan, sehingga SMTP bisa dipakai tanpa mengubah kode backend.

Dari lingkungan:
- Flutter sudah terpasang di mesin pemilik. Android SDK dan emulator ada, `adb` belum ada di PATH. Folder `AplikasiAlbaApp` kosong dan bukan repositori git saat ini; `git init` dikerjakan di tahap fondasi setelah desain disetujui.
- Backend lokal untuk uji: MySQL dan Redis dari DBngin, SeaweedFS sebagai S3, dijalankan dengan `scripts/dev-backend.sh start` di folder dashboard admin; `node scripts/seed.mjs` membuat akun uji (traveller, guide terverifikasi, jadwal, booking, bukti transfer). Kredensial uji ada di `.seed/state.json` dashboard admin.

## 4. Pendekatan yang dipertimbangkan

Pilihan teknologi, dipilih oleh pemilik:
1. **Flutter (Dart), satu kodebase web + Android. Dipilih pemilik.** UI paling konsisten antar platform dan performa Android baik. Konsekuensi: Dart bahasa baru bagi pemilik, tidak ada kode yang bisa dipakai ulang dari dashboard admin, web berat (render canvas), dan alat uji browser berbasis DOM kesulitan membaca isi halaman (lihat §10).
2. Expo (React Native + TypeScript). Ditolak pemilik. Keunggulannya (TypeScript, kode bersama dengan dashboard admin) tidak dipilih.
3. Web responsif + Capacitor. Ditolak: terasa seperti web di dalam kotak di Android.

Cara menyimpan token di web, **pilihan saya, bukan kesepakatan**:
- Di Android: keystore terenkripsi (`flutter_secure_storage`).
- Di web: penyimpanan browser (risiko XSS diterima untuk tugas sekolah). Pola BFF dengan cookie `httpOnly` seperti dashboard admin tidak dipakai: butuh server tambahan dan mengubah cara WebSocket tersambung, tidak sepadan untuk tugas ini.
- Sesi web tidak boleh dibaca dari URL atau dicetak ke log.

## 5. Keputusan

Keputusan pemilik (wawancara 2026-12-09/10): satu app dua tampilan menurut role; web dan Android, web didahulukan; Flutter; semua fitur harus jadi; tampilan ramah ("friendly") dengan referensi dari internet; nama app **Trevora**; splash screen bertipografi doodle yang dirapatkan ala street art; satu bahasa (Indonesia). Jawaban 2026-12-10: demo **harus bisa dibuka teman** (bukan hanya di laptop pemilik); backend akan di-deploy pemilik di Railway paket gratis, dashboard admin di Cloudflare; pengerjaan **secepatnya**; pemilik tidak punya proyek Firebase.

Pilihan saya (dapat diganti pemilik):
- State dan DI: Riverpod. Routing: go_router (deep link web, guard role). HTTP: dio dengan interceptor. Model: `json_serializable`. Penyimpanan: `flutter_secure_storage`. Tidak memakai paket "Material 3 Expressive" pihak ketiga.
- Uang: nominal disimpan sebagai string desimal dan diformat lewat satu komponen/fungsi; tidak pernah jadi `double`. Tidak dijumlahkan lintas mata uang.
- **Push FCM tidak masuk versi pertama**, di web maupun Android. Alasan: pemilik tidak punya proyek Firebase, dan proyek itu harus dibuat di akun Google pemilik (saya tidak bisa membuatnya atas nama pemilik); selain itu pesan chat dan notifikasi sudah sampai lewat WebSocket. Notifikasi masuk lewat WebSocket (`notification:new`), badge unread, dan polling ringan saat soket putus; di Android push mati saat app ditutup, dan itu diterima. FCM menjadi tahap opsional paling akhir: bila pemilik membuat proyek Firebase, pembangun memasang `firebase_messaging`, `google-services.json`, dan mengisi `FIREBASE_SERVICE_ACCOUNT_JSON` di backend (panduan langkahnya ditulis di rencana).
- Peta tanpa SDK: backend menyediakan `directions_url` dan `maps_url` Google Maps; tombol "Buka rute" membuka link itu. Proxy `maps/route` dan `maps/places` dipakai untuk waktu tempuh dan pencarian tempat.
- Hosting web (demo): file statis di Cloudflare Pages.
- **Hosting backend: VM Google pemilik** (`google-vm`, GCP `e2-standard-2`, 2 vCPU, RAM 7,8 GB dengan sekitar 5 GB tersedia, disk 30 GB dengan sekitar 8,8 GB kosong, Docker 29 dan Compose 5). VM itu sudah menjalankan server email (`docker-mailserver`, Roundcube), Caddy sebagai reverse proxy TLS di port 80 dan 443, Crafty (server Minecraft), dan RustDesk, dikelola per proyek di `/opt/<proyek>/compose.yaml`. Backend Trevora ditambahkan sebagai proyek Compose baru `/opt/trevora/compose.yaml` berisi API, MySQL 8, Redis, dan S3 (SeaweedFS, yang sudah terbukti cocok dengan backend ini di uji lokal). API bergabung ke network Docker `mailnet` dan mengirim OTP lewat `SMTP_HOST=mail.fzhafran.my.id` (nama itu alias container `mailserver` di network tersebut), port 587 dengan STARTTLS, memakai mailbox `trevora-nonreply@fzhafran.my.id`; `EMAIL_FROM` harus sama dengan akun itu karena server email memakai `SPOOF_PROTECTION`. Caddy mendapat dua blok baru: `api.fzhafran.my.id` (REST dan WebSocket ke API) dan `s3.fzhafran.my.id` (S3 untuk presigned upload, dengan header CORS dari Caddy). Rekaman DNS ada di Cloudflare dan dibuat pemilik. Ini pilihan saya dengan alasan: browser yang di-hosting lewat HTTPS tidak boleh memanggil backend HTTP, dan presigned URL harus bisa dijangkau browser teman.
- Risiko VM bersama: backend berbagi mesin dengan server email dan Minecraft. Memori habis atau disk penuh bisa menjatuhkan email. Karena itu container diberi batas memori, disk dipantau (build cache Docker 2,7 GB dapat dibersihkan), dan perubahan Caddy divalidasi dan dicadangkan sebelum di-reload.
- Location sharing hanya berjalan saat app terbuka di layar (foreground). Tidak ada layanan latar belakang, izin lokasi latar belakang, atau notifikasi persisten. UI menampilkan pemberitahuan jelas bahwa berbagi lokasi berhenti bila app ditutup. Alasan: pekerjaan latar belakang di Android jauh lebih besar dan web tidak bisa melakukannya sama sekali, jadi perilakunya sengaja disamakan.
- Wordmark TREVORA: pembangun membuat aset SVG sementara bergaya doodle. Pemilik boleh mengganti dengan gambar sendiri kapan saja karena aset itu satu berkas yang dirujuk dari satu tempat. Pekerjaan lain tidak menunggu aset ini.

## 6. Arsitektur

Struktur, mengikuti pola fitur seperti dashboard admin:
- `lib/core/`: konfigurasi, klien HTTP, penyimpanan token, tipe error, uang, waktu, lokal.
- `lib/features/<area>/`: tiap area punya `data/` (repositori, DTO), `application/` (provider), `ui/` (layar, widget). Area: `auth`, `profile`, `explore` (negara, destinasi, tempat, maps), `trips` (trip, itinerary, AI), `documents` (dokumen, visa, paspor), `guides` (cari guide, profil guide), `bookings`, `payments`, `chat`, `notifications`, `location`, `guide_home`, `guide_schedules`, `guide_earnings`.
- `lib/shell/`: dua shell navigasi (traveller, guide) dan layar splash.
- Role menentukan shell dan rute yang boleh dibuka. Guard rute berada di satu tempat. Role tidak dipercaya dari klaim lokal saja: diambil dari `GET /me` setelah login dan setelah refresh.

Klien HTTP:
- Satu interceptor auth. Semua request butuh token melewati satu "token manager" yang menjamin **hanya satu refresh berjalan pada satu waktu** (single-flight), termasuk antar tab web. Request yang gagal `401` karena access token kedaluwarsa menunggu refresh yang sedang berjalan lalu diulang sekali.
- `401 INVALID_REFRESH_TOKEN` atau `401 TOKEN_REVOKED`: hapus sesi, kembali ke login dengan pesan jelas. Tidak ada retry otomatis. Respons refresh yang hilang tidak bisa dipulihkan di sisi client (batasan backend); app harus mengarahkan ke login tanpa tampil seperti crash.
- Parser respons seragam, pemetaan `error.code` ke pesan Indonesia di satu tempat. `429` menampilkan waktu tunggu dari `Retry-After`.
- Request mutasi pembayaran (`payment-proofs`) mengirim `Idempotency-Key`. Tombol aksi tidak bisa ditekan dua kali.

Konfigurasi:
- Satu modul `AppConfig`: base URL API (lewat `--dart-define=TREVORA_API_BASE_URL`), URL WebSocket diturunkan darinya, ukuran halaman, interval polling, batas ukuran file, durasi default location sharing, dan angka lain yang ditulis di docs backend. Tidak ada angka literal di widget. Token desain (warna, radius, jarak, tipografi) berada di satu berkas tema.
- App tidak butuh URL publik storage: foto profil datang sebagai URL dari backend (`profile_photo_url`), file pribadi lewat URL presigned yang dikirim backend. Kunci file hanya dipakai saat upload.

Realtime:
- Satu layanan WebSocket yang hidup selama sesi: ticket → connect → event `connected`. Reconnect dengan backoff eksponensial dan jitter, meminta ticket baru tiap percobaan; berhenti dan logout pada close 1008. Event: `message:new`, `message:ack`, `typing`, `message:read`, `notification:new`, `location:sharing`, `location:update`, `pong`, `error`. Heartbeat ping tiap 30 detik. Setelah reconnect, sinkron ulang riwayat chat dan hitungan unread, karena event bisa terbuang untuk konsumen lambat.
- Fallback REST untuk kirim pesan dan posisi bila soket gagal.

## 7. Fitur dan layar

Tampilan dipilih dari role. Isi tiap layar mengikuti endpoint di docs backend; daftar ini menjadi cakupan untuk rencana.

Bersama (kedua role): splash, daftar (pilih role traveller atau guide), login, lupa dan reset password, verifikasi email (OTP 6 digit, kirim ulang dengan cooldown), ganti password, profil dan pengaturan (nama, telepon, foto, bahasa, tanggal lahir, negara asal), ekspor data pribadi (`GET /me/export`, unduh JSON), hapus akun (`POST /me/delete`, konfirmasi kata sandi, tangani `HAS_ACTIVE_BOOKINGS` dan `HAS_UPCOMING_TOURS`), logout dan logout semua perangkat, notifikasi (daftar, belum dibaca, tandai dibaca), chat (daftar room, riwayat dengan cursor, kirim teks/gambar/dokumen/lokasi/referensi booking, typing, dibaca), chat ke admin (support), location sharing.

Traveller:
- Home (`GET /home`): trip terdekat, status dokumen, status visa, destinasi dan guide rekomendasi, badge unread. Tiap kartu bisa `null` dan tidak boleh merusak layar.
- Jelajah: negara, destinasi (pencarian, filter minat), tempat wisata, peta dan rute (proxy maps), **crowd** dengan tiga state jujur (`actual`, `estimated` berlabel "Perkiraan: …", `unavailable` = "Data Tidak Tersedia", tidak pernah dirender sebagai "sepi").
- Trip: buat, daftar per status, detail, ubah, konfirmasi, batalkan, hapus. Itinerary per hari: tambah/ubah/hapus item, tambah dari tempat wisata, AI generate dan regenerate (hari yang diedit manual dipertahankan).
- AI: rekomendasi dari trip, chat AI (riwayat, hapus percakapan), selalu dengan `disclaimer` dari backend, menangani `AI_NOT_CONFIGURED`, `AI_UNAVAILABLE`, `AI_REFUSED`, `AI_INCOMPLETE`.
- Persiapan: dokumen (cek persyaratan, unggah lewat presign, daftar, detail dengan URL file, konfirmasi, analisis OCR untuk gambar saja, hapus), checklist per trip ("4/5 lengkap"), visa checker (dengan sumber resmi dan disclaimer), passport checker, profil paspor (nomor selalu ter-mask).
- Cari guide: filter (destinasi, tanggal, bahasa, harga per mata uang, rating), profil publik guide dengan ulasan dan jadwal.
- Booking: buat dari jadwal (jumlah peserta, trip opsional), ringkasan pesanan, daftar dan detail dengan `payment_status` (`pending`, `under_review`, `paid`, `refunded`, `failed`), batas bayar (`pay_before`), instruksi pembayaran (rekening platform per mata uang), unggah bukti transfer (`payment-proofs`, header `Idempotency-Key`), riwayat bukti dan alasan penolakan, batal dengan pratinjau refund (`refund_preview`) dan rekening refund, isi rekening refund belakangan (`PUT /bookings/{id}/refund-account`), daftar refund, ulasan setelah tour selesai.
- Selama tour: location sharing opt-in per booking (durasi 5–720 menit, hanya pada jendela waktu yang diizinkan), lihat posisi lawan.

Tour guide:
- Dashboard (`GET /me/dashboard`): jadwal mendatang, booking terbaru, ringkasan pendapatan per mata uang, unread.
- Profil publik (bio, pengalaman, bahasa, sertifikasi, harga), KYC (unggah dokumen lewat presign, minimal satu `id_card`, rekening bank), ganti rekening, status verifikasi dan catatan penolakan. Guide yang belum `verified` tidak bisa publish jadwal.
- Jadwal tour: buat (draft), ubah, publish, batalkan (alasan wajib; semua booking aktif di-refund 100%), hapus, daftar milik sendiri, **peserta terdaftar** (agregat per booking, tanpa data pribadi).
- Booking pada jadwal sendiri (traveller tampil sebagai display name), pendapatan (`GET /me/earnings`: ringkasan, ledger, payout), location sharing dengan traveller.

Role admin: login admin menghasilkan `mfa_required`. App tidak menyelesaikan MFA; tampilkan pesan "Akun admin dikelola lewat dashboard admin".

## 8. Aturan produk yang wajib tampil jujur

Berasal dari prinsip non-negotiable backend (`00-overview.md`) dan dituangkan ke UI:
- Hasil AI (rekomendasi, chat, OCR) selalu disertai `disclaimer` dari respons. Info visa selalu menampilkan `official_source_url` dan `last_verified_at`. Kombinasi tanpa data (`404 VISA_INFO_NOT_AVAILABLE`) ditampilkan sebagai "belum ada data", bukan ditebak.
- Crowd: tiga state di atas. OCR bersifat bantuan administratif; dokumen tidak berubah menjadi `verified` karena OCR.
- Dokumen yang dikonfirmasi traveller sendiri (`verified_by: "traveller"`) diberi label berbeda dari yang diverifikasi admin ("dikonfirmasi sendiri"), karena backend memakai status `verified` untuk keduanya (temuan 3.3).
- Data privat tidak tampil di tempat yang salah (matrix §11 di `07-business-rules`): nomor paspor selalu ter-mask, rekening ter-mask, guide tidak melihat telepon/email traveller.
- Booking hanya "terkonfirmasi" bila `status` dari server `confirmed`. Setelah bukti dikirim, UI menampilkan "menunggu verifikasi admin", bukan "lunas".
- Pembayaran yang disetujui terlambat (booking sudah dibatalkan) membuat refund 100% tanpa rekening dan tanpa notifikasi khusus (temuan 1.1). UI daftar refund harus menyorot refund `pending` yang `account_provided=false` dan menawarkan pengisian rekening.
- Location sharing: tampilkan dengan jelas kapan aktif, kapan berakhir, dan tombol berhenti; tidak pernah berjalan tanpa tindakan eksplisit pengguna.

## 9. Desain visual

Gaya: **friendly**. Referensi yang dibaca (hanya teks halaman, gambarnya tidak terbaca oleh saya): struktur dari Klook dan Airbnb, palet dari studi kasus Contra "Trip Goals". Hex di bawah adalah titik awal saya; penyetelan akhir diserahkan ke pembangun dan pemilik saat melihat layar sungguhan.

- Struktur: pencarian di atas, bottom navigation di HP, bar aksi lengket di bawah pada halaman detail (harga + tombol "Pesan"/"Lanjut"), kartu besar dengan foto, bagian ulasan terpisah dengan urutan dan filter, bottom sheet untuk urut/filter.
- Warna: dasar gading hangat (`#FBF7EE`), primer turquoise (`#12A8A0`), aksen coral (`#FF6B57`) untuk perhatian/aksi penting, mustard (`#F2B33D`) untuk promo dan peringatan ringan. Skema dibuat dengan `ColorScheme.fromSeed`, mode terang saja di versi pertama. Kontras teks memenuhi WCAG AA.
- Bentuk dan tipografi: sudut membulat besar (kartu 20–28), chip berbentuk pil, ilustrasi ramah pada layar kosong; font bulat (kandidat: Nunito atau Plus Jakarta Sans, dibundel sebagai aset, bukan diambil dari CDN). Bahasa teks santai dan jelas.
- Navigasi: traveller — Beranda, Jelajah, Trip, Chat, Profil. Guide — Beranda, Jadwal, Booking, Chat, Profil. Di layar lebar (web) bottom navigation berganti sidebar, konten dibatasi lebar maksimum, daftar menjadi grid. Breakpoint dan lebar maksimum berada di konfigurasi tema.
- Splash: wordmark **TREVORA** huruf doodle tebal, jarak antarhuruf dan antarbaris dirapatkan sampai nyaris bertumpuk seperti stiker atau poster jalanan, beranimasi masuk. Wordmark dibuat sebagai **aset gambar (SVG/PNG)**, bukan font, agar sama di web dan Android dan tidak bergantung pada lisensi font. Di Android, splash sistem hanya gambar diam, lalu animasi berjalan di layar Flutter sesudahnya; di web, ada layar muat bergambar sama sebelum Flutter siap. Gaya splash boleh jauh lebih liar daripada isi app, dengan palet yang sama.
- Aksesibilitas: target sentuh minimal 48dp, label semantik pada kontrol, tidak mengandalkan warna saja untuk status, mendukung ukuran teks besar.

## 10. Pengujian

- Unit: token manager (single-flight, rotasi, kegagalan), parser respons dan pemetaan error, uang dan waktu (timezone destinasi), pemilihan state crowd, mesin status booking di UI.
- Widget: layar utama tiap role dengan data tiruan, state kosong/error/memuat, layout lebar dan sempit, guard rute berdasarkan role.
- Integrasi terhadap backend lokal sungguhan (`dev-backend.sh` + `seed.mjs`): login, refresh paralel, alur booking → unggah bukti → status "menunggu verifikasi", chat dua sisi lewat WebSocket, location sharing, upload presigned dari browser. Android: emulator.
- Risiko pengujian web: Flutter web merender ke canvas, jadi alat browser berbasis DOM (Obscura) hanya melihat kanvas kecuali **semantics** diaktifkan. Pembangun harus memilih jalan uji web (aktifkan semantics, atau `integration_test` lewat chromedriver) dan melaporkannya bila tidak ada yang layak. Alternatif di luar itu hanya dengan persetujuan pemilik.
- Gerbang akhir tiap tahap: `flutter analyze`, `flutter test`, build web release, dan satu alur utama dicoba di browser dan (setelah tahap Android) di emulator.

## 11. Urutan pengerjaan (sasaran, rincian di rencana)

Web didahulukan, Android menyusul, dan semua fitur tetap harus selesai. Karena pemilik minta **secepatnya** dan demo harus bisa dicoba teman, urutan disusun agar jalur utama yang bisa didemokan jadi lebih dulu. Urutan ini sekaligus garis potong bila waktu habis: tahap yang lebih akhir adalah yang paling aman tertinggal.
1. Fondasi: proyek Flutter, tema, `AppConfig`, klien HTTP + token manager, splash, auth (daftar, login, verifikasi email, reset password), shell dua role, guard rute, harness uji.
2. **Jalur demo inti:** guide (profil, KYC, jadwal tour: buat, publish) dan traveller (jelajah, cari guide, booking, instruksi dan unggah bukti transfer, status booking). Verifikasi pembayaran dilakukan admin lewat dashboard admin yang sudah ada. Tahap ini menghasilkan demo end-to-end pertama.
3. Chat, notifikasi, profil dan privasi (ekspor, hapus akun).
4. Trip dan itinerary, refund, ulasan, dashboard dan pendapatan guide.
5. Persiapan dan AI: dokumen, visa, paspor, OCR, AI planner dan chat AI.
6. Location sharing.
7. Android: build APK, izin lokasi, uji emulator dan perangkat, poles akhir. Build web release dan pengecekan di browser dilakukan di tiap tahap; build APK dicoba sedini tahap 2 supaya masalah platform tidak menumpuk di akhir.
8. Opsional, hanya bila pemilik membuat proyek Firebase: FCM.

Deploy: backend di VM Google (§5) menjadi tahap 0, dikerjakan lebih dulu dan terpisah dari pembuatan app. Dashboard admin di Cloudflare dan web Flutter di Cloudflare Pages dilakukan pemilik di akunnya sendiri; rencana menyertakan daftar variabel dan langkah. Selama deploy belum siap, app diuji terhadap backend lokal.

## 12. Pertanyaan terbuka untuk pemilik

- Pemilik menyiapkan: record DNS `api` dan `s3` di Cloudflare mengarah ke IP VM, mailbox `trevora-nonreply@fzhafran.my.id` (kata sandinya tidak dibagikan di chat; diisi sendiri ke berkas rahasia di VM), dan aturan firewall GCP untuk port 80 dan 443 bila belum terbuka (sudah terbuka untuk Caddy).
- Batas kuota email: server email meneruskan lewat Brevo dengan kuota gratis 300 email per hari; email yang melebihi kuota tertahan di antrean.
- Tanggal tugas dikumpulkan belum diketahui; "secepatnya" dipakai sebagai prioritas, bukan tenggat.
- Penggantian nama repo GitHub dan secret deploy (Railway, Cloudflare) setelah rename Alba → Trevora adalah urusan terpisah pemilik, di luar dokumen ini.

## 13. Diserahkan ke pembangun

Versi pasti dependensi, pemecahan layar dan widget, penamaan berkas, rincian model data per endpoint (dibaca dari docs dan kode saat mengerjakan area itu), pilihan paket pendukung (pemilih berkas, kamera, lokasi, WebSocket), mekanisme kunci refresh lintas tab web, tata letak rinci tiap layar dan penyetelan warna dan font, cara menguji web berbasis canvas, dan pembagian tugas paralel bila dipakai.
