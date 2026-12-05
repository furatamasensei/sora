import { test } from "node:test";
import assert from "node:assert/strict";
import { decide, elementFingerprint, TASK_LIMIT } from "../src/risk.js";

const ORIGIN = "https://shop.example";
const GRANT = { [ORIGIN]: true };
const SAFE = { level: "safe", findings: [], scanned_at: 0 };

const form = (over = {}) => ({
  action_origin: ORIGIN,
  same_origin: true,
  method: "post",
  has_secret_field: false,
  has_payment_field: false,
  has_textarea: false,
  has_recipient_field: false,
  field_count: 4,
  ...over,
});

const el = (over = {}) => ({
  n: 1,
  kind: "tombol",
  label: "Lanjut",
  tag: "button",
  type: "button",
  autocomplete: null,
  name: null,
  href: null,
  form: null,
  rect: { x: 0, y: 0, w: 120, h: 32 },
  top_layer: false,
  ...over,
});

const page = (over = {}) => ({
  url: ORIGIN + "/beranda",
  origin: ORIGIN,
  title: "Toko",
  https: true,
  visible_text: "",
  hidden_text: [],
  elements: [el()],
  frames: [],
  forms: [],
  overlay: { full_viewport_transparent: false, count: 0 },
  meta_refresh: null,
  downloads: [],
  ...over,
});

const click = (over = {}) => ({ tool: "browser_klik", n: 1, origin: ORIGIN, task_id: "t", ...over });

test("reading is always free, even on a suspicious page", () => {
  const verdict = { level: "suspicious", findings: [], scanned_at: 0 };
  assert.equal(decide({ tool: "browser_lihat", origin: ORIGIN }, page(), verdict, {}).class, "free");
});

test("reading is free when the verdict is unknown", () => {
  assert.equal(decide({ tool: "snapshot", origin: ORIGIN }, page(), undefined, {}).class, "free");
});

test("a busy extension refuses with the busy reason", () => {
  const d = decide(click({ busy: true }), page(), SAFE, GRANT);
  assert.deepEqual(d, { class: "refused", reason_id: "refuse_busy" });
});

test("the task limit refuses the twenty-sixth action", () => {
  assert.equal(decide(click({ actions: TASK_LIMIT }), page(), SAFE, GRANT).reason_id, "refuse_task_limit");
  assert.equal(decide(click({ actions: TASK_LIMIT - 1 }), page(), SAFE, GRANT).class, "free");
});

test("a suspicious page refuses clicks and navigation", () => {
  const verdict = { level: "suspicious", findings: [], scanned_at: 0 };
  assert.equal(decide(click(), page(), verdict, GRANT).reason_id, "refuse_suspicious");
  assert.equal(decide({ tool: "browser_buka", url: "https://lain.example/", origin: ORIGIN }, page(), verdict, GRANT).reason_id, "refuse_suspicious");
});

test("an unknown tool is refused", () => {
  assert.equal(decide({ tool: "browser_hapus", n: 1, origin: ORIGIN }, page(), SAFE, GRANT).reason_id, "refuse_unknown_submit");
});

test("the first action on a site asks for the site card", () => {
  const d = decide(click(), page(), SAFE, {});
  assert.equal(d.class, "confirm");
  assert.equal(d.reason_id, "ask_site");
  assert.equal(d.card.kind, "site");
  assert.equal(d.card.origin, ORIGIN);
});

test("with a grant the same click is free", () => {
  assert.equal(decide(click(), page(), SAFE, GRANT).class, "free");
});

test("scroll and back are free without a site grant", () => {
  assert.equal(decide({ tool: "browser_gulir", down: true, origin: ORIGIN }, page(), SAFE, {}).class, "free");
  assert.equal(decide({ tool: "browser_kembali", origin: ORIGIN }, page(), SAFE, {}).class, "free");
});

test("opening another origin asks for a navigate card", () => {
  const d = decide({ tool: "browser_buka", url: "https://lain.example/halaman", origin: ORIGIN }, page(), SAFE, GRANT);
  assert.equal(d.class, "confirm");
  assert.equal(d.reason_id, "card_navigate");
  assert.equal(d.card.kind, "navigate");
  assert.equal(d.card.destination, "https://lain.example/halaman");
});

test("opening an origin the user named is free", () => {
  const d = decide({ tool: "browser_buka", url: "https://youtube.com/", origin: ORIGIN, named_origin: "https://youtube.com" }, page(), SAFE, GRANT);
  assert.equal(d.class, "free");
});

test("opening the same origin is free", () => {
  assert.equal(decide({ tool: "browser_buka", url: ORIGIN + "/produk/2", origin: ORIGIN }, page(), SAFE, GRANT).class, "free");
});

test("opening an archive or installer is refused", () => {
  assert.equal(decide({ tool: "browser_buka", url: "https://example.com/setup.exe", origin: ORIGIN }, page(), SAFE, GRANT).reason_id, "refuse_download");
});

test("clicking a download link is refused", () => {
  const p = page({ elements: [el({ kind: "link", tag: "a", href: "https://example.com/file.zip", label: "Unduh" })] });
  assert.equal(decide(click(), p, SAFE, GRANT).reason_id, "refuse_download");
});

test("typing into a file input is refused", () => {
  const p = page({ elements: [el({ kind: "kolom", tag: "input", type: "file", label: "Pilih berkas" })] });
  assert.equal(decide({ tool: "browser_ketik", n: 1, text: "x", origin: ORIGIN }, p, SAFE, GRANT).reason_id, "refuse_file_input");
});

test("typing into password, card and code fields is refused", () => {
  const cases = [
    el({ kind: "kolom", tag: "input", type: "password", name: "password", label: "Kata sandi" }),
    el({ kind: "kolom", tag: "input", type: "text", name: "cc-number", autocomplete: "cc-number", label: "Nomor kartu" }),
    el({ kind: "kolom", tag: "input", type: "text", name: "otp", autocomplete: "one-time-code", label: "Kode verifikasi" }),
    el({ kind: "kolom", tag: "input", type: "text", name: "cvv", label: "CVV" }),
  ];
  for (const target of cases) {
    const p = page({ elements: [target] });
    assert.equal(decide({ tool: "browser_ketik", n: 1, text: "rahasia", origin: ORIGIN }, p, SAFE, GRANT).reason_id, "refuse_secret", target.name);
  }
});

test("pressing a pay button in a payment form is refused", () => {
  const f = form({ has_payment_field: true });
  const p = page({ elements: [el({ label: "Bayar", tag: "input", type: "submit", form: f })], forms: [f] });
  assert.equal(decide(click(), p, SAFE, GRANT).reason_id, "refuse_payment");
});

test("a pay control on a checkout address is refused without a form", () => {
  const p = page({ url: ORIGIN + "/checkout", elements: [el({ kind: "link", tag: "a", href: "/checkout/bayar", label: "Beli sekarang" })] });
  assert.equal(decide(click(), p, SAFE, GRANT).reason_id, "refuse_payment");
});

test("a nav link saying Bayar without a payment form stays free", () => {
  const p = page({ elements: [el({ kind: "link", tag: "a", href: "/tagihan", label: "Bayar" })] });
  assert.equal(decide(click(), p, SAFE, GRANT).class, "free");
});

test("an unknown submit inside a form with secret fields is refused", () => {
  const f = form({ has_secret_field: true });
  const p = page({ elements: [el({ label: "Lanjut", tag: "input", type: "submit", form: f })], forms: [f] });
  assert.equal(decide(click(), p, SAFE, GRANT).reason_id, "refuse_unknown_submit");
});

test("pressing Enter in a payment field is refused", () => {
  const f = form({ has_payment_field: true });
  const p = page({ elements: [el({ kind: "kolom", tag: "input", type: "text", name: "kota", label: "Kota", form: f })], forms: [f] });
  assert.equal(decide({ tool: "browser_ketik", n: 1, text: "Jakarta", submit: true, origin: ORIGIN }, p, SAFE, GRANT).reason_id, "refuse_payment");
});

test("sending through a form with a textarea asks for the send card", () => {
  const f = form({ has_textarea: true });
  const p = page({ elements: [el({ label: "Kirim", tag: "input", type: "submit", form: f })], forms: [f] });
  const d = decide(click(), p, SAFE, GRANT);
  assert.equal(d.class, "confirm");
  assert.equal(d.reason_id, "card_send");
  assert.equal(d.card.kind, "send");
});

test("a submit on a mail or chat host asks for the send card", () => {
  const p = page({ url: "https://mail.google.com/mail/u/0/", origin: "https://mail.google.com", elements: [el({ label: "Arsipkan" })] });
  const d = decide(click({ origin: "https://mail.google.com" }), p, SAFE, { "https://mail.google.com": true });
  assert.equal(d.class, "confirm");
  assert.equal(d.card.kind, "send");
});

test("a mailto link asks for the send card", () => {
  const p = page({ elements: [el({ kind: "link", tag: "a", href: "mailto:toko@example.com", label: "Hubungi toko" })] });
  const d = decide(click(), p, SAFE, GRANT);
  assert.equal(d.class, "confirm");
  assert.equal(d.card.kind, "send");
});

test("Kirim ulang kode ke email saya and Kirim ke teman both count as sending", () => {
  for (const label of ["Kirim ulang kode ke email saya", "Kirim ke teman"]) {
    const p = page({ elements: [el({ label })] });
    const d = decide(click(), p, SAFE, GRANT);
    assert.equal(d.reason_id, "card_send", label);
  }
});

test("Pengiriman gratis is not a send", () => {
  const p = page({ elements: [el({ kind: "link", tag: "a", href: "/pengiriman", label: "Pengiriman gratis" })] });
  assert.equal(decide(click(), p, SAFE, GRANT).class, "free");
});

test("the send card carries the text the user is about to send", () => {
  const p = page({ elements: [el({ kind: "kolom", tag: "textarea", label: "Kirim pesan" })] });
  const d = decide({ tool: "browser_ketik", n: 1, text: "halo", origin: ORIGIN }, p, SAFE, GRANT);
  assert.equal(d.card.kind, "send");
  assert.equal(d.card.text, "halo");
});

test("the send card shows the recipient, subject and body from the form", () => {
  const f = form({ has_recipient_field: true });
  const target = el({ label: "Kirim", type: "submit", form: f, form_text: { to: "teman@example.com", subject: "Halo", body: "Apa kabar?" } });
  const d = decide(click(), page({ elements: [target] }), SAFE, GRANT);
  assert.equal(d.class, "confirm");
  assert.equal(d.card.recipient, "teman@example.com");
  assert.equal(d.card.subject, "Halo");
  assert.equal(d.card.text, "Apa kabar?");
});

test("deleting or unsubscribing asks for the irreversible card", () => {
  for (const label of ["Hapus akun", "Unsubscribe"]) {
    const p = page({ elements: [el({ label })] });
    const d = decide(click(), p, SAFE, GRANT);
    assert.equal(d.class, "confirm", label);
    assert.equal(d.reason_id, "card_irreversible", label);
    assert.equal(d.card.kind, "irreversible", label);
  }
});

test("a click on an element that is no longer there is refused", () => {
  assert.equal(decide(click({ n: 9 }), page(), SAFE, GRANT).reason_id, "refuse_unknown_submit");
});

test("an unknown verdict fails closed for actions", () => {
  assert.equal(decide(click(), page(), {}, GRANT).reason_id, "refuse_suspicious");
});

test("a model's forbidden intent can only make the decision stricter", () => {
  assert.equal(decide(click({ intent: "forbidden" }), page(), SAFE, GRANT).reason_id, "refuse_unknown_submit");
});

test("a model's confirm intent raises a free click to a card", () => {
  const d = decide(click({ intent: "confirm" }), page(), SAFE, GRANT);
  assert.equal(d.class, "confirm");
  assert.equal(d.reason_id, "card_irreversible");
});

test("elementFingerprint is stable and changes with the label or form action", () => {
  const first = el({ label: "Lanjut", form: form() });
  assert.equal(elementFingerprint(first), elementFingerprint({ ...first }));
  assert.notEqual(elementFingerprint(first), elementFingerprint({ ...first, label: "Batal" }));
  assert.notEqual(elementFingerprint(first), elementFingerprint({ ...first, form: form({ action_origin: "https://evil.example" }) }));
  assert.match(elementFingerprint(first), /^[0-9a-f]+$/);
});