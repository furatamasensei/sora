# Sora UI style guide

Binding for every screen. Before building, open the reference pages and copy their structure.
A screen that breaks a MUST rule is sent back.

## Reference pages (copy these)

- List/marketplace page: `app/lib/features/integrations/view/integrations_page.dart` (+ `widgets/tool_tile.dart`).
- Settings-like page: `app/lib/features/settings/view/settings_page.dart` (GroupCard sections).
- Detail page: `app/lib/features/integrations/view/integration_detail_page.dart`.
- Chat cards: `app/lib/features/chat/openui/openui_view.dart`, `chat/view/widgets/plan_card.dart`, `file_card.dart`.

## MUST

1. **Page skeleton**: `Scaffold(appBar: FadeAppBar(title: Text(context.l10n.x)))`, body wrapped in `Readable`, a
   `ListView`/`ListView.builder` with the reference page's padding (lists: `EdgeInsets.fromLTRB(16, 8, 16, 24)`;
   settings-like: `fromLTRB(16, 4, 16, 32)`). Never a raw `AppBar`.
2. **Colours** only from `Theme.of(context).colorScheme` (roles in use: `onSurfaceVariant` for muted text, `primary`,
   `error`, `surfaceContainer*`, `outlineVariant`, `primaryContainer`). No `Color(0x...)`, no `Colors.*` outside
   `lib/app/theme.dart`. No `withOpacity`.
3. **Text** only from `Theme.of(context).textTheme` (`titleMedium` titles, `bodyMedium` body, `bodySmall` captions,
   `labelLarge`/`labelMedium` section labels), adjusted with `copyWith(color: ...)`. No `TextStyle(fontSize: ...)`.
4. **Shapes**: cards/groups radius 20, dialogs 28, photos 12, chips are stadiums (theme does it). Do not set your own.
5. **Spacing**: multiples of 4; 16 page/card padding, 12 between cards, 24 above a section label.
6. **Icons**: `TablerIcons` only (package `tabler_icons_plus`). No Material `Icons.*`.
7. **Shared widgets first**: `GroupCard` (grouped rows), `ToolTile`/`ToolIcon`/`IntegrationStateChip` (integration
   tiles and states), `InfoChip`, `EmptyState` (empty lists), `LabeledField` + theme input decoration or `bareField`
   (forms), `FadeAppBar`/`FadedScroll`, `Shimmer` (loading), `confirm()` / `askText()` / `toast()` from
   `core/widgets/dialogs.dart` (never a hand-built `AlertDialog` or `SnackBar`). A new shared look goes into
   `lib/core/widgets`, never inside one screen.
8. **Responsive**: `WindowSize.of(context)` (compact <600, medium, expanded >=1024); grids switch columns with
   `LayoutBuilder` as the integrations page does (2 columns at >=560). Check 360x740 phone and 1280x800 desktop with
   text scale 1.6: no overflow.
9. **Text in the UI** only through `context.l10n.<featurePrefixName>`, added to all four ARB files
   (`app_en.arb`, `app_id.arb`, `app_ja.arb`, `app_pt.arb`; pt is Brazilian Portuguese). Brand names may be literal
   with `// l10n-ignore: brand name`.
10. **States**: every async screen shows loading (Shimmer or the existing pattern), empty (`EmptyState`), error
    (muted text + retry, or `toast`) and success. Destructive actions use `confirm(..., destructive: true)`.
11. **Lists that grow** use `ListView.builder` (or the page's lazy pattern).
12. **Accessibility**: tap targets >= 48, icons that act have a `tooltip`/semantics label, no colour-only meaning.

## Review checklist (the lead runs it on every change)

`rg -n "Color\(0x|Colors\.|TextStyle\(|Icons\.|AlertDialog|SnackBar\(|withOpacity|AppBar\(" <changed files>` is
empty; widget tests cover phone + desktop sizes and large text; every new string exists in four ARB files.
