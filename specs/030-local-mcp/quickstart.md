# Quickstart: validate Local MCP

## Automated (lead, at the PR gate only; PowerShell with the two build-rule lines from AGENTS.md)
- sorarin: `cargo test -p server --lib local::` and `cargo test -p server --lib connectors::` (job claim with two competing pollers, sealed round trip, enabled-set filtering, unavailable list, call without computer = `computer_offline`, result size caps).
- sora host: `cargo test -p sora-host localmcp::` (stdio client against the fake MCP child, tool rules, step detection in temp dirs, report shape, reconcile start/stop).
- sora core: `cargo test -p sora-core --lib connectors::` (local flag, unavailable prompt, image field, error mapping).
- app: `flutter test test/features/integrations/` (local section, setup page, states, phone + desktop, text 1.6).
- Style check: the `rg` line in `docs/ui-style-guide.md` over changed Dart files prints nothing.

## Manual, real machine (Windows, Blender and Roblox Studio installed; debug desktop app against local sorarin)
1. Integrasi (desktop) shows "Di komputer kamu" with Blender and Roblox Studio, state Hubungkan.
2. Blender: Hubungkan with Blender closed. Steps go done one by one (helper, add-on, Blender opens), end "Terhubung" without typing. Task manager shows one `uv`/python helper child.
3. Ask Sora: "ada objek apa di Blender?" answers without a plan, chat shows "Membaca Blender…"; "tambah kubus" shows a plan; Batal changes nothing; Konfirmasi adds the cube; "lihat hasilnya" shows a Blender screenshot as a photo.
4. Phone (same account): Integrasi shows Blender Terhubung with the computer's name; ask the same two things from the phone: results match, plan card on the phone, Konfirmasi on the phone runs it on the computer.
5. Close Blender, ask again from the phone: Sora reopens it and answers (or says plainly it cannot).
6. Quit the Sora desktop app: phone asks again, Sora says the computer is not active within 5 s; no helper process remains.
7. Roblox Studio: Hubungkan; the step "nyalakan di Studio" appears with Studio's own wording; turn it on; entry reaches Terhubung by itself; read a script (no plan), edit a script (plan, Konfirmasi), screenshot as photo.
8. Disconnect Blender on the phone: desktop shows not connected, helper stops, Sora no longer offers its tools.
9. Sign in as a second account: it sees no computer and cannot call the first account's entries.
