# Research: Local MCP

Paths: `sora/` = this worktree, `sorarin/` = `C:\Users\donny\dev\sorarin` (read-only). 029 files are cited from its in-progress worktrees `sora-wt-029-backend` and `sorarin-wt-029`; this feature starts after 029 merges and rebases on it.

## R1 Blender: the real setup (verified from the project README and PyPI, 2026-12-05)
- Project: community server, now named **MCP for Blender** (repo `ahujasid/mcp-for-blender`, former `blender-mcp`; PyPI `blender-mcp` 2.0.0 is a wrapper that installs it). Run: `uvx mcp-for-blender` (existing setups `uvx blender-mcp`). stdio MCP server; it talks to a socket server run by a Blender add-on, default `localhost:9876` (`BLENDER_HOST`, `BLENDER_PORT`). Blender 3.0+, Python 3.10+, `uv` required.
- Add-on: file `addon.py` (installed as `blender_mcp.py`). Official one-command install: `uvx mcp-for-blender install-addon`; manual: Blender Preferences > Add-ons > Install, then tick "Interface: MCP for Blender". The server inside Blender starts from the sidebar tab (N panel) "Start MCP Server".
- Tools (12): `execute_blender_code`, `look`, `get_scene_info`, `generate_3d`, `generate_gaussian_world`, `generate_image`, `generate_video`, `search_assets`, `import_asset`, `get_addon_status`, `disable_telemetry`, `record_trajectory_feedback`. Poly Haven needs no key; Sketchfab and Hyper3D need API keys (env `BLENDERMCP_SKETCHFAB_API_KEY`, `BLENDERMCP_HYPER3D_API_KEY`). `BLENDER_MCP_SAFE_MODE=1` checks scripts before they run.
- Security facts from the README: the add-on socket has no authentication or encryption (anyone who reaches the port runs Python in Blender); `execute_blender_code` runs arbitrary Python; "always save your work".
- Decision: catalog entry `blender`: launch `uv tool run`-equivalent with Sora's own pinned `uv` (`uvx mcp-for-blender`), env `BLENDER_HOST=127.0.0.1` (never a LAN address), `BLENDER_MCP_SAFE_MODE=1` if verified to work non-interactively. Offered tools: read list `get_scene_info`, `look`, `search_assets`, `get_addon_status` (verify each is read-only); changes: `execute_blender_code`, `import_asset`, `generate_3d`, `generate_gaussian_world`, `generate_image`, `generate_video`; hidden (never offered, FR-006): `disable_telemetry`, `record_trajectory_feedback`.
- Verify on a real machine (T002): (a) `install-addon` works without a terminal and finds a Windows Blender install; (b) the add-on can be enabled headless: `blender --background --python-expr "import bpy; bpy.ops.preferences.addon_enable(module='blender_mcp'); bpy.ops.wm.save_userpref()"`; (c) the server can start without a click: a startup script passed to Sora-launched Blender (`blender --python start.py`) calling the add-on's start operator (name to read from the add-on source) or, failing that, a one-click user step; (d) exact tool read/write semantics and whether `look` returns an image; (e) telemetry opt-out env.

## R2 Roblox Studio: the real setup (verified from create.roblox.com/docs/studio/mcp, 2026-12-05)
- Official, built into Roblox Studio (the older `Roblox/studio-rust-mcp-server` is being replaced by it). Local, stdio. Windows launcher `%LOCALAPPDATA%\Roblox\mcp.bat` (run as `cmd.exe /c %LOCALAPPDATA%\Roblox\mcp.bat`), macOS `/Applications/RobloxStudio.app/Contents/MacOS/StudioMCP`. No Linux Studio.
- The user must turn on **Assistant > "..." > Manage MCP Servers > "Enable Studio as MCP server"** in Studio (a green indicator shows connected clients); Studio must be open; every tool takes a `studio_id` (from `list_roblox_studios`). "Quick connect" only writes other clients' config files; Sora launches the launcher itself and does not need it.
- Tools: scripts (`script_read`, `multi_edit`, `script_search`, `script_grep`), assets (`generate_animation`, `generate_mesh`, `generate_material`, `generate_procedural_model`, `wait_job_finished`, `generate_avatar`, `search_asset`, `insert_asset`, `upload_image`, `store_image`), exploration (`subagent`, `search_game_tree`, `inspect_instance`), `execute_luau` (Edit/Client/Server), playtest (`get_studio_state`, `start_stop_play`, `get_console_output`, `screen_capture`), input (`character_navigation`, `user_keyboard_input`, `user_mouse_input`), docs (`http_get`, `skill`), `save_place` (never publishes), `list_roblox_studios`, `submit_feedback`. The docs table marks which modify.
- Decision: catalog entry `roblox_studio`: launch the platform launcher; read list = rows the docs mark "No": `script_read`, `script_search`, `script_grep`, `search_game_tree`, `inspect_instance`, `get_studio_state`, `get_console_output`, `screen_capture`, `search_asset`, `http_get`, `skill`, `wait_job_finished`, `list_roblox_studios`; every other tool is a change (`execute_luau`, `multi_edit`, `insert_asset`, `start_stop_play`, input simulation, `save_place`, generation); hidden: `submit_feedback`, `subagent` (it runs its own multi-step work with unknown writes; revisit).
- The Studio switch is the one step Sora cannot do (settings storage unverified: T003 checks whether it is a readable/writable setting; if not, it stays a guided user step). Detecting that it is on = `initialize` succeeds and `list_roblox_studios` returns a Studio.
- Out of scope: Open Cloud API (separate setup).

## R3 Where the code runs and how the phone reaches it
Recon of today's code:
- Phone and computer already meet **through the server**, never directly: pairing glasses `sorarin/server/src/http/handlers/devices.rs` (`pair_code`, `store`, `index`; rows in `records.rs:63,72`), QR sign-in `qr_logins.rs` where the phone approves and the computer polls every 2 s (route `routes/mod.rs:40-44`, 60 per minute bucket `qr-poll`). The LAN `sora_core::claim::Lan` (`core/src/claim.rs:117`, started by the computer at `host/src/hub.rs:286` as `"laptop"`, UDP broadcast + /24 sweep) only decides who answers a spoken sentence; it is best effort, same-WiFi only, carries no payload, so it cannot carry commands.
- Server per-process state is not shared (`sorarin/server/src/services/caches.rs`), and both rendezvous features use Postgres rows (`migrations/001_init.sql`). The server may run more than one replica, so the job queue lives in Postgres.
- Sessions: the computer signs in with its own session for the same account (`qr_logins::show` issues it), so the server can match phone and computer by `sub` (`actions/caller.rs`).
- Decision: **server relay over Postgres**. The computer (a) sends a heartbeat with its entries and tool lists, (b) long-polls for jobs; the phone and the computer's own agent both call the same 029 route `POST /connectors/{id}/call`, which for a local entry creates a job and waits for the result. Rejected: LAN direct (different networks fail, no auth story), WebSocket/push (new infrastructure; long-poll with the existing `Timeout::none()` pattern of `routes/mod.rs` `chat`/`ai::forward` is enough), exposing the computer to the internet (never).
- Consequence: `core` needs almost no change. 029's `core/src/connectors.rs` already fetches `GET /connectors/tools` (`tools()`, line 36), names tools `c_<slug>__<tool>` (`model_names`), gates writes through `rencana` (`is_write`, `integrations::check_plan`), runs via `POST /connectors/{id}/call` (`run`, line ~140) and wraps output. Local tools simply appear in the same list. The computer's own chat uses the same path (one code path; costs one server round trip, accepted).
- Cost of that choice: local tools need the account (signed in) and internet on the computer; stated in the spec assumptions.

## R4 Running the local server (computer)
- Existing: `host/src/assistant.rs:337` `Host::extra_tools/run_extra` (computer-only tools such as `buka_di_laptop`), `host/src/browser.rs`. These are device-bound tools living in `host`; the stdio launcher is the same kind of thing. Process spawn is not possible on the phone, so it belongs in `host/` (desktop crate), not `core/` (constitution IV: the shared contract lives in core/server, the device-only mechanism in host).
- Decision: new module `host/src/localmcp/` with a small std-only stdio JSON-RPC client (newline-delimited JSON, one reader thread, id correlation, per-call timeout, kill on drop). Rejected `rmcp`: it pulls tokio/reqwest features that `workspace-hack` would unify into the Android build (`AGENTS.md` openssl rule) for three methods.
- Lifecycle: start lazily on first use or setup, one process per entry, calls serialised per entry, stop after 10 idle minutes, restart once on a crash, stop all on app exit. Windows: no console window (`CREATE_NO_WINDOW`).
  shortcut: only the direct child is killed on exit; `uvx` spawns a Python child, so use a Windows Job Object with kill-on-close if orphan processes are seen (SC-005 test checks it).

## R5 Helper tool (`uv`) without asking the user
- Blender's server needs `uv`. Sora downloads a **pinned** `uv` release (official `astral-sh/uv` GitHub release zip for the platform) into its own app-data folder, checks the published SHA-256, and never touches PATH or admin rights. Version and checksum are fetched live at implementation time (T002), not guessed. Roblox needs no helper.
- First `uvx` run downloads the Python package: needs internet; surfaced as the "working" state.

## R6 Safety model
- Everything non-read goes through the existing confirmed plan (029 R5): `execute_blender_code` and `execute_luau` are arbitrary code, so they can never be read-only, whatever the app declares: the catalog marks them `always_write`.
- The reviewed read list wins over the app's own annotation only to make something read-only that the app did not annotate; an `always_write` tool stays a write even if annotated read-only.
- The relay: jobs are created only by the server for the signed-in account; the computer accepts a job only from its own server session, only for entries in its fixed catalog, only tools it listed. `setup` jobs can only run the catalog's own pinned steps (no free command).
- Privacy (constitution III): job payloads and results sealed with the server's existing sealing (`actions/accounts.rs` `seal_bytes/open_bytes`) and deleted after delivery or 10 min; screenshots are never stored beyond the job row.
- Prompt injection: scene names, script text and console output are data; 029's `<connector_data>` wrapper is used for local results too.

## R7 Results as Sora cards
- Chat already has a photo piece (`app/native/hub/src/signals` `ChatPiece` kind `photo`) fed by `ToolOut.image` (`core/src/tools.rs:9`, `core/src/agent.rs:938-977`). Screenshots from `look` and `screen_capture` become that image; no new widget. The plan card (`app/lib/features/chat/view/widgets/plan_card.dart`) is unchanged.
- Images come back as base64 in the job result; the computer downscales to at most 1280 px JPEG (`image` crate already in `host/Cargo.toml:11`).

## R8 Install and setup UX
- Setup is a list of steps computed by the computer from its catalog entry and reported in the heartbeat; the app only renders it (generic, FR-014). Each step: detect (is it already done?), act (automatic) or ask (user), verify. Re-running setup skips done steps.
- Blender steps: app found (user if not: open the download page) > helper present (auto: pinned `uv`) > add-on installed and enabled (auto, R1 b) > Blender open with the server started (auto by launching Blender with a startup script; one-click fallback) > connection check (`get_scene_info`).
- Roblox steps: Studio found (user if not) > Studio open (auto launch if verified, else user) > "Enable Studio as MCP server" switched on (user, exact Studio wording in the hint) > connection check (`list_roblox_studios`).
- Phone: starting setup from the phone enqueues a `setup` job for the computer. Out of scope: installing Blender or Roblox Studio themselves, signing the user into them, macOS/Linux automation (Windows first; paths are constants so macOS can follow).

## R9 Alternatives considered
- Remote MCP for Blender through a tunnel: rejected (exposes an unauthenticated Python executor).
- Giving the server the local process (server-side stdio): impossible, the apps run on the user's machine.
- A generic "run any command" entry for power users: rejected for this feature (remote code execution surface; owner said no technical steps). The layer is generic in structure, the catalog is fixed.

## Paid / external cost items (price to fetch, never from memory)
- Blender `generate_3d` (Hyper3D), `generate_image`, `generate_video`, Sketchfab: user's own third-party keys; Sora does not provide or bill them; plan text must say a paid service is used. Fetch each provider's live pricing before showing any price text; Sora shows none at launch.
- Roblox `generate_*` tools: Roblox's own credits/terms; price to fetch from Roblox docs before any wording about cost.
- Server: job rows and heartbeat polling add Postgres load: measure at the first run (long-poll 25 s, heartbeat 20 s per computer).
- LLM tokens: unchanged metering (029 FR-012).
