import { home, privacy, notFound } from "./pages.ts";

/// The server's own address; api.sorarin.app forwards here unchanged (method, headers, body, streamed replies).
const ORIGIN = "https://sorarin-api.kindsmoke-5946e350.indonesiacentral.azurecontainerapps.io";

const html = (body: string, status = 200) =>
  new Response(body, { status, headers: { "content-type": "text/html; charset=utf-8", "cache-control": "public, max-age=300" } });

export default {
  async fetch(req: Request): Promise<Response> {
    const url = new URL(req.url);
    if (url.hostname === "api.sorarin.app") {
      // a new Request to the origin keeps the stream: Sora's replies and spoken audio arrive as they are written
      return fetch(new Request(ORIGIN + url.pathname + url.search, req));
    }
    if (url.pathname === "/") return html(home);
    if (url.pathname === "/privasi" || url.pathname === "/privacy") return html(privacy);
    return html(notFound, 404);
  },
};
