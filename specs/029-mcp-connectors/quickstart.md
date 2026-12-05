# Quickstart: validate MCP connectors

## Automated (run by the lead at the PR gate only)
- sorarin: `cargo test -p server --lib connectors::` and `cargo test -p server --lib mcp::` (guard, oauth, client
  against a fake MCP server bound to a test port; the guard's private-IP refusal is bypassed only via a test flag).
- sora core: `cargo test -p sora-core --lib connectors::`.
- app: `flutter test test/features/integrations/` (connectors section, detail, add server, phone + desktop, text 1.6)
  and the chat activity label test.
- Style check on changed Dart files: the `rg` line in `docs/ui-style-guide.md` prints nothing.

## Manual (debug desktop app against a local sorarin)
1. Integrasi shows the Connectors section with the verified catalog, grouped.
2. Connect a no-auth public test MCP server through "Tambah server MCP": actions listed; ask Sora to use a read tool:
   answer arrives, chat showed "Membaca …".
3. Add `http://example.com/mcp` → "alamat harus aman (https)"; add `https://127.0.0.1/mcp` → refused as private.
4. Connect an OAuth catalog app (e.g. Linear): browser sign-in, return, state Terhubung; a write request shows a plan;
   Batal changes nothing; Konfirmasi performs it.
5. Disconnect: gone on desktop and phone; Sora no longer offers its tools.
