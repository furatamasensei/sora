# Data model: the rename table

One table, server-side (`legacy` in chat.rs), maps each new name to its old name. Only names that change are listed; Google tools (`sheets_*`, `docs_*`, `slides_*`, `drive_*`, `forms_*`, `gmail_send`) and plugin tools (`c_<id>__<tool>`) are already English and keep their names.

## Server tools

| Old | New | Notes |
|---|---|---|
| `baca_agenda` | `read_agenda` | |
| `baca_todo` | `read_todos` | |
| `baca_catatan` | `read_notes` | |
| `baca_keuangan` | `read_finance` | |
| `tambah_todo` | `add_todo` | |
| `tambah_catatan` | `add_note` | |
| `daftar` | `lists` | to-dos, shopping lists, checklists |
| `kalender` | `calendar` | Agenda events |
| `catatan` | `notes` | |
| `keuangan` | `finance` | |
| `hutang` | `debts` | |
| `sesi_lama` | `past_sessions` | |
| `ingat` | `remember` | the memory tool; settings `remember:false` removes it |
| `hitung` | `calculate` | |
| `akhiri_obrolan` | `end_talk` | `END_TALK`; the prompt's stale `akhiri_percakapan` is fixed to this |
| `cari_web` | `web_search` | |
| `cari_tempat` | `find_places` | |
| `cuaca` | `weather` | |
| `baca_halaman` | `read_page` | |
| `baca_lampiran` | `read_attachment` | |
| `buat_gambar` | `create_image` | |
| `rencana` | `plan` | shown as a card, never run |

## Device tools (sent by the apps)

| Old | New | Device |
|---|---|---|
| `navigasi` | `navigate` | phone |
| `telepon` | `call` | phone |
| `baca_pesan` | `read_messages` | phone |
| `balas_pesan` | `reply_message` | phone |
| `putar_musik` | `play_music` | phone |
| `kontrol_musik` | `music_control` | phone |
| `pasang_alarm` | `set_alarm` | phone |
| `lokasi_sekarang` | `current_location` | phone |
| `lihat_kamera` | `look_camera` | desktop |
| `ambil_foto` | `take_photo` | desktop |
| `lihat_layar` | `look_screen` | desktop |
| `browser_lihat` | `browser_view` | desktop app, extension |
| `browser_klik` | `browser_click` | desktop app, extension |
| `browser_ketik` | `browser_type` | desktop app, extension |
| `browser_gulir` | `browser_scroll` | desktop app, extension |
| `browser_kembali` | `browser_back` | desktop app, extension |
| `browser_buka` | `browser_open` | desktop app, extension |

## Parameters

Every Indonesian parameter name becomes its English word; enum values the model chooses become English too.

| Old | New | Example tools |
|---|---|---|
| `jam` | `time` | set_alarm |
| `kontak` | `contact` | call, reply_message |
| `isi` | `text` | reply_message |
| `judul` | `title` | notes, lists |
| `nomor` | `number` | browser_click, browser_type |
| `teks` | `text` | browser_type |
| `kirim` | `submit` | browser_type |
| `arah` | `direction` (`up`/`down`, was `atas`/`bawah`) | browser_scroll |
| `tempat` / `tujuan` | `place` / `destination` | navigate |

The implementation reads each tool's parameters and renames all remaining Indonesian ones the same way; the full list lands in each tool's tests.

## Plan card

| Field | Change |
|---|---|
| `lang` | new: `id`, `en`, `ja` or `pt`, the talk's language; fixed plan lines follow it (FR-009) |

## Validation

- A device tool name stays 1–40 lowercase letters or `_`, and still cannot equal a server tool name: `calendar`, `notes`, `remember` etc. are server names, no device tool takes them.
- The legacy table is one-to-one; a test asserts no old name equals any new name.
