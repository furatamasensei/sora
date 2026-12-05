// One user request: a loop of POST /browser/turn model steps. Every tool the model asks for runs through
// background's run(), so it passes the same page scan, action gate and confirmations as a bridge command.
// Ends on a reply, an error, Stop, or when the turn cap is reached (25 actions are enforced by risk.js).
import { browserTurn } from "./api.js";

const MAX_TURNS = 30;
const MAX_CONTENT = 12000;

// Contract tool names -> the run(msg) commands of the fixed interface.
const TOOL_COMMANDS = {
  browser_lihat: () => ({ cmd: "snapshot" }),
  browser_klik: (args) => ({ cmd: "click", n: args.nomor }),
  browser_ketik: (args) => ({ cmd: "type", n: args.nomor, text: args.teks, submit: Boolean(args.kirim) }),
  browser_gulir: (args) => ({ cmd: "scroll", down: args.arah !== "atas" }),
  browser_kembali: () => ({ cmd: "back" }),
  browser_buka: (args) => ({ cmd: "open", url: args.url }),
};

function pageOf(model, verdict) {
  return {
    url: model.url,
    origin: model.origin,
    title: model.title,
    verdict: verdict.level,
    findings: (verdict.findings || []).map((f) => f.code).slice(0, 20),
  };
}

/**
 * @param {{text: string, emit: (event: object) => void, inspect: () => Promise<{model: object, verdict: object}>,
 *          run: (msg: object) => Promise<string>, isStopped: () => boolean}} options
 */
export async function runTask({ text, emit, inspect, run, isStopped }) {
  const tz = -new Date().getTimezoneOffset();
  const messages = [{ role: "user", content: String(text || "") }];
  try {
    for (let turn = 0; turn < MAX_TURNS; turn++) {
      if (isStopped()) return;
      const { model, verdict } = await inspect();
      const reply = await browserTurn(messages, pageOf(model, verdict), tz);
      if (isStopped()) return;
      if (!reply || reply.kind === "failed") {
        emit({ k: "error", reason_id: "failed" });
        return;
      }
      if (reply.kind === "reply") {
        emit({ k: "reply", text: reply.text });
        return;
      }
      if (reply.kind !== "tool_call" || !reply.assistant) {
        emit({ k: "error", reason_id: "failed" });
        return;
      }
      messages.push(reply.assistant);
      let result;
      const build = TOOL_COMMANDS[reply.name];
      if (!build) {
        result = "perintah itu tidak dikenal";
      } else {
        try {
          result = await run(build(reply.args || {}));
        } catch (err) {
          // a refusal is the model's to explain, so it comes back as the tool's result
          result = "gagal: " + String(err && err.message ? err.message : err);
        }
      }
      messages.push({ role: "tool", tool_call_id: reply.id, name: reply.name, content: String(result).slice(0, MAX_CONTENT) });
    }
    // the turn cap is the task limit, in the panel's own words
    emit({ k: "refused", reason_id: "refuse_task_limit" });
  } catch (err) {
    // ApiError.kind is signed_out | quota | subscription | unreachable | failed (the panel words them)
    const kind = err && (err.reason_id || err.code);
    if (kind === "signed_out") emit({ k: "signed_out" });
    else emit({ k: "error", reason_id: kind || "failed" });
  }
}
