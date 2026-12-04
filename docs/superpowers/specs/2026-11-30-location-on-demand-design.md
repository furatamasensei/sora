# Location on demand, no hardcoded town

## Why
The phone holds a high-accuracy GPS stream for as long as Sora runs (`phone_engine.dart`, `getPositionStream`), only
to forward fixes to the glasses: the location icon never goes away. Meanwhile Sora on the phone never uses GPS at all
(`PhoneHost` has no `location()`), so `cari_tempat` searches "… in Sukamaju" for everyone, and the prompt and the STT
hint name Sukamaju (`LOKASI` in `phone.env`). Users anywhere should get places near where they are.

## Goals
- No continuous location: a single fix is taken only when something needs it (a place search, the glasses asking).
- Places near the user's current position, from any town; the town name comes from that position.
- No town hardcoded in the phone build.

## Non-goals
- Changing the place search provider: `cari_tempat` stays on OpenStreetMap (Tavily is web search, not a map).
- Background location permission ("allow all the time").

## Anti-goals
- A location icon that lingers between requests.
- Sora naming a town the user is not in.

## Approaches
1. **Fix on demand, cached (picked).** A tool that needs the position asks for one fix (Dart `getCurrentPosition`,
   short timeout); the fix is cached ~10 min; the prompt only reads the cache, never triggers GPS. The glasses ask the
   phone over BLE when they need it.
2. Keep the stream but lower accuracy/longer interval: the icon still shows all the time. Rejected.
3. Periodic one-shot fixes (every N minutes): icon blinks with no reason, wasted fixes. Rejected.

## Design
- **Phone (Rust + Dart):** `PhoneHost::location()` returns the cached fix when fresh, else asks Dart for one fix through
  the existing Dart tool channel and caches it. A cache-only read (`Host::location_cached`, default = `location`) is
  what the system prompt uses, so ordinary turns never start GPS.
- **Glasses:** the GPS stream is removed. The phone sends one fix when the bridge connects (if permission); later the
  glasses call the hidden phone tool `lokasi_sekarang` over the existing BLE `call` channel (no new message). Firmware asks for one when a tool needs the position and
  its fix is missing or older than ~10 min, waiting a few seconds at most.
- **Town name:** reverse geocoding (Nominatim `reverse`) of the cached fix, cached with it; used in the prompt
  ("sekitar <kota>"); the STT hint names only a configured town. Unknown position: the prompt says the location is unknown and Sora asks for
  the area; `cari_tempat` without a fix searches the query as said (no box).
- **Config:** `LOKASI` becomes optional (the laptop, which has no GPS, may still set it); removed from `phone.env`.

## Left to the builder
Cache ages and timeouts, the exact Dart tool name, how firmware waits for the reply.
