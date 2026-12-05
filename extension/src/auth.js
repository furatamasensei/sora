// Signing in to Sorarin from the panel: a one-time code shown as a QR, approved by the signed-in phone
// (the same flow the web app uses; the secret that polls never appears in the QR). The session token
// lives in storage.local, so the browser keeps the sign-in across restarts.

// Mirrors app/lib/core/config.dart (sorarinServer).
export const SERVER = "https://sorarin-api.kindsmoke-5946e350.indonesiacentral.azurecontainerapps.io";

/// The phone only accepts our QR: the same prefix the app's scanner reads.
export const QR_PREFIX = "sorarin-login:";

export const SESSION_KEY = "session";

const read = async (response) => {
  try {
    return await response.json();
  } catch {
    return null;
  }
};

/** A fresh one-time code: `{ code, secret, expires_at }` (unix seconds). */
export async function startSignIn() {
  const response = await fetch(SERVER + "/auth/qr", {
    method: "POST",
    headers: { Accept: "application/json" },
  });
  const body = response.ok ? await read(response) : null;
  if (!body || typeof body.code !== "string" || typeof body.secret !== "string") {
    throw new Error("qr_failed");
  }
  return {
    code: body.code,
    secret: body.secret,
    expires_at: Math.floor(Date.now() / 1000) + (Number(body.expires_in) || 120),
  };
}

/**
 * One poll: `{ token }` once the phone approved, null while it waits, "expired" when the code ran out.
 * Saves the session before answering.
 */
export async function pollSignIn({ code, secret }) {
  const response = await fetch(SERVER + "/auth/qr/" + encodeURIComponent(code), {
    headers: { "x-qr-secret": secret, Accept: "application/json" },
  });
  if (response.status === 202) return null;
  if (response.status === 410) return "expired";
  if (!response.ok) throw new Error("poll_failed");
  const body = await read(response);
  if (!body || typeof body.token !== "string" || !body.token) throw new Error("poll_failed");
  await chrome.storage.local.set({
    [SESSION_KEY]: { token: body.token, signed_in_at: Math.floor(Date.now() / 1000) },
  });
  return { token: body.token };
}

/** The saved session token, or null when signed out. */
export async function token() {
  const stored = await chrome.storage.local.get(SESSION_KEY);
  const session = stored && stored[SESSION_KEY];
  return session && typeof session.token === "string" && session.token ? session.token : null;
}

/** Forget the session (sign-out, or the server refusing it). */
export async function signOut() {
  await chrome.storage.local.remove(SESSION_KEY);
}
