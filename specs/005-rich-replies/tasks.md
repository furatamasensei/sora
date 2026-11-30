# Tasks: Rich replies

- [x] T001 Core: `text::plain_for_speech` drops fenced ```openui blocks (test)
- [x] T002 Core: `Agent.rich_ui`; the system prompt gets the OpenUI rules + component signatures only when it is on
  (test); phone hub sets it for app chat turns (off while the card is open), desktop sets it
- [x] T003 Dart: OpenUI Lang parser (statements, strings/numbers/bools/null, arrays, objects, refs, `$vars`, calls,
  `@actions`, root rule, partial input) with tests
- [x] T004 Dart: component library + renderer widget (hidden while incomplete) with a widget test
- [x] T005 Dart: ReplyText splits text and the openui block; actions → ChatCubit.send / url_launcher / local state
- [ ] T006 Build to the phone; ask a finance summary and a choice question; check render + voice
- [ ] T007 Mark tasks; commit on `005-rich-replies`
