# Trevora

Satu aplikasi Flutter untuk web dan Android, dengan tampilan traveller dan pemandu wisata.

Butuh Flutter 3.50.2.

## Jalankan

```bash
# backend lokal (MySQL dan Redis harus hidup)
../AplikasiAlbaAdminDash/scripts/dev-backend.sh start

flutter run -d chrome --web-port 5555
```

Kode OTP muncul di log backend (`AplikasiAlbaAdminDash/.seed/backend.log`).

Alamat API diatur lewat `--dart-define=TREVORA_API_BASE_URL=...` (default `http://localhost:8080`).
Origin web app harus ada di `CORS_ALLOWED_ORIGINS` backend.

## Tes

```bash
flutter analyze
flutter test
```

## Build web

```bash
flutter build web --release --no-web-resources-cdn \
  --dart-define=TREVORA_API_BASE_URL=https://api.fzhafran.my.id
```

## Dokumen

- Desain: `docs/superpowers/specs/2026-12-10-trevora-app-design.md`
- Rencana: `docs/superpowers/plans/`
