// One model step of a browser task, as the contract fixes it. The background worker owns the loop and
// the page; this module owns the wire: the bearer token, the request shape, and the answers the panel
// words for the user. Throws ApiError for everything that is not a normal reply.

import { server, token, signOut } from "./auth.js";

/**
 * kind: "signed_out" (no session, or the server refused it), "quota", "subscription",
 * "unreachable" (network), "failed" (anything else). The panel maps these to its own words.
 */
export class ApiError extends Error {
  constructor(kind, info = {}) {
    super(kind);
    this.name = "ApiError";
    this.kind = kind;
    this.reason_id = kind;
    this.status = info.status || 0;
    this.code = info.code || "";
    this.reset = info.reset ?? null;
  }
}

const read = async (response) => {
  try {
    return await response.json();
  } catch {
    return null;
  }
};

/**
 * POST /browser/turn for one step: the transcript, the page in words (verdict and findings only, never
 * page text), the timezone as the app sends it, and contract 2 (English tool names, specs/043). Resolves
 * the contract body (`reply` | `tool_call` | `failed`); throws ApiError otherwise.
 */
export async function browserTurn(messages, page, tz) {
  const session = await token();
  if (!session) throw new ApiError("signed_out");

  let response;
  try {
    response = await fetch((await server()) + "/browser/turn", {
      method: "POST",
      headers: {
        Authorization: "Bearer " + session,
        Accept: "application/json",
        "content-type": "application/json",
      },
      body: JSON.stringify({ messages, page, tz, contract: 2 }),
    });
  } catch {
    throw new ApiError("unreachable");
  }

  if (response.status === 401) {
    await signOut();
    throw new ApiError("signed_out", { status: 401 });
  }
  if (response.status === 402) {
    const body = await read(response);
    const code = body && body.code;
    throw new ApiError(code === "quota_exceeded" ? "quota" : "subscription", {
      status: 402,
      code,
      reset: body && body.reset,
    });
  }
  if (!response.ok) throw new ApiError("failed", { status: response.status });

  const body = await read(response);
  if (!body || !["reply", "tool_call", "failed"].includes(body.kind)) {
    throw new ApiError("failed", { status: response.status });
  }
  return body;
}
