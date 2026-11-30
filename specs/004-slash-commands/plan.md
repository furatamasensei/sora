# Implementation Plan: Slash commands

**Branch**: `004-slash-commands` | **Spec**: [spec.md](spec.md)

## Summary

A new `sora-core` module `slash` maps each feature command to its tool. `Agent::turn` recognises a leading command
and, when that tool is offered on this device, sends `tool_choice: {type: function, function: {name}}` on the first
LLM call of the turn only (later rounds choose freely so Sora can answer). Not offered: no force, a short note in the
user message so Sora says it works on the phone. `/ringkas` adds a hint only. The app's composer shows the command
list (a small Dart table: name, line, icon, phone-only) as a popup when the field starts with "/", turns a pick into
a chip, and sends "/name text"; `/baru` calls `ChatCubit.newChat`.

## Constitution Check

I evidence (unit tests + a device check), II smallest change (existing Type/ChatSend path, existing tools), III no
new data leaves, IV mapping in the shared core, V Indonesian strings: PASS.

## Files

- core/src/slash.rs (new), core/src/lib.rs, core/src/agent.rs (`chat` gets an optional forced tool)
- app/lib/features/chat/view/slash_commands.dart (new: table + popup), chat_view.dart (composer chip)
- tests: core slash + agent force; Dart command filter
