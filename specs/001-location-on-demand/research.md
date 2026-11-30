# Research: Location on demand

## How the phone gets a fix without a stream
- **Decision**: Dart `Geolocator.getCurrentPosition` (accuracy medium, time limit 8 s), falling back to
  `getLastKnownPosition` when the fix times out.
- **Rationale**: a single request turns the indicator on only while it runs; geolocator is already a dependency.
- **Alternatives**: keeping `getPositionStream` with a larger distance filter (indicator stays on); periodic fixes
  (indicator blinks for nothing).

## How Rust asks Dart, and the glasses ask the phone
- **Decision**: a hidden phone tool `lokasi_sekarang`, run through the existing channels: `PhoneHost::run_extra`
  (Rust → Dart signal) on the phone and `phone::call` (BLE `{"t":"call"}`) on the glasses.
- **Rationale**: no new signal type or BLE message; both channels already have ids, timeouts and error paths.
- **Alternatives**: a new `{"t":"locreq"}` BLE message (more firmware + Dart code for the same result).
- The tool is not offered to the model (kept out of `specs`), so the model cannot trigger fixes on its own.

## Town name
- **Decision**: Nominatim `reverse` (`zoom=10`, `accept-language=id`), cached with the fix; `address.city`, else
  `town`, `county`, `state`.
- **Rationale**: `cari_tempat` already calls Nominatim; same usage policy, one request per new fix.
- **Alternatives**: platform geocoder in Dart (glasses and laptop could not share it).

## Cache age
- **Decision**: 10 minutes for nearby searches; the prompt shows any cached fix with no age limit, labelled
  "sekitar <kota>".
- **Rationale**: spec FR-002/FR-003; walking 10 minutes moves well under the 5 km search box.
