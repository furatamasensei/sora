
# Build rule (read first)

Before ANY build (`flutter run`, APK, cargo), follow the build rules in the repo root `AGENTS.md` for that exact
command. `flutter run` debug builds the Rust hub for 3 ABIs (cargokit adds x86 + x64) unless the local cargokit
patch is in place; check it first: `rg -n patched ~/.pub-cache/hosted/pub.dev/rinf-8.11.0/cargokit/gradle/plugin.gradle`.
The log must show only `Building hub for aarch64-linux-android`.

# Proactive Flutter Hot Reload Rule

Whenever you edit or modify any `.dart` file under `lib/` in this project:

1. **When to Skip**:
   - **Files Outside `lib/`**: Only trigger hot reload or hot restart for edits under `lib/`. Do not trigger when modifying files in other directories (e.g., `test/**`, `integration_test/**`, `benchmark/**`, `test_driver/**` or `example/**`).
   - **Comments & Documentation**: Do not trigger hot reload or hot restart when changes only affect comments, docstrings, or whitespace.

2. **Discover & Connect**:
   - Discover active running application instances using the `dtd` MCP Tool (or `list_running_apps` / `vm_service`) from the Dart MCP server.

3. **Trigger Hot Reload / Hot Restart**:
   - Execute the `hot_reload` MCP tool immediately after making changes to UI widgets (including `build` methods of stateful widgets) or simple methods.
   - Execute the `hot_restart` MCP tool if fundamental logic, state initialization (e.g., `initState`), global/static state, or `main()` was modified.
