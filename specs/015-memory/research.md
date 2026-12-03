# Research: Memory

## Decisions

1. **A new sealed document, not `/memos`.** Facts have their own lifecycle: they must survive the talk and must not
   appear in the notes UI. A new `memories` table keeps `/memos` unchanged and follows the same `accounts::load/merge`
   path. Rejected: a `memory` key inside `/settings` (the settings document is phone/desktop only) and a new column in
   `sessions` (deleting the talk would delete the fact).

2. **`/prefs` as a read view.** The glasses carry a device token, and `/settings` answers it with 401. A small GET
   handler reads the `settings` document and the `memories` document and returns `{about, style, remember, facts}`,
   so `core` makes one request per turn and every device behaves the same. The app also reads `/prefs`; writes still go
   to `/settings` (instructions, switch) and `/memories` (facts), which already exist or are new.

3. **Read per turn.** The prompt is cached by the provider; reading `/prefs` on each turn is one small GET and makes an
   edit in the app apply to the next message without restarting Sora or starting a new talk. If the read fails, the
   previous context is kept (offline talks still carry what they knew).

4. **Caps at prompt build, not at save.** All facts stay on the account and in the app; the prompt takes the newest 100
   and stops at 2000 characters. That bounds the fixed prompt without losing data.

5. **Ids in the prompt.** The model needs a stable handle to update/forget. Facts are listed as `- [id] text`, and the
   tool accepts that id. Rejected: resolving by text (two facts can say almost the same thing).

6. **The switch removes both the tool and the facts, never the instructions.** They are separate concerns: turning off
   memory must not silently drop "Tentang kamu". The facts stay on the account so turning it back on restores them.

7. **Secret refusal in the tool.** The prompt says not to save secrets; `run()` also rejects a `⟦rahasia` placeholder,
   because a model can still try. Credentials never reach the server unsealed in any case.

8. **Optimistic app deletes.** The list changes at once and rolls back with `memorySaveFailed` when the PUT fails, like
   the notes page. Hapus semua is one PUT with every id set to null.