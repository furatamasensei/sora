# In-app update (Android)

**Why:** a release takes days of Play review, and users who never update hit bugs that are already fixed. Every user
should run the latest version Play has.

**Goals:** when the Android app opens (cold start or back to the foreground) and Play has a newer version, Play's
full-screen update runs at once. Until the update is done the app can't be used: denying it leaves a blocking page with
a button that starts the update again.

**Non-goals:** code push (Shorebird was turned down: billed per patch install), a minimum version set on the server,
the desktop app (it has no release channel yet).

**Anti-goals:** blocking anyone when Play can't be asked (offline, an install not from Play, a debug build): then the
check is skipped silently.

**Approaches:** (A) Shorebird code push plus a forced update: patches skip review, but cost grows with users ×
patches; turned down. (B, picked) Play In-App Updates alone, immediate flow: no server change, Play already knows the
latest version; every fix still waits for review.

**Decided:** the `in_app_update` plugin; immediate flow for every update; checked on start and on resume; no server
change.

**Left to the builder:** the blocking page's layout, in the app's style; its copy in plain Indonesian.
