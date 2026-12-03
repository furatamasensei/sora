// Fixed endpoints and OAuth client ids shared by the whole app.

/// The Sorarin server; `--dart-define=SORARIN_SERVER=http://127.0.0.1:8080` points a dev build at a local one (build the
/// Rust hub with the same `SORARIN_SERVER` env, see core/src/pairing.rs).
const sorarinServer = String.fromEnvironment('SORARIN_SERVER', defaultValue: 'https://sorarin-api.kindsmoke-5946e350.indonesiacentral.azurecontainerapps.io');

/// Where uncaught release-build errors go (project sora-app); a DSN is a public, write-only key.
const sentryDsn = String.fromEnvironment('SENTRY_DSN', defaultValue: 'https://5171de53fb5dbf749daa941525508cb3@o4512536080482304.ingest.us.sentry.io/4512536106893312');

/// The Web OAuth client: Google puts it in the ID token's audience, which is what the server checks.
const webClientId = '984305381127-88ba41l17p45nthnm3fp9agv5evb2m9j.apps.googleusercontent.com';

/// The "Desktop app" OAuth client (same Google Cloud project as the Web one; its id must be in the server's
/// GOOGLE_CLIENT_IDS), from app/.env via `--dart-define-from-file=.env`. Google treats an installed app's secret as
/// not confidential.
const desktopClientId = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_ID');
const desktopClientSecret = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_SECRET');

/// Wider than this, the layout is a computer's (bigger orb, pages kept to a readable width).
const wideLayout = 720.0;

/// The model Sora uses on the phone (`OPENROUTER_MODEL` in native/hub/phone.env), for the app's own AI calls through
/// the server's proxy (sorting money records, reading receipts).
const soraModel = 'anthropic/claude-haiku-5.5';

/// The glasses aren't for sale yet: every glasses entry point (and Bluetooth, which only the glasses use) sits
/// behind this until they return.
const glassesEnabled = false;
