# Contract: PermissionGate

The one way any feature asks for Android permissions after this change.

## API (Dart, `Engine`)

```dart
/// Asks for every key in [keys] not granted yet, with the explanation page first; true when all are granted.
Future<bool> ensure(List<String> keys);
Future<bool> ensureMic() => ensure(const ['Mikrofon']);
```

- Base `Engine` (desktop, web): returns true (the OS asks itself).
- `PhoneEngine`:
  1. `refreshPermissions()`; drop granted keys; none left → `true`, no UI.
  2. App not resumed (assistant card, screen off, automation) → `false`, no UI.
  3. Push `/permission?keys=<k1>,<k2>` (go_router) and await its `bool` result.
  4. The page: "Allow" → `grant(k)` for each key in order; all granted → pop(true); a key permanently denied →
     page shows "Open settings" (`openAppSettings`), re-checks on resume; "Not now" → pop(false).
  5. Concurrent calls queue (the existing `oneAtATime`): one page at a time.

## Tool side

```dart
abstract class PhoneTool { List<String> get permissions => const []; }
```

`PhoneTools.run(name, args)`: `if (!await gate(tool.permissions)) throw '<plain reason>'` — the reason names the
permission (capability label, Indonesian like other tool results) and "Perangkat & izin". The model turns it into
the reply.

## Route

`/permission` — full screen, `OnboardingFrame`; not in the router's redirect set (opened over home).

## Rust

`PhoneHost::run_extra` waits up to 90 s for a tool result (was 25 s).
