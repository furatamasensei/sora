# Google Play Billing: setup only the owner can do

The server and app side of the subscription are built (specs/008-subscription-quota). These steps need the owner's
Google accounts and cannot be done from code. Do them in order; each says what the server or app needs from it.

## 1. Release signing (Play requires it)
`app/android/app/build.gradle.kts` still signs release builds with the debug key.
1. Create an upload key: `keytool -genkey -v -keystore %USERPROFILE%\sorarin-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`.
2. Add `app/android/key.properties` (never committed) with `storePassword`, `keyPassword`, `keyAlias=upload`, `storeFile`.
3. Point the `release` build type at that signing config instead of `debug`.
4. Use Play App Signing when creating the app (step 2); Google keeps the app signing key.

## 2. Play Console app and merchant account
1. Play Console → create app, package `org.atomiklabs.sora`.
2. Settings → Payments profile: set up the merchant account (bank account in your name, tax info).
3. Enrol in the 15% service fee tier: Play Console → Associated developer accounts (Account Group) → accept the
   15% terms. Auto-renewing subscriptions are 15% for Indonesian buyers either way; the tier also covers one-time purchases.

## 3. The subscription product
Monetize → Products → Subscriptions → Create:
- Product ID: `sora_bulanan` (the app and server use exactly this id).
- One base plan, auto-renewing, monthly, price USD 20 with local taxes added on top (let Play set the IDR price).
- Grace period: on (the server treats `IN_GRACE_PERIOD` as active). Account hold: on.
- No free trial unless you want one (the server only reads the state Google reports).

## 4. Testing
1. Setup → License testing: add the testers' Google accounts.
2. Upload a release build to the Internal testing track (Play Billing only works on a Play-installed build):
   `cd app/android && FLUTTER_ROOT='C:\Users\donny\dev\flutter' ./gradlew bundleRelease -Ptarget-platform=android-arm64 -x lintVitalAnalyzeRelease -x lintVitalRelease -x lintVitalReportRelease`.
3. Testers install from the internal track link and buy with the test card (test renewals happen every few minutes).

## 5. Service account for the Play Developer API (server: `PLAY_SERVICE_ACCOUNT`)
1. Google Cloud console (any project): create a service account, then create a JSON key for it.
2. Enable the "Google Play Android Developer API" in that project.
3. Play Console → Users and permissions → Invite the service account's email → app permissions for `org.atomiklabs.sora`:
   "View financial data" and "Manage orders and subscriptions".
4. Server env: `PLAY_SERVICE_ACCOUNT` = the JSON key file, base64 (`base64 -w0 key.json`), `PLAY_PACKAGE=org.atomiklabs.sora`.

## 6. Real-time Developer Notifications (server: `RTDN_AUDIENCE`, `RTDN_PUSH_SA`)
1. Same Cloud project → Pub/Sub → create topic `play-rtdn`; grant `google-play-developer-notifications@system.gserviceaccount.com`
   the Pub/Sub Publisher role on it.
2. Create a second service account for pushing (e.g. `rtdn-push@…`); give it no other roles.
3. Create a push subscription on the topic: endpoint `https://<server>/play/rtdn`, enable authentication with the push
   service account, audience = the same URL.
4. Play Console → Monetization setup → Real-time developer notifications: topic `projects/<project>/topics/play-rtdn`,
   send a test notification (the server answers 200 and changes nothing).
5. Server env: `RTDN_AUDIENCE=https://<server>/play/rtdn`, `RTDN_PUSH_SA=<push service account email>`.

## 7. Server environment before deploying
- `FREE_SUBS`: the team's account `sub`s (comma-separated), so the team is not locked out when the gate goes live.
  A `sub` is the `sub` claim of the account's session token (or the `owner_sub` of its paired glasses in `devices`).
- `QUOTA_USD`: AI budget per account per subscription period; set to `8` (code default `10`). At USD 20: $17 after
  Play's 15%. Priced past every free tier (2026-12-02, 10 accounts): Azure always on with no free grant $23.65, Neon Launch
  0.25 CU always on $19.35, Worker Paid $5, .app domain $1.18 = $4.92 per account; ($17 / 1.3) − $4.92 = $8.16 keeps
  30% profit on cost. More accounts raise the margin; 3 Azure replicas ($70.96) need ~20 accounts for the same 30%.
- The gate is live as soon as this server deploys: every account outside `FREE_SUBS` needs a subscription.
