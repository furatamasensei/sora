# Contract: fixed interfaces between agents

## A. Host crate (`host/src/computer/`), owner [BE-host]

```rust
// host/src/computer/mod.rs
pub const TOOL: &str = "kendalikan_komputer";           // main-model tool, arg {"tugas": string}
pub const MAX_STEPS: u32 = 40; pub const MAX_SECS: u64 = 600; pub const KEEP_SHOTS: usize = 3; pub const TASK_TOKENS_CAP: u64 = 600_000;
pub fn enabled() -> bool;                                // process-wide atomic, default false
pub fn set_enabled(on: bool);                            // set by the hub on UiCommand::SetComputerUse; false also calls request_stop()
pub fn available() -> bool;                              // cfg!(windows)
pub fn request_stop();                                   // STOP atomic (hotkey, button, switch off)
pub fn tool_spec() -> serde_json::Value;                 // OpenAI function spec for laptop_tools(); [] unless enabled() && available()
pub struct Ending { pub kind: EndKind, pub steps: u32, pub summary: String }  // summary: plain Indonesian
pub enum EndKind { Done, Stopped, StepCap, TimeCap, TokenCap, Failed, Quota }
pub fn run_task(task: &str, http: &dyn sora_core::Http, base: &str, token: &str,
                screen: &dyn Screen, input: &dyn Input, ui: &dyn Ui, cancelled: &dyn Fn() -> bool) -> Ending;

// host/src/computer/capture.rs  (Windows impl: GDI BitBlt; test impl: fake)
pub trait Screen { fn grab(&self) -> Result<Frame, String>; }            // physical pixels, RGB
pub struct Frame { pub w: u32, pub h: u32, pub rgb: Vec<u8> }
pub fn scale_for(w: u32, h: u32) -> f64;                                  // min(1.0, 1280 / max(w,h))
pub fn to_jpeg_scaled(f: &Frame) -> Result<(Vec<u8>, f64), String>;      // (jpeg, scale), quality 70
pub fn to_real(x: i64, y: i64, scale: f64) -> (i64, i64);                 // round(x/scale), round(y/scale)

// host/src/computer/input.rs  (Windows impl: SendInput)
pub trait Input {
    fn move_to(&self, x: i64, y: i64) -> Result<(), String>;
    fn click(&self, button: Button, count: u8) -> Result<(), String>;
    fn button(&self, button: Button, down: bool) -> Result<(), String>;
    fn scroll(&self, dx: i32, dy: i32) -> Result<(), String>;              // notches, + = down/right
    fn type_text(&self, text: &str) -> Result<(), String>;
    fn key(&self, chord: &str, repeat: u32) -> Result<(), String>;         // "ctrl+shift+t", "Return"
    fn cursor(&self) -> Result<(i64, i64), String>;
}
pub enum Button { Left, Right, Middle }

// host/src/computer/anthropic.rs
pub fn request_body(task: &str, w: u32, h: u32, messages: &[serde_json::Value]) -> serde_json::Value;  // contracts/anthropic-messages.md
pub struct Step { pub text: String, pub calls: Vec<Call>, pub assistant: serde_json::Value, pub tokens_in: u64, pub tokens_out: u64 }
pub struct Call { pub id: String, pub name: String, pub input: serde_json::Value }
pub fn parse_reply(v: &serde_json::Value) -> Result<Step, String>;

// host/src/computer/stop.rs
pub struct HotkeyGuard;                                  // RegisterHotKey Ctrl+Alt+S on its own thread; Drop unregisters
pub fn arm() -> Result<HotkeyGuard, String>;             // Err on non-Windows or when the key is taken
pub trait Ui { fn bar(&self, running: bool, step: u32) -> Result<(), String>; }   // Err on running=true aborts the task before any action
```
`DeskHost` (`host/src/assistant.rs`): `extra_tools()` chains `computer::tool_spec()`; `run_extra` routes `computer::TOOL` to `run_task` with `Screen`/`Input` Windows impls, `Event::Status("activity.computer")` per step and `Event::Tool("kendalikan_komputer {step}")`; result text = `Ending.summary`.

## B. Hub signals (Rust), owner [BE-hub]

```rust
// app/native/hub/src/signals/mod.rs
UiCommand::SetComputerUse { on: bool }     // new variant
UiCommand::StopComputer                    // new variant
#[derive(Serialize, Deserialize, RustSignal, SignalPiece)]
pub struct ComputerState { pub running: bool, pub step: u32, pub max_steps: u32, pub ending: String }  // ending "" while running; "done|stopped|step_cap|time_cap|token_cap|failed|quota" at the end
```
`host/src/hub.rs` `View` gains `computer: Option<(u32, u32)>` (step, max) only if the hub forwards it; otherwise `ComputerState` is sent from a callback `computer::set_listener(Box<dyn Fn(ComputerState-like tuple) + Send + Sync>)` (BE-hub picks the simpler; the Dart side only depends on `ComputerState`).

## C. Flutter (owner [FE])

```dart
// app/lib/features/computer_use/bloc/computer_use_cubit.dart
class ComputerUseState { final bool available;   // Platform.isWindows && !kIsWeb
  final bool enabled; final bool consented; final bool running; final int step; final int maxSteps; final String ending; }
class ComputerUseCubit extends Cubit<ComputerUseState> {
  Future<void> load();                  // prefs, sends SetComputerUse
  Future<bool> enable();                // shows nothing itself: returns true if consent already given
  Future<void> confirmConsent();        // sets consented + enabled, sends SetComputerUse{on:true}
  Future<void> disable();               // sends SetComputerUse{on:false}
  void stop();                          // sends StopComputer
}
// app/lib/features/computer_use/view/computer_use_tile.dart      Integrasi tile (ToolTile look)
// app/lib/features/computer_use/view/computer_use_setting.dart   Settings row (SwitchListTile look from settings_page)
// app/lib/features/computer_use/view/computer_consent_sheet.dart explanation + Aktifkan / Batal
// app/lib/features/computer_use/view/computer_bar.dart           compact always-on-top bar, step n/max, Stop
```
l10n keys prefix `computerUse…` (title, off/on, unavailable, consent title/body/confirm, barTitle, barStep {n,max}, stop, ending lines, activity label `chatActivityComputer`).
