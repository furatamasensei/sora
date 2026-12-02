// One Worker for sorarin.app: the web pages, and api.sorarin.app in front of the server (Azure Container Apps Express
// takes no custom domain, and Cloudflare rewrites the Host header only on Enterprise, so the Worker forwards).
import { bindings, defineConfig } from "cf/config";

import * as entrypoint from "./src/index.ts" with { type: "cf-worker" };

export default defineConfig({
  worker: {
    name: "sorarin-web",
    entrypoint,
    compatibilityDate: "2026-11-01",
    domains: ["sorarin.app", "api.sorarin.app"],
    // user files for the server (specs/009-r2-attachments); FILES_SECRET is set with the secrets command
    env: { FILES: bindings.r2({ name: "sorarin" }), FILES_SECRET: bindings.secret() },
  },
});
