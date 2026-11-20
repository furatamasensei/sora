# Reset every device to a new-user state

Use this before testing sign-in, pairing, or onboarding from scratch. Run the steps in order: the account's
server settings are part of the state — an existing voiceprint makes onboarding skip the voice step, which is
not a new user.

Back up first (step 0). Commands assume this repo and the usual paths on this laptop.

## What holds state

| Device  | State | Where |
|---------|-------|-------|
| Android | SharedPreferences (`onboarded`, `profile`, `settings_unsent`) + session token | app data of `com.yui.yui_companion` |
| Desktop | `onboarded`, `profile`; session token; voiceprint; theme | `~/.local/share/com.yui.yui_companion/shared_preferences.json`, keyring item `account=com.yui.yui_companion.secureStorage`, `~/esp32-checker/{voiceprint.json,theme}` |
| Board   | `wifi_ssid`, `wifi_pass`, `dev_token` | NVS partition at `0x9000`, size `0x6000` |
| Server  | voiceprint + `speak` per account | `settings` table (Postgres), one row per `sub` |

The `devices` table keeps rows for paired boards; re-pairing adds a new row and is harmless.

## 0. Back up

```sh
mkdir -p ~/esp32-checker-backup-$(date +%Y%m%d)
cp ~/.local/share/com.yui.yui_companion/shared_preferences.json ~/esp32-checker-backup-*/ 2>/dev/null
cp ~/esp32-checker/voiceprint.json ~/esp32-checker-backup-*/ 2>/dev/null
cp ~/esp32-checker/theme ~/esp32-checker-backup-*/ 2>/dev/null

# server settings (encrypted blobs, safe to keep)
url=$(az containerapp secret show -n sorarin-api -g sorarin --secret-name database-url --query value -o tsv)
docker run --rm postgres:16 psql "$url" \
  -c "COPY (SELECT sub, encode(blob,'base64') AS blob_b64, updated_at FROM settings) TO STDOUT WITH CSV HEADER" \
  > ~/esp32-checker-backup-$(date +%Y%m%d)/server-settings.csv
chmod 600 ~/esp32-checker-backup-*/server-settings.csv
```

`server/.env` has no production `DATABASE_URL` (only `TEST_DATABASE_URL`, and it is unquoted — sourcing it
fails). Always take the URL from the Azure secret above.

## 1. Android

`adb` is not on `PATH` but lives in the Android SDK:

```sh
export PATH=$HOME/Android/Sdk/platform-tools:$PATH
adb devices                 # expect the phone as "device"
adb shell pm clear com.yui.yui_companion
adb shell run-as com.yui.yui_companion ls -R /data/data/com.yui.yui_companion   # empty
```

## 2. Desktop

Quit the app first, otherwise it writes its preferences back on exit. Then remove files and the keyring item:

```sh
pkill -f yui_companion || true
rm -f ~/.local/share/com.yui.yui_companion/shared_preferences.json \
      ~/esp32-checker/voiceprint.json ~/esp32-checker/theme

# session token: secret-tool is not installed, use PyGObject + Secret Service
python3 - <<'EOF'
import gi
gi.require_version('Secret','1')
from gi.repository import Secret
s = Secret.Service.get_sync(Secret.ServiceFlags.LOAD_COLLECTIONS, None)
for c in s.get_collections():
    for it in c.get_items():
        if (it.get_attributes() or {}).get('account') == 'com.yui.yui_companion.secureStorage':
            it.delete_sync(None)
EOF
```

The item's `xdg:schema` attribute is `*`, so `Secret.password_lookup_sync` with the plugin's schema returns
nothing. Enumerate items as above instead.

## 3. Board

Erase only NVS; the firmware stays flashed and boots into pairing mode.

```sh
cd firmware
~/.cargo/bin/espflash erase-parts nvs -p /dev/ttyACM0 --chip esp32s3 \
  --partition-table partitions.csv
```

Gotchas:

- Without `--partition-table` it fails with `missing_partition_table` (the table is not read from flash).
- Do not verify with "read back and expect all `0xFF`": after the reset the firmware boots and ESP-IDF
  re-initialises NVS with PHY calibration data. Check that the pairing keys are gone instead:

```sh
~/.cargo/bin/espflash read-flash 0x9000 0x6000 /tmp/nvs.bin -p /dev/ttyACM0 --chip esp32s3
strings -n 4 /tmp/nvs.bin | grep -E 'dev_token|wifi_ssid|wifi_pass'   # no output
```

## 4. Server settings

There is no `DELETE /settings` route; a `PUT` with an empty voiceprint leaves a row whose `speak` value is
then applied by the app. Delete the row so the account really looks new.

```sh
url=$(az containerapp secret show -n sorarin-api -g sorarin --secret-name database-url --query value -o tsv)
docker run --rm postgres:16 psql "$url" -c "select sub, updated_at from settings"
docker run --rm postgres:16 psql "$url" -c "delete from settings where sub='<sub>'" \
  -c "select count(*) from settings"
```

Get `<sub>` from the row list above (or from the session token's `sub` claim). Delete only the account you
are testing.

Restore the backup:

```sh
docker run --rm -v ~/esp32-checker-backup-$(date +%Y%m%d):/b postgres:16 psql "$url" <<'SQL'
create temp table b(sub text, blob_b64 text, updated_at bigint);
\copy b from '/b/server-settings.csv' with csv header
insert into settings(sub, blob, updated_at)
  select sub, decode(blob_b64,'base64'), updated_at from b
  on conflict (sub) do update set blob = excluded.blob, updated_at = excluded.updated_at;
SQL
```

## Check

- `select count(*) from settings` → `0` for the test account.
- Both files in step 2 are gone, `adb shell run-as … ls` is empty.
- `strings` on the NVS dump has no `dev_token`.
- Open the app: it asks for sign-in; onboarding shows the voice step again.
