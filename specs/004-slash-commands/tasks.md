# Tasks: Slash commands

- [x] T001 Failing tests in core/src/slash.rs: `parse("/catat 25rb bakso")` → (catat, keuangan, "25rb bakso"); unknown
  "/x" and "a/b" → None; `/ringkas` has no tool
- [x] T002 Implement core/src/slash.rs and `pub mod slash`
- [x] T003 Failing agent test: "/catat …" sends tool_choice keuangan on the first LLM call only; "/telepon" on a host
  without that tool sends no tool_choice and the user text carries the note
- [x] T004 Implement the forced first step in core/src/agent.rs
- [x] T005 [P] Dart: app/lib/features/chat/view/slash_commands.dart (table, `matching(query, phone)`), test the filter
- [x] T006 Composer: popup above the field while it starts with "/", pick → chip (removable), send "/name text";
  `/baru` → newChat; phone-only commands hidden on desktop
- [x] T007 Run affected tests; build to the phone; try `/catat 18rb kopi`, `/todo beli susu`, `/baru`
- [x] T008 Mark tasks; commit on `004-slash-commands`
