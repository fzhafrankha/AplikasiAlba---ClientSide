# Trevora Features Plan (spec §11 steps 2–5), built by parallel agents

> **For agentic workers:** you own one feature area. Build it test-first, in your own worktree, and commit there. The spec is the authority: `docs/superpowers/specs/2026-12-10-trevora-app-design.md` (§7 features, §8 honesty rules, §9 design).

**Goal:** every traveller and guide feature the backend offers, working against the real backend.

**Tech stack:** Flutter 3.50.2 (`~/flutter-3.50.2/flutter/bin/flutter`), flutter_riverpod 3, go_router 18, dio, `package:material_ui/material_ui.dart` (never `flutter/material.dart`).

## Global constraints

- **No OpenAPI exists.** Read the Go code: `/Users/isal/Documents/AplikasiAlba/AplikasiAlba-Backend/internal/<area>/` (handler, service, dto structs) plus `docs/03-api/*`, `06-realtime-chat.md`, `07-business-rules-state-machines.md`. The Go code wins. Never edit the backend.
- Money stays a `String` plus currency, shown with `formatMoney`. No `double`, no sums across currencies.
- Statuses shown are the server's. Never claim "paid" or "confirmed" from app state. AI, OCR, visa and crowd data carry the server's disclaimer and source.
- UI language is Indonesian, casual and clear. Private values (passport, bank account) are masked; nothing sensitive is logged.
- Every list and detail has loading, error with retry, and empty states (`AsyncView`, `EmptyState`).
- Action buttons are disabled while their request runs.
- Data providers are `.autoDispose`, so another account never sees cached data.
- Tunable numbers go in a `const` at the top of your feature (core `config.dart` is not yours). Spacing, colour and radius come from `core/theme.dart`.
- Pages outside the shells have their own `Scaffold` + `AppBar`, with the body limited to `Breakpoints.maxContent`. Open them with `context.push`. They must work on a 400px and a 1200px screen.
- Do not add packages. Hand-written `fromJson`, no code generation.

## Shared core (use it, do not edit it)

| Need | Use |
|---|---|
| API calls | `ref.read(apiClientProvider)` → `get`, `post`, `patch`, `delete` return `data`; `getPage(path, query:)` returns `(items, page, perPage, total)` with `.hasMore`. `put` does not exist: ask the lead. |
| Errors | `ApiException(code, fields)`, `errorText(e)`, `showError(context, e)`, `showMessage(context, text)` |
| Current user | `ref.watch(sessionProvider)` → `SignedIn(:final user)`; `sessionProvider.notifier.reloadUser()` |
| Format | `formatMoney`, `formatDate`, `formatDateTime`, `apiDate`, `newIdempotencyKey()` (`core/format.dart`) |
| Files | `pickFile(UploadPurpose.x)` then `ref.read(uploaderProvider).upload(purpose, file)` → file key (`core/upload.dart`) |
| Realtime | `ref.listen(realtimeEventsProvider, ...)`, `ref.read(realtimeProvider).send(event, payload)` (false → use REST). Refetch on the `connected` event. |
| External links | `url_launcher` `launchUrl` |
| Tests | `test/support.dart`: `pumpScreen(tester, screen, handler: (request) => ok(data))`, `ok`, `apiFail`, `fakeApi` |

## Routes

Your `lib/features/<area>/routes.dart` exports the names the router already imports; keep those names. Add your own pages to your `…Pages` list, static paths before `:id` paths.

| Area (owner) | Shell routes | Pages |
|---|---|---|
| `guide` (A) | `/g/home`, `/g/schedules` | `/g/schedules/new`, `/g/schedules/:id`, `/g/guide-profile`, `/g/earnings` |
| `explore` (B) | `/t/home`, `/t/explore` | `/t/destinations/:id`, `/t/guides`, `/t/guides/:guideId` |
| `booking` (C) | `/g/bookings` | `/t/book/:scheduleId`, `/t/bookings`, `/t/bookings/:id`, `/t/refunds`, `/g/bookings/:id` |
| `chat` (D) | `/t/chat`, `/g/chat` | `/t/chats/support`, `/t/chats/booking/:bookingId`, `/t/chats/:roomId`, `/t/notifications`, and the same under `/g/` |
| `trips` (E) | `/t/trips` | `/t/trips/new`, `/t/trips/:id`, `/t/ai` |
| `account`, `documents` (F) | `/t/profile`, `/g/profile` | `/t/account`, `/g/account`, `/t/documents`, `/t/documents/:id`, `/t/visa`, `/t/passport`, `/t/checklist/:tripId` |

Link to another area only by these paths. Never import another feature's files.

## Scope per owner

- **A, guide:** public profile (bio, experience, languages, certifications, price), KYC upload (at least one `id_card`) and bank account, verification status and rejection note; schedules (draft, edit, publish, cancel with reason, delete, participants), unverified guides cannot publish; guide dashboard (`/me/dashboard`); earnings (summary, ledger, payouts) per currency. Entry links from `/g/home` to guide profile, earnings, `/g/notifications`.
- **B, explore:** traveller home (`GET /home`, every card may be null; links to trips, bookings, documents, visa, notifications), countries, destinations with search and interest filter, tourist places, crowd in three honest states, maps search and route with "Buka rute", guide search with filters, public guide profile with reviews and schedules; "Pesan" opens `/t/book/:scheduleId`.
- **C, booking:** order summary and create (unverified email is told to verify), list and detail with `status`, `payment_status`, `pay_before`, platform bank instructions, proof upload with `Idempotency-Key`, proof history and rejection reason, cancel with refund preview and refund account, refunds (highlight pending ones missing an account), review after the tour; guide's bookings on their schedules (traveller shown by display name only). Link to chat with `/t/chats/booking/:id`.
- **D, chat and notifications:** room list with unread, history with cursor, send text, image, document, location, booking reference; typing, read receipts, ack by `client_message_id`; WebSocket with REST fallback and resync; support chat; notifications list, unread, mark read, tap opens the related page by the paths above. Location *sharing* is not part of this.
- **E, trips and AI:** create, list by status, detail, edit, confirm, cancel, delete; itinerary per day (add, edit, delete, add from a tourist place), AI generate and regenerate (manually edited days are kept); recommendations; AI chat with history and delete. Always show `disclaimer`; handle `AI_NOT_CONFIGURED`, `AI_UNAVAILABLE`, `AI_REFUSED`, `AI_INCOMPLETE`.
- **F, account and documents:** edit name, phone, language, birth date, origin country, photo; change password; logout all devices; export data (`GET /me/export` saved as a JSON file on web); delete account (password; handle `HAS_ACTIVE_BOOKINGS`, `HAS_UPCOMING_TOURS`); documents (requirements, upload, list, detail with file URL, confirm, OCR for images only, delete; "dikonfirmasi sendiri" when `verified_by` is `traveller`), trip checklist, visa checker (official source, `last_verified_at`, "belum ada data" on `VISA_INFO_NOT_AVAILABLE`), passport checker and masked passport profile. Keep the "Verifikasi email" and "Keluar" buttons of the profile tab. Guides see no traveller-only links.

## Not in this plan

Location sharing (§11.6), Android (§11.7), FCM.

## Review focus (the lead checks these after merging)

1. Double tap or retry on a payment proof makes one proof (`Idempotency-Key` reused).
2. A null or missing field from the server renders, it does not crash the screen.
3. Another account signing in on the same tab sees none of the previous account's data.
4. A socket drop mid-chat loses no message and duplicates none.
5. Long Indonesian text and 400px width do not overflow.

## Definition of done (each owner)

1. Widget tests for your main screens and the failure cases of your scope; watched failing first.
2. `flutter analyze` clean and `flutter test --timeout 60s` green in your worktree.
3. Wire shapes checked against the running local backend where you can.
4. Committed on your branch. Report: branch name and commit, what you built, what you left out, rulings you made, and any core change you need.
