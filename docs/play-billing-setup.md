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

## 3. The subscription products (four plans, specs/024-subscription-tiers)

One Play subscription per paid plan; the app sells them by id and the server maps each id to a tier
(`PLAY_PRODUCT_PRO`, `PLAY_PRODUCT_MAX`, `PLAY_PRODUCT_ULTRA`). Monetize → Products → Subscriptions → Create,
three times:

| Plan | Product ID | Price | Play's own quota on the server (QUOTA_USD × price/pro) |
| --- | --- | --- | --- |
| Pro (the plan that existed) | `sora_bulanan` | USD 5 (`DODO_PLAN_USD`) | × 1 |
| Max | `sora_max` | USD 25 (`TIER_MAX_USD`) | × 5 |
| Ultra | `sora_ultra` | USD 50 (`TIER_ULTRA_USD`) | × 10 |

For each product:
1. One base plan, auto-renewing, monthly, the price above with local taxes added on top (Play sets the local price).
2. Grace period: on (the server treats `IN_GRACE_PERIOD` as active). Account hold: on.
3. No free trial unless you want one (the server only reads the state Google reports).

Upgrades and downgrades are Play's own plan changes on the same subscription; the server reads whichever product
Google reports on the purchase, so no extra step is needed. A downgrade takes effect at the period end, as Play
schedules it.

## 4. Testing
1. Setup → License testing: add the testers' Google accounts.
2. Upload a release build to the Internal testing track (Play Billing only works on a Play-installed build):
   `cd app/android && ./gradlew bundleRelease -Ptarget-platform=android-arm64 -x lintVitalAnalyzeRelease -x lintVitalRelease -x lintVitalReportRelease`.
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
- `FREE_SUBS`: the team's account `sub`s (comma-separated). They keep every feature and no quota is counted; a `sub`
  is the `sub` claim of the account's session token.
- `QUOTA_USD`: the Pro plan's AI budget per period (code default `10`); Max carries 10× it and Ultra 20×, in the same
  ratio as the prices. Set it to `8` (see the cost note below).
- Plans and prices: `TIER_MAX_USD` (default 100), `TIER_ULTRA_USD` (default 200), `PLAY_PRODUCT_PRO`
  (`sora_bulanan`), `PLAY_PRODUCT_MAX` (`sora_max`), `PLAY_PRODUCT_ULTRA` (`sora_ultra`),
  `DODO_PRODUCT_ID` (Pro), `DODO_MAX_PRODUCT_ID`, `DODO_ULTRA_PRODUCT_ID` (create the three recurring products in
  Dodo's sandbox). Dodo is the only web/desktop payment provider; there is no second one to configure.
- The Free plan: `FREE_MODEL` (default `meta-llama/llama-3.3-70b-instruct:free`, an OpenRouter `:free` model that
  costs nothing), `FREE_MESSAGES_PER_DAY` (30), `FREE_AUDIO_MINUTES_PER_DAY` (10).
- Every plan runs on the one model (`anthropic/claude-haiku-5.5`) and nobody can change it: plans differ only by
  quota. The server rewrites every chat request to that model, whatever the app asks for.
- Free accounts need no subscription anywhere: any account without a paid period is on the Free plan. Only a
  past-due (on hold) or refunded subscription still locks the app, and buying is open to it.
- Cost note: at USD 20 per Pro, $17 after Play's 15%. Priced past every free tier (2026-12-02, 10 accounts): Azure
  always on with no free grant $23.65, Neon Launch 0.25 CU always on $19.35, Worker Paid $5, .app domain $1.18 =
  $4.92 per account; ($17 / 1.3) − $4.92 = $8.16 keeps 30% profit on cost. More accounts raise the margin; 3 Azure
  replicas ($70.96) need ~20 accounts for the same 30%.

## 8. Play payments policy: why Dodo on web and desktop is allowed

Checked against Play's [Payments policy](https://support.google.com/googleplay/android-developer/answer/9858738)
on 2026-12-10. Section 2 requires Play Billing for subscriptions bought **inside the Android app**; section 4 forbids
the Android app (store listing, buttons, links, webviews, messages, sign-up flows) from leading users to another
payment method. Web and desktop are outside Play, so Dodo there is fine, and a plan bought there may unlock the
Android app.

Rules the Android app must keep:

- Buying and upgrading on Android go only through Play (`SubscribeCubit` with a `store`); Dodo's checkout opens only
  without a store (web, desktop).
- No link, button, webview or call to action toward the web checkout or web prices on Android.
- `planElsewhereWeb` ("Your plan is billed on the web…") is allowed: plain information, shown only to someone who
  already pays on the web, with no link and no buy button. Keep it that way.
- Linking out to web payment on Android is legal only through Play's external offers / alternative billing programs
  (US, EEA, UK; enrollment and fees since 2026-06-30). Sora is not enrolled.
