# Research: Developer tools switch

## Decision: read the preference in the Settings page state

**Rationale**: only Settings renders developer rows; SharedPreferences is already used by app_cubit and the
repositories. A cubit would add a lifecycle to maintain for one boolean.

**Alternatives considered**: a SettingsCubit (more code, no second reader), a repository field synced to the
server (the preference must stay local).

## Decision: render developer groups after the switch

**Rationale**: the brief asks for the sections below the switch and visible at once; conditional children of the
same ListView reflow instantly.

**Alternatives considered**: keep the Advanced section in place and only toggle its visibility (still "at once",
but the switch would sit above sections it controls).

## Decision: classification of rows

Developer (hidden): AI/STT/TTS provider/model text, voice threshold slider, log, AI-missing hint, engine extras
(USB/WiFi/BLE).
User (kept): profile, usage, default assistant, spoken replies, wake word, owner voice, permissions, link a
computer, theme, language.
