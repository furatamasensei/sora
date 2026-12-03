# Server error codes

Every error the server returns to the app is JSON with two fields:

```json
{ "error": "Subscription is not active", "code": "subscription_inactive" }
```

`code` is stable: the app maps it to the user's language, so translating the app only needs this list.
`error` is the English fallback for logs and for a client that has no translation for a code. It is not meant
to be shown as-is.

Two refusals also carry the old fields installed apps read (`kode`, and `reset` for the quota): keep them,
the codes above are the ones to use from now on.

| Code | HTTP | English message | What it means for the user |
| --- | --- | --- | --- |
| `invalid_json` | 400 | Body must be a JSON object | The request the app sent was not shaped the way the server expects; nothing was saved. |
| `request_too_large` | 413 | Request body is too large | What the user tried to save is bigger than the server accepts (16 MB overall, less for some kinds of data). |
| `unauthorized` | 401 | Sign in first | The session or device token is missing, expired, or no longer valid; sign in again. |
| `forbidden` | 403 | Not allowed | The account is not allowed to do this. |
| `not_found` | 404 | Not found | The thing asked for does not exist on this server. |
| `method_not_allowed` | 405 | Method not allowed | The app used the wrong HTTP method for this endpoint. |
| `device_unpaired` | 410 | Device is not paired | These glasses were unpaired from the account; pair them again with a code from the phone. |
| `device_only` | 401 | This request is for glasses only | The phone app called an endpoint that only the glasses may call. |
| `storage_unavailable` | 503 | Storage is unavailable | The server cannot reach its database or file storage right now; try again shortly, nothing was lost. |
| `server_error` | 5xx | Something went wrong on the server | An unexpected failure; try again, and report it if it keeps happening. |
| `subscription_inactive` | 402 | Subscription is not active | The account has no active subscription. The app should offer to buy one. |
| `quota_exceeded` | 402 | Monthly quota is used up | The month's AI quota is spent. The refusal carries `reset`: the date (WIB, `YYYY-MM-DD`) the quota fills again. |
| `tier_required` | 402 | This feature needs a paid plan | The account is on the Free plan and this feature (Google integrations, automations) needs Pro or higher. The app should offer the plans page. |
| `daily_limit` | 402 | The free daily limit is used up | A Free account used up its day: `jenis` says `pesan` (messages) or `suara` (speech), and `reset` is the date (WIB) it fills again. |
| `upstream_unreachable` | 502 | Can't reach the service right now, try again later | The AI provider did not answer; try again in a moment. |
| `provider_not_configured` | 503 | Provider is not configured on the server | The server is missing the provider's key; the app can do nothing, report it. |
| `play_unreachable` | 502 | Can't reach Google Play right now, try again | The purchase could not be checked with Google Play; try again. |
| `purchase_owned_by_another_account` | 403 | This purchase belongs to another account | That purchase is bound to a different account and cannot be used here. |
| `not_from_google_play` | 401 | Not from Google Play | The notification did not come from Google Play; ignore it. |
| `queue_unavailable` | 503 | The service is busy, try again | The server is too busy to take the work; Google will retry. |
| `calendar_unreachable` | 502 | Can't reach Calendar right now, try again | Google Calendar did not answer (Calendar calls only; other integrations answer `google_unavailable`); try again in a moment. |
| `calendar_not_configured` | 503 | Calendar is not configured on the server | The server has no Calendar credentials; the app can do nothing, report it. |
| `calendar_code_rejected` | 400 | The calendar access code was rejected | Google refused the code the phone sent; connect again. |
| `integration_unknown` | 404 | There is no integration with that id | The app asked for an integration the server does not offer. |
| `integration_scope_missing` | 400 | Google did not grant the scope this integration needs | The user left a Google permission unticked; connect again and allow every box. |
| `integration_not_installed` | 409 | This integration is not installed | The integration is not connected for this account; the app should offer to install it. |
| `integration_needs_reconnect` | 409 | Google access expired; connect this integration again | Google revoked or expired the access; the user must connect the integration again. |
| `integration_grant_missing` | 400 | Google did not return a refresh token; remove Sora from your Google account and connect again | Google gave no long-lived access; the user must remove Sora in their Google account and connect again. |
| `integration_not_configured` | 503 | This integration is not configured on the server | The server has no Google credentials; the app can do nothing, report it. |
| `integration_code_rejected` | 400 | Google rejected the access code | Google refused the code the phone sent for a Sheets, Docs, Drive or Gmail integration; connect again. |
| `integration_account_mismatch` | 409 | Sora is connected to another Google account; remove the integrations there first | The user picked a different Google account than the one already connected; remove every integration first to switch accounts, or pick the same account. |
| `integration_file_unknown` | 404 | That file was not created by Sora | Sora may only touch files it created itself; the file id is not one of them. |
| `google_unavailable` | 502 | Google is not reachable right now, try again | Google did not answer: an API call, the sign-in code exchange, a token refresh, or the revoke on uninstall (the integration then stays installed); try again in a moment. |
| `invalid_input` | 400 | Varies: names the field that is wrong, e.g. `title must be 1-200 characters` | The request body for an integration or the calendar connect call is missing or malformed; nothing was changed. |
| `invalid_query` | 400 | Query must be 1-200 characters | The place search text is empty or too long. |
| `places_not_configured` | 503 | Place search is not configured on the server | The server has no Places key; the app should fall back to its own map search. |
| `places_quota_exceeded` | 429 | This month's free place searches are used up | Google's free place searches for the month are gone; the app should fall back to OpenStreetMap. |
| `places_unreachable` | 502 | Place search is having trouble right now, try again later | Google Places did not answer; try again or fall back. |
| `invalid_agenda` | 400 | Agenda items must be {id: {title, start, end, ...}}, each id [A-Za-z0-9_-] and not _sync | The agenda update was not shaped correctly; nothing was saved. |
| `invalid_finance` | 400 | Finance entries must be {type, amount, cat, at, …}, {budget: true, cat, amount} or {rule: true, merchant, cat} | The finance update was not shaped correctly; nothing was saved. |
| `invalid_memo` | 400 | Memos must be {id: {title?, body, pinned?, updated?, in?}} or {id: {folder: true, title?, in?, color?, pinned?}}, each id [A-Za-z0-9_-] | The memo update was not shaped correctly; nothing was saved. |
| `invalid_notes` | 400 | Each list must be an array of items | A to-do list in the notes update was not an array of items; nothing was saved. |
| `invalid_sessions` | 400 | Sessions must be {started, device, turns: [{role: user\|assistant, text}]} | The past-talk update was not shaped correctly; nothing was saved. |
| `invalid_feedback` | 400 | Feedback must be {message, rating, question, answer, model, platform} | The feedback body was missing a field or had a value out of range. |
| `feedback_store_failed` | 500 | Failed to save the feedback | The feedback could not be queued; the tap need not be repeated. |
| `settings_not_found` | 404 | No settings saved yet | This account has never saved settings; the app should use its defaults. |
| `pair_code_failed` | 500 | Failed to create a pairing code | The server could not make a pairing code; try again. |
| `invalid_device_id` | 400 | Invalid device id | The glasses' device id is not 12 uppercase hex characters. |
| `invalid_pair_code` | 400 | That pairing code is not valid | The pairing code is wrong, used already, or expired; make a new one on the phone. |
| `device_paired_elsewhere` | 409 | These glasses are paired to another account | These glasses belong to a different account; unpair them there first. |
| `device_not_found` | 404 | Glasses not found | No such glasses are paired to this account. |
| `qr_code_failed` | 500 | Failed to create a sign-in code | The computer could not start a QR sign-in; try again. |
| `invalid_login_code` | 400 | That sign-in code is not valid | The QR code is malformed, already used, or expired; show a new one. |
| `login_code_expired` | 410 | That sign-in code has expired | The QR code timed out (two minutes); show a new one. |
| `invalid_qr_secret` | 401 | Wrong QR secret | The computer is polling with the wrong secret; start a new QR sign-in. |
| `qr_already_approved` | 400 | This QR code was already scanned by another phone | Another phone already approved this code; the second phone must not retry. |
| `invalid_token` | 401 | Sign-in token is not valid | The Google ID token was malformed; sign in again. |
| `unknown_signing_key` | 401 | Sign-in key is not recognised | The token was signed with a key Google does not publish; sign in again. |
| `invalid_signing_key` | 401 | Sign-in key is not valid | Google's published key could not be used; sign in again. |
| `login_rejected` | 401 | Sign-in was rejected, try again | The token was expired, for another app, or otherwise refused. |
| `email_not_verified` | 401 | Email is not verified | The Google account's email is not verified; verify it in Google first. |
| `sign_in_unavailable` | 401 | Sign-in is unavailable right now, try again later | The server could not fetch Google's keys; try again shortly. |
| `unsupported_file_type` | 415 | That file type is not supported | Attachments must be an image, audio, PDF, or plain-text kind the app may send. |
| `empty_file` | 400 | The file is empty | The upload carried no bytes. |
| `attachment_store_failed` | 500 | Failed to save the attachment | The file could not be stored or sealed; try uploading again. |
| `attachment_not_found` | 404 | Attachment not found | The attachment does not exist for this account, or was deleted. |
| `attachment_unreadable` | 404 | Attachment can't be opened | The stored attachment cannot be opened with the server's key. |
| `invalid_referral_code` | 400 | That invite code is not valid | The referral code is mistyped, too short/long, or belongs to nobody; nothing was saved. |
| `own_referral_code` | 400 | That is your own code | The account entered the code it shares; a friend's code is needed. |
| `already_referred` | 409 | A friend's code was already entered | One code per account and it cannot be changed; the page keeps showing the first. |
| `referral_expired` | 409 | A friend's code can only be entered in the first 7 days | The seven-day window from the first sign-in has closed. |
