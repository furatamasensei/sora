# Google Cloud setup (Sign in with Google + Calendar)

One Google Cloud project holds every OAuth client. Clients of different projects do not mix: the Android
and Desktop clients must live in the same project as the Web client, whose id is the ID token's audience.

## 1. Project

1. Create the project (e.g. "Sora").
2. **APIs & Services → Library**: enable **Google Calendar API**, and for the Integrasi tools **Google Sheets API**,
   **Google Docs API**, **Google Drive API** and **Gmail API**.
3. **Google Auth Platform → Branding / OAuth consent screen**: app name "Sora", publisher Atomik Labs, user
   type External. **Data access**: add `openid`, `email`, `profile` and
   `https://www.googleapis.com/auth/calendar.events`, plus for Integrasi
   `https://www.googleapis.com/auth/spreadsheets` (Sheets edits the owner's existing spreadsheets, specs/012),
   `https://www.googleapis.com/auth/drive.file` and `https://www.googleapis.com/auth/gmail.send` (sensitive scopes:
   while the app is in testing, add the testers' Google accounts under **Audience → Test users**). Sheets asks for
   `spreadsheets` and `drive.file` together: new spreadsheets are filed into the Sora folder through Drive.

## 2. OAuth clients (APIs & Services → Credentials → Create credentials → OAuth client ID)

| Type | Fields | Used by |
|------|--------|---------|
| Web application | name "Sora server"; no origins or redirects needed | `webClientId` (app), `GOOGLE_CLIENT_IDS` + `GOOGLE_CLIENT_SECRET` (server) |
| Android | package `org.atomiklabs.sora`, SHA-1 of the signing certificate (below) | Android sign-in (matched by package + SHA-1, its id is not put anywhere) |
| Desktop app | name "Sora desktop" | Windows, macOS and Linux sign-in (browser + loopback, PKCE) |

Android SHA-1: debug and release builds are both signed with the debug keystore today
(`app/android/app/build.gradle.kts`):

```
keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android
SHA1: 82:7B:D1:41:A4:E3:E3:D6:20:88:B6:13:E8:F1:83:B2:2A:15:8F:CB   (this laptop's debug keystore)
```

A real release key, or Play App Signing, gets its own Android client with that certificate's SHA-1.

## 3. Where the ids go

| Value | File |
|-------|------|
| Web client id | `app/lib/core/config.dart` → `webClientId` |
| Web client id + Desktop client id (comma-separated) | `server/.env` → `GOOGLE_CLIENT_IDS`, and the deployed server's env |
| Web client secret | `server/.env` → `GOOGLE_CLIENT_SECRET`, and the deployed server's env |
| Desktop client id / secret | `app/.env` → `GOOGLE_DESKTOP_CLIENT_ID` / `GOOGLE_DESKTOP_CLIENT_SECRET` (built in with `--dart-define-from-file=.env`) |

## 4. Check

- Android: "Masuk dengan Google". A wrong package/SHA-1 shows in the log as
  `masuk Google gagal: canceled [16] Account reauth failed`.
- Desktop: the browser opens Google, then returns to the app.
- Calendar: allowing Calendar access in the app; the server log shows the code traded without error.

## 5. Places (photos of places for `cari_tempat`)

1. **APIs & Services → Library**: enable **Places API (New)** (a billing account must be linked even within the free
   usage).
2. **Credentials → Create credentials → API key**, restrict it to **Places API (New)**.
3. `server/.env` and the deployed server: `GOOGLE_PLACES_KEY=…` (the key never goes into the app).

Cost: each month the first 1,000 searches ask for Enterprise fields (rating, reviews, open now; 1,000 free), then
only Pro fields (name, address, location, Maps link, photos; 5,000 free), and a photo for the first 3 places (1,000
free). The server counts calls per month (`places_usage`) and stops at those free caps (checked 2026-11-30 on
developers.google.com/maps/billing-and-pricing/pricing); past them `cari_tempat` uses OpenStreetMap. Answers are cached
in `places_cache` per query and ~1 km area for 7 days, so a repeat search uses no quota. Photos always show their author (`#oleh=` in the photo URL), as the policy requires.
