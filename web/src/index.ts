import { home } from "./home.ts";
import { notFound, privacy } from "./pages.ts";

/// The server's own address; api.sorarin.app forwards here unchanged (method, headers, body, streamed replies).
const ORIGIN = "https://sorarin-api.kindsmoke-5946e350.indonesiacentral.azurecontainerapps.io";

const html = (body: string, status = 200) =>
  new Response(body, { status, headers: { "content-type": "text/html; charset=utf-8", "cache-control": "public, max-age=300" } });

interface Env {
  /** The `sorarin` R2 bucket: user files (to-do attachments), sealed by the server before they arrive. */
  FILES: R2Bucket;
  /** Shared with the server (`FILES_SECRET`): only the server may read or write user files. */
  FILES_SECRET: string;
}

const enc = new TextEncoder();

/// User files for the server only: GET/PUT/DELETE api.sorarin.app/_files/attachments/<id> with `x-files-secret`.
/// The Worker holds the bucket binding, so no R2 key ever leaves Cloudflare.
async function files(req: Request, env: Env, key: string): Promise<Response> {
  const given = enc.encode(req.headers.get("x-files-secret") ?? "");
  const want = enc.encode(env.FILES_SECRET ?? "");
  if (!want.length || given.length !== want.length || !crypto.subtle.timingSafeEqual(given, want)) {
    return new Response("forbidden", { status: 403 });
  }
  if (!key.startsWith("attachments/") || key.includes("..")) return new Response("bad key", { status: 400 });
  switch (req.method) {
    case "GET": {
      const obj = await env.FILES.get(key);
      return obj ? new Response(obj.body) : new Response("not found", { status: 404 });
    }
    case "PUT":
      if (!req.body) return new Response("empty", { status: 400 });
      await env.FILES.put(key, req.body);
      return new Response(null, { status: 204 });
    case "DELETE":
      await env.FILES.delete(key);
      return new Response(null, { status: 204 });
    default:
      return new Response("method", { status: 405 });
  }
}

export default {
  async fetch(req: Request, env: Env): Promise<Response> {
    const url = new URL(req.url);
    if (url.hostname === "api.sorarin.app" && url.pathname.startsWith("/_files/")) {
      return files(req, env, decodeURIComponent(url.pathname.slice("/_files/".length)));
    }
    if (url.hostname === "api.sorarin.app") {
      // a new Request to the origin keeps the stream: Sora's replies and spoken audio arrive as they are written
      return fetch(new Request(ORIGIN + url.pathname + url.search, req));
    }
    if (url.pathname === "/") return html(home("id"));
    if (url.pathname === "/en" || url.pathname === "/en/") return html(home("en"));
    if (url.pathname === "/privasi" || url.pathname === "/privacy") return html(privacy);
    return html(notFound, 404);
  },
};
