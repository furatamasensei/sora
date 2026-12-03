// The marketing page is one string per language (specs/026-marketing-page): these assertions catch a missing
// translation, a broken template placeholder, or a link that would 404 on the Worker.
import { expect, test } from "bun:test";

import { home } from "./home.ts";

const id = home("id");
const en = home("en");

test("both languages render a complete document", () => {
  for (const [lang, page] of [
    ["id", id],
    ["en", en],
  ] as const) {
    expect(page.startsWith("<!doctype html>")).toBe(true);
    expect(page).toContain(`<html lang="${lang}">`);
    expect(page).toContain("</html>");
    expect(page.match(/<h1/g)?.length).toBe(1);
    expect(page).toContain('<main id="main">');
    expect(page).toContain('<footer class="footer">');
    expect(page).not.toContain("undefined");
    expect(page).not.toContain("[object Object]");
    expect(page).not.toContain("<img");
    expect(page).not.toContain("<script");
  }
});

test("each page links to the other language", () => {
  expect(id).toContain('href="/en"');
  expect(en).toContain('href="/"');
  expect(id).toContain('hreflang="en"');
  expect(en).toContain('hreflang="id"');
});

test("the page is a full marketing page", () => {
  for (const page of [id, en]) {
    expect(page).toContain('id="fitur"');
    expect(page).toContain('id="harga"');
    expect(page).toContain('id="faq"');
    expect(page.match(/<details>/g)?.length).toBe(8);
    expect(page).toContain("org.atomiklabs.sora");
    expect(page).toContain('href="/app"');
    expect(page).toContain('href="/privacy"');
    expect(page).toContain("AGPL-3.0");
    expect(page).toContain("100");
    expect(page).toContain("200");
    for (const name of ["Free", "Pro", "Max", "Ultra"]) expect(page).toContain(`<h3>${name}</h3>`);
  }
});

test("copy does not leak between the two languages", () => {
  expect(id).toContain("Download di Google Play");
  expect(id).not.toContain("Download on Google Play");
  expect(en).toContain("Download on Google Play");
  expect(en).not.toContain("Download di Google Play");
  expect(id).toContain("Kebijakan Privasi");
  expect(en).not.toContain("Kebijakan Privasi");
});