# Login Google + server perantara AI — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** AI dipakai hanya lewat server kita oleh pengguna yang login Google; APK tanpa kunci API.

**Architecture:** crate `server` (axum) menukar ID token Google jadi token sesi JWT, menjaga `/v1/*` dengan
middleware, dan meneruskan permintaan ke provider dengan kunci server. Aplikasi HP login dulu, lalu memberi
`core` `<P>_BASE_URL` = server dan `<P>_API_KEY` = token sesi.

**Tech Stack:** Rust (axum, tokio, reqwest stream, jsonwebtoken), Flutter (google_sign_in, flutter_secure_storage),
GitHub Actions + GHCR, Azure Container Apps (indonesiacentral).

**Spec:** `docs/superpowers/specs/2026-11-19-login-ai-proxy-design.md`

## Global Constraints
- Region `indonesiacentral`; Container Apps consumption, scale ke nol.
- Workflow: hanya push `main` pada `server/**`, `core/**`, `Cargo.lock`, file workflow; `workflow_dispatch`;
  `concurrency` cancel-in-progress; `timeout-minutes: 20`; `Swatinem/rust-cache`; binary dibangun di runner.
- Tidak ada rahasia di APK atau repo. Token sesi berlaku 30 hari.

## Review Focus
- Token sesi kedaluwarsa/rusak → `401`, aplikasi kembali ke login (bukan diam gagal).
- Path di luar allowlist (`/v1/openrouter/models`, `/v1/x/../`) → `404`, tidak diteruskan.
- ID token Google dengan `aud` lain atau `iss` palsu → ditolak.
- Streaming jawaban (SSE TTS) tetap mengalir, tidak ditampung dulu.
- Server tidur: permintaan pertama tetap berhasil (hanya lebih lambat).

---

### Task 1: crate `server` — sesi, middleware, allowlist, proxy
**Files:** Create `server/Cargo.toml`, `server/src/main.rs`, `server/src/auth.rs`, `server/src/proxy.rs`;
Modify `Cargo.toml` (workspace members).
**Interfaces:** env `SESSION_SECRET`, `GOOGLE_CLIENT_IDS` (dipisah koma), `OPENROUTER_API_KEY`, `GROQ_API_KEY`,
`TAVILY_API_KEY`, `PORT`. Routes: `POST /auth/google {id_token} → {token, email}`, `ANY /v1/{provider}/{*path}`,
`GET /health`.
- [ ] Tes: tanpa/rusak/kedaluwarsa token → 401; token sah + path di luar allowlist → 404; sesi sign→verify
      roundtrip; ID token dengan `aud` lain ditolak (JWKS uji dari kunci RSA lokal).
- [ ] Implementasi sampai tes lolos; `cargo test -p sorarin-server`.
- [ ] Commit.

### Task 2: image + GitHub Actions ke GHCR
**Files:** Create `server/Dockerfile`, `.github/workflows/server.yml`.
- [ ] Workflow sesuai Global Constraints; image `ghcr.io/<owner>/sorarin-server:<sha>` + `latest`.
- [ ] Push, pastikan run hijau. Commit.

### Task 3: Azure Container Apps
- [ ] Resource group `sorarin`, environment + app `sorarin-api` di `indonesiacentral`, ingress HTTPS, min 0 replika.
- [ ] Secret: kunci provider, `SESSION_SECRET` (acak), `GOOGLE_CLIENT_IDS`. `GET /health` → 200; `/v1/...` tanpa
      token → 401.

### Task 4: aplikasi HP — login dan sesi
**Files:** Modify `app/lib/phone.dart`, `app/native/hub/src/phone.rs`, `app/pubspec.yaml`; Create `app/lib/session.dart`.
- [ ] Halaman login sebelum onboarding/home; token di secure storage; `401` → logout ke halaman login.
- [ ] `.env` dalam APK tanpa rahasia; `<P>_BASE_URL` = server, `<P>_API_KEY` = token sesi.
- [ ] Uji di HP: login → onboarding → perintah Sora lewat server. Commit dan push.
