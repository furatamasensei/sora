# Contract: the computer side (Rust, crate `host`) and the core change

Fixed signatures between agents. Module `sora/host/src/localmcp/` with files owned by one agent each (tasks.md).

## stdio.rs (agent H1)
```rust
pub struct Stdio { /* child, writer, pending map */ }
impl Stdio {
    /// Starts `cmd` with `args`/`env`, no console window on Windows, stdin/stdout piped, stderr drained to the log.
    pub fn spawn(cmd: &std::path::Path, args: &[String], env: &[(String, String)]) -> Result<Stdio, String>;
    /// JSON-RPC 2.0 request (newline-delimited), waits for the response with the same id. Err("timeout") after `timeout`.
    pub fn request(&self, method: &str, params: serde_json::Value, timeout: std::time::Duration) -> Result<serde_json::Value, String>;
    pub fn notify(&self, method: &str, params: serde_json::Value) -> Result<(), String>;
    pub fn alive(&self) -> bool;
    pub fn stop(&mut self); // kill + wait; also called by Drop
}
/// initialize (protocolVersion "2025-06-18", clientInfo name "sora"), notifications/initialized.
pub fn handshake(s: &Stdio) -> Result<(), String>;
/// tools/list following nextCursor. Each tool: name, description, input_schema, annotations.readOnlyHint (Option<bool>).
pub fn list_tools(s: &Stdio) -> Result<Vec<RawTool>, String>;
/// tools/call; joins `text` content with "\n"; first `image` content (base64 + mimeType) returned raw.
pub fn call_tool(s: &Stdio, name: &str, args: &serde_json::Value, timeout: std::time::Duration) -> Result<RawResult, String>;
pub struct RawTool { pub name: String, pub description: String, pub input_schema: serde_json::Value, pub read_only_hint: Option<bool> }
pub struct RawResult { pub text: String, pub is_error: bool, pub image: Option<(String /*mime*/, String /*base64*/)> }
```

## catalog.rs and setup.rs (agent H2)
```rust
// catalog.rs
pub enum Launch { Uvx { package: &'static str, env: &'static [(&'static str, &'static str)] }, Launcher }
pub struct Entry { pub id: &'static str, pub name: &'static str, pub os: &'static [&'static str], pub launch: Launch,
    pub reads: &'static [&'static str], pub always_write: &'static [&'static str], pub hidden: &'static [&'static str],
    pub steps: &'static [&'static str] }
pub const ENTRIES: &[Entry];                       // blender, roblox_studio
pub fn find(id: &str) -> Option<&'static Entry>;
// setup.rs
#[derive(Clone, Copy, PartialEq, Debug)] pub enum StepState { Done, Doing, Todo, NeedsUser, Failed }
#[derive(Clone, Debug)] pub struct Step { pub id: &'static str, pub state: StepState, pub hint: Option<&'static str> }
/// Idempotent: detects what is done, performs automatic steps in order until one needs the user, fails or is slow
/// (a step running longer than 60 s returns Doing and continues on the next call). Never asks for a path.
pub fn advance(entry: &Entry, data_dir: &std::path::Path) -> Vec<Step>;
/// The command to spawn for `entry` once all steps before `check` are Done: (program, args, env).
pub fn command(entry: &Entry, data_dir: &std::path::Path) -> Option<(std::path::PathBuf, Vec<String>, Vec<(String, String)>)>;
/// Opens the app (Blender with the Sora startup script; Roblox Studio) for a call that found it closed.
pub fn open_app(entry: &Entry, data_dir: &std::path::Path) -> Result<(), String>;
```

## mod.rs (agent H1)
```rust
pub struct Manager { /* per entry: Option<Stdio>, steps, tools, state, call lock */ }
pub struct CallResult { pub text: String, pub is_error: bool, pub image_b64: Option<String> /*jpeg ≤1280px*/, pub code: Option<&'static str> }
impl Manager {
    pub fn new(data_dir: std::path::PathBuf) -> std::sync::Arc<Manager>;
    /// Heartbeat body (data-model.md Report). Cheap; reads cached state.
    pub fn report(&self, host_id: &str, name: &str) -> serde_json::Value;
    /// Applies the account's enabled set: starts/advances setup for enabled entries (background threads, never blocks),
    /// stops helpers of entries no longer enabled. Called with every heartbeat answer; also re-checks needs_user steps.
    pub fn reconcile(self: &std::sync::Arc<Self>, enabled: &[String]);
    /// One call, serialised per entry; reopens a closed app once; applies hidden/read rules; downsizes images.
    pub fn call(&self, entry: &str, tool: &str, args: &serde_json::Value) -> CallResult;
    pub fn stop_all(&self); // app exit
}
pub fn read_only(entry: &catalog::Entry, t: &stdio::RawTool) -> bool; // data-model.md rule
```

## relay.rs (agent H3)
```rust
pub struct RelayCfg { pub server: String, pub bearer: std::sync::Arc<dyn Fn() -> Option<String> + Send + Sync>,
    pub host_id: String, pub name: String }
/// Spawns two threads: heartbeat (PUT /local/host every 20 s, every 5 s while any entry is setting_up; applies the
/// `enabled` answer via Manager::reconcile) and the job loop (GET /local/jobs/next?wait=25, run Manager::call on a
/// worker, POST the result). Backs off 5→60 s on errors; stops when `stop` is set. Uses `sora_core` HTTP like the other host code.
pub fn start(manager: std::sync::Arc<Manager>, cfg: RelayCfg, stop: std::sync::Arc<std::sync::atomic::AtomicBool>);
pub fn host_id(data_dir: &std::path::Path) -> String; // reads or creates localmcp/host_id
```
Wiring (H3): `host/src/hub.rs` `Hub::new` creates the Manager, starts the relay once the account bearer exists, `stop_all` on drop.

## core change (agent C1, file `core/src/connectors.rs` and `core/src/agent.rs`, after 029 merges)
```rust
pub struct Fetched { pub tools: Vec<Tool>, pub unavailable: Vec<Unavailable> }
pub struct Unavailable { pub connector: String, pub connector_name: String, pub reason: String }
pub fn fetch(cfg: &Config, http: &dyn Http) -> Result<Fetched, String>;   // GET /connectors/tools, now with `unavailable`
pub fn tools(cfg: &Config, http: &dyn Http) -> Result<Vec<Tool>, String>; // unchanged signature: fetch(..).tools
pub fn prompt_line(tools: &[Tool], unavailable: &[Unavailable]) -> String; // adds the local-app lines (below)
```
`Tool` gains `pub local: bool` (from `"local": true`). `run` reads optional `image_b64` into `ToolOut.image` (base64 decode) and maps the new error codes (local-api.md) to the Indonesian model text. Prompt additions for local apps (Indonesian): the app runs on the user's own computer; prefer non-destructive changes; plan steps must name what they will replace or delete; tell the user plainly when an app in `unavailable` is needed and why it cannot be used.
